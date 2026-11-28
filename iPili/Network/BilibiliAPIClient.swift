//
//  BilibiliAPIClient.swift
//  iPili
//
//  统一的 B 站 HTTP 客户端：自动附带游客 Cookie、通用请求头、可选 WBI 签名与响应解包。
//

import Foundation

nonisolated enum BilibiliAPIError: Error, LocalizedError, Sendable {
    case invalidURL
    case invalidHTTPStatus(Int)
    case apiError(code: Int, message: String)
    case emptyData
    case missingWBIKeys

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "无效的请求地址"
        case .invalidHTTPStatus(let code): return "网络请求失败（HTTP \(code)）"
        case .apiError(let code, let message): return message.isEmpty ? "接口错误（\(code)）" : message
        case .emptyData: return "返回数据为空"
        case .missingWBIKeys: return "获取签名密钥失败"
        }
    }
}

private nonisolated struct BilibiliEnvelope<T: Decodable & Sendable>: Decodable, Sendable {
    let code: Int
    let message: String?
    let data: T?
}

actor BilibiliAPIClient {
    static let shared = BilibiliAPIClient()

    private let session: URLSession
    private let guestSession: BilibiliGuestSession
    private let wbiSigner: WBISigner
    private let decoder: JSONDecoder

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.httpShouldSetCookies = true
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)
        self.session = session
        self.guestSession = BilibiliGuestSession(session: session)
        self.wbiSigner = WBISigner(session: session)
        self.decoder = JSONDecoder()
    }

    /// 请求标准 B 站 JSON 接口（`{ code, message, data }`）并解码 `data`。
    func getData<T: Decodable & Sendable>(
        path: String,
        params: [String: String] = [:],
        signWBI: Bool = false,
        includeCookie: Bool = true
    ) async throws -> T {
        let raw = try await getRawData(
            path: path,
            params: params,
            signWBI: signWBI,
            includeCookie: includeCookie
        )
        let envelope = try decoder.decode(BilibiliEnvelope<T>.self, from: raw)
        if envelope.code != 0 {
            if signWBI && (envelope.code == -403 || envelope.code == -352) {
                await wbiSigner.invalidate()
            }
            throw BilibiliAPIError.apiError(code: envelope.code, message: envelope.message ?? "")
        }
        guard let data = envelope.data else {
            throw BilibiliAPIError.emptyData
        }
        return data
    }

    /// 请求 B 站接口的原始二进制数据（例如弹幕 Protobuf `seg.so`）。
    func getRawData(
        path: String,
        params: [String: String] = [:],
        signWBI: Bool = false,
        includeCookie: Bool = true
    ) async throws -> Data {
        let cookieHeader = includeCookie ? await guestSession.cookieHeader() : ""
        let url = try await buildURL(path: path, params: params, signWBI: signWBI, cookieHeader: cookieHeader)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for (k, v) in BilibiliConstants.apiHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }
        if !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw BilibiliAPIError.invalidHTTPStatus(-1)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw BilibiliAPIError.invalidHTTPStatus(http.statusCode)
        }
        return data
    }

    func mobileDanmakuSegment(cid: Int, segmentIndex: Int) async throws -> Data {
        guard cid > 0, segmentIndex > 0 else { throw BilibiliAPIError.invalidURL }
        let endpoint = URL(string: "https://app.bilibili.com/bilibili.community.service.dm.v1.DM/DmSegMobile")!
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/grpc", forHTTPHeaderField: "content-type")
        request.setValue("identity", forHTTPHeaderField: "grpc-accept-encoding")
        request.setValue("trailers", forHTTPHeaderField: "te")
        request.httpBody = DanmakuProtobufDecoder.mobileSegmentRequest(cid: cid, segmentIndex: segmentIndex)

        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else {
            throw BilibiliAPIError.invalidHTTPStatus(-1)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw BilibiliAPIError.invalidHTTPStatus(response.statusCode)
        }
        if let status = response.value(forHTTPHeaderField: "grpc-status"), status != "0" {
            throw BilibiliAPIError.emptyData
        }
        guard let payload = DanmakuProtobufDecoder.mobileSegmentPayload(data) else {
            throw BilibiliAPIError.emptyData
        }
        return payload
    }

    /// 直接请求完整外部 URL（如字幕 JSON 文件）。
    func fetchExternalData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for (k, v) in BilibiliConstants.mediaHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw BilibiliAPIError.invalidHTTPStatus((response as? HTTPURLResponse)?.statusCode ?? -1)
        }
        return data
    }

    private func buildURL(
        path: String,
        params: [String: String],
        signWBI: Bool,
        cookieHeader: String
    ) async throws -> URL {
        let baseString = BilibiliConstants.apiBaseURL.absoluteString + path
        if signWBI {
            let signedQuery = try await wbiSigner.signedQuery(for: params, cookieHeader: cookieHeader)
            guard let url = URL(string: "\(baseString)?\(signedQuery)") else {
                throw BilibiliAPIError.invalidURL
            }
            return url
        }

        guard var components = URLComponents(string: baseString) else {
            throw BilibiliAPIError.invalidURL
        }
        if !params.isEmpty {
            components.queryItems = params.keys.sorted().map { URLQueryItem(name: $0, value: params[$0]) }
        }
        guard let url = components.url else {
            throw BilibiliAPIError.invalidURL
        }
        return url
    }
}
