import Foundation

nonisolated struct VideoKey: Identifiable, Hashable, Codable, Sendable {
    let aid: Int
    let bvid: String
    var id: String { "\(aid)-\(bvid)" }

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

nonisolated struct HistoryEntry: Identifiable, Hashable, Sendable {
    /// 业务类型：`archive`（稿件）、`pgc`（番剧 / 影视）、`cheese`（课程）、`live`（直播）、`article(-list)`（专栏）。
    let business: String
    let id: String
    /// 删除接口 `kid` 使用的键（`{business}_{kid}`）。
    /// 番剧的顶层 `kid` 是 ssid，而 `history.oid` 是该集 avid，两者并不相等，所以不能拿 `id` 直接删除。
    let deleteKey: String
    let title: String
    /// 分集标题（番剧 / 影视的 `show_title`，稿件的分 P 标题）。
    let episodeTitle: String?
    /// 服务端角标文案（如「国创」「番剧」「直播中」）。
    let badgeLabel: String?
    let coverURL: URL?
    let authorName: String?
    let viewedAt: Date?
    /// 稿件可播目标；番剧 / 影视为 `nil`。
    let playbackKey: PlaybackKey?
    /// 番剧 / 影视的分集 epid；稿件等类型为 `nil`。
    let pgcEpisodeID: Int?
    let resumeSeconds: Int?
    let durationSeconds: Int?
    let isComplete: Bool

    /// 当前条目能否交给播放器打开（稿件走 aid/bvid/cid，番剧 / 影视走 epid）。
    var canOpen: Bool { playbackKey != nil || (pgcEpisodeID ?? 0) > 0 }

    /// 列表角标文案：区分番剧、课程、直播、专栏等非稿件类型。
    var typeLabel: String? {
        switch business {
        case "pgc": return badgeLabel ?? "番剧"
        case "cheese": return "课程"
        case "live": return badgeLabel ?? "直播"
        case "article", "article-list": return badgeLabel ?? "专栏"
        default: return nil
        }
    }

    /// 播放器与路径菜单中展示的名称；番剧补上分集标题，避免同剧多集同名。
    var playbackTitle: String {
        guard business == "pgc", let episodeTitle else { return title }
        return title.isEmpty ? episodeTitle : "\(title) \(episodeTitle)"
    }

    /// 列表副标题：番剧没有 UP 主，退回显示分集名。
    var subtitle: String? {
        if let authorName, !authorName.isEmpty { return authorName }
        return episodeTitle
    }

    init?(_ row: BiliJSON) {
        let history = row["history"]
        guard let oid = history["oid"].int, let business = history["business"].text else { return nil }
        self.business = business
        id = "\(business)_\(oid)"
        if let kid = row["kid"].int, kid > 0 {
            deleteKey = "\(business)_\(kid)"
        } else {
            deleteKey = "\(business)_\(oid)"
        }
        title = row["title"].text ?? ""
        episodeTitle = row["show_title"].text.flatMap { $0.isEmpty ? nil : $0 }
        badgeLabel = row["badge"].text.flatMap { $0.isEmpty ? nil : $0 }
        coverURL = row["cover"].mediaURL ?? row["covers"].items?.first?.mediaURL
        authorName = row["author_name"].text.flatMap { $0.isEmpty ? nil : $0 }
        viewedAt = row["view_at"].epoch
        isComplete = row["progress"].int == -1
        resumeSeconds = row["progress"].int.map { max(0, $0) }
        durationSeconds = row["duration"].int
        if business == "archive", let bvid = history["bvid"].text, !bvid.isEmpty,
           let cid = history["cid"].int, cid > 0 {
            playbackKey = PlaybackKey(video: VideoKey(aid: oid, bvid: bvid), cid: cid)
            pgcEpisodeID = nil
        } else if business == "pgc", let epid = history["epid"].int, epid > 0 {
            playbackKey = nil
            pgcEpisodeID = epid
        } else {
            playbackKey = nil
            pgcEpisodeID = nil
        }
    }
}

nonisolated enum PlaybackHistoryTarget: Hashable, Sendable {
    /// 普通稿件：`type=3`，按 bvid + cid 归档。
    case archive(PlaybackKey)
    /// 番剧 / 影视：`type=4`，需要 epid 与季 id 才能把进度归到正确条目。
    case pgc(episodeID: Int, seasonID: Int?, bvid: String?, cid: Int, subType: Int?)
}

nonisolated struct PlaybackHistoryEvent: Sendable {
    enum Reason: Sendable { case started, periodic, leaving, changingPart, background, completed }
    let target: PlaybackHistoryTarget
    let positionSeconds: Int
    let reason: Reason
}

/// 历史进度上报的请求正文（`/x/v2/history/report` 与 `/x/click-interface/web/heartbeat`）。
/// 抽成纯函数，便于对稿件 / 番剧两种形状做单元测试。
nonisolated enum PlaybackHistoryForm {
    /// 开始播放时补一条历史建档；番剧不需要，心跳本身即可建档。
    static func reportBody(target: PlaybackHistoryTarget) -> [String: String]? {
        guard case .archive(let key) = target, key.video.aid > 0 else { return nil }
        return ["aid": String(key.video.aid), "type": "3"]
    }

    static func heartbeatBody(
        target: PlaybackHistoryTarget, positionSeconds: Int, isCompleted: Bool
    ) -> [String: String]? {
        let playedTime = String(isCompleted ? -1 : max(0, positionSeconds))
        switch target {
        case .archive(let key):
            guard key.video.aid > 0, key.cid > 0 else { return nil }
            return [
                "bvid": key.video.bvid,
                "cid": String(key.cid),
                "type": "3",
                "played_time": playedTime,
            ]
        case .pgc(let episodeID, let seasonID, let bvid, let cid, let subType):
            guard episodeID > 0, cid > 0 else { return nil }
            var body = [
                "cid": String(cid),
                "epid": String(episodeID),
                "type": "4",
                "played_time": playedTime,
            ]
            if let seasonID, seasonID > 0 { body["sid"] = String(seasonID) }
            if let subType, subType > 0 { body["sub_type"] = String(subType) }
            if let bvid, !bvid.isEmpty { body["bvid"] = bvid }
            return body
        }
    }
}

nonisolated protocol HistoryAPI: Sendable {
    func page(after: HistoryCursor?) async throws -> CursorPage<HistoryEntry, HistoryCursor>
    func search(keyword: String, page: Int) async throws -> [HistoryEntry]
    func remove(_ id: HistoryEntry.ID) async throws
    func report(_ event: PlaybackHistoryEvent) async throws
}

nonisolated enum CoinAmount: Int, CaseIterable, Sendable { case one = 1, two = 2 }

nonisolated struct FavoriteFolder: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let intro: String
    let isPrivate: Bool
    let containsVideo: Bool
    let coverURL: URL?
    let mediaCount: Int
    let mtime: Date?
    let ctime: Date?
    let upperMid: Int?
    let upperName: String?
    let upperFaceURL: URL?
    let attr: Int

    /// 参考 PiliPlus `BiliUtils.isDefaultFav(attr)`：`(attr >> 1) & 1 == 0` 表示默认收藏夹（不可删除）。
    var isDefaultFolder: Bool {
        attr >= 0 && ((attr >> 1) & 1) == 0
    }

    init(
        id: Int,
        title: String,
        intro: String = "",
        isPrivate: Bool = false,
        containsVideo: Bool,
        coverURL: URL? = nil,
        mediaCount: Int = 0,
        mtime: Date? = nil,
        ctime: Date? = nil,
        upperMid: Int? = nil,
        upperName: String? = nil,
        upperFaceURL: URL? = nil,
        attr: Int = -1
    ) {
        self.id = id
        self.title = title
        self.intro = intro
        self.isPrivate = isPrivate
        self.containsVideo = containsVideo
        self.coverURL = coverURL
        self.mediaCount = mediaCount
        self.mtime = mtime
        self.ctime = ctime
        self.upperMid = upperMid
        self.upperName = upperName
        self.upperFaceURL = upperFaceURL
        self.attr = attr
    }
}

/// 收藏夹 / 订阅合集详情页顶部头部元数据（由 B 站 `data["info"]` 解析）。
nonisolated struct CollectionHeaderInfo: Hashable, Sendable {
    let title: String
    let coverURL: URL?
    let intro: String
    let upperMid: Int?
    let upperName: String?
    let upperFaceURL: URL?
    let mediaCount: Int
    let viewCount: Int?
    let isPrivate: Bool?
    let kindLabel: String
}

nonisolated struct FavoritesCursor: Sendable {
    fileprivate let folderID: Int
    fileprivate let page: Int
}

nonisolated struct FavoriteVideo: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let coverURL: URL?
    let upperName: String?
    let durationSeconds: Int?
    let video: VideoKey?
}

nonisolated struct SubscriptionCursor: Sendable { fileprivate let page: Int }

nonisolated struct SubscriptionItem: Identifiable, Hashable, Sendable {
    enum Kind: Int, Hashable, Sendable {
        case folder = 11
        case season = 21
        case other = 0

        init(raw: Int?) {
            switch raw {
            case 11: self = .folder
            case 21: self = .season
            default: self = .other
            }
        }

        var label: String {
            switch self {
            case .folder: "收藏夹"
            case .season: "合集"
            case .other: "订阅"
            }
        }
    }

    let id: Int
    let title: String
    let coverURL: URL?
    let upperName: String?
    let mediaCount: Int
    let kind: Kind
    let mtime: Date?
    let ctime: Date?
    let intro: String
    let upperMid: Int?
    let upperFaceURL: URL?
    let viewCount: Int?

    init(
        id: Int,
        title: String,
        coverURL: URL? = nil,
        upperName: String? = nil,
        mediaCount: Int = 0,
        kind: Kind = .other,
        mtime: Date? = nil,
        ctime: Date? = nil,
        intro: String = "",
        upperMid: Int? = nil,
        upperFaceURL: URL? = nil,
        viewCount: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.coverURL = coverURL
        self.upperName = upperName
        self.mediaCount = mediaCount
        self.kind = kind
        self.mtime = mtime
        self.ctime = ctime
        self.intro = intro
        self.upperMid = upperMid
        self.upperFaceURL = upperFaceURL
        self.viewCount = viewCount
    }
}

nonisolated struct RecentCollectionCard: Identifiable, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case favoriteFolder(FavoriteFolder)
        case subscription(SubscriptionItem)
    }

    let id: String
    let title: String
    let subtitle: String
    let coverURL: URL?
    let updatedAt: Date
    let source: Source
}

nonisolated protocol InteractionAPI: Sendable {
    func relation(for video: VideoKey) async throws -> VideoRelation
    func setLiked(_ liked: Bool, for video: VideoKey) async throws -> VideoRelation
    func setDisliked(_ disliked: Bool, for video: VideoKey) async throws -> VideoRelation
    func addCoins(_ amount: CoinAmount, alsoLike: Bool, to video: VideoKey) async throws -> VideoRelation
    func setFollowing(_ following: Bool, mid: Int) async throws
    func followRelations(mids: [Int]) async throws -> [Int: Bool]
    func folders(for video: VideoKey) async throws -> [FavoriteFolder]
    func favoriteFolders() async throws -> [FavoriteFolder]
    func favorites(in folderID: Int, keyword: String, after: FavoritesCursor?) async throws -> CursorPage<FavoriteVideo, FavoritesCursor>
    func favoriteFolderDetail(folderID: Int, keyword: String, after: FavoritesCursor?) async throws -> (info: CollectionHeaderInfo?, page: CursorPage<FavoriteVideo, FavoritesCursor>)
    func updateFavorites(for video: VideoKey, add: Set<Int>, remove: Set<Int>) async throws -> VideoRelation
    func editFavoriteFolder(id: Int, title: String, intro: String, isPrivate: Bool) async throws
    func deleteFavoriteFolder(id: Int) async throws
}

extension InteractionAPI {
    nonisolated func favoriteFolderDetail(
        folderID: Int,
        keyword: String,
        after: FavoritesCursor?
    ) async throws -> (info: CollectionHeaderInfo?, page: CursorPage<FavoriteVideo, FavoritesCursor>) {
        let page = try await favorites(in: folderID, keyword: keyword, after: after)
        return (nil, page)
    }
}

nonisolated protocol SubscriptionAPI: Sendable {
    func subscriptions(after: SubscriptionCursor?) async throws -> CursorPage<SubscriptionItem, SubscriptionCursor>
    func subscriptionVideos(for item: SubscriptionItem, page: Int) async throws -> (items: [FavoriteVideo], hasMore: Bool)
    func subscriptionDetail(for item: SubscriptionItem, page: Int) async throws -> (info: CollectionHeaderInfo?, items: [FavoriteVideo], hasMore: Bool)
    func cancelSubscription(_ item: SubscriptionItem) async throws
    func recentCollections(limit: Int) async throws -> [RecentCollectionCard]
}

extension SubscriptionAPI {
    nonisolated func subscriptionDetail(
        for item: SubscriptionItem,
        page: Int
    ) async throws -> (info: CollectionHeaderInfo?, items: [FavoriteVideo], hasMore: Bool) {
        let result = try await subscriptionVideos(for: item, page: page)
        return (nil, result.items, result.hasMore)
    }
}

nonisolated struct WatchLaterCursor: Sendable { fileprivate let page: Int }
nonisolated struct BlockedCursor: Sendable { fileprivate let page: Int }

nonisolated struct WatchLaterEntry: Identifiable, Hashable, Sendable {
    let id: Int
    let bvid: String?
    let title: String
    let coverURL: URL?
    let authorName: String?
    let durationSeconds: Int?
    let progressSeconds: Int?
    let isPlayable: Bool
}

nonisolated struct BlockedUser: Identifiable, Hashable, Sendable {
    let mid: Int
    let name: String
    let avatarURL: URL?
    var id: Int { mid }
}

nonisolated protocol WatchLaterAPI: Sendable {
    func page(keyword: String, after: WatchLaterCursor?) async throws -> CursorPage<WatchLaterEntry, WatchLaterCursor>
    func setIncluded(_ included: Bool, video: VideoKey) async throws
}

nonisolated protocol BlockingAPI: Sendable {
    func page(after: BlockedCursor?) async throws -> CursorPage<BlockedUser, BlockedCursor>
    func setBlocked(_ blocked: Bool, mid: Int) async throws
    func blockedIDs() async throws -> Set<Int>
}

actor LibraryService: HistoryAPI, InteractionAPI, SubscriptionAPI, WatchLaterAPI, BlockingAPI {
    private let api: SignedInAPI
    private var pending: Set<String> = []
    private var relationCache: [String: VideoRelation] = [:]
    private var blockedSnapshot: (generation: Int, ids: Set<Int>)?
    private var blockRevision = 0

    func filterIDs() async -> Set<Int> {
        guard let generation = try? await api.account.snapshot().generation else { return [] }
        if let snapshot = blockedSnapshot, snapshot.generation == generation { return snapshot.ids }
        return (try? await blockedIDs()) ?? []
    }

    private let spotlight: LibrarySpotlight?

    init(api: SignedInAPI, spotlight: LibrarySpotlight? = nil) {
        self.api = api
        self.spotlight = spotlight
    }

    private func index(_ entries: [LibrarySpotlight.Entry], domain: String,
                       owner: Int, generation: Int, replacing: Bool = false) async {
        await spotlight?.update(entries, domain: domain, owner: owner, generation: generation,
                                account: api.account, replacing: replacing)
    }

    private func indexVideos(_ videos: [FavoriteVideo], domain: String,
                             owner: Int, generation: Int, replacing: Bool = false) async {
        let entries = videos.compactMap { video -> LibrarySpotlight.Entry? in
            guard let key = video.video else { return nil }
            return .init(key: key.bvid, title: video.title, subtitle: video.upperName)
        }
        await index(entries, domain: domain, owner: owner, generation: generation, replacing: replacing)
    }

    #if os(iOS)
    func refreshSpotlightLibrary(generation: Int) async {
        guard spotlight != nil,
              let session = try? await api.account.snapshot(),
              session.generation == generation else { return }

        var laterEntries: [WatchLaterEntry] = []
        var laterCursor: WatchLaterCursor?
        repeat {
            guard (try? await api.account.check(generation)) != nil,
                  let result = try? await page(keyword: "", after: laterCursor) else { break }
            laterEntries.append(contentsOf: result.items)
            laterCursor = result.next
            if laterCursor == nil {
                await index(watchLaterEntries(laterEntries), domain: "later", owner: session.mid,
                            generation: generation, replacing: true)
            }
        } while laterCursor != nil

        if let firstFolders = try? await favoriteFolders() {
            var folders = firstFolders
            if firstFolders.count >= 50,
               let data = try? await api.request("/x/v3/fav/folder/created/list-all", query: [
                   "up_mid": String(session.mid)
               ], expectedGeneration: generation),
               let rows = data["list"].items {
                let fullList = rows.compactMap(Self.parseFavoriteFolder)
                let enriched = Dictionary(firstFolders.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                folders = fullList.map { enriched[$0.id] ?? $0 }
                await index(folders.map { .init(key: String($0.id), title: $0.title) }, domain: "folders",
                            owner: session.mid, generation: generation, replacing: true)
            }
            for folder in folders where !Task.isCancelled {
                var videos: [FavoriteVideo] = []
                var cursor: FavoritesCursor?
                repeat {
                    guard (try? await api.account.check(generation)) != nil,
                          let result = try? await favoriteFolderDetail(folderID: folder.id, after: cursor)
                    else { break }
                    videos.append(contentsOf: result.page.items)
                    cursor = result.page.next
                    if cursor == nil {
                        await indexVideos(videos, domain: "favorites-\(folder.id)", owner: session.mid,
                                          generation: generation, replacing: true)
                    }
                } while cursor != nil
            }
        }

        var collections: [SubscriptionItem] = []
        var subscriptionCursor: SubscriptionCursor?
        repeat {
            guard (try? await api.account.check(generation)) != nil,
                  let result = try? await subscriptions(after: subscriptionCursor) else { break }
            collections.append(contentsOf: result.items)
            subscriptionCursor = result.next
            if subscriptionCursor == nil {
                await index(subscriptionEntries(collections), domain: "collections", owner: session.mid,
                            generation: generation, replacing: true)
            }
        } while subscriptionCursor != nil

        for item in collections where !Task.isCancelled {
            var videos: [FavoriteVideo] = []
            var page = 1
            while (try? await api.account.check(generation)) != nil,
                  let detail = try? await subscriptionDetail(for: item, page: page) {
                videos.append(contentsOf: detail.items)
                if !detail.hasMore {
                    let domain = item.kind == .folder ? "favorites-\(item.id)" : "season-\(item.id)"
                    await indexVideos(videos, domain: domain, owner: session.mid,
                                      generation: generation, replacing: true)
                    break
                }
                page += 1
            }
        }
    }
    #endif

    private func watchLaterEntries(_ entries: [WatchLaterEntry]) -> [LibrarySpotlight.Entry] {
        entries.compactMap { entry in
            guard entry.isPlayable, let bvid = entry.bvid else { return nil }
            return .init(key: bvid, title: entry.title, subtitle: entry.authorName)
        }
    }

    private func subscriptionEntries(_ items: [SubscriptionItem]) -> [LibrarySpotlight.Entry] {
        items.map { .init(key: "\($0.kind.rawValue)-\($0.id)", title: $0.title, subtitle: $0.upperName) }
    }

    // MARK: - 浏览记录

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

    func search(keyword: String, page: Int) async throws -> [HistoryEntry] {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let data = try await api.request("/x/web-interface/history/search", query: [
            "pn": String(max(1, page)),
            "keyword": trimmed,
            "business": "all",
        ])
        return (data["list"].items ?? []).compactMap(HistoryEntry.init)
    }

    /// 删除一条浏览记录；入参为 `HistoryEntry.deleteKey`（`{business}_{kid}`，番剧为 `pgc_{ssid}`）。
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
        guard let heartbeat = PlaybackHistoryForm.heartbeatBody(
            target: event.target,
            positionSeconds: event.positionSeconds,
            isCompleted: event.reason == .completed
        ) else { throw ServiceError.invalidInput }
        if event.reason == .started, let body = PlaybackHistoryForm.reportBody(target: event.target) {
            _ = try await api.request("/x/v2/history/report", form: body, expectedGeneration: generation)
        }
        _ = try await api.request("/x/click-interface/web/heartbeat", form: heartbeat,
                                  expectedGeneration: generation)
    }

    // MARK: - 点赞、点踩、投币、关注、收藏

    func relation(for video: VideoKey) async throws -> VideoRelation {
        let generation = try await api.account.snapshot().generation
        return try await relation(for: video, generation: generation)
    }

    private func relation(for video: VideoKey, generation: Int) async throws -> VideoRelation {
        let data = try await api.request("/x/web-interface/archive/relation", query: ["bvid": video.bvid],
                                         expectedGeneration: generation)
        let rel = VideoRelation(attention: data["attention"].flag ?? false,
                                favorite: data["favorite"].flag ?? false,
                                like: data["like"].flag ?? false,
                                dislike: data["dislike"].flag ?? false,
                                coin: data["coin"].int ?? 0)
        relationCache["\(generation):\(video.aid)"] = rel
        return rel
    }

    /// 确定性视频互动状态迁移（避免写后立即读 `/archive/relation` 命中 B 站读缓存旧值导致状态回弹）。
    nonisolated static func applyLikeTransition(_ liked: Bool, to current: VideoRelation) -> VideoRelation {
        var next = current
        next.like = liked
        if liked { next.dislike = false }
        return next
    }

    nonisolated static func applyDislikeTransition(_ disliked: Bool, to current: VideoRelation) -> VideoRelation {
        var next = current
        next.dislike = disliked
        if disliked { next.like = false }
        return next
    }

    nonisolated static func applyCoinTransition(_ amount: CoinAmount, alsoLike: Bool, to current: VideoRelation) -> VideoRelation {
        var next = current
        next.coin = min(2, next.coin + amount.rawValue)
        if alsoLike {
            next.like = true
            next.dislike = false
        }
        return next
    }

    func setLiked(_ liked: Bool, for video: VideoKey) async throws -> VideoRelation {
        guard video.aid > 0, !video.bvid.isEmpty else { throw ServiceError.invalidInput }
        let generation = try await api.account.snapshot().generation
        let pendingKey = "\(generation):like:\(video.aid)"
        guard pending.insert(pendingKey).inserted else { throw ServiceError.unavailable }
        defer { pending.remove(pendingKey) }

        let cacheKey = "\(generation):\(video.aid)"
        let baseline: VideoRelation
        if let cached = relationCache[cacheKey] {
            baseline = cached
        } else {
            baseline = (try? await relation(for: video, generation: generation)) ?? VideoRelation()
        }

        do {
            _ = try await api.request(
                "/x/web-interface/archive/like",
                form: ["aid": String(video.aid), "like": liked ? "1" : "2"],
                expectedGeneration: generation
            )
        } catch ServiceError.rejected(let code, _) where (liked && code == 65006) || (!liked && code == 65004) {
            // 幂等状态：服务端已处于目标点赞状态
        }

        let updated = Self.applyLikeTransition(liked, to: baseline)
        relationCache[cacheKey] = updated
        return updated
    }

    func setDisliked(_ disliked: Bool, for video: VideoKey) async throws -> VideoRelation {
        guard video.aid > 0, !video.bvid.isEmpty else { throw ServiceError.invalidInput }
        let generation = try await api.account.snapshot().generation
        let pendingKey = "\(generation):dislike:\(video.aid)"
        guard pending.insert(pendingKey).inserted else { throw ServiceError.unavailable }
        defer { pending.remove(pendingKey) }

        let cacheKey = "\(generation):\(video.aid)"
        let baseline: VideoRelation
        if let cached = relationCache[cacheKey] {
            baseline = cached
        } else {
            baseline = (try? await relation(for: video, generation: generation)) ?? VideoRelation()
        }

        do {
            _ = try await api.appPost(
                "/x/v2/view/dislike",
                host: .app,
                fields: ["aid": String(video.aid), "dislike": disliked ? "0" : "1"],
                expectedGeneration: generation
            )
        } catch ServiceError.rejected(let code, _) where (disliked && code == 65006) || (!disliked && code == 65004) {
            // 幂等状态
        }

        let updated = Self.applyDislikeTransition(disliked, to: baseline)
        relationCache[cacheKey] = updated
        return updated
    }

    func addCoins(_ amount: CoinAmount, alsoLike: Bool, to video: VideoKey) async throws -> VideoRelation {
        guard video.aid > 0, !video.bvid.isEmpty else { throw ServiceError.invalidInput }
        let generation = try await api.account.snapshot().generation
        let pendingKey = "\(generation):coin:\(video.aid)"
        guard pending.insert(pendingKey).inserted else { throw ServiceError.unavailable }
        defer { pending.remove(pendingKey) }

        let cacheKey = "\(generation):\(video.aid)"
        let baseline: VideoRelation
        if let cached = relationCache[cacheKey] {
            baseline = cached
        } else {
            baseline = (try? await relation(for: video, generation: generation)) ?? VideoRelation()
        }

        _ = try await api.request(
            "/x/web-interface/coin/add",
            form: [
                "aid": String(video.aid),
                "multiply": String(amount.rawValue),
                "select_like": alsoLike ? "1" : "0",
            ],
            expectedGeneration: generation
        )

        let updated = Self.applyCoinTransition(amount, alsoLike: alsoLike, to: baseline)
        relationCache[cacheKey] = updated
        return updated
    }

    func setFollowing(_ following: Bool, mid: Int) async throws {
        guard mid > 0 else { throw ServiceError.invalidInput }
        _ = try await api.request("/x/relation/modify", form: [
            "fid": String(mid),
            "act": following ? "1" : "2",
            "re_src": "11",
        ])
    }

    /// 批量查询合作视频成员关注态（参照 PiliPlus `Api.relations` `/x/relation/relations`）。
    func followRelations(mids: [Int]) async throws -> [Int: Bool] {
        let valid = Array(Set(mids.filter { $0 > 0 }))
        guard !valid.isEmpty else { return [:] }
        let generation = try await api.account.snapshot().generation
        let data = try await api.request(
            "/x/relation/relations",
            query: ["fids": valid.map(String.init).joined(separator: ",")],
            expectedGeneration: generation
        )
        var result: [Int: Bool] = [:]
        if let dict = data.object {
            for (key, value) in dict {
                let mid = value["mid"].int ?? Int(key) ?? 0
                guard mid > 0 else { continue }
                let attr = value["attribute"].int ?? 0
                // B 站关系属性：1=悄悄关注, 2=已关注, 6=互相关注
                result[mid] = (attr == 1 || attr == 2 || attr == 6)
            }
        }
        return result
    }

    func folders(for video: VideoKey) async throws -> [FavoriteFolder] {
        let session = try await api.account.snapshot()
        let data = try await api.request("/x/v3/fav/folder/created/list-all", query: [
            "up_mid": String(session.mid),
            "rid": String(video.aid),
            "type": "2",
        ], expectedGeneration: session.generation)
        return (data["list"].items ?? []).compactMap(Self.parseFavoriteFolder)
    }

    func favoriteFolders() async throws -> [FavoriteFolder] {
        let session = try await api.account.snapshot()
        let data = try await api.request("/x/v3/fav/folder/created/list", query: [
            "up_mid": String(session.mid),
            "pn": "1",
            "ps": "50",
        ], expectedGeneration: session.generation)
        let rich = (data["list"].items ?? []).compactMap(Self.parseFavoriteFolder)
        if !rich.isEmpty {
            let isComplete = data["has_more"].flag == false || rich.count < 50
            await index(rich.map { .init(key: String($0.id), title: $0.title) },
                        domain: "folders", owner: session.mid, generation: session.generation, replacing: isComplete)
            return rich
        }
        let fallback = try await api.request("/x/v3/fav/folder/created/list-all", query: [
            "up_mid": String(session.mid),
        ], expectedGeneration: session.generation)
        let folders = (fallback["list"].items ?? []).compactMap(Self.parseFavoriteFolder)
        await index(folders.map { .init(key: String($0.id), title: $0.title) },
                    domain: "folders", owner: session.mid, generation: session.generation, replacing: true)
        return folders
    }

    #if os(iOS)
    func spotlightFavoriteFolder(id: Int) async throws -> FavoriteFolder? {
        let session = try await api.account.snapshot()
        let folders = try await favoriteFolders()
        if let folder = folders.first(where: { $0.id == id }) { return folder }
        let data = try await api.request("/x/v3/fav/folder/created/list-all", query: [
            "up_mid": String(session.mid)
        ], expectedGeneration: session.generation)
        return (data["list"].items ?? []).compactMap(Self.parseFavoriteFolder).first { $0.id == id }
    }
    #endif

    private static func parseFavoriteFolder(_ row: BiliJSON) -> FavoriteFolder? {
        guard let id = row["id"].int else { return nil }
        let attr = row["attr"].int ?? -1
        let upper = row["upper"]
        return FavoriteFolder(
            id: id,
            title: row["title"].text ?? "",
            intro: row["intro"].text ?? "",
            isPrivate: attr >= 0 ? ((attr & 1) == 1) : false,
            containsVideo: row["fav_state"].flag ?? false,
            coverURL: row["cover"].mediaURL,
            mediaCount: row["media_count"].int ?? 0,
            mtime: row["mtime"].epoch,
            ctime: row["ctime"].epoch,
            upperMid: upper["mid"].int ?? row["mid"].int,
            upperName: upper["name"].text,
            upperFaceURL: upper["face"].mediaURL,
            attr: attr
        )
    }

    private static func parseCollectionInfo(_ info: BiliJSON, kindLabel: String) -> CollectionHeaderInfo? {
        guard let title = info["title"].text, !title.isEmpty else { return nil }
        let upper = info["upper"]
        let attr = info["attr"].int
        let isPrivate = attr.map { ($0 & 1) == 1 }
        return CollectionHeaderInfo(
            title: title,
            coverURL: info["cover"].mediaURL,
            intro: info["intro"].text ?? "",
            upperMid: upper["mid"].int ?? info["mid"].int,
            upperName: upper["name"].text,
            upperFaceURL: upper["face"].mediaURL,
            mediaCount: info["media_count"].int ?? 0,
            viewCount: info["view_count"].int ?? info["cnt_info"]["play"].int,
            isPrivate: isPrivate,
            kindLabel: kindLabel
        )
    }

    func favorites(in folderID: Int, keyword: String = "", after cursor: FavoritesCursor?) async throws -> CursorPage<FavoriteVideo, FavoritesCursor> {
        try await favoriteFolderDetail(folderID: folderID, keyword: keyword, after: cursor).page
    }

    func favoriteFolderDetail(
        folderID: Int,
        keyword: String = "",
        after cursor: FavoritesCursor?
    ) async throws -> (info: CollectionHeaderInfo?, page: CursorPage<FavoriteVideo, FavoritesCursor>) {
        guard folderID > 0, cursor == nil || cursor?.folderID == folderID else { throw ServiceError.invalidInput }
        let session = try await api.account.snapshot()
        let page = cursor?.page ?? 1
        let data = try await api.request("/x/v3/fav/resource/list", query: [
            "media_id": String(folderID), "pn": String(page), "ps": "20",
            "keyword": keyword, "order": "mtime",
            "type": "0", "tid": "0", "platform": "web"
        ], expectedGeneration: session.generation)
        let info = Self.parseCollectionInfo(data["info"], kindLabel: "收藏夹")
        let rows = data["medias"].items ?? []
        let items = rows.compactMap { row -> FavoriteVideo? in
            guard let id = row["id"].int else { return nil }
            let bvid = row["bvid"].text ?? row["bv_id"].text
            let video = row["type"].int == 2
                ? bvid.flatMap { $0.isEmpty ? nil : VideoKey(aid: id, bvid: $0) } : nil
            return FavoriteVideo(
                id: id,
                title: row["title"].text ?? "",
                coverURL: row["cover"].mediaURL,
                upperName: row["upper"]["name"].text,
                durationSeconds: row["duration"].int,
                video: video
            )
        }
        let next = !rows.isEmpty && data["has_more"].flag == true
            ? FavoritesCursor(folderID: folderID, page: page + 1) : nil
        await indexVideos(items, domain: "favorites-\(folderID)", owner: session.mid,
                          generation: session.generation, replacing: cursor == nil && next == nil && keyword.isEmpty)
        return (info, CursorPage(items: items, next: next))
    }

    func updateFavorites(for video: VideoKey, add: Set<Int>, remove: Set<Int>) async throws -> VideoRelation {
        guard add.isDisjoint(with: remove), add.union(remove).allSatisfy({ $0 > 0 }) else {
            throw ServiceError.invalidInput
        }
        if add.isEmpty && remove.isEmpty { return try await relation(for: video) }
        let session = try await api.account.snapshot()
        let relation = try await mutate(for: video, path: "/x/v3/fav/resource/batch-deal", fields: [
            "resources": "\(video.aid):2",
            "add_media_ids": add.sorted().map(String.init).joined(separator: ","),
            "del_media_ids": remove.sorted().map(String.init).joined(separator: ",")
        ])
        if let spotlight {
            for folder in remove {
                await spotlight.remove(domain: "favorites-\(folder)", key: video.bvid, owner: session.mid,
                                       generation: session.generation, account: api.account)
            }
            for folder in add where (try? await api.account.check(session.generation)) != nil {
                _ = try? await favoriteFolderDetail(folderID: folder, after: nil)
            }
        }
        return relation
    }

    func editFavoriteFolder(id: Int, title: String, intro: String, isPrivate: Bool) async throws {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id > 0, !trimmed.isEmpty else { throw ServiceError.invalidInput }
        _ = try await api.request("/x/v3/fav/folder/edit", form: [
            "media_id": String(id),
            "title": trimmed,
            "intro": intro.trimmingCharacters(in: .whitespacesAndNewlines),
            "privacy": isPrivate ? "1" : "0",
        ])
    }

    func deleteFavoriteFolder(id: Int) async throws {
        guard id > 0 else { throw ServiceError.invalidInput }
        let session = try await api.account.snapshot()
        _ = try await api.request("/x/v3/fav/folder/del", form: [
            "media_ids": String(id),
        ], expectedGeneration: session.generation)
        await spotlight?.remove(domain: "folders", key: String(id), owner: session.mid,
                                generation: session.generation, account: api.account)
        await spotlight?.remove(domain: "favorites-\(id)", owner: session.mid,
                                generation: session.generation, account: api.account)
    }

    // MARK: - 订阅列表 & 最近添加

    func subscriptions(after cursor: SubscriptionCursor?) async throws -> CursorPage<SubscriptionItem, SubscriptionCursor> {
        let session = try await api.account.snapshot()
        let page = cursor?.page ?? 1
        let data = try await api.request("/x/v3/fav/folder/collected/list", query: [
            "up_mid": String(session.mid),
            "pn": String(page),
            "ps": "20",
            "platform": "web",
        ], expectedGeneration: session.generation)
        let rows = data["list"].items ?? []
        let items = rows.compactMap { row -> SubscriptionItem? in
            guard let id = row["id"].int else { return nil }
            let upper = row["upper"]
            return SubscriptionItem(
                id: id,
                title: row["title"].text ?? "",
                coverURL: row["cover"].mediaURL,
                upperName: upper["name"].text,
                mediaCount: row["media_count"].int ?? 0,
                kind: SubscriptionItem.Kind(raw: row["type"].int),
                mtime: row["mtime"].epoch,
                ctime: row["ctime"].epoch,
                intro: row["intro"].text ?? "",
                upperMid: upper["mid"].int ?? row["mid"].int,
                upperFaceURL: upper["face"].mediaURL,
                viewCount: row["view_count"].int ?? row["cnt_info"]["play"].int
            )
        }
        let hasMore = data["has_more"].flag == true && !rows.isEmpty
        await index(subscriptionEntries(items),
                    domain: "collections", owner: session.mid, generation: session.generation,
                    replacing: cursor == nil && !hasMore)
        return CursorPage(items: items, next: hasMore ? SubscriptionCursor(page: page + 1) : nil)
    }

    func subscriptionVideos(for item: SubscriptionItem, page: Int) async throws -> (items: [FavoriteVideo], hasMore: Bool) {
        let detail = try await subscriptionDetail(for: item, page: page)
        return (detail.items, detail.hasMore)
    }

    func subscriptionDetail(
        for item: SubscriptionItem,
        page: Int
    ) async throws -> (info: CollectionHeaderInfo?, items: [FavoriteVideo], hasMore: Bool) {
        if item.kind == .folder {
            let cursor = page > 1 ? FavoritesCursor(folderID: item.id, page: page) : nil
            let result = try await favoriteFolderDetail(folderID: item.id, keyword: "", after: cursor)
            return (result.info, result.page.items, result.page.next != nil)
        }
        let session = try await api.account.snapshot()
        let data = try await api.request("/x/space/fav/season/list", query: [
            "season_id": String(item.id),
            "pn": String(max(1, page)),
            "ps": "20",
        ], expectedGeneration: session.generation)
        let info = Self.parseCollectionInfo(data["info"], kindLabel: item.kind.label)
        let rows = data["medias"].items ?? []
        let videos = rows.compactMap { row -> FavoriteVideo? in
            guard let id = row["id"].int else { return nil }
            let bvid = row["bvid"].text ?? row["bv_id"].text
            let key = bvid.flatMap { $0.isEmpty ? nil : VideoKey(aid: id, bvid: $0) }
            return FavoriteVideo(
                id: id,
                title: row["title"].text ?? "",
                coverURL: row["cover"].mediaURL,
                upperName: row["upper"]["name"].text,
                durationSeconds: row["duration"].int,
                video: key
            )
        }
        let total = data["info"]["media_count"].int ?? 0
        let hasMore = !rows.isEmpty && (total > 0 ? page * 20 < total : rows.count == 20)
        await indexVideos(videos, domain: "season-\(item.id)", owner: session.mid,
                          generation: session.generation, replacing: page == 1 && !hasMore)
        return (info, videos, hasMore)
    }

    func cancelSubscription(_ item: SubscriptionItem) async throws {
        let session = try await api.account.snapshot()
        if item.kind == .folder {
            _ = try await api.request("/x/v3/fav/folder/unfav", form: ["media_id": String(item.id)], expectedGeneration: session.generation)
        } else {
            _ = try await api.request("/x/v3/fav/season/unfav", form: [
                "platform": "web",
                "season_id": String(item.id),
            ], expectedGeneration: session.generation)
        }
        await spotlight?.remove(domain: "collections", key: "\(item.kind.rawValue)-\(item.id)",
                                owner: session.mid, generation: session.generation, account: api.account)
        let domain = item.kind == .folder ? "favorites-\(item.id)" : "season-\(item.id)"
        await spotlight?.remove(domain: domain, owner: session.mid,
                                generation: session.generation, account: api.account)
    }

    func recentCollections(limit: Int = 20) async throws -> [RecentCollectionCard] {
        async let foldersTask = favoriteFolders()
        async let subsTask = subscriptions(after: nil)
        let folders = (try? await foldersTask) ?? []
        let subs = (try? await subsTask)?.items ?? []
        return Self.mergeRecentCollections(folders: folders, subscriptions: subs, limit: limit)
    }

    nonisolated static func mergeRecentCollections(
        folders: [FavoriteFolder],
        subscriptions: [SubscriptionItem],
        limit: Int = 20
    ) -> [RecentCollectionCard] {
        var cards: [RecentCollectionCard] = []
        for folder in folders {
            let timestamp = max(folder.mtime ?? .distantPast, folder.ctime ?? .distantPast)
            cards.append(RecentCollectionCard(
                id: "fav-\(folder.id)",
                title: folder.title,
                subtitle: "收藏夹 · \(folder.mediaCount) 个内容",
                coverURL: folder.coverURL,
                updatedAt: timestamp,
                source: .favoriteFolder(folder)
            ))
        }
        for sub in subscriptions {
            let timestamp = max(sub.mtime ?? .distantPast, sub.ctime ?? .distantPast)
            cards.append(RecentCollectionCard(
                id: "sub-\(sub.kind.rawValue)-\(sub.id)",
                title: sub.title,
                subtitle: "\(sub.kind.label) · \(sub.mediaCount) 个内容",
                coverURL: sub.coverURL,
                updatedAt: timestamp,
                source: .subscription(sub)
            ))
        }
        cards.sort { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id < rhs.id
        }
        return Array(cards.prefix(max(0, limit)))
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

    // MARK: - 稍后再看

    func page(keyword: String = "", after cursor: WatchLaterCursor?) async throws -> CursorPage<WatchLaterEntry, WatchLaterCursor> {
        let page = cursor?.page ?? 1
        let session = try await api.account.snapshot()
        let data = try await api.request("/x/v2/history/toview/web", query: [
            "pn": String(page), "ps": "20", "viewed": "0", "key": keyword, "asc": "false",
            "need_split": "true", "web_location": "333.881"
        ], signed: true, expectedGeneration: session.generation)
        let rows = data["list"].items ?? []
        let entries = rows.compactMap { row -> WatchLaterEntry? in
            guard let aid = row["aid"].int else { return nil }
            let bvid = row["bvid"].text
            return WatchLaterEntry(
                id: aid,
                bvid: bvid,
                title: row["title"].text ?? "",
                coverURL: row["pic"].mediaURL,
                authorName: row["owner"]["name"].text,
                durationSeconds: row["duration"].int,
                progressSeconds: row["progress"].int.map { max(0, $0) },
                isPlayable: !(bvid ?? "").isEmpty && (row["state"].int ?? 0) == 0
            )
        }
        let hasMore = !rows.isEmpty && (data["count"].int.map { page * 20 < $0 } ?? (rows.count == 20))
        await index(watchLaterEntries(entries), domain: "later", owner: session.mid, generation: session.generation,
                    replacing: cursor == nil && !hasMore && keyword.isEmpty)
        return CursorPage(items: entries, next: hasMore ? WatchLaterCursor(page: page + 1) : nil)
    }

    func setIncluded(_ included: Bool, video: VideoKey) async throws {
        guard video.aid > 0 else { throw ServiceError.invalidInput }
        let session = try await api.account.snapshot()
        if included {
            _ = try await api.request("/x/v2/history/toview/add", form: ["aid": String(video.aid)],
                                      expectedGeneration: session.generation)
            if spotlight != nil, (try? await api.account.check(session.generation)) != nil {
                _ = try? await page(keyword: "", after: nil)
            }
        } else {
            _ = try await api.request("/x/v2/history/toview/v2/dels", form: ["resources": String(video.aid)],
                                      expectedGeneration: session.generation)
            await spotlight?.remove(domain: "later", key: video.bvid, owner: session.mid,
                                    generation: session.generation, account: api.account)
        }
    }

    // MARK: - 拉黑

    func page(after cursor: BlockedCursor?) async throws -> CursorPage<BlockedUser, BlockedCursor> {
        let generation = try await api.account.snapshot().generation
        return try await blockedPage(after: cursor, generation: generation)
    }

    private func blockedPage(after cursor: BlockedCursor?, generation: Int) async throws -> CursorPage<BlockedUser, BlockedCursor> {
        let page = cursor?.page ?? 1
        let data = try await api.request("/x/relation/blacks", query: [
            "pn": String(page), "ps": "50", "re_version": "0", "jsonp": "jsonp"
        ], expectedGeneration: generation)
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
