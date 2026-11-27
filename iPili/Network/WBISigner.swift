//
//  WBISigner.swift
//  iPili
//
//  B 站 Web WBI 参数签名，逻辑对齐 PiliPlus `lib/utils/wbi_sign.dart`。
//

import CryptoKit
import Foundation

actor WBISigner {
    struct Keys: Sendable {
        let imgKey: String
        let subKey: String
        let fetchedDay: Date
    }

    private static let mixinKeyEncTab: [Int] = [
        46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35,
        27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
    ]

    private static let rfc3986Allowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    private let session: URLSession
    private var cachedKeys: Keys?
    private var inFlightTask: Task<Keys, Error>?

    init(session: URLSession) {
        self.session = session
    }

    /// 获取当日有效的 WBI imgKey / subKey 并对参数签名，返回已编码的 query string（含 `wts` 与 `w_rid`）。
    func signedQuery(for params: [String: String], cookieHeader: String) async throws -> String {
        let keys = try await loadKeys(cookieHeader: cookieHeader)
        let wts = Int(Date().timeIntervalSince1970)
        return Self.sign(params: params, imgKey: keys.imgKey, subKey: keys.subKey, wts: wts)
    }

    /// 清除缓存（当服务端返回风控/签名失效时可触发刷新）。
    func invalidate() {
        cachedKeys = nil
    }

    // MARK: - 纯函数签名（便于单元测试）

    nonisolated static func mixinKey(imgKey: String, subKey: String) -> String {
        let chars = Array(imgKey + subKey)
        var result = String()
        result.reserveCapacity(mixinKeyEncTab.count)
        for index in mixinKeyEncTab where index < chars.count {
            result.append(chars[index])
        }
        return result
    }

    nonisolated static func sign(params: [String: String], imgKey: String, subKey: String, wts: Int) -> String {
        var allParams = params
        allParams["wts"] = String(wts)

        let query = allParams.keys.sorted().map { key -> String in
            let rawValue = allParams[key] ?? ""
            let filtered = rawValue.filter { !"'!*()".contains($0) }
            let encodedKey = encodeURIComponent(key)
            let encodedValue = encodeURIComponent(filtered)
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")

        let key = mixinKey(imgKey: imgKey, subKey: subKey)
        let digest = Insecure.MD5.hash(data: Data((query + key).utf8))
        let wRid = digest.map { String(format: "%02x", $0) }.joined()
        return "\(query)&w_rid=\(wRid)"
    }

    nonisolated static func extractKey(from urlString: String) -> String {
        guard let lastComponent = urlString.split(separator: "/").last else { return "" }
        if let dotIndex = lastComponent.lastIndex(of: ".") {
            return String(lastComponent[..<dotIndex])
        }
        return String(lastComponent)
    }

    private nonisolated static func encodeURIComponent(_ string: String) -> String {
        string.addingPercentEncoding(withAllowedCharacters: rfc3986Allowed) ?? string
    }

    // MARK: - 拉取 Nav WBI 密钥

    private func loadKeys(cookieHeader: String) async throws -> Keys {
        if let cachedKeys, Calendar.current.isDateInToday(cachedKeys.fetchedDay) {
            return cachedKeys
        }
        if let inFlightTask {
            return try await inFlightTask.value
        }

        let task = Task<Keys, Error> {
            try await fetchNavKeys(cookieHeader: cookieHeader)
        }
        inFlightTask = task
        do {
            let keys = try await task.value
            cachedKeys = keys
            inFlightTask = nil
            return keys
        } catch {
            inFlightTask = nil
            throw error
        }
    }

    private func fetchNavKeys(cookieHeader: String) async throws -> Keys {
        let url = BilibiliConstants.apiBaseURL.appending(path: "/x/web-interface/nav")
        var request = URLRequest(url: url)
        for (k, v) in BilibiliConstants.apiHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }
        if !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BilibiliAPIError.invalidHTTPStatus((response as? HTTPURLResponse)?.statusCode ?? -1)
        }

        let decoded = try JSONDecoder().decode(NavResponse.self, from: data)
        guard let wbi = decoded.data?.wbiImg else {
            throw BilibiliAPIError.missingWBIKeys
        }

        let imgKey = Self.extractKey(from: wbi.imgURL)
        let subKey = Self.extractKey(from: wbi.subURL)
        guard !imgKey.isEmpty, !subKey.isEmpty else {
            throw BilibiliAPIError.missingWBIKeys
        }
        return Keys(imgKey: imgKey, subKey: subKey, fetchedDay: Date())
    }
}

private nonisolated struct NavResponse: Decodable, Sendable {
    let data: NavData?
}

private nonisolated struct NavData: Decodable, Sendable {
    let wbiImg: WBIImg?

    enum CodingKeys: String, CodingKey {
        case wbiImg = "wbi_img"
    }
}

private nonisolated struct WBIImg: Decodable, Sendable {
    let imgURL: String
    let subURL: String

    enum CodingKeys: String, CodingKey {
        case imgURL = "img_url"
        case subURL = "sub_url"
    }
}
