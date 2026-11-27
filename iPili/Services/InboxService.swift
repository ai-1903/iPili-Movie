import Foundation

nonisolated struct InboxUnread: Sendable {
    let privateMessages: Int?
    let replies: Int?
    let mentions: Int?
    let likes: Int?
    let system: Int?
}

nonisolated struct Conversation: Identifiable, Sendable {
    struct ID: Hashable, Sendable { let mid: Int; let type: Int }
    let id: ID
    let title: String
    let avatarURL: URL?
    let lastMessage: String?
    let unread: Int
}

nonisolated struct InboxMessage: Identifiable, Sendable {
    enum Content: Sendable { case text(String), image(URL), unsupported }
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

nonisolated enum NotificationKind: String, CaseIterable, Sendable {
    case replies, mentions, likes, system
}
nonisolated struct InboxNotification: Identifiable, Sendable {
    let id: Int64
    let kind: NotificationKind
    let title: String
    let summary: String?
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
    func notifications(_ kind: NotificationKind, after: NotificationCursor?) async throws
        -> CursorPage<InboxNotification, NotificationCursor>
}

nonisolated struct InboxService: InboxAPI {
    let api: SignedInAPI
    private static let web = ["build": "0", "mobi_app": "web"]
    private static let sessionPath = "/session_svr/v1/session_svr/"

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
        let generation = try await api.account.snapshot().generation
        var query = Self.web
        query["session_type"] = "1"
        query["group_fold"] = "1"
        query["unfollow_fold"] = "0"
        query["sort_rule"] = "2"
        query["end_ts"] = cursor.map { String($0.timestamp) }
        let data = try await api.request(Self.sessionPath + "get_sessions", host: .messages, query: query,
                                         signed: true, expectedGeneration: generation)
        let rows = data["session_list"].items ?? []
        let ids = rows.compactMap { $0["talker_id"].int }
        let cards: BiliJSON
        if ids.isEmpty {
            cards = .null
        } else {
            var query = Self.web
            query["uids"] = ids.map(String.init).joined(separator: ",")
            do {
                cards = try await api.request("/account/v1/user/cards", host: .messages, query: query,
                                              expectedGeneration: generation)
            } catch is CancellationError { throw CancellationError() }
            catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
            catch { cards = .null }
        }
        let items = rows.compactMap { row -> Conversation? in
            guard let mid = row["talker_id"].int else { return nil }
            let card = cards[String(mid)]
            let lastMessage: String?
            if case .text(let text) = InboxMessage.content(of: row["last_msg"]) { lastMessage = text }
            else { lastMessage = nil }
            return Conversation(id: .init(mid: mid, type: row["session_type"].int ?? 1),
                                title: card["name"].text ?? card["uname"].text ?? String(mid),
                                avatarURL: card["face"].mediaURL, lastMessage: lastMessage,
                                unread: row["unread_count"].int ?? 0)
        }
        let timestamp = rows.last?["session_ts"].integer
        let next = data["has_more"].flag == true && timestamp != cursor?.timestamp
            ? timestamp.map { ConversationCursor(timestamp: $0) } : nil
        return CursorPage(items: items, next: next)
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
                return .init(id: id, kind: kind, title: row["title"].text ?? "", summary: webText ?? content, date: date)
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
            return .init(id: id, kind: kind, title: detail["title"].text ?? user["nickname"].text ?? "",
                         summary: detail["source_content"].text ?? detail["content"].text, date: time)
        }
        let token = container["cursor"]
        let next = token["is_end"].flag != true && !older.isEmpty
            ? token["id"].integer.map { NotificationCursor(kind: kind, id: $0, time: token["time"].integer) } : nil
        return CursorPage(items: items, next: next == cursor ? nil : next)
    }
}
