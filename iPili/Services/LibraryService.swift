import Foundation

nonisolated struct VideoKey: Hashable, Codable, Sendable {
    let aid: Int
    let bvid: String

    init(aid: Int, bvid: String) { self.aid = aid; self.bvid = bvid }
    init(_ video: Video) { self.init(aid: video.aid, bvid: video.bvid) }
}

nonisolated struct PlaybackKey: Hashable, Codable, Sendable {
    let video: VideoKey
    let cid: Int
}

nonisolated struct CursorPage<Item: Sendable, Cursor: Sendable>: Sendable {
    let items: [Item]
    let next: Cursor?
}

nonisolated struct HistoryCursor: Equatable, Sendable {
    fileprivate let max: Int
    fileprivate let viewAt: Int
    fileprivate let business: String?
}

nonisolated struct HistoryEntry: Identifiable, Sendable {
    let id: String
    let title: String
    let coverURL: URL?
    let viewedAt: Date?
    let playbackKey: PlaybackKey?
    let resumeSeconds: Int?
    let isComplete: Bool

    init?(_ row: BiliJSON) {
        let history = row["history"]
        guard let oid = history["oid"].int, let business = history["business"].text else { return nil }
        id = "\(business)_\(oid)"
        title = row["title"].text ?? ""
        coverURL = row["cover"].mediaURL ?? row["covers"].items?.first?.mediaURL
        viewedAt = row["view_at"].epoch
        isComplete = row["progress"].int == -1
        resumeSeconds = row["progress"].int.map { max(0, $0) }
        if business == "archive", let bvid = history["bvid"].text, !bvid.isEmpty,
           let cid = history["cid"].int, cid > 0 {
            playbackKey = PlaybackKey(video: VideoKey(aid: oid, bvid: bvid), cid: cid)
        } else {
            playbackKey = nil
        }
    }
}

nonisolated struct PlaybackHistoryEvent: Sendable {
    enum Reason: Sendable { case started, periodic, leaving, changingPart, background, completed }
    let key: PlaybackKey
    let positionSeconds: Int
    let reason: Reason
}

nonisolated protocol HistoryAPI: Sendable {
    func page(after: HistoryCursor?) async throws -> CursorPage<HistoryEntry, HistoryCursor>
    func remove(_ id: HistoryEntry.ID) async throws
    func report(_ event: PlaybackHistoryEvent) async throws
}

nonisolated enum CoinAmount: Int, Sendable { case one = 1, two = 2 }

nonisolated struct FavoriteFolder: Identifiable, Sendable {
    let id: Int
    let title: String
    let containsVideo: Bool
}

nonisolated struct FavoritesCursor: Sendable {
    fileprivate let folderID: Int
    fileprivate let page: Int
}

nonisolated struct FavoriteVideo: Identifiable, Sendable {
    let id: Int
    let title: String
    let coverURL: URL?
    let video: VideoKey?
}

nonisolated protocol InteractionAPI: Sendable {
    func relation(for video: VideoKey) async throws -> VideoRelation
    func setLiked(_ liked: Bool, for video: VideoKey) async throws -> VideoRelation
    func addCoins(_ amount: CoinAmount, alsoLike: Bool, to video: VideoKey) async throws -> VideoRelation
    func folders(for video: VideoKey) async throws -> [FavoriteFolder]
    func favoriteFolders() async throws -> [FavoriteFolder]
    func favorites(in folderID: Int, after: FavoritesCursor?) async throws -> CursorPage<FavoriteVideo, FavoritesCursor>
    func updateFavorites(for video: VideoKey, add: Set<Int>, remove: Set<Int>) async throws -> VideoRelation
}

nonisolated struct WatchLaterCursor: Sendable { fileprivate let page: Int }
nonisolated struct BlockedCursor: Sendable { fileprivate let page: Int }

nonisolated struct WatchLaterEntry: Identifiable, Sendable {
    let id: Int
    let bvid: String?
    let title: String
    let coverURL: URL?
    let progressSeconds: Int?
    let isPlayable: Bool
}

nonisolated struct BlockedUser: Identifiable, Sendable {
    let mid: Int
    let name: String
    let avatarURL: URL?
    var id: Int { mid }
}

nonisolated protocol WatchLaterAPI: Sendable {
    func page(after: WatchLaterCursor?) async throws -> CursorPage<WatchLaterEntry, WatchLaterCursor>
    func setIncluded(_ included: Bool, video: VideoKey) async throws
}

nonisolated protocol BlockingAPI: Sendable {
    func page(after: BlockedCursor?) async throws -> CursorPage<BlockedUser, BlockedCursor>
    func setBlocked(_ blocked: Bool, mid: Int) async throws
    func blockedIDs() async throws -> Set<Int>
}

actor LibraryService: HistoryAPI, InteractionAPI, WatchLaterAPI, BlockingAPI {
    private let api: SignedInAPI
    private var pending: Set<String> = []
    private var blockedSnapshot: (generation: Int, ids: Set<Int>)?
    private var blockRevision = 0

    func filterIDs() async -> Set<Int> {
        guard let generation = try? await api.account.snapshot().generation else { return [] }
        if let snapshot = blockedSnapshot, snapshot.generation == generation { return snapshot.ids }
        return (try? await blockedIDs()) ?? []
    }

    init(api: SignedInAPI) { self.api = api }

    func page(after cursor: HistoryCursor?) async throws -> CursorPage<HistoryEntry, HistoryCursor> {
        var parameters = ["type": "all", "ps": "20", "max": String(cursor?.max ?? 0),
                          "view_at": String(cursor?.viewAt ?? 0)]
        parameters["business"] = cursor?.business
        let data = try await api.request("/x/web-interface/history/cursor", query: parameters)
        let entries = (data["list"].items ?? []).compactMap(HistoryEntry.init)
        let token = data["cursor"]
        let next: HistoryCursor?
        let last = data["list"].items?.last
        if !entries.isEmpty, let max = token["max"].int ?? last?["history"]["oid"].int,
           let time = token["view_at"].int ?? last?["view_at"].int, time > 0 {
            next = HistoryCursor(max: max, viewAt: time, business: token["business"].text)
        } else {
            next = nil
        }
        return CursorPage(items: entries, next: next == cursor ? nil : next)
    }

    func remove(_ id: HistoryEntry.ID) async throws {
        _ = try await api.request("/x/v2/history/delete", form: ["kid": id, "jsonp": "jsonp"])
    }

    func report(_ event: PlaybackHistoryEvent) async throws {
        let generation: Int
        do { generation = try await api.account.snapshot().generation }
        catch ServiceError.loginRequired { return }
        catch ServiceError.sessionExpired { return }
        try await report(event, generation: generation)
    }

    func report(_ event: PlaybackHistoryEvent, generation: Int) async throws {
        guard event.key.video.aid > 0, event.key.cid > 0 else { throw ServiceError.invalidInput }
        if event.reason == .started {
            _ = try await api.request("/x/v2/history/report", form: [
                "aid": String(event.key.video.aid), "type": "3"
            ], expectedGeneration: generation)
        }
        _ = try await api.request("/x/click-interface/web/heartbeat", form: [
            "bvid": event.key.video.bvid, "cid": String(event.key.cid), "type": "3",
            "played_time": String(event.reason == .completed ? -1 : max(0, event.positionSeconds))
        ], expectedGeneration: generation)
    }

    func relation(for video: VideoKey) async throws -> VideoRelation {
        let generation = try await api.account.snapshot().generation
        return try await relation(for: video, generation: generation)
    }

    private func relation(for video: VideoKey, generation: Int) async throws -> VideoRelation {
        let data = try await api.request("/x/web-interface/archive/relation", query: ["bvid": video.bvid],
                                         expectedGeneration: generation)
        return VideoRelation(attention: data["attention"].flag ?? false,
                             favorite: data["favorite"].flag ?? false,
                             like: data["like"].flag ?? false,
                             dislike: data["dislike"].flag ?? false,
                             coin: data["coin"].int ?? 0)
    }

    func setLiked(_ liked: Bool, for video: VideoKey) async throws -> VideoRelation {
        try await mutate(for: video, path: "/x/web-interface/archive/like",
                         fields: ["aid": String(video.aid), "like": liked ? "1" : "2"])
    }

    func addCoins(_ amount: CoinAmount, alsoLike: Bool, to video: VideoKey) async throws -> VideoRelation {
        try await mutate(for: video, path: "/x/web-interface/coin/add",
                         fields: ["aid": String(video.aid), "multiply": String(amount.rawValue),
                                  "select_like": alsoLike ? "1" : "0"])
    }

    func folders(for video: VideoKey) async throws -> [FavoriteFolder] {
        try await favoriteFolders(containing: video)
    }

    func favoriteFolders() async throws -> [FavoriteFolder] {
        try await favoriteFolders(containing: nil)
    }

    private func favoriteFolders(containing video: VideoKey?) async throws -> [FavoriteFolder] {
        let session = try await api.account.snapshot()
        var query = ["up_mid": String(session.mid)]
        if let video {
            query["rid"] = String(video.aid)
            query["type"] = "2"
        }
        let data = try await api.request("/x/v3/fav/folder/created/list-all", query: query,
                                         expectedGeneration: session.generation)
        return (data["list"].items ?? []).compactMap { row in
            guard let id = row["id"].int else { return nil }
            return FavoriteFolder(id: id, title: row["title"].text ?? "", containsVideo: row["fav_state"].flag ?? false)
        }
    }

    func favorites(in folderID: Int, after cursor: FavoritesCursor?) async throws -> CursorPage<FavoriteVideo, FavoritesCursor> {
        guard folderID > 0, cursor == nil || cursor?.folderID == folderID else { throw ServiceError.invalidInput }
        let page = cursor?.page ?? 1
        let data = try await api.request("/x/v3/fav/resource/list", query: [
            "media_id": String(folderID), "pn": String(page), "ps": "20", "order": "mtime",
            "type": "0", "tid": "0", "platform": "web"
        ])
        let rows = data["medias"].items ?? []
        let items = rows.compactMap { row -> FavoriteVideo? in
            guard let id = row["id"].int else { return nil }
            let bvid = row["bvid"].text ?? row["bv_id"].text
            let video = row["type"].int == 2
                ? bvid.flatMap { $0.isEmpty ? nil : VideoKey(aid: id, bvid: $0) } : nil
            return FavoriteVideo(id: id, title: row["title"].text ?? "", coverURL: row["cover"].mediaURL, video: video)
        }
        let next = !rows.isEmpty && data["has_more"].flag == true
            ? FavoritesCursor(folderID: folderID, page: page + 1) : nil
        return CursorPage(items: items, next: next)
    }

    func updateFavorites(for video: VideoKey, add: Set<Int>, remove: Set<Int>) async throws -> VideoRelation {
        guard add.isDisjoint(with: remove), add.union(remove).allSatisfy({ $0 > 0 }) else {
            throw ServiceError.invalidInput
        }
        if add.isEmpty && remove.isEmpty { return try await relation(for: video) }
        return try await mutate(for: video, path: "/x/v3/fav/resource/batch-deal", fields: [
            "resources": "\(video.aid):2",
            "add_media_ids": add.sorted().map(String.init).joined(separator: ","),
            "del_media_ids": remove.sorted().map(String.init).joined(separator: ",")
        ])
    }

    private func mutate(for video: VideoKey, path: String, fields: [String: String]) async throws -> VideoRelation {
        guard video.aid > 0, !video.bvid.isEmpty else { throw ServiceError.invalidInput }
        let generation = try await api.account.snapshot().generation
        let id = "\(generation):\(video.aid)"
        guard pending.insert(id).inserted else { throw ServiceError.unavailable }
        defer { pending.remove(id) }
        _ = try await api.request(path, form: fields, expectedGeneration: generation)
        do { return try await relation(for: video, generation: generation) }
        catch is CancellationError { throw CancellationError() }
        catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
        catch { throw ServiceError.outcomeUnknown }
    }

    func page(after cursor: WatchLaterCursor?) async throws -> CursorPage<WatchLaterEntry, WatchLaterCursor> {
        let page = cursor?.page ?? 1
        let data = try await api.request("/x/v2/history/toview/web", query: [
            "pn": String(page), "ps": "20", "viewed": "0", "key": "", "asc": "false",
            "need_split": "true", "web_location": "333.881"
        ], signed: true)
        let rows = data["list"].items ?? []
        let entries = rows.compactMap { row -> WatchLaterEntry? in
            guard let aid = row["aid"].int else { return nil }
            let bvid = row["bvid"].text
            return WatchLaterEntry(id: aid, bvid: bvid, title: row["title"].text ?? "",
                                   coverURL: row["pic"].mediaURL, progressSeconds: row["progress"].int.map { max(0, $0) },
                                   isPlayable: !(bvid ?? "").isEmpty && (row["state"].int ?? 0) == 0)
        }
        let hasMore = !rows.isEmpty && (data["count"].int.map { page * 20 < $0 } ?? (rows.count == 20))
        return CursorPage(items: entries, next: hasMore ? WatchLaterCursor(page: page + 1) : nil)
    }

    func setIncluded(_ included: Bool, video: VideoKey) async throws {
        guard video.aid > 0 else { throw ServiceError.invalidInput }
        if included {
            _ = try await api.request("/x/v2/history/toview/add", form: ["aid": String(video.aid)])
        } else {
            _ = try await api.request("/x/v2/history/toview/v2/dels", form: ["resources": String(video.aid)])
        }
    }

    func page(after cursor: BlockedCursor?) async throws -> CursorPage<BlockedUser, BlockedCursor> {
        let generation = try await api.account.snapshot().generation
        return try await blockedPage(after: cursor, generation: generation)
    }

    private func blockedPage(after cursor: BlockedCursor?, generation: Int) async throws -> CursorPage<BlockedUser, BlockedCursor> {
        let page = cursor?.page ?? 1
        let data = try await api.request("/x/relation/blacks", query: [
            "pn": String(page), "ps": "50", "re_version": "0", "jsonp": "jsonp"
        ],
                                         expectedGeneration: generation)
        let rows = data["list"].items ?? []
        let entries = rows.compactMap { row -> BlockedUser? in
            guard let mid = row["mid"].int else { return nil }
            return BlockedUser(mid: mid, name: row["uname"].text ?? "", avatarURL: row["face"].mediaURL)
        }
        let hasMore = !rows.isEmpty && (data["total"].int.map { page * 50 < $0 } ?? (rows.count == 50))
        return CursorPage(items: entries, next: hasMore ? BlockedCursor(page: page + 1) : nil)
    }

    func setBlocked(_ blocked: Bool, mid: Int) async throws {
        guard mid > 0 else { throw ServiceError.invalidInput }
        let generation = try await api.account.snapshot().generation
        _ = try await api.request("/x/relation/modify", form: [
            "fid": String(mid), "act": blocked ? "5" : "6", "re_src": "11",
            "gaia_source": "web_main", "spmid": "333.1387"
        ], expectedGeneration: generation)
        blockRevision += 1
        if blockedSnapshot?.generation == generation {
            if blocked { blockedSnapshot?.ids.insert(mid) }
            else { blockedSnapshot?.ids.remove(mid) }
        }
    }

    func blockedIDs() async throws -> Set<Int> {
        let generation = try await api.account.snapshot().generation
        let revision = blockRevision
        var cursor: BlockedCursor?
        var ids = Set<Int>()
        repeat {
            let response = try await blockedPage(after: cursor, generation: generation)
            ids.formUnion(response.items.map(\.mid))
            cursor = response.next
        } while cursor != nil
        if blockRevision != revision { return try await blockedIDs() }
        blockedSnapshot = (generation, ids)
        return ids
    }
}
