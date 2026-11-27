import Foundation

nonisolated enum DynamicsFeed: Hashable, Sendable {
    case all, video, pgc, article, creator(Int), topic(id: String, sort: Int)
}

nonisolated struct DynamicsCursor: Hashable, Sendable {
    fileprivate let feed: DynamicsFeed
    fileprivate let offset: String
    fileprivate let generation: Int
}

nonisolated struct DynamicPost: Identifiable, Sendable {
    let id: String
    let kind: String
    let authorID: Int?
    let authorName: String?
    let publishedAt: Date?
    let text: String
    let images: [URL]
    let videoID: String?
    let episodeID: Int?
    let originalID: String?
    let topicID: String?
    let topicName: String?
    let isLiked: Bool?
    let commentID: String?
    let commentType: Int?

    init?(_ row: BiliJSON) {
        guard let id = row["id_str"].text, !id.isEmpty else { return nil }
        self.id = id
        kind = row["type"].text ?? ""
        let modules = row["modules"]
        let author = modules["module_author"]
        let dynamic = modules["module_dynamic"]
        let major = dynamic["major"]
        authorID = author["mid"].int
        authorName = author["name"].text
        publishedAt = author["pub_ts"].epoch
        text = major["opus"]["summary"]["text"].text ?? dynamic["desc"]["text"].text ?? ""
        images = (major["opus"]["pics"].items ?? major["draw"]["items"].items ?? [])
            .compactMap { $0["url"].mediaURL ?? $0["src"].mediaURL }
        videoID = major["archive"]["bvid"].text ?? major["ugc_season"]["bvid"].text
        episodeID = major["pgc"]["epid"].int
        originalID = row["orig"]["id_str"].text
        topicID = dynamic["topic"]["id"].integer.map(String.init)
        topicName = dynamic["topic"]["name"].text
        isLiked = modules["module_stat"]["like"]["status"].flag
        commentID = row["basic"]["comment_id_str"].text
        commentType = row["basic"]["comment_type"].int
    }
}

nonisolated struct BiliImageUpload: Sendable {
    enum Format: String, Sendable { case jpeg, png, gif, webp }

    let data: Data
    let format: Format

    func body(boundary: String, csrf: String) -> Data {
        var body = Data()
        for (key, value) in [("category", "daily"), ("biz", "new_dyn"), ("csrf", csrf)] {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file_up\"; filename=\"image.\(format.rawValue)\"\r\nContent-Type: image/\(format.rawValue)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
}

nonisolated enum DynamicContent: Sendable {
    case text(String), emoji(String), mention(name: String, mid: Int)

    fileprivate var fields: [String: Any] {
        switch self {
        case .text(let text): ["raw_text": text, "type": 1, "biz_id": ""]
        case .emoji(let text): ["raw_text": text, "type": 9, "biz_id": ""]
        case .mention(let name, let mid): ["raw_text": "@\(name)", "type": 2, "biz_id": String(mid)]
        }
    }
}

nonisolated struct DynamicDraft: Sendable {
    var content: [DynamicContent]
    var images: [BiliImageUpload] = []
    var repostID: String? = nil
}

nonisolated struct DynamicMention: Identifiable, Sendable {
    let id: Int
    let name: String
    let avatar: URL?
}

nonisolated protocol DynamicsAPI: Sendable {
    func page(_ feed: DynamicsFeed, after cursor: DynamicsCursor?) async throws -> CursorPage<DynamicPost, DynamicsCursor>
    func detail(id: String) async throws -> DynamicPost
    func setLiked(_ liked: Bool, id: String) async throws
    func replies(for post: DynamicPost, sort: ReplySortMode, page: Int) async throws -> CursorPage<Reply, Int>
    func subReplies(for post: DynamicPost, root: Int, page: Int) async throws -> CursorPage<Reply, Int>
    func addReply(to post: DynamicPost, text: String, root: Int?, parent: Int?) async throws
    func mentions(matching keyword: String) async throws -> [DynamicMention]
    func publish(_ draft: DynamicDraft) async throws
    func remove(id: String) async throws
    func setPinned(_ pinned: Bool, id: String) async throws
}

extension DynamicsAPI {
    nonisolated func publish(text: String, reposting id: String? = nil) async throws {
        try await publish(DynamicDraft(content: [.text(text)], repostID: id))
    }
}

nonisolated struct DynamicsService: DynamicsAPI {
    let api: SignedInAPI

    func page(_ feed: DynamicsFeed, after cursor: DynamicsCursor?) async throws -> CursorPage<DynamicPost, DynamicsCursor> {
        let session = try await api.account.snapshot()
        if let cursor, cursor.feed != feed || cursor.generation != session.generation {
            throw ServiceError.invalidInput
        }
        var query = ["features": "itemOpusStyle,opusBigCover"]
        var path = "/x/polymer/web-dynamic/v1/feed/all"
        switch feed {
        case .all: query["type"] = "all"
        case .video: query["type"] = "video"
        case .pgc: query["type"] = "pgc"
        case .article: query["type"] = "article"
        case .creator(let mid):
            guard mid > 0 else { throw ServiceError.invalidInput }
            query["host_mid"] = String(mid)
        case .topic(let id, let sort):
            try validate(id)
            path = "/x/polymer/web-dynamic/v1/feed/topic"
            query["topic_id"] = id
            query["sort_by"] = String(sort)
            query["source"] = "Web"
            query["page_size"] = "20"
        }
        query["offset"] = cursor?.offset
        var result = try await api.request(path, query: query, expectedGeneration: session.generation)
        if case .topic = feed {
            result = result["topic_card_list"]
            if case .null = result { return CursorPage(items: [], next: nil) }
        }
        return try Self.feedPage(result, feed: feed, offset: cursor?.offset, generation: session.generation)
    }

    static func feedPage(_ result: BiliJSON, feed: DynamicsFeed, offset: String?, generation: Int) throws
        -> CursorPage<DynamicPost, DynamicsCursor> {
        guard let more = result["has_more"].flag, let rows = result["items"].items else {
            throw ServiceError.invalidResponse
        }
        var seen = Set<String>()
        let posts = rows.compactMap { row in
            if case .topic = feed { return DynamicPost(row["dynamic_card_item"]) }
            return DynamicPost(row)
        }.filter { seen.insert($0.id).inserted }
        let next = result["offset"].text.flatMap { token in
            more && !token.isEmpty && token != offset
                ? DynamicsCursor(feed: feed, offset: token, generation: generation) : nil
        }
        return CursorPage(items: posts, next: next)
    }

    func detail(id: String) async throws -> DynamicPost {
        try validate(id)
        let result = try await api.request(
            "/x/polymer/web-dynamic/v1/detail",
            query: ["id": id, "features": "itemOpusStyle,opusBigCover", "timezone_offset": "-480",
                    "gaia_source": "Athena", "web_location": "333.1330",
                    "x-bili-device-req-json": #"{"platform":"web","device":"pc","spmid":"333.1330"}"#]
        )
        guard let post = DynamicPost(result["item"]) else { throw ServiceError.invalidResponse }
        return post
    }

    func setLiked(_ liked: Bool, id: String) async throws {
        try validate(id)
        _ = try await api.request("/x/dynamic/feed/dyn/thumb",
                                  form: ["dyn_id_str": id, "up": liked ? "1" : "2", "spmid": "333.1365.0.0"],
                                  csrfInQuery: true, referer: "https://t.bilibili.com")
    }

    func mentions(matching keyword: String) async throws -> [DynamicMention] {
        var query = ["web_location": "333.1365"]
        let keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keyword.isEmpty { query["keyword"] = keyword }
        let result = try await api.request("/x/polymer/web-dynamic/v1/mention/search", query: query)
        let rows = (result["groups"].items ?? []).flatMap { $0["items"].items ?? [] }
        var seen = Set<Int>()
        return rows.compactMap { row in
            guard let id = row["uid"].int, let name = row["name"].text,
                  seen.insert(id).inserted else { return nil }
            return DynamicMention(id: id, name: name, avatar: row["face"].mediaURL)
        }
    }

    func publish(_ draft: DynamicDraft) async throws {
        let id = draft.repostID
        if let id { try validate(id) }
        let contents = draft.content.map(\.fields)
        let hasText = contents.contains {
            ($0["raw_text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }
        guard id != nil || !draft.images.isEmpty || hasText,
              draft.images.count <= 9,
              draft.images.allSatisfy({ !$0.data.isEmpty }),
              id == nil || draft.images.isEmpty else { throw ServiceError.invalidInput }
        let session = try await api.account.snapshot()
        var pictures: [[String: Any]] = []
        for image in draft.images {
            let result = try await api.request("/x/dynamic/feed/draw/upload_bfs",
                                               expectedGeneration: session.generation, upload: image)
            guard let url = result["image_url"].mediaURL,
                  let width = result["image_width"].int, let height = result["image_height"].int,
                  let size = result["img_size"].double else { throw ServiceError.invalidResponse }
            pictures.append(["img_src": url.absoluteString, "img_width": width,
                             "img_height": height, "img_size": size])
        }
        let seconds = Int(Date().timeIntervalSince1970)
        let scene = pictures.isEmpty ? (id == nil ? 1 : 4) : 2
        var request: [String: Any] = [
            "content": ["contents": contents],
            "scene": scene,
            "upload_id": "\(session.mid)_\(seconds)_\(Int.random(in: 1000...9999))",
            "meta": ["app_meta": ["from": "create.dynamic.web", "mobi_app": "web"]],
        ]
        if !pictures.isEmpty { request["pics"] = pictures }
        var payload: [String: Any] = ["dyn_req": request]
        if let id { payload["web_repost_src"] = ["dyn_id_str": id] }
        _ = try await api.request(
            "/x/dynamic/feed/create/dyn",
            query: ["platform": "web", "x-bili-device-req-json": #"{"platform":"web","device":"pc"}"#,
                    "x-bili-web-req-json": #"{"spm_id":"333.999"}"#],
            expectedGeneration: session.generation,
            json: JSONSerialization.data(withJSONObject: payload)
        )
    }

    func remove(id: String) async throws {
        try validate(id)
        _ = try await api.request("/x/dynamic/feed/operate/remove", query: ["platform": "web"],
                                  json: JSONSerialization.data(withJSONObject: ["dyn_id_str": id]))
    }

    func setPinned(_ pinned: Bool, id: String) async throws {
        try validate(id)
        let action = pinned ? "set_top" : "rm_top"
        _ = try await api.request("/x/dynamic/feed/space/\(action)", form: ["dyn_str": id], csrfInQuery: true)
    }

    func replies(for post: DynamicPost, sort: ReplySortMode, page: Int) async throws -> CursorPage<Reply, Int> {
        try await commentPage(post, page: page, sort: sort == .hot ? "1" : "0", root: nil)
    }

    func subReplies(for post: DynamicPost, root: Int, page: Int) async throws -> CursorPage<Reply, Int> {
        guard root > 0 else { throw ServiceError.invalidInput }
        return try await commentPage(post, page: page, sort: "1", root: root)
    }

    func addReply(to post: DynamicPost, text: String, root: Int?, parent: Int?) async throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              root.map({ $0 > 0 }) ?? true,
              parent.map({ $0 > 0 && root != nil }) ?? true else { throw ServiceError.invalidInput }
        var fields = try commentFields(post)
        fields["message"] = text
        fields["root"] = root.map(String.init)
        fields["parent"] = parent.map(String.init)
        _ = try await api.request("/x/v2/reply/add", form: fields)
    }

    private func commentPage(_ post: DynamicPost, page: Int, sort: String, root: Int?) async throws
        -> CursorPage<Reply, Int> {
        guard (1...Int.max / 20).contains(page) else { throw ServiceError.invalidInput }
        var query = try commentFields(post)
        query["sort"] = sort
        query["root"] = root.map(String.init)
        query["pn"] = String(page)
        query["ps"] = "20"
        let result = try await api.request(root == nil ? "/x/v2/reply" : "/x/v2/reply/reply", query: query)
        let rows = result["replies"].items ?? []
        var seen = Set<Int>()
        let replies = rows.compactMap(Self.decodeReply).filter { seen.insert($0.id).inserted }
        let total = result["page"]["count"].int
        let more = !rows.isEmpty && (total.map { page * 20 < $0 } ?? (rows.count >= 20))
        return CursorPage(items: replies, next: more ? page + 1 : nil)
    }

    private func commentFields(_ post: DynamicPost) throws -> [String: String] {
        guard let id = post.commentID, let type = post.commentType, type > 0 else { throw ServiceError.unavailable }
        try validate(id)
        return ["oid": id, "type": String(type)]
    }

    private static func decodeReply(_ row: BiliJSON) -> Reply? {
        guard let id = row["rpid"].int else { return nil }
        let member = row["member"]
        return Reply(
            rpid: id, ctime: row["ctime"].int ?? 0, like: row["like"].int ?? 0,
            member: ReplyMember(mid: member["mid"].text ?? member["mid"].integer.map(String.init) ?? "",
                                uname: member["uname"].text ?? "", avatar: member["avatar"].text),
            content: ReplyContent(message: row["content"]["message"].text ?? ""),
            location: row["reply_control"]["location"].text,
            subReplyCount: row["rcount"].int ?? 0,
            previewReplies: (row["replies"].items ?? []).compactMap(decodeReply)
        )
    }

    private func validate(_ id: String) throws {
        guard !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw ServiceError.invalidInput
        }
    }
}
