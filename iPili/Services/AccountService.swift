import Foundation
import Observation
import Security

nonisolated struct VIPStatus: Sendable {
    let isActive: Bool?
    let type: Int?
    let expiresAt: Date?
}

nonisolated struct AccountProfile: Sendable {
    let mid: Int
    let name: String
    let avatarURL: URL?
    let vip: VIPStatus

    init(_ data: BiliJSON) throws {
        guard data["isLogin"].flag == true else { throw ServiceError.sessionExpired }
        guard let mid = data["mid"].int, mid > 0, let name = data["uname"].text else {
            throw ServiceError.invalidResponse
        }
        self.mid = mid
        self.name = name
        avatarURL = data["face"].mediaURL
        let expiry = data["vipDueDate"].integer ?? data["vip"]["due_date"].integer
        vip = VIPStatus(
            isActive: data["vipStatus"].flag ?? data["vip"]["status"].flag,
            type: data["vipType"].int ?? data["vip"]["type"].int,
            expiresAt: expiry.flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0) / 1000) : nil }
        )
    }
}

nonisolated enum SessionState: Sendable {
    case restoring, guest, authenticated(AccountProfile), expired
}

nonisolated struct QRChallenge: Sendable {
    let id: UUID
    let url: URL
    let expiresAt: Date?
    let pollInterval: Duration
}

nonisolated enum QRPoll: Sendable {
    case waiting, scanned, expired, signedIn(AccountProfile)
}

@MainActor protocol AccountAPI: AnyObject {
    var state: SessionState { get }
    func restore() async throws
    func beginQRLogin() async throws -> QRChallenge
    func pollQRLogin(_ challenge: QRChallenge) async throws -> QRPoll
    func cancelQRLogin()
    func cancelQRLogin(_ challenge: QRChallenge)
    func refreshProfile() async throws -> AccountProfile
    func signOut() async
}

private struct StoredAccount: Codable {
    let cookies: AccountCookies
    let mid: Int
    let name: String
    let avatarURL: URL?
}

@MainActor @Observable
final class AccountService: AccountAPI {
    private(set) var state: SessionState = .restoring
    private(set) var generation = 0
    @ObservationIgnored private var credentials: AccountCookies?
    @ObservationIgnored private var currentChallenge: (UUID, String)?
    @ObservationIgnored private var challengeGeneration = UUID()
    @ObservationIgnored private var pollingChallenge: UUID?
    @ObservationIgnored private var restoring = false
    let transport: BiliAccountTransport
    private let persistent: Bool

    init(transport: BiliAccountTransport, persistent: Bool) {
        self.transport = transport
        self.persistent = persistent
    }

    func restore() async throws {
        guard case .restoring = state, !restoring else { return }
        restoring = true
        defer { restoring = false }
        guard persistent, let stored = try load() else {
            state = .guest
            return
        }
        credentials = stored.cookies
        let version = generation
        do {
            _ = try await refreshProfile()
        } catch ServiceError.transport {
            guard generation == version else { throw CancellationError() }
            generation += 1
            state = .authenticated(AccountProfile(cached: stored))
        } catch ServiceError.sessionExpired {
            return
        }
    }

    func beginQRLogin() async throws -> QRChallenge {
        cancelQRLogin()
        let id = challengeGeneration
        let result = try await transport.request("/x/passport-login/web/qrcode/generate", host: .passport)
        try Task.checkCancellation()
        guard challengeGeneration == id else { throw CancellationError() }
        guard let url = result.data["url"].mediaURL, let token = result.data["qrcode_key"].text else {
            throw ServiceError.invalidResponse
        }
        currentChallenge = (id, token)
        return QRChallenge(id: id, url: url, expiresAt: nil, pollInterval: .seconds(2))
    }

    func pollQRLogin(_ challenge: QRChallenge) async throws -> QRPoll {
        guard let (id, token) = currentChallenge, id == challenge.id,
              pollingChallenge != id else { throw CancellationError() }
        pollingChallenge = id
        defer { if pollingChallenge == id { pollingChallenge = nil } }
        let result = try await transport.request(
            "/x/passport-login/web/qrcode/poll", host: .passport, query: ["qrcode_key": token]
        )
        try Task.checkCancellation()
        guard currentChallenge?.0 == id else { throw CancellationError() }
        switch result.data["code"].int {
        case 86101: return .waiting
        case 86090: return .scanned
        case 86038:
            cancelQRLogin()
            return .expired
        case 0:
            let allowed = ["SESSDATA", "bili_jct", "DedeUserID", "DedeUserID__ckMd5", "sid"]
            var values: [String: String] = [:]
            for cookie in result.cookies where allowed.contains(cookie.name) {
                values[cookie.name] = cookie.value
            }
            if let url = result.data["url"].mediaURL,
               let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
               components.host == "www.bilibili.com" {
                for field in components.queryItems ?? [] where allowed.contains(field.name) && values[field.name] == nil {
                    if field.name == "SESSDATA" {
                        // Retain percent encoding in the value supplied for the Cookie header.
                        values[field.name] = components.percentEncodedQueryItems?.first { $0.name == field.name }?.value
                    } else {
                        values[field.name] = field.value
                    }
                }
            }
            values = values.filter { !$0.value.isEmpty && $0.value.utf8.allSatisfy { (33...126).contains($0) && $0 != 59 } }
            guard values["SESSDATA"] != nil, values["bili_jct"] != nil else {
                throw ServiceError.invalidResponse
            }
            let cookies = AccountCookies(values: values)
            let profile = try await fetchProfile(cookies)
            try Task.checkCancellation()
            guard currentChallenge?.0 == id else { throw CancellationError() }
            try save(cookies, profile: profile)
            cancelQRLogin()
            generation += 1
            credentials = cookies
            state = .authenticated(profile)
            return .signedIn(profile)
        case let code?:
            throw ServiceError.rejected(code: code, message: result.data["message"].text ?? "")
        case nil: throw ServiceError.invalidResponse
        }
    }

    func cancelQRLogin(_ challenge: QRChallenge) {
        if currentChallenge?.0 == challenge.id { cancelQRLogin() }
    }

    func cancelQRLogin() {
        challengeGeneration = UUID()
        currentChallenge = nil
        pollingChallenge = nil
    }

    func refreshProfile() async throws -> AccountProfile {
        guard let credentials else { throw ServiceError.loginRequired }
        let version = generation
        do {
            let profile = try await fetchProfile(credentials)
            try check(version)
            try save(credentials, profile: profile)
            if case .restoring = state { generation += 1 }
            state = .authenticated(profile)
            return profile
        } catch ServiceError.sessionExpired {
            invalidate(version)
            throw ServiceError.sessionExpired
        }
    }

    func signOut() async {
        cancelQRLogin()
        clear(to: .guest)
    }

    func snapshot() throws -> (cookies: AccountCookies, mid: Int, generation: Int) {
        guard case .authenticated(let profile) = state, let credentials else {
            if case .expired = state { throw ServiceError.sessionExpired }
            throw ServiceError.loginRequired
        }
        return (credentials, profile.mid, generation)
    }

    func downloadContext() -> (mid: Int?, generation: Int) {
        ((try? snapshot())?.mid, generation)
    }

    func check(_ version: Int) throws {
        try Task.checkCancellation()
        guard version == generation else { throw CancellationError() }
    }

    func invalidate(_ version: Int) {
        if version == generation { clear(to: .expired) }
    }

    private func fetchProfile(_ cookies: AccountCookies) async throws -> AccountProfile {
        try await AccountProfile(transport.request("/x/web-interface/nav", cookies: cookies).data)
    }

    private func clear(to state: SessionState) {
        generation += 1
        credentials = nil
        if persistent { SecItemDelete(keychainQuery as CFDictionary) }
        self.state = state
    }

    private var keychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.icerya.iPili.bilibili",
         kSecAttrAccount as String: "active"]
    }

    private func load() throws -> StoredAccount? {
        var query = keychainQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw ServiceError.unavailable }
        return try JSONDecoder().decode(StoredAccount.self, from: data)
    }

    private func save(_ cookies: AccountCookies, profile: AccountProfile) throws {
        guard persistent else { return }
        let data = try JSONEncoder().encode(StoredAccount(
            cookies: cookies, mid: profile.mid, name: profile.name, avatarURL: profile.avatarURL
        ))
        let attributes = [kSecValueData as String: data]
        let status = SecItemUpdate(keychainQuery as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound else { throw ServiceError.unavailable }
        var query = keychainQuery
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw ServiceError.unavailable }
    }
}

private extension AccountProfile {
    init(cached: StoredAccount) {
        mid = cached.mid
        name = cached.name
        avatarURL = cached.avatarURL
        vip = VIPStatus(isActive: nil, type: nil, expiresAt: nil)
    }
}

nonisolated struct SignedInAPI: Sendable {
    let account: AccountService

    func request(
        _ path: String, host: BiliAccountTransport.Host = .api,
        query: [String: String] = [:], form: [String: String]? = nil,
        signed: Bool = false, csrfInQuery: Bool = false, expectedGeneration: Int? = nil,
        json: Data? = nil, upload: BiliImageUpload? = nil,
        referer: String = BilibiliConstants.referer
    ) async throws -> BiliJSON {
        let session = try await account.snapshot()
        if let expectedGeneration, expectedGeneration != session.generation { throw CancellationError() }
        var form = form
        var query = query
        if form != nil || csrfInQuery || json != nil {
            guard let csrf = session.cookies.csrf else { throw ServiceError.sessionExpired }
            form?["csrf"] = csrf
            if csrfInQuery || json != nil {
                query["csrf"] = csrf
                query["csrf_token"] = csrf
            }
        }
        do {
            let result = try await account.transport.request(
                path, host: host, query: query, form: form, cookies: session.cookies,
                signed: signed, mutation: csrfInQuery, json: json, upload: upload, referer: referer
            )
            try await account.check(session.generation)
            return result.data
        } catch {
            try await account.check(session.generation)
            if case ServiceError.sessionExpired = error {
                await account.invalidate(session.generation)
            }
            throw error
        }
    }
}
