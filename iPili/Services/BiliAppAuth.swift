import CryptoKit
import Foundation
import Security

nonisolated enum BiliAppSign {
    static func signed(
        _ parameters: [String: String],
        appKey: String = BilibiliConstants.appKey,
        appSec: String = BilibiliConstants.appSec,
        timestamp: Int? = nil
    ) -> [String: String] {
        var params = parameters
        params["appkey"] = appKey
        params["ts"] = String(timestamp ?? Int(Date().timeIntervalSince1970))
        let canonical = canonicalQuery(params)
        let digest = Insecure.MD5.hash(data: Data((canonical + appSec).utf8))
        params["sign"] = digest.map { String(format: "%02x", $0) }.joined()
        return params
    }

    static func canonicalQuery(_ parameters: [String: String]) -> String {
        parameters.sorted { $0.key < $1.key }
            .map { "\(percentEncode($0.key))=\(percentEncode($0.value))" }
            .joined(separator: "&")
    }

    static func percentEncode(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

nonisolated enum BiliRSAEncryptor {
    static func encrypt(_ plaintext: String, pemPublicKey: String) throws -> String {
        let stripped = pemPublicKey
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let derData = Data(base64Encoded: stripped) else {
            throw ServiceError.invalidResponse
        }

        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
        ]
        var cfError: Unmanaged<CFError>?
        let key: SecKey
        if let direct = SecKeyCreateWithData(derData as CFData, attributes as CFDictionary, &cfError) {
            key = direct
        } else if let pkcs1 = extractPKCS1PublicKey(fromSPKI: derData),
                  let parsed = SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, &cfError) {
            key = parsed
        } else {
            throw ServiceError.invalidResponse
        }

        guard let encrypted = SecKeyCreateEncryptedData(
            key,
            .rsaEncryptionPKCS1,
            Data(plaintext.utf8) as CFData,
            &cfError
        ) as Data? else {
            throw ServiceError.invalidResponse
        }
        return encrypted.base64EncodedString()
    }

    private static func extractPKCS1PublicKey(fromSPKI data: Data) -> Data? {
        let bytes = [UInt8](data)
        var index = 0
        func readLength() -> Int? {
            guard index < bytes.count else { return nil }
            let first = bytes[index]
            index += 1
            if first & 0x80 == 0 { return Int(first) }
            let count = Int(first & 0x7F)
            guard count > 0, count <= 4, index + count <= bytes.count else { return nil }
            var length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[index])
                index += 1
            }
            return length
        }
        // Outer SEQUENCE
        guard index < bytes.count, bytes[index] == 0x30 else { return nil }
        index += 1
        guard readLength() != nil else { return nil }
        // AlgorithmIdentifier SEQUENCE -> skip
        guard index < bytes.count, bytes[index] == 0x30 else { return nil }
        index += 1
        guard let algLen = readLength(), index + algLen <= bytes.count else { return nil }
        index += algLen
        // SubjectPublicKey BIT STRING
        guard index < bytes.count, bytes[index] == 0x03 else { return nil }
        index += 1
        guard let bitLen = readLength(), bitLen > 1, index + bitLen <= bytes.count else { return nil }
        index += 1 // unused bits byte (0x00)
        return Data(bytes[index..<(index + bitLen - 1)])
    }
}

nonisolated struct GeetestChallenge: Identifiable, Hashable, Sendable {
    let id = UUID()
    let gt: String
    let challenge: String
    let recaptchaToken: String
}

nonisolated struct GeetestSolution: Hashable, Sendable {
    let challenge: String
    let validate: String
    let seccode: String
    let recaptchaToken: String
}

nonisolated struct RiskVerificationChallenge: Identifiable, Hashable, Sendable {
    let id = UUID()
    let message: String
    let url: String
    let tmpToken: String
    let requestID: String
    let source: String
    let maskedPhone: String
}

nonisolated struct AuthenticatedTokenPayload: Sendable {
    let cookies: AccountCookies
    let accessKey: String?
    let refreshToken: String?
}

nonisolated enum SMSCodeOutcome: Sendable {
    case sent(captchaKey: String)
    case captchaRequired(GeetestChallenge)
}

nonisolated enum AuthLoginOutcome: Sendable {
    case authenticated(AuthenticatedTokenPayload)
    case captchaRequired(GeetestChallenge)
    case riskVerificationRequired(RiskVerificationChallenge)
}

nonisolated enum TVQRPollOutcome: Sendable {
    case waiting
    case scanned
    case expired
    case authenticated(AuthenticatedTokenPayload)
}

actor BiliAppAuthClient {
    private let session: URLSession
    private let buvid: String
    private let deviceID: String

    init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 15
        self.session = URLSession(configuration: config)
        let rawID = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        self.deviceID = rawID
        self.buvid = "XY" + String(rawID.prefix(35))
    }

    // MARK: - TV/HD 二维码登录（同时返回 access_token 与 cookie_info）

    func requestTVQRCode() async throws -> (authCode: String, url: URL) {
        let params = BiliAppSign.signed([
            "local_id": "0",
            "platform": "android",
            "mobi_app": "android_hd",
        ])
        let envelope = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/passport-tv-login/qrcode/auth_code",
            query: params,
            form: nil
        )
        let data = try decodeData(envelope)
        guard let authCode = data["auth_code"].text, !authCode.isEmpty,
              let url = data["url"].mediaURL else {
            throw ServiceError.invalidResponse
        }
        return (authCode, url)
    }

    func pollTVQRCode(authCode: String) async throws -> TVQRPollOutcome {
        let params = BiliAppSign.signed([
            "auth_code": authCode,
            "local_id": "0",
        ])
        let envelope = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/passport-tv-login/qrcode/poll",
            query: params,
            form: nil
        )
        guard let code = envelope["code"].int else { throw ServiceError.invalidResponse }
        switch code {
        case 86039:
            return .waiting
        case 86090:
            return .scanned
        case 86038:
            return .expired
        case 0:
            let payload = try extractTokenPayload(from: envelope["data"], tokenContainer: envelope["data"])
            return .authenticated(payload)
        default:
            throw ServiceError.rejected(code: code, message: envelope["message"].text ?? "扫码登录失败")
        }
    }

    // MARK: - 密码加密公钥

    func fetchWebKey() async throws -> (hash: String, key: String) {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "passport.bilibili.com"
        components.path = "/x/passport-login/web/key"
        guard let url = components.url else { throw ServiceError.invalidInput }
        var request = URLRequest(url: url)
        request.setValue(BilibiliConstants.appHDUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await perform(request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let envelope = try? JSONDecoder().decode(BiliJSON.self, from: data) else {
            throw ServiceError.invalidResponse
        }
        let body = try decodeData(envelope)
        guard let hash = body["hash"].text, let key = body["key"].text else {
            throw ServiceError.invalidResponse
        }
        return (hash, key)
    }

    // MARK: - 短信验证码

    func sendSMSCode(tel: String, countryCode: Int = 86, captcha: GeetestSolution? = nil) async throws -> SMSCodeOutcome {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let sessionHash = Insecure.MD5.hash(data: Data((buvid + String(nowMs)).utf8))
            .map { String(format: "%02x", $0) }.joined()
        var fields: [String: String] = [
            "build": "2001100",
            "buvid": buvid,
            "c_locale": "zh_CN",
            "channel": "master",
            "cid": String(countryCode),
            "disable_rcmd": "0",
            "local_id": buvid,
            "login_session_id": sessionHash,
            "mobi_app": "android_hd",
            "platform": "android",
            "s_locale": "zh_CN",
            "statistics": BilibiliConstants.appHDStatistics,
            "tel": tel,
        ]
        if let captcha {
            fields["gee_challenge"] = captcha.challenge
            fields["gee_seccode"] = captcha.seccode
            fields["gee_validate"] = captcha.validate
            fields["recaptcha_token"] = captcha.recaptchaToken
        }
        let signed = BiliAppSign.signed(fields)
        let envelope = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/passport-login/sms/send",
            query: [:],
            form: signed
        )
        guard let code = envelope["code"].int else { throw ServiceError.invalidResponse }
        let data = envelope["data"]
        if code == 0, let recaptcha = data["recaptcha_url"].text, recaptcha.isEmpty,
           let captchaKey = data["captcha_key"].text, !captchaKey.isEmpty {
            return .sent(captchaKey: captchaKey)
        }
        if code == 0 || code == -105 {
            if let urlStr = data["recaptcha_url"].text, !urlStr.isEmpty,
               let parsed = parseGeetestURL(urlStr) {
                return .captchaRequired(parsed)
            }
            let pre = try await preCapture()
            return .captchaRequired(pre)
        }
        throw ServiceError.rejected(code: code, message: envelope["message"].text ?? "发送验证码失败")
    }

    func loginBySMS(tel: String, countryCode: Int = 86, code: String, captchaKey: String) async throws -> AuthenticatedTokenPayload {
        let (_, key) = try await fetchWebKey()
        let dt = try BiliRSAEncryptor.encrypt(Self.randomASCII(length: 16), pemPublicKey: key)
        let signed = BiliAppSign.signed([
            "bili_local_id": deviceID,
            "build": "2001100",
            "buvid": buvid,
            "c_locale": "zh_CN",
            "captcha_key": captchaKey,
            "channel": "master",
            "cid": String(countryCode),
            "code": code,
            "device": "phone",
            "device_id": deviceID,
            "device_name": "vivo",
            "device_platform": "Android14vivo",
            "disable_rcmd": "0",
            "dt": BiliAppSign.percentEncode(dt),
            "from_pv": "main.my-information.my-login.0.click",
            "from_url": BiliAppSign.percentEncode("bilibili://user_center/mine"),
            "local_id": buvid,
            "mobi_app": "android_hd",
            "platform": "android",
            "s_locale": "zh_CN",
            "statistics": BilibiliConstants.appHDStatistics,
            "tel": tel,
        ])
        let envelope = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/passport-login/login/sms",
            query: [:],
            form: signed
        )
        let data = try decodeData(envelope)
        return try extractTokenPayload(from: data, tokenContainer: data["token_info"])
    }

    // MARK: - 密码登录与风控验证

    func loginByPassword(username: String, password: String, captcha: GeetestSolution? = nil) async throws -> AuthLoginOutcome {
        let (salt, key) = try await fetchWebKey()
        let encryptedPassword = try BiliRSAEncryptor.encrypt(salt + password, pemPublicKey: key)
        let dt = try BiliRSAEncryptor.encrypt(Self.randomASCII(length: 16), pemPublicKey: key)

        var fields: [String: String] = [
            "bili_local_id": deviceID,
            "build": "2001100",
            "buvid": buvid,
            "c_locale": "zh_CN",
            "channel": "master",
            "device": "phone",
            "device_id": deviceID,
            "device_name": "vivo",
            "device_platform": "Android14vivo",
            "disable_rcmd": "0",
            "dt": BiliAppSign.percentEncode(dt),
            "from_pv": "main.homepage.avatar-nologin.all.click",
            "from_url": BiliAppSign.percentEncode("bilibili://pegasus/promo"),
            "local_id": buvid,
            "mobi_app": "android_hd",
            "password": encryptedPassword,
            "permission": "ALL",
            "platform": "android",
            "s_locale": "zh_CN",
            "statistics": BilibiliConstants.appHDStatistics,
            "username": username,
        ]
        if let captcha {
            fields["gee_challenge"] = captcha.challenge
            fields["gee_seccode"] = captcha.seccode
            fields["gee_validate"] = captcha.validate
            fields["recaptcha_token"] = captcha.recaptchaToken
        }
        let signed = BiliAppSign.signed(fields)
        let envelope = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/passport-login/oauth2/login",
            query: [:],
            form: signed
        )
        guard let code = envelope["code"].int else { throw ServiceError.invalidResponse }
        if code == -105 {
            if let urlStr = envelope["data"]["url"].text, let parsed = parseGeetestURL(urlStr) {
                return .captchaRequired(parsed)
            }
            return .captchaRequired(try await preCapture())
        }
        guard code == 0 else {
            throw ServiceError.rejected(code: code, message: envelope["message"].text ?? "登录失败")
        }
        let data = envelope["data"]
        if data["status"].int == 2, let riskURL = data["url"].text,
           let comps = URLComponents(string: riskURL),
           let tmpToken = comps.queryItems?.first(where: { $0.name == "tmp_token" })?.value {
            let requestID = comps.queryItems?.first(where: { $0.name == "request_id" })?.value ?? ""
            let source = comps.queryItems?.first(where: { $0.name == "source" })?.value ?? "risk"
            let masked = (try? await fetchSafeCenterPhone(tmpCode: tmpToken)) ?? ""
            return .riskVerificationRequired(RiskVerificationChallenge(
                message: data["message"].text ?? "本次登录环境存在风险，需要验证绑定手机号",
                url: riskURL,
                tmpToken: tmpToken,
                requestID: requestID,
                source: source,
                maskedPhone: masked
            ))
        }
        let payload = try extractTokenPayload(from: data, tokenContainer: data["token_info"])
        return .authenticated(payload)
    }

    func preCapture() async throws -> GeetestChallenge {
        let envelope = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/safecenter/captcha/pre",
            query: [:],
            form: [:]
        )
        let data = try decodeData(envelope)
        guard let gt = data["gee_gt"].text, !gt.isEmpty,
              let challenge = data["gee_challenge"].text, !challenge.isEmpty,
              let token = data["recaptcha_token"].text, !token.isEmpty else {
            throw ServiceError.invalidResponse
        }
        return GeetestChallenge(gt: gt, challenge: challenge, recaptchaToken: token)
    }

    func sendRiskSMSCode(challenge: RiskVerificationChallenge, captcha: GeetestSolution) async throws -> String {
        let signed = BiliAppSign.signed([
            "disable_rcmd": "0",
            "sms_type": "loginTelCheck",
            "tmp_code": challenge.tmpToken,
            "gee_challenge": captcha.challenge,
            "gee_seccode": captcha.seccode,
            "gee_validate": captcha.validate,
            "recaptcha_token": captcha.recaptchaToken,
        ])
        let envelope = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/safecenter/common/sms/send",
            query: [:],
            form: signed,
            extraHeaders: ["Referer": challenge.url]
        )
        let data = try decodeData(envelope)
        guard let captchaKey = data["captcha_key"].text, !captchaKey.isEmpty else {
            throw ServiceError.invalidResponse
        }
        return captchaKey
    }

    func verifyRiskSMS(challenge: RiskVerificationChallenge, code: String, captchaKey: String) async throws -> AuthenticatedTokenPayload {
        let verifySigned = BiliAppSign.signed([
            "type": "loginTelCheck",
            "code": code,
            "tmp_code": challenge.tmpToken,
            "request_id": challenge.requestID,
            "source": challenge.source,
            "captcha_key": captchaKey,
        ])
        let verifyEnv = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/safecenter/login/tel/verify",
            query: [:],
            form: verifySigned,
            extraHeaders: ["Referer": challenge.url]
        )
        let verifyData = try decodeData(verifyEnv)
        guard let oauthCode = verifyData["code"].text, !oauthCode.isEmpty else {
            throw ServiceError.invalidResponse
        }

        let tokenSigned = BiliAppSign.signed([
            "build": "2001100",
            "buvid": buvid,
            "code": oauthCode,
            "disable_rcmd": "0",
            "grant_type": "authorization_code",
            "local_id": buvid,
            "mobi_app": "android_hd",
            "platform": "android",
        ])
        let tokenEnv = try await postEnvelope(
            host: "passport.bilibili.com",
            path: "/x/passport-login/oauth2/access_token",
            query: [:],
            form: tokenSigned
        )
        let tokenData = try decodeData(tokenEnv)
        return try extractTokenPayload(from: tokenData, tokenContainer: tokenData["token_info"])
    }

    private func fetchSafeCenterPhone(tmpCode: String) async throws -> String {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "passport.bilibili.com"
        components.path = "/x/safecenter/user/info"
        components.queryItems = [URLQueryItem(name: "tmp_code", value: tmpCode)]
        guard let url = components.url else { throw ServiceError.invalidInput }
        var request = URLRequest(url: url)
        request.setValue(BilibiliConstants.appHDUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await perform(request)
        let envelope = try JSONDecoder().decode(BiliJSON.self, from: data)
        let body = try decodeData(envelope)
        return body["account_info"]["hide_tel"].text ?? ""
    }

    // MARK: - Helpers

    private func postEnvelope(
        host: String,
        path: String,
        query: [String: String],
        form: [String: String]?,
        extraHeaders: [String: String] = [:]
    ) async throws -> BiliJSON {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        if !query.isEmpty {
            components.percentEncodedQuery = BiliAppSign.canonicalQuery(query)
        }
        guard let url = components.url else { throw ServiceError.invalidInput }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue(buvid, forHTTPHeaderField: "buvid")
        request.setValue("prod", forHTTPHeaderField: "env")
        request.setValue("android_hd", forHTTPHeaderField: "app-key")
        request.setValue(BilibiliConstants.appHDUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        for (k, v) in extraHeaders { request.setValue(v, forHTTPHeaderField: k) }
        if let form {
            request.httpBody = Data(BiliAppSign.canonicalQuery(form).utf8)
        }
        let (data, response) = try await perform(request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let envelope = try? JSONDecoder().decode(BiliJSON.self, from: data) else {
            throw ServiceError.invalidResponse
        }
        return envelope
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw ServiceError.transport
        }
    }

    private func decodeData(_ envelope: BiliJSON) throws -> BiliJSON {
        guard let code = envelope["code"].int else { throw ServiceError.invalidResponse }
        guard code == 0 else {
            throw ServiceError.rejected(code: code, message: envelope["message"].text ?? "请求失败")
        }
        return envelope["data"]
    }

    private func extractTokenPayload(from data: BiliJSON, tokenContainer: BiliJSON) throws -> AuthenticatedTokenPayload {
        let allowed = Set(["SESSDATA", "bili_jct", "DedeUserID", "DedeUserID__ckMd5", "sid"])
        var values: [String: String] = [:]
        for item in data["cookie_info"]["cookies"].items ?? [] {
            if let name = item["name"].text, allowed.contains(name),
               let value = item["value"].text, !value.isEmpty {
                values[name] = value
            }
        }
        guard values["SESSDATA"] != nil, values["bili_jct"] != nil else {
            throw ServiceError.invalidResponse
        }
        let accessKey = tokenContainer["access_token"].text ?? data["access_token"].text
        let refreshToken = tokenContainer["refresh_token"].text ?? data["refresh_token"].text
        return AuthenticatedTokenPayload(
            cookies: AccountCookies(values: values),
            accessKey: accessKey,
            refreshToken: refreshToken
        )
    }

    private func parseGeetestURL(_ raw: String) -> GeetestChallenge? {
        guard let comps = URLComponents(string: raw),
              let items = comps.queryItems,
              let gt = items.first(where: { $0.name == "gee_gt" })?.value, !gt.isEmpty,
              let challenge = items.first(where: { $0.name == "gee_challenge" })?.value, !challenge.isEmpty,
              let token = items.first(where: { $0.name == "recaptcha_token" })?.value, !token.isEmpty else {
            return nil
        }
        return GeetestChallenge(gt: gt, challenge: challenge, recaptchaToken: token)
    }

    private static func randomASCII(length: Int) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String((0..<length).map { _ in chars.randomElement()! })
    }
}
