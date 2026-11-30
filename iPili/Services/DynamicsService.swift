import Foundation

nonisolated enum DynamicsFeed: Hashable, Sendable {
    case all, video, pgc, article, creator(Int), space(Int), topic(id: String, sort: Int)
}

nonisolated struct DynamicsCursor: Hashable, Sendable {
    fileprivate let feed: DynamicsFeed
    fileprivate let offset: String
    fileprivate let generation: Int
}

nonisolated final class DynamicPostBox: Sendable {
    let value: DynamicPost
    init(_ value: DynamicPost) { self.value = value }
}

nonisolated struct FollowedUpItem: Identifiable, Hashable, Sendable {
    let mid: Int
    let name: String
    let avatarURL: URL?
    let hasUpdate: Bool
    var id: Int { mid }
}

nonisolated struct DynamicPost: Identifiable, Sendable {
    let id: String
    let kind: String
    let authorID: Int?
    let authorName: String?
    let authorFaceURL: URL?
    let authorIsVIP: Bool
    let authorVerify: OfficialVerifyKind
    let pubAction: String?
    let pubTimeText: String?
    let publishedAt: Date?
    let text: String
    let emotes: [String: URL]
    let images: [URL]
    let videoID: String?
    let episodeID: Int?
    let seasonID: Int?
    let mediaTitle: String?
    let mediaCoverURL: URL?
    let mediaDurationText: String?
    let mediaPlayCount: Int?
    let mediaPlayText: String?
    let mediaJumpURL: URL?
    let originalID: String?
    let originPost: DynamicPostBox?
    let topicID: String?
    let topicName: String?
    var isLiked: Bool?
    var likeCount: Int
    var commentCount: Int
    var forwardCount: Int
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
        let stat = modules["module_stat"]

        authorID = author["mid"].int
        authorName = author["name"].text
        authorFaceURL = author["face"].mediaURL
        authorIsVIP = author["vip"]["status"].int == 1
        authorVerify = OfficialVerifyKind(
            role: author["official_verify"]["role"].int,
            type: author["official_verify"]["type"].int
        )
        pubAction = author["pub_action"].text
        pubTimeText = author["pub_time"].text
        publishedAt = author["pub_ts"].epoch

        // 优先解析详情接口完整段落（opus.content.paragraphs），再回退摘要与 desc
        var paragraphTexts: [String] = []
        var paragraphImages: [URL] = []
        var parsedEmotes: [String: URL] = [:]

        let opusParagraphs = major["opus"]["content"]["paragraphs"].items
            ?? modules["module_content"]["paragraphs"].items
            ?? []
        for para in opusParagraphs {
            if let nodes = para["text"]["nodes"].items {
                var line = ""
                for node in nodes {
                    if let word = node["word"]["words"].text {
                        line += word
                    } else if let emojiKey = node["emoji"]["text"].text {
                        line += emojiKey
                        if let url = node["emoji"]["gif_url"].mediaURL ?? node["emoji"]["icon_url"].mediaURL {
                            parsedEmotes[emojiKey] = url
                        }
                    } else if let raw = node["rich"]["text"].text {
                        line += raw
                    }
                }
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { paragraphTexts.append(trimmed) }
            }
            if let picItems = para["pic"]["pics"].items {
                for pic in picItems {
                    if let url = pic["url"].mediaURL ?? pic["src"].mediaURL {
                        paragraphImages.append(url)
                    }
                }
            }
        }

        let summaryText = major["opus"]["summary"]["text"].text ?? dynamic["desc"]["text"].text ?? ""
        text = paragraphTexts.isEmpty ? summaryText : paragraphTexts.joined(separator: "\n\n")

        // 解析富文本节点中的 B 站表情
        let richNodes = (major["opus"]["summary"]["rich_text_nodes"].items ?? [])
            + (dynamic["desc"]["rich_text_nodes"].items ?? [])
        for node in richNodes {
            let emoji = node["emoji"]
            if let key = emoji["text"].text,
               let url = emoji["gif_url"].mediaURL ?? emoji["icon_url"].mediaURL {
                parsedEmotes[key] = url
            }
        }
        emotes = parsedEmotes

        var mergedImages: [URL] = []
        var seenImageURLs = Set<URL>()
        let basePics = (major["opus"]["pics"].items ?? major["draw"]["items"].items ?? [])
            .compactMap { $0["url"].mediaURL ?? $0["src"].mediaURL }
        for url in basePics + paragraphImages where seenImageURLs.insert(url).inserted {
            mergedImages.append(url)
        }
        images = mergedImages

        let archive = major["archive"]
        let pgc = major["pgc"]
        let ugcSeason = major["ugc_season"]
        let article = major["article"]
        let opus = major["opus"]

        videoID = archive["bvid"].text ?? ugcSeason["bvid"].text
        episodeID = pgc["epid"].int
        seasonID = pgc["season_id"].int

        mediaTitle = archive["title"].text
            ?? pgc["title"].text
            ?? ugcSeason["title"].text
            ?? article["title"].text
            ?? opus["title"].text
        mediaCoverURL = archive["cover"].mediaURL
            ?? pgc["cover"].mediaURL
            ?? ugcSeason["cover"].mediaURL
            ?? article["covers"].items?.first?.mediaURL
        mediaDurationText = archive["duration_text"].text ?? ugcSeason["duration_text"].text
        mediaPlayCount = archive["stat"]["play"].displayCount ?? pgc["stat"]["play"].displayCount
        mediaPlayText = archive["stat"]["play"].text ?? pgc["stat"]["play"].text
        mediaJumpURL = archive["jump_url"].mediaURL
            ?? pgc["jump_url"].mediaURL
            ?? article["jump_url"].mediaURL
            ?? opus["jump_url"].mediaURL

        originalID = row["orig"]["id_str"].text
        if let orig = DynamicPost(row["orig"]) {
            originPost = DynamicPostBox(orig)
        } else {
            originPost = nil
        }

        topicID = dynamic["topic"]["id"].integer.map(String.init)
        topicName = dynamic["topic"]["name"].text
        isLiked = stat["like"]["status"].flag
        likeCount = stat["like"]["count"].int ?? 0
        commentCount = stat["comment"]["count"].int ?? 0
        forwardCount = stat["forward"]["count"].int ?? 0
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
    func followedUps() async throws -> [FollowedUpItem]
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
        case .space(let mid):
            guard mid > 0 else { throw ServiceError.invalidInput }
            path = "/x/polymer/web-dynamic/v1/feed/space"
            query["host_mid"] = String(mid)
            query["timezone_offset"] = "-480"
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

    func followedUps() async throws -> [FollowedUpItem] {
        let session = try await api.account.snapshot()
        let result = try await api.request(
            "/x/polymer/web-dynamic/v1/portal",
            query: ["up_list_more": "1", "web_location": "333.1365"],
            expectedGeneration: session.generation
        )
        let rows = result["up_list"].items ?? []
        var seen = Set<Int>()
        return rows.compactMap { row -> FollowedUpItem? in
            guard let mid = row["mid"].int, mid > 0,
                  let name = row["uname"].text,
                  seen.insert(mid).inserted else { return nil }
            return FollowedUpItem(
                mid: mid,
                name: name,
                avatarURL: row["face"].mediaURL,
                hasUpdate: row["has_update"].flag ?? false
            )
        }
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
        // 参考 PiliPlus `lib/http/dynamics.dart`：`/x/dynamic/feed/dyn/thumb` 必须传 JSON body（up 为整型 1/2）+ csrf 在 query 中
        let body = try JSONSerialization.data(withJSONObject: [
            "dyn_id_str": id,
            "up": liked ? 1 : 2,
            "spmid": "333.1365.0.0",
        ])
        _ = try await api.request(
            "/x/dynamic/feed/dyn/thumb",
            csrfInQuery: true,
            json: body,
            referer: "https://t.bilibili.com/"
        )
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
        let replies = rows.compactMap(BilibiliVideoRepository.parseBiliJSONReply).filter { seen.insert($0.id).inserted }
        let total = result["page"]["count"].int
        let more = !rows.isEmpty && (total.map { page * 20 < $0 } ?? (rows.count >= 20))
        return CursorPage(items: replies, next: more ? page + 1 : nil)
    }

    private func commentFields(_ post: DynamicPost) throws -> [String: String] {
        guard let id = post.commentID, let type = post.commentType, type > 0 else { throw ServiceError.unavailable }
        try validate(id)
        return ["oid": id, "type": String(type)]
    }

    private func validate(_ id: String) throws {
        guard !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw ServiceError.invalidInput
        }
    }
}
