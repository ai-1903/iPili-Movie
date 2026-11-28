import Foundation

nonisolated struct InboxUnread: Sendable {
    let privateMessages: Int?
    let replies: Int?
    let mentions: Int?
    let likes: Int?
    let system: Int?

    var interactionBadgeCount: Int {
        [replies, mentions, likes].compactMap { $0 }.reduce(0, +)
    }

    var totalBadgeCount: Int {
        [privateMessages, replies, mentions, likes, system].compactMap { $0 }.reduce(0, +)
    }
}

nonisolated struct Conversation: Identifiable, Hashable, Sendable {
    struct ID: Hashable, Sendable { let mid: Int; let type: Int }
    let id: ID
    let title: String
    let avatarURL: URL?
    let lastMessage: String?
    let lastMessageAt: Date?
    let maxSeqno: Int64
    var unread: Int
    var isPinned: Bool
    var isMuted: Bool
    let isSpecialFollow: Bool
    let isOfficial: Bool
}

nonisolated struct ContactUser: Identifiable, Hashable, Sendable {
    let mid: Int
    let name: String
    let sign: String
    let avatarURL: URL?
    let isSpecialFollow: Bool
    var id: Int { mid }
}

// MARK: - 结构化私信与通知内容模型（参照 PiliPlus chat_item.dart）

nonisolated struct InboxVideoCard: Hashable, Sendable {
    let bvid: String?
    let aid: Int?
    let title: String
    let coverURL: URL?
    let durationSeconds: Int
    let attachText: String?
}

nonisolated struct InboxNotifyModule: Hashable, Sendable {
    let title: String
    let detail: String
}

nonisolated struct InboxNotifyJump: Hashable, Sendable {
    let text: String
    let url: URL?
    let rawURI: String
}

nonisolated struct InboxNotifyCard: Hashable, Sendable {
    let title: String
    let text: String?
    let modules: [InboxNotifyModule]
    let jumps: [InboxNotifyJump]
}

nonisolated struct InboxShareCard: Hashable, Sendable {
    let kindLabel: String
    let title: String
    let subtitle: String?
    let author: String?
    let coverURL: URL?
    let bvid: String?
    let aid: Int?
    let jumpURL: URL?
}

nonisolated struct InboxMultiCardItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let field2: String?
    let field3: String?
    let coverURL: URL?
    let bvid: String?
    let jumpURL: URL?
}

nonisolated struct InboxMessage: Identifiable, Hashable, Sendable {
    enum Content: Hashable, Sendable {
        case text(String, emotes: [String: URL])
        case image(URL)
        case videoCard(InboxVideoCard)
        case notifyCard(InboxNotifyCard)
        case shareCard(InboxShareCard)
        case pictureCard(imageURL: URL, jumpURL: URL?)
        case multiCard(mainTitle: String, items: [InboxMultiCardItem])
        case tip(String)
        case unsupported(preview: String?)
    }

    let sequence: Int64
    let senderMID: Int
    let isIncoming: Bool
    let sentAt: Date?
    let content: Content
    let isWithdrawn: Bool
    let isAutoReply: Bool
    var id: Int64 { sequence }

    var isFullWidthCard: Bool {
        switch content {
        case .videoCard, .notifyCard, .pictureCard, .multiCard, .tip:
            return true
        case .text, .image, .shareCard, .unsupported:
            return false
        }
    }

    static func content(of row: BiliJSON, emotes: [String: URL] = [:]) -> Content {
        guard let raw = row["content"].text else { return .unsupported(preview: nil) }
        let msgType = row["msg_type"].int ?? 0
        guard let body = try? JSONDecoder().decode(BiliJSON.self, from: Data(raw.utf8)) else {
            return msgType == 1 ? .text(raw, emotes: emotes) : .unsupported(preview: raw)
        }

        switch msgType {
        case 1:
            if let text = body["content"].text {
                return .text(text, emotes: emotes)
            }
            return .unsupported(preview: raw)

        case 2, 6:
            if let url = body["url"].mediaURL {
                return .image(url)
            }
            return .unsupported(preview: "[图片]")

        case 7: // EN_MSG_TYPE_SHARE_V2
            let source = body["source"].int ?? 0
            let kindLabel: String = switch source {
            case 2: "相簿"
            case 5: "视频"
            case 6: "专栏"
            case 11: "动态"
            case 16: "番剧"
            default: "分享"
            }
            let bvid = body["bvid"].text ?? Self.extractBVID(from: body["url"].text)
            let aid = body["id"].int
            let jumpURL: URL? = {
                if let url = body["url"].mediaURL { return url }
                if source == 5, let bvid, !bvid.isEmpty {
                    return URL(string: "https://www.bilibili.com/video/\(bvid)/")
                }
                if source == 6, let rid = aid {
                    return URL(string: "https://www.bilibili.com/read/cv\(rid)")
                }
                return nil
            }()
            return .shareCard(InboxShareCard(
                kindLabel: kindLabel,
                title: body["title"].text ?? "分享内容",
                subtitle: body["headline"].text,
                author: body["author"].text,
                coverURL: body["thumb"].mediaURL ?? body["cover"].mediaURL,
                bvid: source == 5 ? bvid : nil,
                aid: source == 5 ? aid : nil,
                jumpURL: jumpURL
            ))

        case 10: // EN_MSG_TYPE_NOTIFY_MSG（系统通知/官方通知卡片）
            let title = body["title"].text ?? "系统通知"
            let text = body["text"].text
            let modules = (body["modules"].items ?? []).compactMap { item -> InboxNotifyModule? in
                guard let mTitle = item["title"].text, let detail = item["detail"].text else { return nil }
                return InboxNotifyModule(title: mTitle, detail: detail)
            }
            var jumps: [InboxNotifyJump] = []
            for suffix in ["", "_2", "_3"] {
                if let uri = body["jump_uri\(suffix)"].text, !uri.isEmpty {
                    let label = body["jump_text\(suffix)"].text
                    jumps.append(InboxNotifyJump(
                        text: (label?.isEmpty == false ? label! : "查看详情"),
                        url: BilibiliConstants.normalizedHTTPSURL(from: uri) ?? URL(string: uri),
                        rawURI: uri
                    ))
                }
            }
            return .notifyCard(InboxNotifyCard(title: title, text: text, modules: modules, jumps: jumps))

        case 11: // EN_MSG_TYPE_VIDEO_CARD（视频更新推送）
            let times = body["times"].int ?? 0
            let title = times == 0 ? (body["title"].text ?? "内容已失效") : (body["title"].text ?? "视频推送")
            let attachText = body["attach_msg"]["content"].text
            return .videoCard(InboxVideoCard(
                bvid: body["bvid"].text,
                aid: body["aid"].int,
                title: title,
                coverURL: body["cover"].mediaURL,
                durationSeconds: times,
                attachText: attachText
            ))

        case 12: // EN_MSG_TYPE_ARTICLE_CARD（专栏卡片）
            let rid = body["rid"].int
            let cover = body["image_urls"].items?.first?.mediaURL
            let url = rid.flatMap { URL(string: "https://www.bilibili.com/read/cv\($0)") }
            return .shareCard(InboxShareCard(
                kindLabel: "专栏",
                title: body["title"].text ?? "专栏文章",
                subtitle: body["summary"].text,
                author: nil,
                coverURL: cover,
                bvid: nil,
                aid: nil,
                jumpURL: url
            ))

        case 13: // EN_MSG_TYPE_PICTURE_CARD
            if let pic = body["pic_url"].mediaURL {
                let jump = body["jump_url"].text.flatMap { BilibiliConstants.normalizedHTTPSURL(from: $0) ?? URL(string: $0) }
                return .pictureCard(imageURL: pic, jumpURL: jump)
            }
            return .unsupported(preview: "[图片卡片]")

        case 14: // EN_MSG_TYPE_COMMON_SHARE_CARD（直播/通用分享）
            let source = body["source"].text ?? "分享"
            let roomID = body["sourceID"].text ?? body["sourceID"].integer.map(String.init)
            let liveURL = (source == "直播" ? roomID.flatMap { URL(string: "https://live.bilibili.com/\($0)") } : nil)
            return .shareCard(InboxShareCard(
                kindLabel: source,
                title: body["title"].text ?? "分享内容",
                subtitle: nil,
                author: body["author"].text,
                coverURL: body["cover"].mediaURL,
                bvid: nil,
                aid: nil,
                jumpURL: liveURL
            ))

        case 16: // 多条视频/活动更新推送卡
            let mainTitle = body["main_title"].text ?? "更新通知"
            let subCards = (body["sub_cards"].items ?? []).enumerated().map { idx, item -> InboxMultiCardItem in
                let jumpRaw = item["jump_url"].text
                let bvid = Self.extractBVID(from: jumpRaw)
                let jumpURL = jumpRaw.flatMap { BilibiliConstants.normalizedHTTPSURL(from: $0) ?? URL(string: $0) }
                return InboxMultiCardItem(
                    id: "\(idx)-\(item["field1"].text ?? "")-\(jumpRaw ?? "")",
                    title: item["field1"].text ?? "查看详情",
                    field2: item["field2"].text,
                    field3: item["field3"].text,
                    coverURL: item["cover_url"].mediaURL,
                    bvid: bvid,
                    jumpURL: jumpURL
                )
            }
            return .multiCard(mainTitle: mainTitle, items: subCards)

        case 18: // EN_MSG_TYPE_TIP_MESSAGE
            if let innerRaw = body["content"].text,
               let arr = try? JSONDecoder().decode(BiliJSON.self, from: Data(innerRaw.utf8)),
               let list = arr.items {
                let joined = list.compactMap { $0["text"].text }.joined(separator: "\n")
                if !joined.isEmpty { return .tip(joined) }
            }
            if let direct = body["content"].text, !direct.isEmpty {
                return .tip(direct)
            }
            return .unsupported(preview: nil)

        default:
            if let fallback = body["title"].text ?? body["text"].text ?? body["content"].text, !fallback.isEmpty {
                return .text(fallback, emotes: emotes)
            }
            return .unsupported(preview: nil)
        }
    }

    static func previewText(of row: BiliJSON) -> String? {
        switch content(of: row) {
        case .text(let text, _): return text
        case .image: return "[图片]"
        case .videoCard(let card): return "[视频] \(card.title)"
        case .notifyCard(let card): return card.text?.isEmpty == false ? "\(card.title)：\(card.text!)" : card.title
        case .shareCard(let card): return "[\(card.kindLabel)] \(card.title)"
        case .pictureCard: return "[图片通知]"
        case .multiCard(let title, _): return title
        case .tip(let text): return text
        case .unsupported(let preview):
            if let preview, !preview.isEmpty { return preview }
            return row["content"].text == nil ? nil : "[消息]"
        }
    }

    static func extractBVID(from string: String?) -> String? {
        guard let string, !string.isEmpty else { return nil }
        let pattern = #"BV[0-9A-Za-z]{10}"#
        guard let range = string.range(of: pattern, options: .regularExpression) else { return nil }
        return String(string[range])
    }
}

nonisolated enum NotificationKind: String, CaseIterable, Hashable, Sendable {
    case replies, mentions, likes, system

    var title: String {
        switch self {
        case .replies: "回复我的"
        case .mentions: "@我"
        case .likes: "收到的赞"
        case .system: "系统通知"
        }
    }
}

nonisolated struct InboxNotification: Identifiable, Hashable, Sendable {
    let id: Int64
    let kind: NotificationKind
    let title: String
    let summary: String?
    let avatarURL: URL?
    let date: Date?
}

nonisolated struct ConversationCursor: Sendable { fileprivate let timestamp: Int64 }
nonisolated struct MessageCursor: Sendable { fileprivate let sequence: Int64 }
nonisolated struct NotificationCursor: Equatable, Sendable {
    fileprivate let kind: NotificationKind
    fileprivate let id: Int64
    fileprivate let time: Int64?
}

nonisolated protocol InboxAPI: Sendable {
    func unread() async throws -> InboxUnread
    func conversations(after: ConversationCursor?) async throws -> CursorPage<Conversation, ConversationCursor>
    func messages(in id: Conversation.ID, before: MessageCursor?) async throws -> CursorPage<InboxMessage, MessageCursor>
    func sendMessage(to talkerMID: Int, text: String) async throws
    func acknowledge(_ id: Conversation.ID, through sequence: Int64) async throws
    func setPinned(_ pinned: Bool, conversation: Conversation.ID) async throws
    func setMuted(_ muted: Bool, talkerMID: Int) async throws
    func removeConversation(_ id: Conversation.ID) async throws
    func notifications(_ kind: NotificationKind, after: NotificationCursor?) async throws -> CursorPage<InboxNotification, NotificationCursor>
    func followings(mid: Int?, page: Int) async throws -> (items: [ContactUser], hasMore: Bool)
    func fans(mid: Int?, page: Int) async throws -> (items: [ContactUser], hasMore: Bool)
}

extension InboxAPI {
    nonisolated func followings(page: Int) async throws -> (items: [ContactUser], hasMore: Bool) {
        try await followings(mid: nil, page: page)
    }

    nonisolated func fans(page: Int) async throws -> (items: [ContactUser], hasMore: Bool) {
        try await fans(mid: nil, page: page)
    }
}

nonisolated struct InboxService: InboxAPI {
    let api: SignedInAPI
    private static let web = ["build": "0", "mobi_app": "web"]
    private static let sessionPath = "/session_svr/v1/session_svr/"
    private static let messageReferer = "https://message.bilibili.com/"

    /// B 站常见官号/系统服务号关键字与已知系统会话 ID（用于收件箱「系统消息」一键筛选）。
    static let officialKeywords = [
        "社区中心", "系统通知", "服务通知", "创作助手", "直播助手",
        "哔哩哔哩", "bilibili", "B站", "客服", "小助手", "活动中心",
    ]
    static let knownOfficialMIDs: Set<Int> = [
        844424930131964, 844424930131965, 844424930131966, 844424930131967,
        37090048, 8047632, 208259, 6823116,
    ]

    func unread() async throws -> InboxUnread {
        let generation = try await api.account.snapshot().generation
        async let direct = api.request(Self.sessionPath + "single_unread", host: .messages,
                                       query: Self.web.merging(["unread_type": "0"]) { _, new in new },
                                       expectedGeneration: generation,
                                       referer: Self.messageReferer)
        async let feed = api.request("/x/msgfeed/unread", query: Self.web,
                                     expectedGeneration: generation,
                                     referer: Self.messageReferer)
        let (messages, notifications) = try await (direct, feed)
        let counts = ["follow_unread", "unfollow_unread"].compactMap { messages[$0].int }
        return InboxUnread(privateMessages: counts.isEmpty ? nil : counts.reduce(0, +),
                           replies: notifications["reply"].int, mentions: notifications["at"].int,
                           likes: notifications["like"].int, system: notifications["sys_msg"].int)
    }

    /// 兼容 `/x/im/user_infos`（数组）与 `/account/v1/user/cards`（数组或对象），统一按 mid 建立索引。
    static func indexUserCards(_ json: BiliJSON) -> [Int: BiliJSON] {
        var result: [Int: BiliJSON] = [:]
        if let list = json.items {
            for item in list {
                if let mid = item["mid"].int {
                    result[mid] = item
                }
            }
        } else if let dict = json.object {
            for (key, value) in dict {
                if let mid = value["mid"].int ?? Int(key) {
                    result[mid] = value
                }
            }
        }
        return result
    }

    func conversations(after cursor: ConversationCursor?) async throws -> CursorPage<Conversation, ConversationCursor> {
        let session = try await api.account.snapshot()
        var query = Self.web
        query["session_type"] = "1"
        query["group_fold"] = "1"
        query["unfollow_fold"] = "0"
        query["sort_rule"] = "2"
        query["end_ts"] = cursor.map { String($0.timestamp) }

        let requestQuery = query

        async let sessionsTask = api.request(
            Self.sessionPath + "get_sessions",
            host: .messages,
            query: requestQuery,
            signed: true,
            expectedGeneration: session.generation,
            referer: Self.messageReferer
        )
        async let specialTask = fetchSpecialFollowMIDs(generation: session.generation)

        let data = try await sessionsTask
        let specialMIDs = await specialTask
        let rows = data["session_list"].items ?? []
        let ids = Array(Set(rows.compactMap { $0["talker_id"].int }))

        let userMap: [Int: BiliJSON]
        let mutedMIDs: Set<Int>
        if ids.isEmpty {
            userMap = [:]
            mutedMIDs = []
        } else {
            let uidsStr = ids.map(String.init).joined(separator: ",")
            async let usersTask: [Int: BiliJSON] = fetchUserCards(ids: ids, generation: session.generation)
            async let dndTask: Set<Int> = fetchMutedMIDs(ownMID: session.mid, uidsStr: uidsStr, generation: session.generation)
            userMap = await usersTask
            mutedMIDs = await dndTask
        }

        let items = rows.compactMap { row -> Conversation? in
            guard let mid = row["talker_id"].int else { return nil }
            let card = userMap[mid] ?? .null
            let title = nonEmpty(card["name"].text)
                ?? nonEmpty(card["uname"].text)
                ?? nonEmpty(row["account_info"]["name"].text)
                ?? String(mid)
            let avatarURL = card["face"].mediaURL ?? row["account_info"]["pic_url"].mediaURL
            let lastMessage = InboxMessage.previewText(of: row["last_msg"])
            let sessionType = row["session_type"].int ?? 1
            let topTS = row["top_ts"].integer ?? 0
            let sessionTS = row["session_ts"].integer
            let lastAt: Date? = sessionTS.flatMap { ts in
                let seconds = ts > 10_000_000_000 ? Double(ts) / 1_000_000.0 : Double(ts)
                return seconds > 0 ? Date(timeIntervalSince1970: seconds) : nil
            }
            let maxSeq = row["max_seqno"].integer ?? row["last_msg"]["msg_seqno"].integer ?? 0
            let isMuted = mutedMIDs.contains(mid) || (row["is_dnd"].flag ?? false)
            let isOfficial = Self.isOfficialAccount(
                mid: mid,
                sessionType: sessionType,
                systemMsgType: row["system_msg_type"].int ?? 0,
                title: title,
                officialVerifyType: card["official_verify"]["type"].int ?? card["official"]["type"].int
            )
            return Conversation(
                id: .init(mid: mid, type: sessionType),
                title: title,
                avatarURL: avatarURL,
                lastMessage: lastMessage,
                lastMessageAt: lastAt,
                maxSeqno: maxSeq,
                unread: row["unread_count"].int ?? 0,
                isPinned: topTS > 0,
                isMuted: isMuted,
                isSpecialFollow: specialMIDs.contains(mid),
                isOfficial: isOfficial
            )
        }

        let timestamp = rows.last?["session_ts"].integer
        let next = data["has_more"].flag == true && timestamp != cursor?.timestamp
            ? timestamp.map { ConversationCursor(timestamp: $0) } : nil
        return CursorPage(items: items, next: next)
    }

    private func fetchUserCards(ids: [Int], generation: Int) async -> [Int: BiliJSON] {
        var combined: [Int: BiliJSON] = [:]
        // 分片避免 uids 过长导致接口拒绝（每批最多 40 个）
        let chunkSize = 40
        for start in stride(from: 0, to: ids.count, by: chunkSize) {
            let chunk = Array(ids[start..<min(start + chunkSize, ids.count)])
            let uidsStr = chunk.map(String.init).joined(separator: ",")
            var q = Self.web
            q["uids"] = uidsStr
            // 优先走 PiliPlus 同款 /x/im/user_infos
            if let imData = try? await api.request(
                "/x/im/user_infos",
                host: .messages,
                query: q,
                csrfInQuery: true,
                expectedGeneration: generation,
                referer: Self.messageReferer
            ) {
                let indexed = Self.indexUserCards(imData)
                for (k, v) in indexed { combined[k] = v }
            }
            // 仍缺失的 mid 回退 /account/v1/user/cards
            let missing = chunk.filter { combined[$0] == nil }
            if !missing.isEmpty {
                var fallbackQuery = Self.web
                fallbackQuery["uids"] = missing.map(String.init).joined(separator: ",")
                if let cardData = try? await api.request(
                    "/account/v1/user/cards",
                    host: .messages,
                    query: fallbackQuery,
                    expectedGeneration: generation,
                    referer: Self.messageReferer
                ) {
                    let indexed = Self.indexUserCards(cardData)
                    for (k, v) in indexed { combined[k] = v }
                }
            }
        }
        return combined
    }

    private func nonEmpty(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func isOfficialAccount(
        mid: Int,
        sessionType: Int,
        systemMsgType: Int,
        title: String,
        officialVerifyType: Int?
    ) -> Bool {
        if systemMsgType > 0 || sessionType != 1 { return true }
        if knownOfficialMIDs.contains(mid) { return true }
        if officialVerifyType == 1 { return true } // 机构/官方认证
        return officialKeywords.contains { title.localizedCaseInsensitiveContains($0) }
    }

    private func fetchSpecialFollowMIDs(generation: Int) async -> Set<Int> {
        do {
            let data = try await api.request("/x/relation/tag", query: [
                "tagid": "-10",
                "pn": "1",
                "ps": "50",
            ], expectedGeneration: generation)
            let list = data.items ?? data["list"].items ?? []
            return Set(list.compactMap { $0["mid"].int })
        } catch {
            return []
        }
    }

    private func fetchMutedMIDs(ownMID: Int, uidsStr: String, generation: Int) async -> Set<Int> {
        do {
            var q = Self.web
            q["own_uid"] = String(ownMID)
            q["uids_str"] = uidsStr
            let data = try await api.request(
                "/link_setting/v1/link_setting/get_msg_dnd",
                host: .messages,
                query: q,
                csrfInQuery: true,
                expectedGeneration: generation,
                referer: Self.messageReferer
            )
            let settings = data["uid_settings"].items ?? []
            return Set(settings.compactMap { row -> Int? in
                guard row["setting"].int == 1 else { return nil }
                return row["uid"].int
            })
        } catch {
            return []
        }
    }

    func messages(in id: Conversation.ID, before cursor: MessageCursor?) async throws -> CursorPage<InboxMessage, MessageCursor> {
        let session = try await api.account.snapshot()
        var query = Self.web
        query["talker_id"] = String(id.mid)
        query["session_type"] = String(id.type)
        query["size"] = "20"
        query["sender_device_id"] = "1"
        query["web_location"] = "333.1296"
        if let cursor {
            query["begin_seqno"] = "0"
            query["end_seqno"] = String(cursor.sequence)
        } else {
            query["begin_seqno"] = "0"
        }

        let data: BiliJSON
        do {
            data = try await api.request(
                "/svr_sync/v1/svr_sync/fetch_session_msgs",
                host: .messages,
                query: query,
                signed: true,
                expectedGeneration: session.generation,
                referer: Self.messageReferer
            )
        } catch {
            // 部分风控或 WBI 签名不兼容时回退无 WBI 请求
            data = try await api.request(
                "/svr_sync/v1/svr_sync/fetch_session_msgs",
                host: .messages,
                query: query,
                signed: false,
                expectedGeneration: session.generation,
                referer: Self.messageReferer
            )
        }

        var emotes: [String: URL] = [:]
        for info in data["e_infos"].items ?? [] {
            if let text = info["text"].text,
               let url = info["gif_url"].mediaURL ?? info["url"].mediaURL {
                emotes[text] = url
            }
        }

        let rawRows = data["messages"].items ?? []
        let items = rawRows.compactMap { row -> InboxMessage? in
            if row["msg_type"].int == 5 { return nil } // 撤回控制消息不展示
            guard let sequence = row["msg_seqno"].integer ?? row["seqno"].integer,
                  let sender = row["sender_uid"].int else { return nil }
            let source = row["msg_source"].int ?? 0
            return InboxMessage(
                sequence: sequence,
                senderMID: sender,
                isIncoming: sender != session.mid,
                sentAt: row["timestamp"].epoch,
                content: InboxMessage.content(of: row, emotes: emotes),
                isWithdrawn: row["msg_status"].int == 1,
                isAutoReply: (8...11).contains(source)
            )
        }.sorted { $0.sequence < $1.sequence }

        let minSeq = data["min_seqno"].integer ?? items.first?.sequence
        let hasMore = data["has_more"].flag == true
        let next = hasMore && minSeq != nil && minSeq != cursor?.sequence
            ? minSeq.map { MessageCursor(sequence: $0) } : nil
        return CursorPage(items: items, next: next)
    }

    func sendMessage(to talkerMID: Int, text: String) async throws {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard talkerMID > 0, !trimmed.isEmpty else { throw ServiceError.invalidInput }
        let session = try await api.account.snapshot()
        let devID = UUID().uuidString.uppercased()
        let timestamp = Int(Date().timeIntervalSince1970)
        let contentData = try JSONSerialization.data(withJSONObject: ["content": trimmed])
        let contentJSON = String(decoding: contentData, as: UTF8.self)

        var form = Self.web
        form["msg[sender_uid]"] = String(session.mid)
        form["msg[receiver_id]"] = String(talkerMID)
        form["msg[receiver_type]"] = "1"
        form["msg[msg_type]"] = "1"
        form["msg[msg_status]"] = "0"
        form["msg[dev_id]"] = devID
        form["msg[timestamp]"] = String(timestamp)
        form["msg[new_face_version]"] = "1"
        form["msg[content]"] = contentJSON
        form["from_firework"] = "0"
        form["csrf_token"] = session.cookies.csrf ?? ""

        _ = try await api.request(
            "/web_im/v1/web_im/send_msg",
            host: .messages,
            query: [
                "w_sender_uid": String(session.mid),
                "w_receiver_id": String(talkerMID),
                "w_dev_id": devID,
            ],
            form: form,
            signed: true,
            expectedGeneration: session.generation,
            referer: Self.messageReferer
        )
    }

    func acknowledge(_ id: Conversation.ID, through sequence: Int64) async throws {
        guard id.mid > 0, sequence > 0 else { throw ServiceError.invalidInput }
        var query = Self.web
        query["talker_id"] = String(id.mid)
        query["session_type"] = String(id.type)
        query["ack_seqno"] = String(sequence)
        _ = try await api.request(Self.sessionPath + "update_ack", host: .messages, query: query,
                                  signed: true, csrfInQuery: true, referer: Self.messageReferer)
    }

    func setPinned(_ pinned: Bool, conversation: Conversation.ID) async throws {
        var form = Self.web
        form["talker_id"] = String(conversation.mid)
        form["session_type"] = String(conversation.type)
        form["op_type"] = pinned ? "0" : "1"
        _ = try await api.request(Self.sessionPath + "set_top", host: .messages, form: form, signed: false, referer: Self.messageReferer)
    }

    func setMuted(_ muted: Bool, talkerMID: Int) async throws {
        let session = try await api.account.snapshot()
        var form = Self.web
        form["uid"] = String(session.mid)
        form["setting"] = muted ? "1" : "0"
        form["dnd_uid"] = String(talkerMID)
        _ = try await api.request("/link_setting/v1/link_setting/set_msg_dnd", host: .messages, form: form, referer: Self.messageReferer)
    }

    func removeConversation(_ id: Conversation.ID) async throws {
        var form = Self.web
        form["talker_id"] = String(id.mid)
        form["session_type"] = String(id.type)
        _ = try await api.request(Self.sessionPath + "remove_session", host: .messages, form: form, referer: Self.messageReferer)
    }

    func notifications(_ kind: NotificationKind, after cursor: NotificationCursor?) async throws
        -> CursorPage<InboxNotification, NotificationCursor> {
        guard cursor == nil || cursor?.kind == kind else { throw ServiceError.invalidInput }
        var query = Self.web
        query["web_location"] = "333.40164"
        if kind == .system {
            query["page_size"] = "20"
            query["cursor"] = cursor.map { String($0.id) }
            let data = try await api.request("/x/sys-msg/query_notify_list", host: .system, query: query, referer: Self.messageReferer)
            let rows = data.items ?? []
            let items = rows.compactMap { row -> InboxNotification? in
                guard let id = row["id"].integer else { return nil }
                let content = row["content"].text
                let webText = content.flatMap { try? JSONDecoder().decode(BiliJSON.self, from: Data($0.utf8)) }?["web"].text
                let date = row["time_at"].text.flatMap { value in
                    try? Date.ISO8601FormatStyle().parse(value.replacingOccurrences(of: " ", with: "T") + "+08:00")
                }
                return .init(id: id, kind: kind, title: row["title"].text ?? "", summary: webText ?? content, avatarURL: nil, date: date)
            }
            let next = rows.last?["cursor"].integer.map { NotificationCursor(kind: kind, id: $0, time: nil) }
            return CursorPage(items: items, next: next == cursor ? nil : next)
        }
        let (path, timeKey): (String, String) = switch kind {
        case .replies: ("reply", "reply_time")
        case .mentions: ("at", "at_time")
        case .likes: ("like", "like_time")
        case .system: throw ServiceError.invalidInput
        }
        query["platform"] = "web"
        query["id"] = cursor.map { String($0.id) }
        query[timeKey] = cursor?.time.map(String.init)
        let data = try await api.request("/x/msgfeed/" + path, query: query, referer: Self.messageReferer)
        return Self.feedPage(data, kind: kind, timeKey: timeKey, after: cursor)
    }

    static func feedPage(_ data: BiliJSON, kind: NotificationKind, timeKey: String, after cursor: NotificationCursor?)
        -> CursorPage<InboxNotification, NotificationCursor> {
        let container = kind == .likes ? data["total"] : data
        let older = container["items"].items ?? []
        let latest = kind == .likes && cursor == nil ? (data["latest"]["items"].items ?? []) : []
        var seen: Set<Int64> = []
        let items = (latest + older).compactMap { row -> InboxNotification? in
            guard let id = row["id"].integer, seen.insert(id).inserted else { return nil }
            let detail = row["item"]
            let user = row["users"].items?.first ?? row["user"]
            let time = row[timeKey].epoch ?? row["latest_time"].epoch
            return .init(
                id: id,
                kind: kind,
                title: user["nickname"].text ?? detail["title"].text ?? "",
                summary: detail["source_content"].text ?? detail["content"].text ?? detail["title"].text,
                avatarURL: user["avatar"].mediaURL,
                date: time
            )
        }
        let token = container["cursor"]
        let next = token["is_end"].flag != true && !older.isEmpty
            ? token["id"].integer.map { NotificationCursor(kind: kind, id: $0, time: token["time"].integer) } : nil
        return CursorPage(items: items, next: next == cursor ? nil : next)
    }

    // MARK: - 通讯录（关注 / 粉丝，支持本人或指定 UP 主）

    func followings(mid: Int?, page: Int) async throws -> (items: [ContactUser], hasMore: Bool) {
        let targetMID: Int
        let data: BiliJSON
        if let mid, mid > 0 {
            targetMID = mid
            data = try await api.optionalRequest("/x/relation/followings", query: [
                "vmid": String(targetMID),
                "pn": String(max(1, page)),
                "ps": "20",
                "order": "desc",
            ])
        } else {
            let session = try await api.account.snapshot()
            data = try await api.request("/x/relation/followings", query: [
                "vmid": String(session.mid),
                "pn": String(max(1, page)),
                "ps": "20",
                "order": "desc",
            ], expectedGeneration: session.generation)
        }
        return Self.parseContactPage(data, page: page)
    }

    func fans(mid: Int?, page: Int) async throws -> (items: [ContactUser], hasMore: Bool) {
        let targetMID: Int
        let data: BiliJSON
        if let mid, mid > 0 {
            targetMID = mid
            data = try await api.optionalRequest("/x/relation/fans", query: [
                "vmid": String(targetMID),
                "pn": String(max(1, page)),
                "ps": "20",
                "order": "desc",
            ])
        } else {
            let session = try await api.account.snapshot()
            data = try await api.request("/x/relation/fans", query: [
                "vmid": String(session.mid),
                "pn": String(max(1, page)),
                "ps": "20",
                "order": "desc",
            ], expectedGeneration: session.generation)
        }
        return Self.parseContactPage(data, page: page)
    }

    private static func parseContactPage(_ data: BiliJSON, page: Int) -> (items: [ContactUser], hasMore: Bool) {
        let rows = data["list"].items ?? []
        let items = rows.compactMap { row -> ContactUser? in
            guard let mid = row["mid"].int else { return nil }
            return ContactUser(
                mid: mid,
                name: row["uname"].text ?? String(mid),
                sign: row["sign"].text ?? "",
                avatarURL: row["face"].mediaURL,
                isSpecialFollow: row["special"].int == 1
            )
        }
        let total = data["total"].int ?? 0
        let hasMore = !rows.isEmpty && (total > 0 ? page * 20 < total : rows.count == 20)
        return (items, hasMore)
    }
}
