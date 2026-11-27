import Foundation

nonisolated struct InboxUnread: Sendable {
    let privateMessages: Int?
    let replies: Int?
    let mentions: Int?
    let likes: Int?
    let system: Int?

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

nonisolated struct InboxMessage: Identifiable, Hashable, Sendable {
    enum Content: Hashable, Sendable { case text(String), image(URL), unsupported }
    let sequence: Int64
    let senderMID: Int
    let isIncoming: Bool
    let sentAt: Date?
    let content: Content
    var id: Int64 { sequence }

    static func content(of row: BiliJSON) -> Content {
        guard let raw = row["content"].text,
              let body = try? JSONDecoder().decode(BiliJSON.self, from: Data(raw.utf8)) else { return .unsupported }
        switch row["msg_type"].int {
        case 1: return body["content"].text.map(Content.text) ?? .unsupported
        case 2: return body["url"].mediaURL.map(Content.image) ?? .unsupported
        default: return .unsupported
        }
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
    func acknowledge(_ id: Conversation.ID, through sequence: Int64) async throws
    func setPinned(_ pinned: Bool, conversation: Conversation.ID) async throws
    func setMuted(_ muted: Bool, talkerMID: Int) async throws
    func removeConversation(_ id: Conversation.ID) async throws
    func notifications(_ kind: NotificationKind, after: NotificationCursor?) async throws -> CursorPage<InboxNotification, NotificationCursor>
    func followings(page: Int) async throws -> (items: [ContactUser], hasMore: Bool)
    func fans(page: Int) async throws -> (items: [ContactUser], hasMore: Bool)
}

nonisolated struct InboxService: InboxAPI {
    let api: SignedInAPI
    private static let web = ["build": "0", "mobi_app": "web"]
    private static let sessionPath = "/session_svr/v1/session_svr/"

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
                                       expectedGeneration: generation)
        async let feed = api.request("/x/msgfeed/unread", query: Self.web, expectedGeneration: generation)
        let (messages, notifications) = try await (direct, feed)
        let counts = ["follow_unread", "unfollow_unread"].compactMap { messages[$0].int }
        return InboxUnread(privateMessages: counts.isEmpty ? nil : counts.reduce(0, +),
                           replies: notifications["reply"].int, mentions: notifications["at"].int,
                           likes: notifications["like"].int, system: notifications["sys_msg"].int)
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
            expectedGeneration: session.generation
        )
        async let specialTask = fetchSpecialFollowMIDs(generation: session.generation)

        let data = try await sessionsTask
        let specialMIDs = await specialTask
        let rows = data["session_list"].items ?? []
        let ids = rows.compactMap { $0["talker_id"].int }

        let cards: BiliJSON
        let mutedMIDs: Set<Int>
        if ids.isEmpty {
            cards = .null
            mutedMIDs = []
        } else {
            let uidsStr = ids.map(String.init).joined(separator: ",")
            async let cardsTask: BiliJSON = {
                var q = Self.web
                q["uids"] = uidsStr
                do {
                    return try await api.request("/account/v1/user/cards", host: .messages, query: q,
                                                 expectedGeneration: session.generation)
                } catch is CancellationError { throw CancellationError() }
                catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
                catch { return .null }
            }()
            async let dndTask: Set<Int> = fetchMutedMIDs(ownMID: session.mid, uidsStr: uidsStr, generation: session.generation)
            cards = try await cardsTask
            mutedMIDs = await dndTask
        }

        let items = rows.compactMap { row -> Conversation? in
            guard let mid = row["talker_id"].int else { return nil }
            let card = cards[String(mid)]
            let title = card["name"].text ?? card["uname"].text ?? row["account_info"]["name"].text ?? String(mid)
            let avatarURL = card["face"].mediaURL ?? row["account_info"]["pic_url"].mediaURL
            let lastMessage: String?
            switch InboxMessage.content(of: row["last_msg"]) {
            case .text(let text): lastMessage = text
            case .image: lastMessage = "[图片]"
            case .unsupported: lastMessage = row["last_msg"]["content"].text == nil ? nil : "[消息]"
            }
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
                expectedGeneration: generation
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
        query["begin_seqno"] = cursor.map { String($0.sequence) }
        let data = try await api.request("/svr_sync/v1/svr_sync/fetch_session_msgs", host: .messages,
                                         query: query, signed: true, expectedGeneration: session.generation)
        let items = (data["messages"].items ?? []).compactMap { row -> InboxMessage? in
            guard let sequence = row["msg_seqno"].integer ?? row["seqno"].integer,
                  let sender = row["sender_uid"].int else { return nil }
            return InboxMessage(sequence: sequence, senderMID: sender, isIncoming: sender != session.mid,
                                sentAt: row["timestamp"].epoch, content: InboxMessage.content(of: row))
        }.sorted { $0.sequence < $1.sequence }
        let sequence = data["min_seqno"].integer ?? items.first?.sequence
        let next = data["has_more"].flag == true && sequence != cursor?.sequence
            ? sequence.map { MessageCursor(sequence: $0) } : nil
        return CursorPage(items: items, next: next)
    }

    func acknowledge(_ id: Conversation.ID, through sequence: Int64) async throws {
        guard id.mid > 0, sequence > 0 else { throw ServiceError.invalidInput }
        var query = Self.web
        query["talker_id"] = String(id.mid)
        query["session_type"] = String(id.type)
        query["ack_seqno"] = String(sequence)
        _ = try await api.request(Self.sessionPath + "update_ack", host: .messages, query: query,
                                  signed: true, csrfInQuery: true)
    }

    func setPinned(_ pinned: Bool, conversation: Conversation.ID) async throws {
        var form = Self.web
        form["talker_id"] = String(conversation.mid)
        form["session_type"] = String(conversation.type)
        form["op_type"] = pinned ? "0" : "1"
        _ = try await api.request(Self.sessionPath + "set_top", host: .messages, form: form, signed: false)
    }

    func setMuted(_ muted: Bool, talkerMID: Int) async throws {
        let session = try await api.account.snapshot()
        var form = Self.web
        form["uid"] = String(session.mid)
        form["setting"] = muted ? "1" : "0"
        form["dnd_uid"] = String(talkerMID)
        _ = try await api.request("/link_setting/v1/link_setting/set_msg_dnd", host: .messages, form: form)
    }

    func removeConversation(_ id: Conversation.ID) async throws {
        var form = Self.web
        form["talker_id"] = String(id.mid)
        form["session_type"] = String(id.type)
        _ = try await api.request(Self.sessionPath + "remove_session", host: .messages, form: form)
    }

    func notifications(_ kind: NotificationKind, after cursor: NotificationCursor?) async throws
        -> CursorPage<InboxNotification, NotificationCursor> {
        guard cursor == nil || cursor?.kind == kind else { throw ServiceError.invalidInput }
        var query = Self.web
        query["web_location"] = "333.40164"
        if kind == .system {
            query["page_size"] = "20"
            query["cursor"] = cursor.map { String($0.id) }
            let data = try await api.request("/x/sys-msg/query_notify_list", host: .system, query: query)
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
        let data = try await api.request("/x/msgfeed/" + path, query: query)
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

    // MARK: - 通讯录（关注 / 粉丝）

    func followings(page: Int) async throws -> (items: [ContactUser], hasMore: Bool) {
        let session = try await api.account.snapshot()
        let data = try await api.request("/x/relation/followings", query: [
            "vmid": String(session.mid),
            "pn": String(max(1, page)),
            "ps": "20",
            "order": "desc",
        ], expectedGeneration: session.generation)
        return Self.parseContactPage(data, page: page)
    }

    func fans(page: Int) async throws -> (items: [ContactUser], hasMore: Bool) {
        let session = try await api.account.snapshot()
        let data = try await api.request("/x/relation/fans", query: [
            "vmid": String(session.mid),
            "pn": String(max(1, page)),
            "ps": "20",
            "order": "desc",
        ], expectedGeneration: session.generation)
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
