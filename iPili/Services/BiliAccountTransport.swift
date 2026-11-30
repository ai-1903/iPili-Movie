import Foundation

nonisolated enum ServiceError: Error, Sendable {
    case loginRequired, sessionExpired, invalidInput, forbidden, unavailable
    case rateLimited(retryAfterSeconds: Int?)
    case transport, invalidResponse, outcomeUnknown, insufficientStorage
    case rejected(code: Int, message: String)
}

nonisolated enum BiliJSON: Decodable, Sendable {
    case object([String: Self]), array([Self]), string(String), int(Int64), double(Double), bool(Bool), null

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let object = try? value.decode([String: Self].self) { self = .object(object) }
        else if let array = try? value.decode([Self].self) { self = .array(array) }
        else if let int = try? value.decode(Int64.self) { self = .int(int) }
        else if let double = try? value.decode(Double.self) { self = .double(double) }
        else if let bool = try? value.decode(Bool.self) { self = .bool(bool) }
        else if let string = try? value.decode(String.self) { self = .string(string) }
        else { self = .null }
    }

    subscript(key: String) -> Self {
        if case .object(let value) = self { return value[key] ?? .null }
        return .null
    }

    var integer: Int64? {
        switch self {
        case .int(let value): value
        case .double(let value): Int64(exactly: value.rounded(.towardZero))
        case .string(let value): Int64(value)
        default: nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .double(let value): value
        case .int(let value): Double(value)
        case .string(let value): Double(value)
        default: nil
        }
    }

    var object: [String: Self]? { if case .object(let value) = self { value } else { nil } }
    var int: Int? { integer.flatMap(Int.init(exactly:)) }
    /// Bilibili sometimes returns counts already abbreviated for its Chinese UI.
    var displayCount: Int? {
        if let int { return max(0, int) }
        let value = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let multiplier: Double
        switch value.last {
        case "万", "萬": multiplier = 10_000
        case "亿", "億": multiplier = 100_000_000
        default: return nil
        }
        guard let number = Double(value.dropLast()), number >= 0 else { return nil }
        return Int(exactly: (number * multiplier).rounded())
    }

    var double: Double? { doubleValue }

    var text: String? { if case .string(let value) = self { value } else { nil } }
    var items: [Self]? { if case .array(let value) = self { value } else { nil } }
    var flag: Bool? { if case .bool(let value) = self { value } else { int.map { $0 != 0 } } }
    var mediaURL: URL? { BilibiliConstants.normalizedHTTPSURL(from: text) }
    var epoch: Date? { integer.map { Date(timeIntervalSince1970: Double($0)) } }
}

nonisolated struct AccountCookies: Codable, Sendable {
    let values: [String: String]
    var header: String { values.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ") }
    var csrf: String? { values["bili_jct"] }
}

actor BiliAccountTransport {
    enum Host: String, Sendable {
        case api = "api.bilibili.com"
        case app = "app.bilibili.com"
        case passport = "passport.bilibili.com"
        case messages = "api.vc.bilibili.com"
        case system = "message.bilibili.com"
        case space = "space.bilibili.com"
        case live = "api.live.bilibili.com"
    }

    private let session: URLSession
    private let signing: WBISigner

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration, delegate: RejectAccountRedirect(), delegateQueue: nil)
        self.session = session
        self.signing = WBISigner(session: session)
    }

    func request(
        _ path: String, host: Host = .api, query: [String: String] = [:],
        form: [String: String]? = nil, cookies: AccountCookies? = nil,
        signed: Bool = false, mutation: Bool = false, json: Data? = nil, upload: BiliImageUpload? = nil,
        referer: String = BilibiliConstants.referer
    ) async throws -> (data: BiliJSON, cookies: [HTTPCookie]) {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host.rawValue
        components.path = path
        if signed {
            do {
                components.percentEncodedQuery = try await signing.signedQuery(for: query, cookieHeader: cookies?.header ?? "")
            } catch {
                try Task.checkCancellation()
                throw ServiceError.transport
            }
        } else if !query.isEmpty {
            components.percentEncodedQuery = String(decoding: Self.formBody(query), as: UTF8.self)
                .replacingOccurrences(of: "+", with: "%20")
        }
        guard let url = components.url else { throw ServiceError.invalidInput }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue(BilibiliConstants.webBaseURL, forHTTPHeaderField: "Origin")
        if let cookies { request.setValue(cookies.header, forHTTPHeaderField: "Cookie") }
        if let upload {
            guard let csrf = cookies?.csrf else { throw ServiceError.sessionExpired }
            let boundary = UUID().uuidString
            request.httpMethod = "POST"
            request.httpBody = upload.body(boundary: boundary, csrf: csrf)
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        } else if let json {
            request.httpMethod = "POST"
            request.httpBody = json
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if let form {
            request.httpMethod = "POST"
            request.httpBody = Self.formBody(form)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }

        let writes = mutation || form != nil || json != nil || upload != nil
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw writes ? ServiceError.outcomeUnknown : ServiceError.transport
        }
        guard let response = result.1 as? HTTPURLResponse else { throw ServiceError.invalidResponse }
        switch response.statusCode {
        case 200..<300: break
        case 401: throw ServiceError.sessionExpired
        case 403: throw ServiceError.forbidden
        case 429: throw ServiceError.rateLimited(retryAfterSeconds: response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
        case 500...: throw writes ? ServiceError.outcomeUnknown : ServiceError.transport
        default: throw ServiceError.transport
        }
        let data: BiliJSON
        do {
            data = try Self.decodeResponse(result.0, writes: writes)
        } catch ServiceError.rateLimited(let retryAfterSeconds) {
            if signed { await signing.invalidate() }
            throw ServiceError.rateLimited(retryAfterSeconds: retryAfterSeconds)
        }
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, field in
            if let key = field.key as? String, let value = field.value as? String { result[key] = value }
        }
        return (data, HTTPCookie.cookies(withResponseHeaderFields: headers, for: url))
    }

    func appSignedPost(
        _ path: String,
        host: Host = .app,
        fields: [String: String],
        accessKey: String
    ) async throws -> BiliJSON {
        var params = fields
        params["access_key"] = accessKey
        params["mobi_app"] = "android_hd"
        params["platform"] = "android"
        params["build"] = "2001100"
        let signed = BiliAppSign.signed(params)

        var components = URLComponents()
        components.scheme = "https"
        components.host = host.rawValue
        components.path = path
        guard let url = components.url else { throw ServiceError.invalidInput }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue(BilibiliConstants.appHDUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(BiliAppSign.canonicalQuery(signed).utf8)

        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw ServiceError.outcomeUnknown
        }
        guard let response = result.1 as? HTTPURLResponse else { throw ServiceError.invalidResponse }
        switch response.statusCode {
        case 200..<300: break
        case 401: throw ServiceError.sessionExpired
        case 403: throw ServiceError.forbidden
        case 429: throw ServiceError.rateLimited(retryAfterSeconds: response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
        case 500...: throw ServiceError.outcomeUnknown
        default: throw ServiceError.transport
        }
        return try Self.decodeResponse(result.0, writes: true)
    }

    /// App 端 GET 签名请求（参照 PiliPlus `account_mgr.dart`，登录态附带 `access_key`，游客态不附带亦可访问公开空间）。
    func appSignedGet(
        _ path: String,
        host: Host = .app,
        query: [String: String],
        accessKey: String?,
        cookies: AccountCookies? = nil,
        buvid: String? = nil
    ) async throws -> BiliJSON {
        var params = query
        if let accessKey, !accessKey.isEmpty {
            params["access_key"] = accessKey
        }
        if params["mobi_app"] == nil { params["mobi_app"] = "android" }
        if params["platform"] == nil { params["platform"] = "android" }
        if params["build"] == nil { params["build"] = "8430300" }
        let signed = BiliAppSign.signed(params)

        var components = URLComponents()
        components.scheme = "https"
        components.host = host.rawValue
        components.path = path
        components.percentEncodedQuery = BiliAppSign.canonicalQuery(signed)
        guard let url = components.url else { throw ServiceError.invalidInput }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(BilibiliConstants.appHDUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("cronet", forHTTPHeaderField: "bili-http-engine")
        if let cookies { request.setValue(cookies.header, forHTTPHeaderField: "Cookie") }
        if let buvid {
            request.setValue(buvid, forHTTPHeaderField: "buvid")
            request.setValue("prod", forHTTPHeaderField: "env")
            request.setValue("android64", forHTTPHeaderField: "app-key")
        }

        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw ServiceError.transport
        }
        guard let response = result.1 as? HTTPURLResponse else { throw ServiceError.invalidResponse }
        switch response.statusCode {
        case 200..<300: break
        case 401: throw ServiceError.sessionExpired
        case 403: throw ServiceError.forbidden
        case 429: throw ServiceError.rateLimited(retryAfterSeconds: response.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init))
        default: throw ServiceError.transport
        }
        return try Self.decodeResponse(result.0, writes: false)
    }

    /// 兼容返回 `{"status": true}`（如 `/ajax/report/add`）或标准 `{"code": 0}` 的写请求。
    func postRawEnvelope(
        _ path: String,
        host: Host,
        form: [String: String],
        cookies: AccountCookies,
        referer: String = BilibiliConstants.referer
    ) async throws -> BiliJSON {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host.rawValue
        components.path = path
        guard let url = components.url else { throw ServiceError.invalidInput }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        request.setValue("https://\(host.rawValue)", forHTTPHeaderField: "Origin")
        request.setValue(cookies.header, forHTTPHeaderField: "Cookie")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.formBody(form)

        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw ServiceError.outcomeUnknown
        }
        guard let response = result.1 as? HTTPURLResponse else { throw ServiceError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else { throw ServiceError.transport }
        guard let envelope = try? JSONDecoder().decode(BiliJSON.self, from: result.0) else {
            throw ServiceError.invalidResponse
        }
        return envelope
    }

    nonisolated static func formBody(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789*-._")
        func encode(_ value: String) -> String {
            (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
                .replacingOccurrences(of: "%20", with: "+")
        }
        let body = fields.sorted { $0.key < $1.key }
            .map { "\(encode($0.key))=\(encode($0.value))" }
            .joined(separator: "&")
        return Data(body.utf8)
    }

    nonisolated static func decodeResponse(_ data: Data, writes: Bool) throws -> BiliJSON {
        guard let envelope = try? JSONDecoder().decode(BiliJSON.self, from: data),
              let code = envelope["code"].int else {
            throw writes ? ServiceError.outcomeUnknown : ServiceError.invalidResponse
        }
        if code != 0 {
            switch code {
            case -101: throw ServiceError.sessionExpired
            case -403: throw ServiceError.forbidden
            case -412, -352, -509: throw ServiceError.rateLimited(retryAfterSeconds: nil)
            default: throw ServiceError.rejected(code: code, message: envelope["message"].text ?? "")
            }
        }
        if case .null = envelope["data"] { return envelope["result"] }
        return envelope["data"]
    }
}

private nonisolated final class RejectAccountRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
