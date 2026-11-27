import Foundation
import zlib

// MARK: - 视频笔记模型与服务（对齐 PiliPlus /x/note/publish/list/archive）

nonisolated struct VideoNoteSummary: Identifiable, Hashable, Sendable {
    let id: Int
    let cvid: Int
    let title: String
    let summary: String
    let pubtime: String
    let authorName: String
    let authorMID: Int
    let authorFace: URL?
    let authorIsVIP: Bool
}

nonisolated struct VideoNoteDetail: Sendable {
    let cvid: Int
    let title: String
    let authorName: String
    let paragraphs: [String]
    let imageURLs: [URL]
}

actor VideoNoteService {
    static let shared = VideoNoteService()

    private let apiClient: BilibiliAPIClient

    init(apiClient: BilibiliAPIClient = .shared) {
        self.apiClient = apiClient
    }

    func fetchNotes(aid: Int, page: Int = 1) async throws -> (items: [VideoNoteSummary], total: Int) {
        let data = try await apiClient.getRawData(
            path: "/x/note/publish/list/archive",
            params: [
                "oid": String(aid),
                "oid_type": "0",
                "pn": String(max(1, page)),
                "ps": "15",
            ],
            signWBI: false,
            includeCookie: true
        )
        let json = try JSONDecoder().decode(BiliJSON.self, from: data)
        if let code = json["code"].int, code != 0 {
            throw ServiceError.rejected(code: code, message: json["message"].text ?? "加载笔记失败")
        }
        let total = json["data"]["page"]["total"].int ?? 0
        let rows = json["data"]["list"].items ?? []
        let items: [VideoNoteSummary] = rows.compactMap { row in
            let cvid = row["cvid"].int ?? 0
            guard cvid > 0 else { return nil }
            let author = row["author"]
            let vipStatus = author["vip_info"]["status"].int ?? 0
            let vipType = author["vip_info"]["type"].int ?? 0
            return VideoNoteSummary(
                id: cvid,
                cvid: cvid,
                title: row["title"].text ?? "视频笔记",
                summary: row["summary"].text ?? "",
                pubtime: row["pubtime"].text ?? "",
                authorName: author["name"].text ?? "B站用户",
                authorMID: author["mid"].int ?? 0,
                authorFace: author["face"].mediaURL,
                authorIsVIP: vipStatus > 0 && vipType == 2
            )
        }
        return (items, total)
    }

    func fetchNoteDetail(note: VideoNoteSummary) async throws -> VideoNoteDetail {
        // 1. 尝试 /x/article/view 获取专栏/笔记结构化正文
        if let data = try? await apiClient.getRawData(
            path: "/x/article/view",
            params: ["id": String(note.cvid)],
            signWBI: false,
            includeCookie: true
        ), let json = try? JSONDecoder().decode(BiliJSON.self, from: data),
           json["code"].int == 0 {
            let contentHTML = json["data"]["content"].text ?? ""
            let opus = json["data"]["opus"]
            var paragraphs: [String] = []
            var images: [URL] = []

            if let opusParas = opus["content"]["paragraphs"].items, !opusParas.isEmpty {
                for para in opusParas {
                    if let nodes = para["text"]["nodes"].items {
                        let line = nodes.compactMap { $0["word"]["words"].text }.joined()
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { paragraphs.append(trimmed) }
                    }
                    if let pics = para["pic"]["pics"].items {
                        for pic in pics {
                            if let url = pic["url"].mediaURL { images.append(url) }
                        }
                    }
                }
            }

            if paragraphs.isEmpty && !contentHTML.isEmpty {
                let extracted = Self.extractHTML(contentHTML)
                paragraphs = extracted.paragraphs
                images.append(contentsOf: extracted.images)
            }

            if !paragraphs.isEmpty || !images.isEmpty {
                return VideoNoteDetail(
                    cvid: note.cvid,
                    title: json["data"]["title"].text ?? note.title,
                    authorName: note.authorName,
                    paragraphs: paragraphs,
                    imageURLs: images
                )
            }
        }

        // 2. 兜底：抓取专栏网页正文
        if let url = URL(string: "https://www.bilibili.com/read/cv\(note.cvid)"),
           let htmlData = try? await apiClient.fetchExternalData(from: url) {
            let html = String(decoding: htmlData, as: UTF8.self)
            let extracted = Self.extractHTML(html)
            if !extracted.paragraphs.isEmpty || !extracted.images.isEmpty {
                return VideoNoteDetail(
                    cvid: note.cvid,
                    title: note.title,
                    authorName: note.authorName,
                    paragraphs: extracted.paragraphs,
                    imageURLs: extracted.images
                )
            }
        }

        return VideoNoteDetail(
            cvid: note.cvid,
            title: note.title,
            authorName: note.authorName,
            paragraphs: note.summary.isEmpty ? ["暂无可解析的正文内容"] : [note.summary],
            imageURLs: []
        )
    }

    nonisolated static func extractHTML(_ html: String) -> (paragraphs: [String], images: [URL]) {
        var images: [URL] = []
        if let imgRegex = try? NSRegularExpression(pattern: #"(?:data-src|src)=["']([^"']+\.(?:jpg|jpeg|png|webp)[^"']*)["']"#, options: .caseInsensitive) {
            let range = NSRange(html.startIndex..., in: html)
            for match in imgRegex.matches(in: html, range: range) {
                if let r = Range(match.range(at: 1), in: html) {
                    let raw = String(html[r])
                    if let url = BilibiliConstants.normalizedHTTPSURL(from: raw), !images.contains(url) {
                        images.append(url)
                    }
                }
            }
        }

        var paragraphs: [String] = []
        if let pRegex = try? NSRegularExpression(pattern: #"<(?:p|li|h[1-6])[^>]*>([\s\S]*?)</(?:p|li|h[1-6])>"#, options: .caseInsensitive) {
            let range = NSRange(html.startIndex..., in: html)
            for match in pRegex.matches(in: html, range: range) {
                if let r = Range(match.range(at: 1), in: html) {
                    let stripped = String(html[r])
                        .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                        .replacingOccurrences(of: "&nbsp;", with: " ")
                        .replacingOccurrences(of: "&amp;", with: "&")
                        .replacingOccurrences(of: "&lt;", with: "<")
                        .replacingOccurrences(of: "&gt;", with: ">")
                        .replacingOccurrences(of: "&quot;", with: "\"")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stripped.isEmpty {
                        paragraphs.append(stripped)
                    }
                }
            }
        }
        return (paragraphs, images)
    }
}

// MARK: - 弹幕云端屏蔽词同步服务（对齐 PiliPlus /x/dm/filter/user）

nonisolated enum DanmakuBlockTabKind: Int, CaseIterable, Identifiable, Codable, Sendable {
    case keyword = 0
    case regex = 1
    case user = 2

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .keyword: "关键词"
        case .regex: "正则"
        case .user: "用户"
        }
    }

    var placeholder: String {
        switch self {
        case .keyword: "输入需要屏蔽的关键词"
        case .regex: "输入正则表达式（无需包含头尾的 /）"
        case .user: "输入用户 UID（同步时自动转 CRC32 哈希）"
        }
    }
}

nonisolated struct CloudDanmakuFilterRule: Identifiable, Hashable, Sendable {
    let id: Int
    let type: DanmakuBlockTabKind
    let filter: String
}

enum DanmakuBlockCloudService {
    nonisolated static func crc32Hex(for text: String) -> String {
        let bytes = Array(text.utf8)
        let crc = bytes.withUnsafeBufferPointer { ptr -> uLong in
            guard let base = ptr.baseAddress else { return 0 }
            return zlib.crc32(0, base, uInt(ptr.count))
        }
        return String(format: "%x", crc)
    }

    static func fetchRules(account: any AccountAPI) async throws -> [CloudDanmakuFilterRule] {
        guard let accountService = account as? AccountService else { throw ServiceError.loginRequired }
        let api = SignedInAPI(account: accountService)
        let data = try await api.request("/x/dm/filter/user")
        let rows = data["rule"].items ?? []
        return rows.compactMap { row in
            guard let id = row["id"].int,
                  let rawType = row["type"].int,
                  let kind = DanmakuBlockTabKind(rawValue: rawType),
                  let filter = row["filter"].text, !filter.isEmpty else { return nil }
            return CloudDanmakuFilterRule(id: id, type: kind, filter: filter)
        }
    }

    static func addRule(filter: String, kind: DanmakuBlockTabKind, account: any AccountAPI) async throws -> CloudDanmakuFilterRule {
        guard let accountService = account as? AccountService else { throw ServiceError.loginRequired }
        let api = SignedInAPI(account: accountService)
        let payload = kind == .user ? crc32Hex(for: filter) : filter
        let data = try await api.request("/x/dm/filter/user/add", form: [
            "type": String(kind.rawValue),
            "filter": payload,
        ])
        let id = data["id"].int ?? Int.random(in: 100_000...999_999)
        return CloudDanmakuFilterRule(id: id, type: kind, filter: data["filter"].text ?? payload)
    }

    static func deleteRule(id: Int, account: any AccountAPI) async throws {
        guard let accountService = account as? AccountService else { throw ServiceError.loginRequired }
        let api = SignedInAPI(account: accountService)
        _ = try await api.request("/x/dm/filter/user/del", form: [
            "ids": String(id),
        ])
    }
}

// MARK: - WebDAV 配置同步服务（对齐 PiliPlus WebDav）

nonisolated struct WebDAVConfig: Codable, Equatable, Sendable {
    var uri: String = ""
    var username: String = ""
    var password: String = ""
    var directory: String = "/iPili"

    var isValid: Bool {
        !uri.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum WebDAVSyncError: LocalizedError {
    case invalidConfiguration
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: "请先填写有效的 WebDAV 服务器地址"
        case .httpStatus(let code): "WebDAV 请求失败（HTTP \(code)）"
        }
    }
}

actor WebDAVSyncService {
    static let shared = WebDAVSyncService()
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    private func authHeader(username: String, password: String) -> String? {
        guard !username.isEmpty || !password.isEmpty else { return nil }
        let raw = "\(username):\(password)"
        return "Basic \(Data(raw.utf8).base64EncodedString())"
    }

    private func buildURL(config: WebDAVConfig, appendFile: String? = nil) throws -> URL {
        var base = config.uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { throw WebDAVSyncError.invalidConfiguration }
        while base.hasSuffix("/") { base.removeLast() }

        var dir = config.directory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !dir.isEmpty {
            if !dir.hasPrefix("/") { dir = "/" + dir }
            while dir.hasSuffix("/") { dir.removeLast() }
        }

        var full = base + dir
        if let file = appendFile {
            full += "/" + file
        }
        guard let url = URL(string: full) else { throw WebDAVSyncError.invalidConfiguration }
        return url
    }

    func testConnection(config: WebDAVConfig) async throws {
        let dirURL = try buildURL(config: config)
        var req = URLRequest(url: dirURL)
        req.httpMethod = "MKCOL"
        req.timeoutInterval = 12
        if let auth = authHeader(username: config.username, password: config.password) {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        let (_, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        // 200/201/204 = created; 405/301/409 = already exists
        guard (200..<300).contains(code) || code == 405 || code == 301 else {
            throw WebDAVSyncError.httpStatus(code)
        }
    }

    func backup(data: Data, config: WebDAVConfig) async throws {
        try? await testConnection(config: config)
        let fileURL = try buildURL(config: config, appendFile: "ipili_settings_ios.json")
        var req = URLRequest(url: fileURL)
        req.httpMethod = "PUT"
        req.httpBody = data
        req.timeoutInterval = 15
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let auth = authHeader(username: config.username, password: config.password) {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        let (_, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(code) else {
            throw WebDAVSyncError.httpStatus(code)
        }
    }

    func restore(config: WebDAVConfig) async throws -> Data {
        let fileURL = try buildURL(config: config, appendFile: "ipili_settings_ios.json")
        var req = URLRequest(url: fileURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        if let auth = authHeader(username: config.username, password: config.password) {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(code) else {
            throw WebDAVSyncError.httpStatus(code)
        }
        return data
    }
}
