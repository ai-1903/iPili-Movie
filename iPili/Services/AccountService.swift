import Foundation
import Observation
import Security

nonisolated struct VIPStatus: Hashable, Sendable {
    let isActive: Bool?
    let type: Int?
    let expiresAt: Date?
}

nonisolated enum AccountNameHighlight: Equatable, Sendable {
    case normal
    case pink
    case aprilFoolsGreen
}

nonisolated struct AccountProfile: Sendable {
    let mid: Int
    let name: String
    let avatarURL: URL?
    let vip: VIPStatus
    let coins: Double?
    let currentExp: Int?
    let nextExp: Int?
    let level: Int?
    let dynamicCount: Int?
    let followingCount: Int?
    let followerCount: Int?

    init(
        mid: Int,
        name: String,
        avatarURL: URL?,
        vip: VIPStatus,
        coins: Double? = nil,
        currentExp: Int? = nil,
        nextExp: Int? = nil,
        level: Int? = nil,
        dynamicCount: Int? = nil,
        followingCount: Int? = nil,
        followerCount: Int? = nil
    ) {
        self.mid = mid
        self.name = name
        self.avatarURL = avatarURL
        self.vip = vip
        self.coins = coins
        self.currentExp = currentExp
        self.nextExp = nextExp
        self.level = level
        self.dynamicCount = dynamicCount
        self.followingCount = followingCount
        self.followerCount = followerCount
    }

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
        coins = data["money"].doubleValue
        let levelInfo = data["level_info"]
        level = levelInfo["current_level"].int
        currentExp = levelInfo["current_exp"].int
        nextExp = level == 6 ? currentExp : levelInfo["next_exp"].int
        dynamicCount = nil
        followingCount = nil
        followerCount = nil
    }

    func withStats(dynamicCount: Int?, followingCount: Int?, followerCount: Int?) -> AccountProfile {
        AccountProfile(
            mid: mid,
            name: name,
            avatarURL: avatarURL,
            vip: vip,
            coins: coins,
            currentExp: currentExp,
            nextExp: nextExp,
            level: level,
            dynamicCount: dynamicCount,
            followingCount: followingCount,
            followerCount: followerCount
        )
    }

    func nameHighlight(on date: Date = Date(), calendar: Calendar = .current) -> AccountNameHighlight {
        guard vip.isActive == true else { return .normal }
        let comps = calendar.dateComponents([.month, .day], from: date)
        if comps.month == 4 && comps.day == 1 {
            return .aprilFoolsGreen
        }
        return .pink
    }
}

nonisolated struct SavedAccountSummary: Identifiable, Hashable, Sendable {
    let mid: Int
    let name: String
    let avatarURL: URL?
    let isActive: Bool
    var id: Int { mid }
}

nonisolated enum SessionState: Sendable {
    case restoring, guest, authenticated(AccountProfile), expired

    var profile: AccountProfile? {
        if case .authenticated(let profile) = self { return profile }
        return nil
    }

    var isAuthenticated: Bool {
        if case .authenticated = self { return true }
        return false
    }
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

nonisolated enum AccountLoginResult: Sendable {
    case signedIn(AccountProfile)
    case captchaRequired(GeetestChallenge)
    case riskVerificationRequired(RiskVerificationChallenge)
}

@MainActor protocol AccountAPI: AnyObject {
    var state: SessionState { get }
    var savedAccounts: [SavedAccountSummary] { get }
    func restore() async throws
    func beginQRLogin() async throws -> QRChallenge
    func pollQRLogin(_ challenge: QRChallenge) async throws -> QRPoll
    func cancelQRLogin()
    func cancelQRLogin(_ challenge: QRChallenge)
    func sendSMSCode(tel: String, countryCode: Int, captcha: GeetestSolution?) async throws -> SMSCodeOutcome
    func loginBySMS(tel: String, countryCode: Int, code: String, captchaKey: String) async throws -> AccountProfile
    func loginByPassword(username: String, password: String, captcha: GeetestSolution?) async throws -> AccountLoginResult
    func sendRiskSMSCode(challenge: RiskVerificationChallenge, captcha: GeetestSolution) async throws -> String
    func verifyRiskSMS(challenge: RiskVerificationChallenge, code: String, captchaKey: String) async throws -> AccountProfile
    func preCapture() async throws -> GeetestChallenge
    func switchAccount(to mid: Int) async throws
    func removeSavedAccount(mid: Int) async
    func refreshProfile() async throws -> AccountProfile
    func signOut() async
}

private struct StoredAccount: Codable {
    let cookies: AccountCookies
    let accessKey: String?
    let refreshToken: String?
    let mid: Int
    let name: String
    let avatarURL: URL?

    init(
        cookies: AccountCookies,
        accessKey: String? = nil,
        refreshToken: String? = nil,
        mid: Int,
        name: String,
        avatarURL: URL?
    ) {
        self.cookies = cookies
        self.accessKey = accessKey
        self.refreshToken = refreshToken
        self.mid = mid
        self.name = name
        self.avatarURL = avatarURL
    }
}

private struct StoredAccountVault: Codable {
    var activeMID: Int?
    var accounts: [StoredAccount]
}

@MainActor @Observable
final class AccountService: AccountAPI {
    private(set) var state: SessionState = .restoring
    private(set) var generation = 0
    private(set) var savedAccounts: [SavedAccountSummary] = []

    @ObservationIgnored private var credentials: AccountCookies?
    @ObservationIgnored private var accessKey: String?
    @ObservationIgnored private var refreshToken: String?
    @ObservationIgnored private var vault = StoredAccountVault(activeMID: nil, accounts: [])
    @ObservationIgnored private var currentChallenge: (UUID, String)?
    @ObservationIgnored private var challengeGeneration = UUID()
    @ObservationIgnored private var pollingChallenge: UUID?
    @ObservationIgnored private var restoring = false

    let transport: BiliAccountTransport
    let appAuth: BiliAppAuthClient
    private let persistent: Bool

    init(transport: BiliAccountTransport, appAuth: BiliAppAuthClient = BiliAppAuthClient(), persistent: Bool) {
        self.transport = transport
        self.appAuth = appAuth
        self.persistent = persistent
    }

    func restore() async throws {
        guard case .restoring = state, !restoring else { return }
        restoring = true
        defer { restoring = false }
        guard persistent, let loadedVault = try loadVault() else {
            state = .guest
            rebuildSavedAccounts()
            return
        }
        vault = loadedVault
        rebuildSavedAccounts()
        guard let activeMID = vault.activeMID,
              let stored = vault.accounts.first(where: { $0.mid == activeMID }) else {
            state = .guest
            return
        }
        credentials = stored.cookies
        accessKey = stored.accessKey
        refreshToken = stored.refreshToken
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

    // MARK: - TV/HD 二维码登录

    func beginQRLogin() async throws -> QRChallenge {
        cancelQRLogin()
        let id = challengeGeneration
        let result = try await appAuth.requestTVQRCode()
        try Task.checkCancellation()
        guard challengeGeneration == id else { throw CancellationError() }
        currentChallenge = (id, result.authCode)
        return QRChallenge(
            id: id,
            url: result.url,
            expiresAt: Date().addingTimeInterval(180),
            pollInterval: .seconds(2)
        )
    }

    func pollQRLogin(_ challenge: QRChallenge) async throws -> QRPoll {
        guard let (id, authCode) = currentChallenge, id == challenge.id,
              pollingChallenge != id else { throw CancellationError() }
        pollingChallenge = id
        defer { if pollingChallenge == id { pollingChallenge = nil } }

        let outcome = try await appAuth.pollTVQRCode(authCode: authCode)
        try Task.checkCancellation()
        guard currentChallenge?.0 == id else { throw CancellationError() }

        switch outcome {
        case .waiting:
            return .waiting
        case .scanned:
            return .scanned
        case .expired:
            cancelQRLogin()
            return .expired
        case .authenticated(let payload):
            let profile = try await finalizeSignIn(payload: payload, expectedChallengeID: id)
            return .signedIn(profile)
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

    // MARK: - 短信验证码与密码登录

    func sendSMSCode(tel: String, countryCode: Int = 86, captcha: GeetestSolution? = nil) async throws -> SMSCodeOutcome {
        try await appAuth.sendSMSCode(tel: tel, countryCode: countryCode, captcha: captcha)
    }

    func loginBySMS(tel: String, countryCode: Int = 86, code: String, captchaKey: String) async throws -> AccountProfile {
        let payload = try await appAuth.loginBySMS(tel: tel, countryCode: countryCode, code: code, captchaKey: captchaKey)
        return try await finalizeSignIn(payload: payload, expectedChallengeID: nil)
    }

    func loginByPassword(username: String, password: String, captcha: GeetestSolution? = nil) async throws -> AccountLoginResult {
        let outcome = try await appAuth.loginByPassword(username: username, password: password, captcha: captcha)
        switch outcome {
        case .authenticated(let payload):
            let profile = try await finalizeSignIn(payload: payload, expectedChallengeID: nil)
            return .signedIn(profile)
        case .captchaRequired(let challenge):
            return .captchaRequired(challenge)
        case .riskVerificationRequired(let challenge):
            return .riskVerificationRequired(challenge)
        }
    }

    func preCapture() async throws -> GeetestChallenge {
        try await appAuth.preCapture()
    }

    func sendRiskSMSCode(challenge: RiskVerificationChallenge, captcha: GeetestSolution) async throws -> String {
        try await appAuth.sendRiskSMSCode(challenge: challenge, captcha: captcha)
    }

    func verifyRiskSMS(challenge: RiskVerificationChallenge, code: String, captchaKey: String) async throws -> AccountProfile {
        let payload = try await appAuth.verifyRiskSMS(challenge: challenge, code: code, captchaKey: captchaKey)
        return try await finalizeSignIn(payload: payload, expectedChallengeID: nil)
    }

    private func finalizeSignIn(payload: AuthenticatedTokenPayload, expectedChallengeID: UUID?) async throws -> AccountProfile {
        let profile = try await fetchProfile(payload.cookies)
        try Task.checkCancellation()
        if let expectedChallengeID, currentChallenge?.0 != expectedChallengeID {
            throw CancellationError()
        }
        cancelQRLogin()
        let record = StoredAccount(
            cookies: payload.cookies,
            accessKey: payload.accessKey,
            refreshToken: payload.refreshToken,
            mid: profile.mid,
            name: profile.name,
            avatarURL: profile.avatarURL
        )
        vault.accounts.removeAll { $0.mid == profile.mid }
        vault.accounts.insert(record, at: 0)
        vault.activeMID = profile.mid
        try saveVault()
        generation += 1
        credentials = payload.cookies
        accessKey = payload.accessKey
        refreshToken = payload.refreshToken
        state = .authenticated(profile)
        rebuildSavedAccounts()
        return profile
    }

    // MARK: - 多账号切换与退出

    func switchAccount(to mid: Int) async throws {
        guard let stored = vault.accounts.first(where: { $0.mid == mid }) else {
            throw ServiceError.unavailable
        }
        cancelQRLogin()
        vault.activeMID = mid
        try saveVault()
        generation += 1
        credentials = stored.cookies
        accessKey = stored.accessKey
        refreshToken = stored.refreshToken
        state = .authenticated(AccountProfile(cached: stored))
        rebuildSavedAccounts()
        _ = try? await refreshProfile()
    }

    func removeSavedAccount(mid: Int) async {
        let wasActive = vault.activeMID == mid
        vault.accounts.removeAll { $0.mid == mid }
        if wasActive {
            vault.activeMID = nil
            credentials = nil
            accessKey = nil
            refreshToken = nil
            generation += 1
            state = .guest
        }
        try? saveVault()
        rebuildSavedAccounts()
    }

    func refreshProfile() async throws -> AccountProfile {
        guard let credentials else { throw ServiceError.loginRequired }
        let version = generation
        do {
            let profile = try await fetchProfile(credentials)
            try check(version)
            let updated = StoredAccount(
                cookies: credentials,
                accessKey: accessKey,
                refreshToken: refreshToken,
                mid: profile.mid,
                name: profile.name,
                avatarURL: profile.avatarURL
            )
            if let idx = vault.accounts.firstIndex(where: { $0.mid == profile.mid }) {
                vault.accounts[idx] = updated
            } else {
                vault.accounts.insert(updated, at: 0)
            }
            vault.activeMID = profile.mid
            try saveVault()
            if case .restoring = state { generation += 1 }
            state = .authenticated(profile)
            rebuildSavedAccounts()
            return profile
        } catch ServiceError.sessionExpired {
            invalidate(version)
            throw ServiceError.sessionExpired
        }
    }

    func signOut() async {
        cancelQRLogin()
        if let activeMID = vault.activeMID {
            vault.accounts.removeAll { $0.mid == activeMID }
        }
        vault.activeMID = nil
        clearCurrentSession(to: .guest)
    }

    func snapshot() throws -> (cookies: AccountCookies, accessKey: String?, mid: Int, generation: Int) {
        guard case .authenticated(let profile) = state, let credentials else {
            if case .expired = state { throw ServiceError.sessionExpired }
            throw ServiceError.loginRequired
        }
        return (credentials, accessKey, profile.mid, generation)
    }

    func downloadContext() -> (mid: Int?, generation: Int) {
        ((try? snapshot())?.mid, generation)
    }

    func check(_ version: Int) throws {
        try Task.checkCancellation()
        guard version == generation else { throw CancellationError() }
    }

    func invalidate(_ version: Int) {
        if version == generation {
            if let activeMID = vault.activeMID {
                vault.accounts.removeAll { $0.mid == activeMID }
                vault.activeMID = nil
            }
            clearCurrentSession(to: .expired)
        }
    }

    private func fetchProfile(_ cookies: AccountCookies) async throws -> AccountProfile {
        async let navTask = transport.request("/x/web-interface/nav", cookies: cookies)
        async let statTask: BiliJSON? = try? await transport.request("/x/web-interface/nav/stat", cookies: cookies).data
        let navData = try await navTask.data
        let base = try AccountProfile(navData)
        if let stat = await statTask {
            return base.withStats(
                dynamicCount: stat["dynamic_count"].int,
                followingCount: stat["following"].int,
                followerCount: stat["follower"].int
            )
        }
        return base
    }

    private func clearCurrentSession(to state: SessionState) {
        generation += 1
        credentials = nil
        accessKey = nil
        refreshToken = nil
        try? saveVault()
        self.state = state
        rebuildSavedAccounts()
    }

    private func rebuildSavedAccounts() {
        savedAccounts = vault.accounts.map { account in
            SavedAccountSummary(
                mid: account.mid,
                name: account.name,
                avatarURL: account.avatarURL,
                isActive: account.mid == vault.activeMID && state.isAuthenticated
            )
        }
    }

    private var keychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.icerya.iPili.bilibili",
         kSecAttrAccount as String: "active"]
    }

    private func loadVault() throws -> StoredAccountVault? {
        var query = keychainQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw ServiceError.unavailable }
        if let decoded = try? JSONDecoder().decode(StoredAccountVault.self, from: data) {
            return decoded
        }
        if let legacy = try? JSONDecoder().decode(StoredAccount.self, from: data) {
            return StoredAccountVault(activeMID: legacy.mid, accounts: [legacy])
        }
        return nil
    }

    private func saveVault() throws {
        guard persistent else { return }
        if vault.accounts.isEmpty {
            SecItemDelete(keychainQuery as CFDictionary)
            return
        }
        let data = try JSONEncoder().encode(vault)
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
        self.init(
            mid: cached.mid,
            name: cached.name,
            avatarURL: cached.avatarURL,
            vip: VIPStatus(isActive: nil, type: nil, expiresAt: nil)
        )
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

    func appPost(
        _ path: String,
        host: BiliAccountTransport.Host = .app,
        fields: [String: String],
        expectedGeneration: Int? = nil
    ) async throws -> BiliJSON {
        let session = try await account.snapshot()
        if let expectedGeneration, expectedGeneration != session.generation { throw CancellationError() }
        guard let accessKey = session.accessKey, !accessKey.isEmpty else {
            throw ServiceError.rejected(code: -1, message: "请重新登录后使用该功能")
        }
        do {
            let data = try await account.transport.appSignedPost(
                path,
                host: host,
                fields: fields,
                accessKey: accessKey
            )
            try await account.check(session.generation)
            return data
        } catch {
            try await account.check(session.generation)
            if case ServiceError.sessionExpired = error {
                await account.invalidate(session.generation)
            }
            throw error
        }
    }

    /// 登录态优先、游客态降级的公开读取请求（适用于空间信息、公开投稿、动态、大航海、充电榜等）。
    func optionalRequest(
        _ path: String,
        host: BiliAccountTransport.Host = .api,
        query: [String: String] = [:],
        signed: Bool = false,
        referer: String = BilibiliConstants.referer
    ) async throws -> BiliJSON {
        let session = try? await account.snapshot()
        let result = try await account.transport.request(
            path,
            host: host,
            query: query,
            form: nil,
            cookies: session?.cookies,
            signed: signed,
            mutation: false,
            referer: referer
        )
        if let session {
            try await account.check(session.generation)
        }
        return result.data
    }

    /// App 端 GET 签名请求：已登录时附带 `access_key`，游客态自动以公开身份访问。
    func appGet(
        _ path: String,
        host: BiliAccountTransport.Host = .app,
        query: [String: String]
    ) async throws -> BiliJSON {
        let session = try? await account.snapshot()
        let data = try await account.transport.appSignedGet(
            path,
            host: host,
            query: query,
            accessKey: session?.accessKey
        )
        if let session {
            try await account.check(session.generation)
        }
        return data
    }

    /// 提交返回 `{"status": true}` 或 `{"code": 0}` 的表单接口（如举报 UP 主）。
    func postStatus(
        _ path: String,
        host: BiliAccountTransport.Host,
        form: [String: String],
        referer: String = BilibiliConstants.referer
    ) async throws -> Bool {
        let session = try await account.snapshot()
        guard let csrf = session.cookies.csrf else { throw ServiceError.sessionExpired }
        var body = form
        body["csrf"] = csrf
        let envelope = try await account.transport.postRawEnvelope(
            path,
            host: host,
            form: body,
            cookies: session.cookies,
            referer: referer
        )
        try await account.check(session.generation)
        if envelope["status"].flag == true { return true }
        if envelope["code"].int == 0 { return true }
        if let msg = envelope["message"].text ?? envelope["data"].text, !msg.isEmpty {
            throw ServiceError.rejected(code: envelope["code"].int ?? -1, message: msg)
        }
        return false
    }
}
