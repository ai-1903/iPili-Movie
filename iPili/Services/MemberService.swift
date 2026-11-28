//
//  MemberService.swift
//  iPili
//
//  用户主页（Member Space）完整数据模型与服务层，严格对齐 PiliPlus `lib/http/member.dart` 与 `models_new/space/`。
//  同时兼容登录态与游客态，并在 App 端 `/x/v2/space` 失败时自动回退至 Web WBI 接口兜底。
//

import Foundation

// MARK: - 空间路由标识

nonisolated struct MemberSpaceRoute: Hashable, Identifiable, Sendable {
    let mid: Int
    var initialName: String? = nil
    var initialFace: String? = nil
    var fromViewAid: String? = nil

    var id: Int { mid }
}

// MARK: - 空间关系状态

/// 对齐 PiliPlus `MemberController.relation`（0 未关注 / 1 悄悄关注 / 2 已关注 / 4,6 已互关 / -10 特别关注 / 128 已拉黑 / -1 被对方拉黑）
nonisolated enum MemberRelationState: Int, Hashable, Sendable {
    case blockedByTarget = -1
    case none = 0
    case whisper = 1
    case following = 2
    case mutual = 6
    case special = -10
    case blocked = 128

    init(rawRelation: Int, isSpecial: Bool = false) {
        if rawRelation == 128 || rawRelation == -1 {
            self = rawRelation == 128 ? .blocked : .blockedByTarget
            return
        }
        if isSpecial && (rawRelation == 2 || rawRelation == 4 || rawRelation == 6) {
            self = .special
            return
        }
        switch rawRelation {
        case 1: self = .whisper
        case 2: self = .following
        case 4, 6: self = .mutual
        case -10: self = .special
        default: self = .none
        }
    }

    var isFollowing: Bool {
        switch self {
        case .whisper, .following, .mutual, .special: true
        case .none, .blocked, .blockedByTarget: false
        }
    }

    var isBlocked: Bool { self == .blocked }

    var primaryLabel: String {
        switch self {
        case .none, .blockedByTarget: "关注"
        case .whisper: "悄悄关注"
        case .following: "已关注"
        case .mutual: "已互关"
        case .special: "特别关注"
        case .blocked: "移除黑名单"
        }
    }

    var shortSymbol: String {
        switch self {
        case .none, .blockedByTarget: "plus"
        case .special: "star.fill"
        case .whisper, .following, .mutual: "checkmark"
        case .blocked: "nosign"
        }
    }
}

nonisolated struct MemberRelationDetail: Hashable, Sendable {
    let attribute: Int
    let special: Bool
    let tagIDs: [Int]
    let mtime: Date?
}

nonisolated struct FollowGroupTag: Identifiable, Hashable, Sendable {
    let tagID: Int
    let name: String
    let count: Int
    var id: Int { tagID }
}

// MARK: - 空间主数据结构

nonisolated struct SpaceBannerImage: Identifiable, Hashable, Sendable {
    let id: String
    let headerURL: URL
    let fullCoverURL: URL
    let title: String?
    let subtitle: String?
}

nonisolated struct SpaceTagItem: Identifiable, Hashable, Sendable {
    let id: String
    let type: String
    let title: String
    let uri: URL?
}

nonisolated struct SpaceLiveInfo: Hashable, Sendable {
    let roomID: Int
    let roomStatus: Int
    let liveStatus: Int
    let title: String?
    let url: URL?

    var isLive: Bool { liveStatus == 1 && roomID > 0 }
    var hasRoom: Bool { roomStatus == 1 && roomID > 0 }
}

nonisolated struct SpaceReservationItem: Identifiable, Hashable, Sendable {
    let sid: Int
    let name: String
    let descText: String?
    var total: Int
    var isFollow: Bool
    let dynamicID: String?
    let lotteryText: String?
    let lotteryURL: URL?

    var id: Int { sid }
}

nonisolated struct SpaceTabSubItem: Identifiable, Hashable, Sendable {
    let id: String
    let param: String
    let title: String
    let seasonID: Int?
    let seriesID: Int?
}

nonisolated struct SpaceTabItem: Identifiable, Hashable, Sendable {
    let param: String
    let title: String
    let subItems: [SpaceTabSubItem]

    var id: String { param }
}

nonisolated struct SpaceArchiveItem: Identifiable, Hashable, Sendable {
    let id: String
    let aid: Int
    let bvid: String
    let cid: Int
    let param: String
    let title: String
    let coverURL: URL?
    let authorName: String
    let authorMID: Int
    let durationSeconds: Int
    let durationText: String?
    let playCount: Int
    let danmakuCount: Int
    let publishTimeText: String?
    let publishDate: Date?
    let badges: [String]
    let isCooperation: Bool
    let isCharging: Bool
    let seasonID: Int?
    let gotoType: String?
    let uri: URL?

    func toVideo(fallbackOwner: Owner) -> Video {
        let owner = authorMID > 0
            ? Owner(mid: authorMID, name: authorName.isEmpty ? fallbackOwner.name : authorName, face: fallbackOwner.face)
            : fallbackOwner
        return Video(
            bvid: bvid,
            aid: aid,
            cid: cid,
            pic: coverURL?.absoluteString,
            title: title,
            pubdate: Int(publishDate?.timeIntervalSince1970 ?? 0),
            desc: "",
            duration: max(0, durationSeconds),
            owner: owner,
            stat: VideoStat(view: playCount, danmaku: danmakuCount, reply: 0, favorite: 0, coin: 0, share: 0, like: 0),
            dimension: Dimension(width: 16, height: 9)
        )
    }

    var videoKey: VideoKey? {
        guard aid > 0, !bvid.isEmpty else { return nil }
        return VideoKey(aid: aid, bvid: bvid)
    }
}

nonisolated struct SpaceAudioItem: Identifiable, Hashable, Sendable {
    let id: Int
    let uid: Int
    let title: String
    let coverURL: URL?
    let bvid: String?
    let aid: Int?
    let cid: Int?
    let createdAt: Date?
    let playCount: Int
    let commentCount: Int
}

nonisolated struct SpaceArticleItem: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let summary: String
    let coverURL: URL?
    let viewCount: Int
    let likeCount: Int
    let replyCount: Int
    let publishDate: Date?
    let jumpURL: URL?
}

nonisolated struct SpaceOpusItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let coverURL: URL?
    let likeText: String?
    let jumpURL: URL?
}

nonisolated struct SpaceSeasonSeriesItem: Identifiable, Hashable, Sendable {
    let id: String
    let rawID: Int
    let isSeason: Bool
    let name: String
    let coverURL: URL?
    let total: Int
    let mtime: Date?
    let description: String
}

nonisolated struct SpaceBangumiItem: Identifiable, Hashable, Sendable {
    let seasonID: Int
    let title: String
    let coverURL: URL?
    let subtitle: String?
    let badge: String?
    let progressText: String?
    var id: Int { seasonID }
}

nonisolated struct SpaceCheeseItem: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let subtitle: String
    let coverURL: URL?
    let statusText: String?
    let linkURL: URL?
}

nonisolated struct SpaceGuardItem: Identifiable, Hashable, Sendable {
    let mid: Int
    let name: String
    let faceURL: URL?
    let guardLevel: Int
    let rank: Int
    var id: Int { mid }

    var levelLabel: String {
        switch guardLevel {
        case 1: "总督"
        case 2: "提督"
        case 3: "舰长"
        default: "大航海"
        }
    }
}

nonisolated struct UpowerRankItem: Identifiable, Hashable, Sendable {
    let mid: Int
    let name: String
    let faceURL: URL?
    let rank: Int
    let dayText: String?
    var id: Int { mid }
}

nonisolated struct SpaceFavSection: Hashable, Sendable {
    let createdCount: Int
    let createdFolders: [FavoriteFolder]
    let collectedCount: Int
    let collectedItems: [SubscriptionItem]
}

nonisolated struct WebArchiveTag: Identifiable, Hashable, Sendable {
    let id: String
    let tid: Int
    let specialType: String?
    let name: String
    let count: Int
}

nonisolated enum WebArchiveOrder: String, CaseIterable, Identifiable, Sendable {
    case pubdate = "pubdate"
    case click = "click"
    case stow = "stow"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .pubdate: "最新发布"
        case .click: "最多播放"
        case .stow: "最多收藏"
        }
    }
}

nonisolated enum AppArchiveOrder: String, CaseIterable, Identifiable, Sendable {
    case pubdate = "pubdate"
    case click = "click"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .pubdate: "最新发布"
        case .click: "最多播放"
        }
    }
}

nonisolated enum MemberContributeKind: String, Hashable, Sendable {
    case video
    case charging
    case season
    case series
    case bangumi
    case comic

    var appPath: String {
        switch self {
        case .video: "/x/v2/space/archive/cursor"
        case .charging: "/x/v2/space/archive/charging"
        case .season: "/x/v2/space/season/videos"
        case .series: "/x/v2/space/series"
        case .bangumi: "/x/v2/space/bangumi"
        case .comic: "/x/v2/space/comic"
        }
    }
}

nonisolated struct SpaceArchivePage: Sendable {
    let items: [SpaceArchiveItem]
    let count: Int?
    let hasNext: Bool
    let hasPrev: Bool
    let nextCursor: Int?
    let episodicText: String?
}

nonisolated struct WebArchivePage: Sendable {
    let items: [SpaceArchiveItem]
    let tags: [WebArchiveTag]
    let totalCount: Int
    let hasMore: Bool
}

nonisolated struct MemberSpaceData: Sendable {
    let mid: Int
    let name: String
    let faceURL: URL?
    let sign: String
    let fansCount: Int
    let attentionCount: Int
    let likeCount: Int
    let level: Int
    let isSeniorMember: Bool
    let isVIP: Bool
    let vipLabel: String?
    let officialVerify: OfficialVerifyKind
    let officialDesc: String?
    let silence: Bool
    let spaceTags: [SpaceTagItem]
    let lightBannerURL: URL?
    let darkBannerURL: URL?
    let collectionBanners: [SpaceBannerImage]
    let relation: MemberRelationState
    let isFollowedByTarget: Bool
    let live: SpaceLiveInfo?
    let guardCount: Int
    let guardCountText: String?
    let guardPreviewAvatars: [URL]
    let chargeCount: Int
    let chargePreviewAvatars: [URL]
    let followedByFollowingNames: [String]
    let followedByFollowingCount: Int
    let reservations: [SpaceReservationItem]
    let tabs: [SpaceTabItem]
    let defaultTabParam: String?
    let hasSeasonOrSeries: Bool

    // 主页精选预览数据
    let archiveCount: Int
    let homeArchives: [SpaceArchiveItem]
    let audioCount: Int
    let homeAudios: [SpaceAudioItem]
    let favouriteCount: Int
    let homeFavourites: [FavoriteFolder]
    let coinArchiveCount: Int
    let homeCoinArchives: [SpaceArchiveItem]
    let likeArchiveCount: Int
    let homeLikeArchives: [SpaceArchiveItem]
    let articleCount: Int
    let homeArticles: [SpaceArticleItem]
    let bangumiCount: Int
    let homeBangumis: [SpaceBangumiItem]

    /// 用户是否存在任何可播放内容（视频 / 音频）。无任何可播放内容时，关注按钮作为主按钮展开，不显示「最新视频」。
    var hasPlayableContent: Bool {
        archiveCount > 0 || !homeArchives.isEmpty || audioCount > 0 || !homeAudios.isEmpty
    }

    /// 优先返回最新可播放视频；若无视频则返回最新音频。
    var latestPlayableVideo: SpaceArchiveItem? {
        homeArchives.first(where: { !$0.bvid.isEmpty })
    }

    var latestPlayableAudio: SpaceAudioItem? {
        homeAudios.first
    }

    var ipLocationText: String? {
        for tag in spaceTags where tag.type == "location" {
            let trimmed = tag.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    var ownerModel: Owner {
        Owner(mid: mid, name: name, face: faceURL?.absoluteString)
    }

    func bannerURLs(isDark: Bool) -> [URL] {
        if !collectionBanners.isEmpty {
            return collectionBanners.map(\.headerURL)
        }
        if isDark, let dark = darkBannerURL {
            return [dark]
        }
        if let light = lightBannerURL {
            return [light]
        }
        if let dark = darkBannerURL {
            return [dark]
        }
        return []
    }

    func fullCoverURLs(isDark: Bool) -> [URL] {
        if !collectionBanners.isEmpty {
            return collectionBanners.map(\.fullCoverURL)
        }
        return bannerURLs(isDark: isDark)
    }

    func nameHighlight(on date: Date = Date(), calendar: Calendar = .current) -> AccountNameHighlight {
        guard isVIP else { return .normal }
        let comps = calendar.dateComponents([.month, .day], from: date)
        if comps.month == 4 && comps.day == 1 {
            return .aprilFoolsGreen
        }
        return .pink
    }
}

// MARK: - 协议定义

nonisolated protocol MemberAPI: Sendable {
    func fetchSpace(mid: Int, fromViewAid: String?) async throws -> MemberSpaceData
    func fetchArchive(
        mid: Int,
        kind: MemberContributeKind,
        aid: String?,
        order: AppArchiveOrder?,
        sortAsc: Bool,
        page: Int?,
        next: Int?,
        seasonID: Int?,
        seriesID: Int?,
        includeCursor: Bool
    ) async throws -> SpaceArchivePage
    func fetchAudio(mid: Int, page: Int) async throws -> (items: [SpaceAudioItem], hasMore: Bool, total: Int)
    func fetchAudioPlayURL(sid: Int) async throws -> URL
    func fetchArticle(mid: Int, page: Int) async throws -> (items: [SpaceArticleItem], hasMore: Bool)
    func fetchOpus(mid: Int, page: Int, offset: String) async throws -> (items: [SpaceOpusItem], nextOffset: String?, hasMore: Bool)
    func fetchSeasonSeries(mid: Int, page: Int) async throws -> (items: [SpaceSeasonSeriesItem], hasMore: Bool, total: Int)
    func fetchWebArchive(
        mid: Int,
        tid: Int,
        specialType: String?,
        keyword: String?,
        order: WebArchiveOrder,
        page: Int
    ) async throws -> WebArchivePage
    func fetchMemberDynamics(mid: Int, offset: String?) async throws -> (items: [DynamicPost], nextOffset: String?, hasMore: Bool)
    func searchMemberDynamics(mid: Int, keyword: String, page: Int, offset: String?) async throws -> (items: [DynamicPost], nextOffset: String?, hasMore: Bool, total: Int?)
    func fetchSpaceFavorites(mid: Int) async throws -> SpaceFavSection
    func fetchCreatedFavorites(mid: Int, page: Int) async throws -> (items: [FavoriteFolder], hasMore: Bool)
    func fetchCollectedFavorites(mid: Int, page: Int) async throws -> (items: [SubscriptionItem], hasMore: Bool)
    func fetchCoinArchives(mid: Int, page: Int) async throws -> (items: [SpaceArchiveItem], hasMore: Bool)
    func fetchLikeArchives(mid: Int, page: Int) async throws -> (items: [SpaceArchiveItem], hasMore: Bool)
    func fetchCheese(mid: Int, page: Int) async throws -> (items: [SpaceCheeseItem], hasMore: Bool)
    func fetchUserRelation(mid: Int) async throws -> MemberRelationDetail
    func removeFan(mid: Int) async throws
    func setSpecialFollow(_ isSpecial: Bool, mid: Int) async throws
    func fetchFollowTags() async throws -> [FollowGroupTag]
    func setFollowTags(mid: Int, tagIDs: Set<Int>) async throws
    func createFollowTag(name: String) async throws -> Int
    func fetchGuardList(ruid: Int, page: Int) async throws -> (items: [SpaceGuardItem], hasMore: Bool)
    func fetchUpowerRank(mid: Int, page: Int) async throws -> [UpowerRankItem]
    func toggleReserve(sid: Int, isCurrentlyFollowed: Bool) async throws
    func reportMember(mid: Int, reasons: [Int], reasonV2: Int?) async throws -> Bool
}

// MARK: - 实现

nonisolated struct MemberService: MemberAPI {
    let api: SignedInAPI

    private static let appStatistics = #"{"appId":1,"platform":3,"version":"8.43.0","abtest":""}"#
    private static let dynFeatures = "itemOpusStyle,opusBigCover,onlyfansVote,endFooterHidden,decorationCard,onlyfansAssetsV2,ugcDelete,onlyfansQaCard,editable,tribeeEdit,avatarAutoTheme"

    // MARK: - 空间主信息（App `/x/v2/space` 优先 + Web 降级兜底）

    func fetchSpace(mid: Int, fromViewAid: String? = nil) async throws -> MemberSpaceData {
        guard mid > 0 else { throw ServiceError.invalidInput }
        var params: [String: String] = [
            "build": "8430300",
            "version": "8.43.0",
            "c_locale": "zh_CN",
            "channel": "master",
            "mobi_app": "android",
            "platform": "android",
            "s_locale": "zh_CN",
            "statistics": Self.appStatistics,
            "vmid": String(mid),
        ]
        if let fromViewAid, !fromViewAid.isEmpty {
            params["from_view_aid"] = fromViewAid
        }

        if let data = try? await api.appGet("/x/v2/space", host: .app, query: params) {
            var parsed = Self.parseSpaceData(data, fallbackMID: mid)
            // 若已登录但账号无 access_key，补充拉取一次 Web `/x/relation` 校准关注与特别关注状态
            let session = try? await api.account.snapshot()
            if let session, session.mid != mid, (session.accessKey ?? "").isEmpty,
               let rel = try? await fetchUserRelation(mid: mid) {
                parsed = Self.overrideRelation(parsed, detail: rel)
            }
            return parsed
        }

        // 降级兜底：使用 Web WBI 接口组合（参考 PiliPlus `memberInfo` + `memberStat` + `memberView`）
        return try await fetchSpaceWebFallback(mid: mid)
    }

    private func fetchSpaceWebFallback(mid: Int) async throws -> MemberSpaceData {
        let spaceReferer = "https://space.bilibili.com/\(mid)"
        var infoQuery = Self.webAntiRiskParams()
        infoQuery["mid"] = String(mid)
        infoQuery["token"] = ""
        infoQuery["platform"] = "web"
        infoQuery["web_location"] = "1550101"
        let frozenInfoQuery = infoQuery

        async let infoTask: BiliJSON? = try? await api.optionalRequest(
            "/x/space/wbi/acc/info",
            query: frozenInfoQuery,
            signed: true,
            referer: spaceReferer
        )
        async let cardTask: BiliJSON? = try? await api.optionalRequest(
            "/x/web-interface/card",
            query: ["mid": String(mid), "photo": "true"],
            referer: spaceReferer
        )
        async let statTask: BiliJSON? = try? await api.optionalRequest(
            "/x/relation/stat",
            query: ["vmid": String(mid)],
            referer: spaceReferer
        )
        async let viewTask: BiliJSON? = try? await api.optionalRequest(
            "/x/space/upstat",
            query: ["mid": String(mid)],
            referer: spaceReferer
        )
        async let relTask: MemberRelationDetail? = try? await fetchUserRelation(mid: mid)
        async let arcTask: WebArchivePage? = try? await fetchWebArchive(
            mid: mid,
            tid: 0,
            specialType: nil,
            keyword: nil,
            order: .pubdate,
            page: 1
        )

        let info = await infoTask
        let cardWrap = await cardTask
        let stat = await statTask
        let view = await viewTask
        let rel = await relTask
        let webArc = await arcTask

        guard info != nil || cardWrap != nil else {
            throw ServiceError.transport
        }

        let cardObj = cardWrap?["card"] ?? .null
        let name = info?["name"].text ?? cardObj["name"].text ?? "UID \(mid)"
        let face = info?["face"].mediaURL ?? cardObj["face"].mediaURL
        let sign = info?["sign"].text ?? cardObj["sign"].text ?? ""
        let fans = stat?["follower"].int ?? cardWrap?["follower"].int ?? 0
        let following = stat?["following"].int ?? cardObj["attention"].int ?? 0
        let likes = view?["likes"].int ?? cardWrap?["like_num"].int ?? 0
        let level = info?["level"].int ?? cardObj["level_info"]["current_level"].int ?? 0
        let vipStatus = info?["vip"]["status"].int ?? cardObj["vip"]["status"].int ?? 0
        let vipLabel = info?["vip"]["label"]["text"].text
        let officialRole = info?["official"]["role"].int ?? cardObj["official_verify"]["type"].int
        let officialType = info?["official"]["type"].int ?? cardObj["official_verify"]["type"].int
        let officialDesc = info?["official"]["title"].text ?? cardObj["official_verify"]["desc"].text
        let banner = info?["top_photo"].mediaURL ?? cardWrap?["space"]["l_img"].mediaURL ?? cardWrap?["space"]["s_img"].mediaURL
        let liveObj = info?["live_room"]
        let live: SpaceLiveInfo? = liveObj?["roomid"].int.map {
            SpaceLiveInfo(
                roomID: $0,
                roomStatus: liveObj?["roomStatus"].int ?? 0,
                liveStatus: liveObj?["liveStatus"].int ?? 0,
                title: liveObj?["title"].text,
                url: liveObj?["url"].mediaURL
            )
        }
        let relationState = rel.map { MemberRelationState(rawRelation: $0.attribute, isSpecial: $0.special) } ?? .none
        let fallbackTabs: [SpaceTabItem] = [
            SpaceTabItem(param: "contribute", title: "投稿", subItems: [
                SpaceTabSubItem(id: "video", param: "video", title: "视频", seasonID: nil, seriesID: nil),
            ]),
            SpaceTabItem(param: "dynamic", title: "动态", subItems: []),
            SpaceTabItem(param: "home", title: "主页", subItems: []),
            SpaceTabItem(param: "season_series", title: "合集列表", subItems: []),
            SpaceTabItem(param: "favorite", title: "收藏", subItems: []),
            SpaceTabItem(param: "bangumi", title: "追番", subItems: []),
        ]

        return MemberSpaceData(
            mid: mid,
            name: name,
            faceURL: face,
            sign: sign,
            fansCount: fans,
            attentionCount: following,
            likeCount: likes,
            level: level,
            isSeniorMember: info?["is_senior_member"].int == 1,
            isVIP: vipStatus == 1,
            vipLabel: vipLabel,
            officialVerify: OfficialVerifyKind(role: officialRole, type: officialType),
            officialDesc: officialDesc,
            silence: info?["silence"].int == 1,
            spaceTags: [],
            lightBannerURL: banner,
            darkBannerURL: nil,
            collectionBanners: [],
            relation: relationState,
            isFollowedByTarget: false,
            live: live,
            guardCount: 0,
            guardCountText: nil,
            guardPreviewAvatars: [],
            chargeCount: 0,
            chargePreviewAvatars: [],
            followedByFollowingNames: [],
            followedByFollowingCount: 0,
            reservations: [],
            tabs: fallbackTabs,
            defaultTabParam: (webArc?.totalCount ?? 0) > 0 ? "contribute" : "dynamic",
            hasSeasonOrSeries: false,
            archiveCount: webArc?.totalCount ?? cardWrap?["archive_count"].int ?? 0,
            homeArchives: webArc?.items ?? [],
            audioCount: 0,
            homeAudios: [],
            favouriteCount: 0,
            homeFavourites: [],
            coinArchiveCount: 0,
            homeCoinArchives: [],
            likeArchiveCount: 0,
            homeLikeArchives: [],
            articleCount: 0,
            homeArticles: [],
            bangumiCount: 0,
            homeBangumis: []
        )
    }

    // MARK: - 空间主数据解析（纯函数，支持单元测试）

    static func parseSpaceData(_ json: BiliJSON, fallbackMID: Int) -> MemberSpaceData {
        let card = json["card"]
        let images = json["images"]
        let mid = card["mid"].int ?? fallbackMID
        let name = card["name"].text ?? "UID \(mid)"
        let faceURL = card["face"].mediaURL
        let sign = card["sign"].text ?? ""
        let fansCount = card["fans"].int ?? 0
        let attentionCount = card["attention"].int ?? 0
        let likeCount = card["likes"]["like_num"].int ?? 0
        let levelInfo = card["level_info"]
        let level = levelInfo["current_level"].int ?? 0
        let isSeniorMember = levelInfo["identity"].int == 2
        let vip = card["vip"]
        let isVIP = (vip["vipStatus"].int ?? vip["status"].int ?? 0) > 0
        let vipLabel = vip["label"]["text"].text
        let officialVerify = OfficialVerifyKind(
            role: card["official_verify"]["role"].int,
            type: card["official_verify"]["type"].int
        )
        let officialDesc = nonEmpty(card["official_verify"]["splice_title"].text)
            ?? nonEmpty(card["official_verify"]["desc"].text)
        let silence = card["silence"].int == 1

        let spaceTags: [SpaceTagItem] = (card["space_tag"].items ?? []).compactMap { row in
            guard let type = row["type"].text,
                  ["location", "real_name"].contains(type),
                  let title = nonEmpty(row["title"].text) else { return nil }
            return SpaceTagItem(
                id: "\(type)-\(title)",
                type: type,
                title: title,
                uri: row["uri"].mediaURL
            )
        }

        let lightBannerURL = images["imgUrl"].mediaURL
        let darkBannerURL = images["night_imgurl"].mediaURL
        // 参考 PiliPlus `lib/models_new/space/space/top.dart`：`item.image.default_image` 与 `cover`
        let collectionBanners: [SpaceBannerImage] = (images["collection_top_simple"]["top"]["result"].items ?? []).enumerated().compactMap { idx, row in
            let header = row["item"]["image"]["default_image"].mediaURL
                ?? row["header"].mediaURL
                ?? row["cover"].mediaURL
                ?? row["img_url"].mediaURL
            let full = row["cover"].mediaURL
                ?? row["item"]["image"]["default_image"].mediaURL
                ?? row["img_url"].mediaURL
                ?? header
            guard let header, let full else { return nil }
            let titleObj = row["title"]
            return SpaceBannerImage(
                id: "col-\(idx)-\(header.absoluteString)",
                headerURL: header,
                fullCoverURL: full,
                title: titleObj["title"].text,
                subtitle: titleObj["sub_title"].text
            )
        }

        // 关系状态解析（对齐 PiliPlus `MemberController.customHandleResponse` 第 97-110 行）
        let rawTopRelation = json["relation"].int
        let guestRelation = json["guest_relation"].int
        let cardRel = card["relation"]
        let relSpecial = json["rel_special"].int == 1
        let relation: MemberRelationState = {
            if rawTopRelation == -1 { return .blocked }
            if rawTopRelation == -999 && guestRelation == -1 { return .blockedByTarget }
            if cardRel["is_follow"].int == 1 {
                return MemberRelationState(rawRelation: cardRel["status"].int ?? 2, isSpecial: relSpecial)
            }
            return MemberRelationState(rawRelation: rawTopRelation ?? 0, isSpecial: relSpecial)
        }()
        let isFollowedByTarget = cardRel["is_followed"].int == 1

        // 直播信息
        let liveObj = json["live"]
        let live: SpaceLiveInfo? = liveObj["roomid"].int.flatMap { rid in
            rid > 0 ? SpaceLiveInfo(
                roomID: rid,
                roomStatus: liveObj["roomStatus"].int ?? 0,
                liveStatus: liveObj["liveStatus"].int ?? 0,
                title: liveObj["title"].text,
                url: liveObj["url"].mediaURL
            ) : nil
        }

        // 大航海与充电（对齐 PiliPlus `guard.dart` & `elec.dart`）
        let guardObj = json["guard"]
        let guardDesc = guardObj["desc"].text ?? ""
        let parsedGuardCount: Int = {
            if let direct = guardObj["count"].int { return direct }
            if let range = guardDesc.range(of: #"^\d+"#, options: .regularExpression),
               let val = Int(guardDesc[range]) {
                return val
            }
            return (guardObj["item"].items ?? []).count
        }()
        let guardAvatars = (guardObj["item"].items ?? []).compactMap { $0["face"].mediaURL }

        let elecObj = json["elec"]
        let chargeCount = elecObj["total"].int ?? 0
        let chargeAvatars = (elecObj["list"].items ?? []).compactMap { $0["avatar"].mediaURL ?? $0["face"].mediaURL }

        // 共同关注
        let followedUpperItems = card["followings_followed_upper"]["items"].items ?? []
        let followedNames = followedUpperItems.compactMap { $0["name"].text }

        // 预约活动
        let reservations: [SpaceReservationItem] = (json["reservation_card_list"].items ?? []).compactMap { row in
            guard let sid = row["sid"].int, let rName = row["name"].text else { return nil }
            return SpaceReservationItem(
                sid: sid,
                name: rName,
                descText: row["desc_text_1"].text,
                total: row["total"].int ?? 0,
                isFollow: row["is_follow"].int == 1 || row["is_follow"].flag == true,
                dynamicID: row["dynamic_id"].text,
                lotteryText: row["lottery_prize_info"]["text"].text,
                lotteryURL: row["lottery_prize_info"]["jump_url"].mediaURL
            )
        }

        // 主页精选模块
        let fallbackOwner = Owner(mid: mid, name: name, face: faceURL?.absoluteString)
        let archiveObj = json["archive"]
        let archiveCount = archiveObj["count"].int ?? 0
        let homeArchives = (archiveObj["item"].items ?? []).compactMap { parseSpaceArchiveItem($0, fallbackOwner: fallbackOwner) }

        let audiosObj = json["audios"]
        let audioCount = audiosObj["count"].int ?? 0
        let homeAudios = (audiosObj["item"].items ?? []).compactMap(parseSpaceAudioItem)

        let favObj = json["favourite2"]
        let favouriteCount = favObj["count"].int ?? 0
        let homeFavourites = (favObj["item"].items ?? []).compactMap(parseSpaceFavFolder)

        let coinObj = json["coin_archive"]
        let coinArchiveCount = coinObj["count"].int ?? 0
        let homeCoinArchives = (coinObj["item"].items ?? []).compactMap { parseSpaceArchiveItem($0, fallbackOwner: fallbackOwner) }

        let likeObj = json["like_archive"]
        let likeArchiveCount = likeObj["count"].int ?? 0
        let homeLikeArchives = (likeObj["item"].items ?? []).compactMap { parseSpaceArchiveItem($0, fallbackOwner: fallbackOwner) }

        let articleObj = json["article"]
        let articleCount = articleObj["count"].int ?? 0
        let homeArticles = (articleObj["item"].items ?? []).compactMap(parseSpaceArticleItem)

        let seasonObj = json["season"]
        let bangumiCount = seasonObj["count"].int ?? 0
        let homeBangumis = (seasonObj["item"].items ?? []).compactMap(parseSpaceBangumiItem)

        let hasSeasonOrSeries = (json["ugc_season"]["count"].int ?? 0) > 0
            || !(json["series"]["item"].items ?? []).isEmpty

        let hasHomeItems = !homeArchives.isEmpty || !homeFavourites.isEmpty || !homeCoinArchives.isEmpty
            || !homeLikeArchives.isEmpty || !homeArticles.isEmpty || !homeAudios.isEmpty || !homeBangumis.isEmpty

        // 分区 Tab 解析（对齐 PiliPlus `tab2` + `MemberTabType`）
        let allowedParams: Set<String> = ["home", "dynamic", "contribute", "favorite", "bangumi", "cheese"]
        var tabs: [SpaceTabItem] = (json["tab2"].items ?? []).compactMap { row in
            guard let param = row["param"].text, allowedParams.contains(param) else { return nil }
            if param == "home" && !hasHomeItems { return nil }
            let title = nonEmpty(row["title"].text) ?? Self.defaultTabTitle(for: param)
            var subs: [SpaceTabSubItem] = (row["items"].items ?? []).enumerated().compactMap { idx, sub in
                guard let sp = sub["param"].text else { return nil }
                let sid = sub["season_id"].int
                let serid = sub["series_id"].int
                let subID = "\(sp)-\(sid ?? 0)-\(serid ?? 0)-\(idx)"
                return SpaceTabSubItem(
                    id: subID,
                    param: sp,
                    title: nonEmpty(sub["title"].text) ?? sp,
                    seasonID: sid,
                    seriesID: serid
                )
            }
            if param == "contribute" && hasSeasonOrSeries && !subs.contains(where: { $0.param == "ugcSeason" }) {
                subs.append(SpaceTabSubItem(id: "ugcSeason", param: "ugcSeason", title: "全部合集/列表", seasonID: nil, seriesID: nil))
            }
            return SpaceTabItem(param: param, title: title, subItems: subs)
        }
        // 若有合集列表，在顶层分区菜单中也提供「合集列表」直达项（契合 Sketch `投稿/动态/主页/合集列表`）
        if hasSeasonOrSeries && !tabs.contains(where: { $0.param == "season_series" }) {
            tabs.append(SpaceTabItem(param: "season_series", title: "合集列表", subItems: []))
        }
        if tabs.isEmpty {
            tabs = [
                SpaceTabItem(param: "dynamic", title: "动态", subItems: []),
                SpaceTabItem(param: "contribute", title: "投稿", subItems: [
                    SpaceTabSubItem(id: "video", param: "video", title: "视频", seasonID: nil, seriesID: nil),
                ]),
            ]
        }

        var defaultTab = json["default_tab"].text
        if defaultTab == "video" { defaultTab = "contribute" }

        return MemberSpaceData(
            mid: mid,
            name: name,
            faceURL: faceURL,
            sign: sign,
            fansCount: fansCount,
            attentionCount: attentionCount,
            likeCount: likeCount,
            level: level,
            isSeniorMember: isSeniorMember,
            isVIP: isVIP,
            vipLabel: vipLabel,
            officialVerify: officialVerify,
            officialDesc: officialDesc,
            silence: silence,
            spaceTags: spaceTags,
            lightBannerURL: lightBannerURL,
            darkBannerURL: darkBannerURL,
            collectionBanners: collectionBanners,
            relation: relation,
            isFollowedByTarget: isFollowedByTarget,
            live: live,
            guardCount: parsedGuardCount,
            guardCountText: parsedGuardCount > 0 ? String(parsedGuardCount) : nil,
            guardPreviewAvatars: guardAvatars,
            chargeCount: chargeCount,
            chargePreviewAvatars: chargeAvatars,
            followedByFollowingNames: followedNames,
            followedByFollowingCount: followedUpperItems.count,
            reservations: reservations,
            tabs: tabs,
            defaultTabParam: defaultTab,
            hasSeasonOrSeries: hasSeasonOrSeries,
            archiveCount: archiveCount,
            homeArchives: homeArchives,
            audioCount: audioCount,
            homeAudios: homeAudios,
            favouriteCount: favouriteCount,
            homeFavourites: homeFavourites,
            coinArchiveCount: coinArchiveCount,
            homeCoinArchives: homeCoinArchives,
            likeArchiveCount: likeArchiveCount,
            homeLikeArchives: homeLikeArchives,
            articleCount: articleCount,
            homeArticles: homeArticles,
            bangumiCount: bangumiCount,
            homeBangumis: homeBangumis
        )
    }

    private static func overrideRelation(_ base: MemberSpaceData, detail: MemberRelationDetail) -> MemberSpaceData {
        MemberSpaceData(
            mid: base.mid, name: base.name, faceURL: base.faceURL, sign: base.sign,
            fansCount: base.fansCount, attentionCount: base.attentionCount, likeCount: base.likeCount,
            level: base.level, isSeniorMember: base.isSeniorMember, isVIP: base.isVIP, vipLabel: base.vipLabel,
            officialVerify: base.officialVerify, officialDesc: base.officialDesc, silence: base.silence,
            spaceTags: base.spaceTags, lightBannerURL: base.lightBannerURL, darkBannerURL: base.darkBannerURL,
            collectionBanners: base.collectionBanners,
            relation: MemberRelationState(rawRelation: detail.attribute, isSpecial: detail.special),
            isFollowedByTarget: base.isFollowedByTarget, live: base.live,
            guardCount: base.guardCount, guardCountText: base.guardCountText, guardPreviewAvatars: base.guardPreviewAvatars,
            chargeCount: base.chargeCount, chargePreviewAvatars: base.chargePreviewAvatars,
            followedByFollowingNames: base.followedByFollowingNames, followedByFollowingCount: base.followedByFollowingCount,
            reservations: base.reservations, tabs: base.tabs, defaultTabParam: base.defaultTabParam,
            hasSeasonOrSeries: base.hasSeasonOrSeries,
            archiveCount: base.archiveCount, homeArchives: base.homeArchives,
            audioCount: base.audioCount, homeAudios: base.homeAudios,
            favouriteCount: base.favouriteCount, homeFavourites: base.homeFavourites,
            coinArchiveCount: base.coinArchiveCount, homeCoinArchives: base.homeCoinArchives,
            likeArchiveCount: base.likeArchiveCount, homeLikeArchives: base.homeLikeArchives,
            articleCount: base.articleCount, homeArticles: base.homeArticles,
            bangumiCount: base.bangumiCount, homeBangumis: base.homeBangumis
        )
    }

    // MARK: - 投稿游标流（视频 / 充电 / 合集 / 系列 / 追番 / 漫画）

    func fetchArchive(
        mid: Int,
        kind: MemberContributeKind,
        aid: String? = nil,
        order: AppArchiveOrder? = nil,
        sortAsc: Bool = false,
        page: Int? = nil,
        next: Int? = nil,
        seasonID: Int? = nil,
        seriesID: Int? = nil,
        includeCursor: Bool = false
    ) async throws -> SpaceArchivePage {
        var params: [String: String] = [
            "build": "8430300",
            "version": "8.43.0",
            "c_locale": "zh_CN",
            "channel": "master",
            "mobi_app": "android",
            "platform": "android",
            "s_locale": "zh_CN",
            "ps": "20",
            "qn": kind == .video ? "80" : "32",
            "statistics": Self.appStatistics,
            "vmid": String(mid),
        ]
        if let aid, !aid.isEmpty { params["aid"] = aid }
        if let order { params["order"] = order.rawValue }
        if kind != .video {
            params["sort"] = sortAsc ? "asc" : "desc"
        } else if sortAsc {
            params["sort"] = "asc"
        }
        if let page { params["pn"] = String(max(1, page)) }
        if let next { params["next"] = String(next) }
        if let seasonID { params["season_id"] = String(seasonID) }
        if let seriesID { params["series_id"] = String(seriesID) }
        if includeCursor { params["include_cursor"] = "true" }

        let data = try await api.appGet(kind.appPath, host: .app, query: params)
        let fallbackOwner = Owner(mid: mid, name: "", face: nil)
        let rows = data["item"].items ?? []
        let items = rows.compactMap { Self.parseSpaceArchiveItem($0, fallbackOwner: fallbackOwner) }
        let nextToken = data["next"].int
        let hasNext: Bool = {
            if kind == .video { return data["has_next"].flag ?? !rows.isEmpty }
            if kind == .season { return false }
            if let nextToken { return nextToken != 0 && !rows.isEmpty }
            return rows.count >= 20
        }()
        return SpaceArchivePage(
            items: items,
            count: data["count"].int,
            hasNext: hasNext,
            hasPrev: data["has_prev"].flag ?? false,
            nextCursor: nextToken,
            episodicText: data["episodic_button"]["text"].text
        )
    }

    // MARK: - 音频投稿 & 音频直链

    func fetchAudio(mid: Int, page: Int) async throws -> (items: [SpaceAudioItem], hasMore: Bool, total: Int) {
        let data = try await api.optionalRequest("/audio/music-service/web/song/upper", query: [
            "pn": String(max(1, page)),
            "ps": "20",
            "order": "1",
            "uid": String(mid),
            "web_location": "333.1387",
        ])
        let rows = data["data"].items ?? []
        let items = rows.compactMap(Self.parseSpaceAudioItem)
        let total = data["totalSize"].int ?? items.count
        let curPage = data["curPage"].int ?? page
        let pageCount = data["pageCount"].int ?? 1
        return (items, curPage < pageCount && !items.isEmpty, total)
    }

    func fetchAudioPlayURL(sid: Int) async throws -> URL {
        let data = try await api.optionalRequest("/audio/music-service-c/web/url", query: [
            "sid": String(sid),
            "privilege": "2",
            "quality": "2",
        ])
        if let first = data["cdns"].items?.first?.mediaURL {
            return first
        }
        throw ServiceError.unavailable
    }

    // MARK: - 专栏 & 图文（Opus）

    func fetchArticle(mid: Int, page: Int) async throws -> (items: [SpaceArticleItem], hasMore: Bool) {
        let data = try await api.appGet("/x/v2/space/article", host: .app, query: [
            "build": "8430300",
            "channel": "master",
            "version": "8.43.0",
            "c_locale": "zh_CN",
            "mobi_app": "android",
            "platform": "android",
            "pn": String(max(1, page)),
            "ps": "10",
            "s_locale": "zh_CN",
            "statistics": Self.appStatistics,
            "vmid": String(mid),
        ])
        let rows = data["item"].items ?? []
        let items = rows.compactMap(Self.parseSpaceArticleItem)
        let count = data["count"].int ?? 0
        return (items, !rows.isEmpty && (count > 0 ? page * 10 < count : rows.count >= 10))
    }

    func fetchOpus(mid: Int, page: Int, offset: String = "") async throws -> (items: [SpaceOpusItem], nextOffset: String?, hasMore: Bool) {
        let data = try await api.optionalRequest(
            "/x/polymer/web-dynamic/v1/opus/feed/space",
            query: [
                "host_mid": String(mid),
                "page": String(max(1, page)),
                "offset": offset,
                "type": "all",
                "web_location": "333.1387",
            ],
            signed: true,
            referer: "https://space.bilibili.com/\(mid)"
        )
        let rows = data["items"].items ?? []
        let items = rows.compactMap { row -> SpaceOpusItem? in
            guard let oid = row["opus_id"].text ?? row["opus_id"].integer.map(String.init), !oid.isEmpty else { return nil }
            let jump = row["jump_url"].mediaURL ?? URL(string: "https://www.bilibili.com/opus/\(oid)")
            return SpaceOpusItem(
                id: oid,
                title: Self.nonEmpty(row["content"].text) ?? "图文动态",
                coverURL: row["cover"]["url"].mediaURL,
                likeText: row["stat"]["like"].text,
                jumpURL: jump
            )
        }
        let hasMore = data["has_more"].flag ?? false
        let nextOffset = Self.nonEmpty(data["offset"].text)
        return (items, hasMore ? nextOffset : nil, hasMore)
    }

    // MARK: - 合集与系列列表

    func fetchSeasonSeries(mid: Int, page: Int) async throws -> (items: [SpaceSeasonSeriesItem], hasMore: Bool, total: Int) {
        let data = try await api.optionalRequest("/x/polymer/web-space/seasons_series_list", query: [
            "mid": String(mid),
            "page_num": String(max(1, page)),
            "page_size": "10",
        ], referer: "https://space.bilibili.com/\(mid)")
        let lists = data["items_lists"]
        var items: [SpaceSeasonSeriesItem] = []
        for row in lists["seasons_list"].items ?? [] {
            let meta = row["meta"]
            if let sid = meta["season_id"].int {
                items.append(SpaceSeasonSeriesItem(
                    id: "season-\(sid)",
                    rawID: sid,
                    isSeason: true,
                    name: meta["name"].text ?? "视频合集",
                    coverURL: meta["cover"].mediaURL,
                    total: meta["total"].int ?? 0,
                    mtime: meta["ptime"].epoch,
                    description: meta["description"].text ?? ""
                ))
            }
        }
        for row in lists["series_list"].items ?? [] {
            let meta = row["meta"]
            if let serID = meta["series_id"].int {
                items.append(SpaceSeasonSeriesItem(
                    id: "series-\(serID)",
                    rawID: serID,
                    isSeason: false,
                    name: meta["name"].text ?? "视频列表",
                    coverURL: meta["cover"].mediaURL ?? row["archives"].items?.first?["pic"].mediaURL,
                    total: meta["total"].int ?? 0,
                    mtime: meta["mtime"].epoch,
                    description: meta["description"].text ?? ""
                ))
            }
        }
        let total = lists["page"]["total"].int ?? items.count
        let hasMore = !items.isEmpty && page * 10 < total
        return (items, hasMore, total)
    }

    // MARK: - 网页投稿 & 空间视频搜索（WBI）

    func fetchWebArchive(
        mid: Int,
        tid: Int = 0,
        specialType: String? = nil,
        keyword: String? = nil,
        order: WebArchiveOrder = .pubdate,
        page: Int = 1
    ) async throws -> WebArchivePage {
        var query = Self.webAntiRiskParams()
        query["mid"] = String(mid)
        query["ps"] = "30"
        query["tid"] = String(tid)
        query["pn"] = String(max(1, page))
        query["order"] = order.rawValue
        query["platform"] = "web"
        query["web_location"] = "333.1387"
        query["order_avoided"] = "true"
        if let keyword, !keyword.isEmpty { query["keyword"] = keyword }
        if let specialType, !specialType.isEmpty { query["special_type"] = specialType }

        let data = try await api.optionalRequest(
            "/x/space/wbi/arc/search",
            query: query,
            signed: true,
            referer: "https://space.bilibili.com/\(mid)"
        )

        let list = data["list"]
        let fallbackOwner = Owner(mid: mid, name: "", face: nil)
        let vlist = list["vlist"].items ?? []
        let items = vlist.compactMap { row -> SpaceArchiveItem? in
            guard let bvid = row["bvid"].text, !bvid.isEmpty else { return nil }
            let aid = row["aid"].int ?? 0
            let lengthStr = row["length"].text
            return SpaceArchiveItem(
                id: "web-\(bvid)",
                aid: aid,
                bvid: bvid,
                cid: 0,
                param: String(aid),
                title: row["title"].text ?? "",
                coverURL: row["pic"].mediaURL,
                authorName: row["author"].text ?? fallbackOwner.name,
                authorMID: row["mid"].int ?? mid,
                durationSeconds: Self.parseLengthSeconds(lengthStr),
                durationText: lengthStr,
                playCount: row["play"].int ?? 0,
                danmakuCount: row["video_review"].int ?? 0,
                publishTimeText: nil,
                publishDate: row["created"].epoch,
                badges: row["is_charging_arc"].flag == true ? ["充电专属"] : [],
                isCooperation: row["is_union_video"].int == 1,
                isCharging: row["is_charging_arc"].flag == true,
                seasonID: nil,
                gotoType: "av",
                uri: nil
            )
        }

        var tags: [WebArchiveTag] = []
        let totalCount = data["page"]["count"].int ?? items.count
        if let tlist = list["tlist"].object, !tlist.isEmpty {
            tags.append(WebArchiveTag(id: "tid-0", tid: 0, specialType: nil, name: "全部", count: totalCount))
            let sorted = tlist.values.compactMap { row -> WebArchiveTag? in
                guard let t = row["tid"].int, let n = row["name"].text else { return nil }
                return WebArchiveTag(id: "tid-\(t)", tid: t, specialType: nil, name: n, count: row["count"].int ?? 0)
            }.sorted { $0.count > $1.count }
            tags.append(contentsOf: sorted)
        }

        let hasMore = !vlist.isEmpty && page * 30 < totalCount
        return WebArchivePage(items: items, tags: tags, totalCount: totalCount, hasMore: hasMore)
    }

    // MARK: - TA 的动态 & 空间动态搜索

    func fetchMemberDynamics(mid: Int, offset: String? = nil) async throws -> (items: [DynamicPost], nextOffset: String?, hasMore: Bool) {
        var query = Self.webAntiRiskParams()
        query["offset"] = offset ?? ""
        query["host_mid"] = String(mid)
        query["timezone_offset"] = "-480"
        query["features"] = Self.dynFeatures
        query["platform"] = "web"
        query["web_location"] = "333.1387"
        query["x-bili-device-req-json"] = #"{"platform":"web","device":"pc","spmid":"333.1387"}"#

        let data = try await api.optionalRequest(
            "/x/polymer/web-dynamic/v1/feed/space",
            query: query,
            signed: true,
            referer: "https://space.bilibili.com/\(mid)/dynamic"
        )
        let rows = data["items"].items ?? []
        var seen = Set<String>()
        let posts = rows.compactMap(DynamicPost.init).filter { seen.insert($0.id).inserted }
        let hasMore = data["has_more"].flag ?? false
        let next = Self.nonEmpty(data["offset"].text)
        let validNext = (hasMore && next != offset) ? next : nil
        return (posts, validNext, validNext != nil)
    }

    func searchMemberDynamics(mid: Int, keyword: String, page: Int, offset: String? = nil) async throws -> (items: [DynamicPost], nextOffset: String?, hasMore: Bool, total: Int?) {
        var query: [String: String] = [
            "host_mid": String(mid),
            "page": String(max(1, page)),
            "keyword": keyword,
            "features": Self.dynFeatures,
            "web_location": "333.1387",
        ]
        if let offset, !offset.isEmpty { query["offset"] = offset }

        let data = try await api.optionalRequest(
            "/x/polymer/web-dynamic/v1/feed/space/search",
            query: query,
            referer: "https://space.bilibili.com/\(mid)/dynamic"
        )
        let rows = data["items"].items ?? []
        var seen = Set<String>()
        let posts = rows.compactMap(DynamicPost.init).filter { seen.insert($0.id).inserted }
        let hasMore = data["has_more"].flag ?? false
        let next = Self.nonEmpty(data["offset"].text)
        return (posts, hasMore ? next : nil, hasMore && !posts.isEmpty, data["total"].int)
    }

    // MARK: - TA 的收藏 / 投币 / 点赞 / 课堂

    func fetchSpaceFavorites(mid: Int) async throws -> SpaceFavSection {
        let data = try await api.optionalRequest("/x/v3/fav/folder/space", query: [
            "up_mid": String(mid),
            "platform": "web",
        ])
        let list = data.items ?? []
        var createdCount = 0
        var created: [FavoriteFolder] = []
        var collectedCount = 0
        var collected: [SubscriptionItem] = []

        for section in list {
            let id = section["id"].int ?? 0
            let resp = section["mediaListResponse"]
            let count = resp["count"].int ?? 0
            let rows = resp["list"].items ?? []
            if id == 1 {
                createdCount = count
                created = rows.compactMap(Self.parseSpaceFavFolder)
            } else if id == 2 {
                collectedCount = count
                collected = rows.compactMap(Self.parseSpaceSubItem)
            }
        }
        return SpaceFavSection(
            createdCount: createdCount,
            createdFolders: created,
            collectedCount: collectedCount,
            collectedItems: collected
        )
    }

    func fetchCreatedFavorites(mid: Int, page: Int) async throws -> (items: [FavoriteFolder], hasMore: Bool) {
        let data = try await api.optionalRequest("/x/v3/fav/folder/created/list", query: [
            "up_mid": String(mid),
            "pn": String(max(1, page)),
            "ps": "20",
        ])
        let items = (data["list"].items ?? []).compactMap(Self.parseSpaceFavFolder)
        return (items, data["has_more"].flag == true && !items.isEmpty)
    }

    func fetchCollectedFavorites(mid: Int, page: Int) async throws -> (items: [SubscriptionItem], hasMore: Bool) {
        let data = try await api.optionalRequest("/x/v3/fav/folder/collected/list", query: [
            "up_mid": String(mid),
            "pn": String(max(1, page)),
            "ps": "20",
            "platform": "web",
        ])
        let items = (data["list"].items ?? []).compactMap(Self.parseSpaceSubItem)
        return (items, data["has_more"].flag == true && !items.isEmpty)
    }

    func fetchCoinArchives(mid: Int, page: Int) async throws -> (items: [SpaceArchiveItem], hasMore: Bool) {
        let data = try await api.appGet("/x/v2/space/coinarc", host: .app, query: [
            "pn": String(max(1, page)),
            "ps": "20",
            "vmid": String(mid),
        ])
        let rows = data["item"].items ?? []
        let items = rows.compactMap { Self.parseSpaceArchiveItem($0, fallbackOwner: Owner(mid: mid, name: "", face: nil)) }
        let count = data["count"].int ?? 0
        return (items, !rows.isEmpty && (count > 0 ? page * 20 < count : rows.count >= 20))
    }

    func fetchLikeArchives(mid: Int, page: Int) async throws -> (items: [SpaceArchiveItem], hasMore: Bool) {
        let data = try await api.appGet("/x/v2/space/likearc", host: .app, query: [
            "pn": String(max(1, page)),
            "ps": "20",
            "vmid": String(mid),
        ])
        let rows = data["item"].items ?? []
        let items = rows.compactMap { Self.parseSpaceArchiveItem($0, fallbackOwner: Owner(mid: mid, name: "", face: nil)) }
        let count = data["count"].int ?? 0
        return (items, !rows.isEmpty && (count > 0 ? page * 20 < count : rows.count >= 20))
    }

    func fetchCheese(mid: Int, page: Int) async throws -> (items: [SpaceCheeseItem], hasMore: Bool) {
        let data = try await api.optionalRequest("/pugv/app/web/season/page", query: [
            "pn": String(max(1, page)),
            "ps": "30",
            "mid": String(mid),
            "web_location": "333.1387",
        ])
        let rows = data["items"].items ?? []
        let items = rows.compactMap { row -> SpaceCheeseItem? in
            guard let id = row["season_id"].int else { return nil }
            return SpaceCheeseItem(
                id: id,
                title: row["title"].text ?? "课程",
                subtitle: row["subtitle"].text ?? "",
                coverURL: row["cover"].mediaURL,
                statusText: row["status_label"].text ?? row["ep_count_show"].text,
                linkURL: row["link"].mediaURL ?? URL(string: "https://www.bilibili.com/cheese/play/ss\(id)")
            )
        }
        return (items, data["page"]["next"].flag == true && !items.isEmpty)
    }

    // MARK: - 关系、关注时间、特别关注、关注分组

    func fetchUserRelation(mid: Int) async throws -> MemberRelationDetail {
        let data = try await api.request("/x/relation", query: ["fid": String(mid)])
        let attr = data["attribute"].int ?? 0
        let special = data["special"].int == 1
        let tags = (data["tag"].items ?? []).compactMap(\.int)
        let mtime = data["mtime"].integer.flatMap { $0 > 0 ? Date(timeIntervalSince1970: Double($0)) : nil }
        return MemberRelationDetail(attribute: attr, special: special, tagIDs: tags, mtime: mtime)
    }

    func removeFan(mid: Int) async throws {
        guard mid > 0 else { throw ServiceError.invalidInput }
        _ = try await api.request("/x/relation/modify", form: [
            "fid": String(mid),
            "act": "7",
            "re_src": "11",
        ])
    }

    func setSpecialFollow(_ isSpecial: Bool, mid: Int) async throws {
        guard mid > 0 else { throw ServiceError.invalidInput }
        let path = isSpecial ? "/x/relation/tag/special/add" : "/x/relation/tag/special/del"
        _ = try await api.request(path, form: ["fid": String(mid)])
    }

    func fetchFollowTags() async throws -> [FollowGroupTag] {
        let data = try await api.request("/x/relation/tags")
        let rows = data.items ?? []
        return rows.compactMap { row -> FollowGroupTag? in
            guard let id = row["tagid"].int, let name = row["name"].text else { return nil }
            return FollowGroupTag(tagID: id, name: name, count: row["count"].int ?? 0)
        }
    }

    func setFollowTags(mid: Int, tagIDs: Set<Int>) async throws {
        let joined = tagIDs.isEmpty ? "0" : tagIDs.sorted().map(String.init).joined(separator: ",")
        _ = try await api.request(
            "/x/relation/tags/addUsers",
            query: ["x-bili-device-req-json": #"{"platform":"web","device":"pc","spmid":"333.1387"}"#],
            form: [
                "fids": String(mid),
                "tagids": joined,
            ]
        )
    }

    func createFollowTag(name: String) async throws -> Int {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ServiceError.invalidInput }
        let data = try await api.request(
            "/x/relation/tag/create",
            query: ["x-bili-device-req-json": #"{"platform":"web","device":"pc","spmid":"333.1387"}"#],
            form: ["tag": trimmed]
        )
        guard let tagID = data["tagid"].int else { throw ServiceError.invalidResponse }
        return tagID
    }

    // MARK: - 大航海舰队 / 充电榜 / 预约 / 举报

    func fetchGuardList(ruid: Int, page: Int) async throws -> (items: [SpaceGuardItem], hasMore: Bool) {
        let data = try await api.optionalRequest(
            "/xlive/app-ucenter/v1/guard/MainGuardCardAll",
            host: .live,
            query: [
                "page": String(max(1, page)),
                "page_size": "20",
                "ruid": String(ruid),
            ]
        )
        let rows = data["guard_top_list"].items ?? data["list"].items ?? []
        let items = rows.enumerated().compactMap { idx, row -> SpaceGuardItem? in
            let uinfo = row["uinfo"]
            let uid = row["uid"].int ?? uinfo["uid"].int ?? 0
            guard uid > 0 else { return nil }
            let base = uinfo["base"]
            let name = base["name"].text ?? row["username"].text ?? "UID \(uid)"
            let face = base["face"].mediaURL ?? row["face"].mediaURL
            let level = row["guard_level"].int ?? uinfo["guard"]["level"].int ?? 3
            return SpaceGuardItem(
                mid: uid,
                name: name,
                faceURL: face,
                guardLevel: level,
                rank: row["rank"].int ?? ((page - 1) * 20 + idx + 1)
            )
        }
        return (items, data["has_more"].int == 1 && !items.isEmpty)
    }

    func fetchUpowerRank(mid: Int, page: Int) async throws -> [UpowerRankItem] {
        var query: [String: String] = [
            "up_mid": String(mid),
            "pn": String(max(1, page)),
            "ps": "100",
            "mobi_app": "web",
            "web_location": "333.1196",
        ]
        if let csrf = (try? await api.account.snapshot())?.cookies.csrf {
            query["csrf"] = csrf
        }
        let data = try await api.optionalRequest("/x/upower/up/member/rank/v2", query: query)
        let rows = data["rank_info"].items ?? []
        return rows.enumerated().compactMap { idx, row in
            guard let uid = row["mid"].int else { return nil }
            return UpowerRankItem(
                mid: uid,
                name: row["nickname"].text ?? row["uname"].text ?? "UID \(uid)",
                faceURL: row["avatar"].mediaURL ?? row["face"].mediaURL,
                rank: row["rank"].int ?? (idx + 1),
                dayText: row["day"].int.map { "充电 \($0) 天" }
            )
        }
    }

    func toggleReserve(sid: Int, isCurrentlyFollowed: Bool) async throws {
        let path = isCurrentlyFollowed ? "/x/space/reserve/cancel" : "/x/space/reserve"
        _ = try await api.request(path, form: ["sid": String(sid)])
    }

    func reportMember(mid: Int, reasons: [Int], reasonV2: Int?) async throws -> Bool {
        guard mid > 0, !reasons.isEmpty else { throw ServiceError.invalidInput }
        var form: [String: String] = [
            "mid": String(mid),
            "reason": reasons.sorted().map(String.init).joined(separator: ","),
        ]
        if let reasonV2 {
            form["reason_v2"] = String(reasonV2)
        }
        return try await api.postStatus(
            "/ajax/report/add",
            host: .space,
            form: form,
            referer: "https://space.bilibili.com/\(mid)"
        )
    }

    // MARK: - 内部解析辅助

    private static func parseSpaceArchiveItem(_ row: BiliJSON, fallbackOwner: Owner) -> SpaceArchiveItem? {
        let param = row["param"].text ?? row["aid"].integer.map(String.init) ?? ""
        let bvid = row["bvid"].text ?? ""
        let aid = row["aid"].int ?? Int(param) ?? 0
        guard !bvid.isEmpty || aid > 0 || !param.isEmpty else { return nil }
        let title = row["title"].text ?? ""
        let badges = (row["badges"].items ?? []).compactMap { nonEmpty($0["text"].text) }
        let lengthText = row["length"].text
        let duration = row["duration"].int ?? parseLengthSeconds(lengthText)
        let cid = row["first_cid"].int ?? row["cid"].int ?? 0
        let authorName = nonEmpty(row["author"].text) ?? fallbackOwner.name
        let ctime = row["ctime"].epoch ?? row["pubdate"].epoch
        let uniqueID = !bvid.isEmpty ? bvid : (!param.isEmpty ? param : "\(aid)-\(title.hashValue)")

        return SpaceArchiveItem(
            id: uniqueID,
            aid: aid,
            bvid: bvid,
            cid: cid,
            param: param,
            title: title,
            coverURL: row["cover"].mediaURL ?? row["pic"].mediaURL,
            authorName: authorName,
            authorMID: row["mid"].int ?? fallbackOwner.mid,
            durationSeconds: max(0, duration),
            durationText: lengthText,
            playCount: row["play"].int ?? row["view"].int ?? 0,
            danmakuCount: row["danmaku"].int ?? row["video_review"].int ?? 0,
            publishTimeText: nonEmpty(row["publish_time_text"].text),
            publishDate: ctime,
            badges: badges,
            isCooperation: row["is_cooperation"].flag == true,
            isCharging: badges.contains(where: { $0.contains("充电") }),
            seasonID: row["season"]["season_id"].int,
            gotoType: row["goto"].text,
            uri: row["uri"].mediaURL
        )
    }

    private static func parseSpaceAudioItem(_ row: BiliJSON) -> SpaceAudioItem? {
        guard let id = row["id"].int else { return nil }
        let ctimeRaw = row["ctime"].integer
        let createdAt: Date? = ctimeRaw.flatMap { raw in
            guard raw > 0 else { return nil }
            let secs = raw > 10_000_000_000 ? Double(raw) / 1000.0 : Double(raw)
            return Date(timeIntervalSince1970: secs)
        }
        return SpaceAudioItem(
            id: id,
            uid: row["uid"].int ?? 0,
            title: row["title"].text ?? "音频",
            coverURL: row["cover"].mediaURL,
            bvid: nonEmpty(row["bvid"].text),
            aid: row["aid"].int,
            cid: row["cid"].int,
            createdAt: createdAt,
            playCount: row["statistic"]["play"].int ?? row["play_count"].int ?? 0,
            commentCount: row["statistic"]["comment"].int ?? row["reply_count"].int ?? 0
        )
    }

    private static func parseSpaceArticleItem(_ row: BiliJSON) -> SpaceArticleItem? {
        guard let id = row["id"].int else { return nil }
        let cover = row["image_urls"].items?.first?.mediaURL
            ?? row["origin_image_urls"].items?.first?.mediaURL
            ?? row["banner_url"].mediaURL
        return SpaceArticleItem(
            id: id,
            title: row["title"].text ?? "专栏",
            summary: row["summary"].text ?? "",
            coverURL: cover,
            viewCount: row["stats"]["view"].int ?? 0,
            likeCount: row["stats"]["like"].int ?? 0,
            replyCount: row["stats"]["reply"].int ?? 0,
            publishDate: row["publish_time"].epoch ?? row["ctime"].epoch,
            jumpURL: URL(string: "https://www.bilibili.com/read/cv\(id)")
        )
    }

    private static func parseSpaceBangumiItem(_ row: BiliJSON) -> SpaceBangumiItem? {
        let sid = row["season_id"].int ?? row["param"].int ?? 0
        guard sid > 0 else { return nil }
        return SpaceBangumiItem(
            seasonID: sid,
            title: row["title"].text ?? "番剧",
            coverURL: row["cover"].mediaURL,
            subtitle: row["styles"].text ?? row["newest_ep_index"].text,
            badge: nonEmpty(row["badge"].text) ?? nonEmpty(row["badges"].items?.first?["text"].text),
            progressText: nonEmpty(row["label"].text)
        )
    }

    private static func parseSpaceFavFolder(_ row: BiliJSON) -> FavoriteFolder? {
        guard let id = row["id"].int ?? row["media_id"].int else { return nil }
        let attr = row["attr"].int ?? 0
        return FavoriteFolder(
            id: id,
            title: row["title"].text ?? "收藏夹",
            intro: row["intro"].text ?? "",
            isPrivate: (attr & 1) == 1,
            containsVideo: false,
            coverURL: row["cover"].mediaURL,
            mediaCount: row["media_count"].int ?? row["count"].int ?? 0,
            mtime: row["mtime"].epoch,
            ctime: row["ctime"].epoch
        )
    }

    private static func parseSpaceSubItem(_ row: BiliJSON) -> SubscriptionItem? {
        guard let id = row["id"].int else { return nil }
        return SubscriptionItem(
            id: id,
            title: row["title"].text ?? "订阅",
            coverURL: row["cover"].mediaURL,
            upperName: row["upper"]["name"].text,
            mediaCount: row["media_count"].int ?? 0,
            kind: SubscriptionItem.Kind(raw: row["type"].int),
            mtime: row["mtime"].epoch,
            ctime: row["ctime"].epoch
        )
    }

    private static func defaultTabTitle(for param: String) -> String {
        switch param {
        case "home": "主页"
        case "dynamic": "动态"
        case "contribute": "投稿"
        case "favorite": "收藏"
        case "bangumi": "追番"
        case "cheese": "课堂"
        default: param
        }
    }

    private static func parseLengthSeconds(_ raw: String?) -> Int {
        guard let raw, !raw.isEmpty else { return 0 }
        let parts = raw.split(separator: ":").compactMap { Int($0) }
        switch parts.count {
        case 2: return parts[0] * 60 + parts[1]
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        default: return 0
        }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func webAntiRiskParams() -> [String: String] {
        let seedA = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let seedB = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let dmImgStr = Data(seedA.prefix(24).utf8).base64EncodedString()
        let dmCoverStr = Data((seedA + seedB).prefix(48).utf8).base64EncodedString()
        return [
            "dm_img_list": "[]",
            "dm_img_str": dmImgStr,
            "dm_cover_img_str": dmCoverStr,
            "dm_img_inter": #"{"ds":[],"wh":[0,0,0],"of":[0,0,0]}"#,
        ]
    }
}
