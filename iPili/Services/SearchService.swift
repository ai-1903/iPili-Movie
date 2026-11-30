import Foundation

// MARK: - 搜索筛选模型

nonisolated enum SearchCategory: String, CaseIterable, Identifiable, Sendable {
    case video = "video"
    case bangumi = "media_bangumi"
    case mediaFT = "media_ft"
    case liveRoom = "live_room"
    case user = "bili_user"
    case article = "article"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .video: "视频"
        case .bangumi: "番剧"
        case .mediaFT: "影视"
        case .liveRoom: "直播间"
        case .user: "用户"
        case .article: "专栏"
        }
    }
}

nonisolated enum SearchSortOrder: String, CaseIterable, Identifiable, Sendable {
    case totalrank = "totalrank"
    case click = "click"
    case pubdate = "pubdate"
    case dm = "dm"
    case stow = "stow"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .totalrank: "推荐"
        case .click: "播放多"
        case .pubdate: "新发布"
        case .dm: "弹幕多"
        case .stow: "收藏多"
        }
    }
}

nonisolated enum SearchPubTimePreset: String, CaseIterable, Identifiable, Sendable {
    case all
    case day
    case week
    case halfYear
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "不限"
        case .day: "最近一天"
        case .week: "最近一周"
        case .halfYear: "最近半年"
        case .custom: "选择日期"
        }
    }
}

nonisolated enum SearchDurationFilter: Int, CaseIterable, Identifiable, Sendable {
    case all = 0
    case under10m = 1
    case between10And30m = 2
    case between30And60m = 3
    case over60m = 4

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .all: "全部时长"
        case .under10m: "0-10分钟"
        case .between10And30m: "10-30分钟"
        case .between30And60m: "30-60分钟"
        case .over60m: "60分钟+"
        }
    }
}

nonisolated enum SearchZoneFilter: Int, CaseIterable, Identifiable, Sendable {
    case all = 0
    case douga = 1
    case anime = 13
    case guochuang = 167
    case music = 3
    case dance = 129
    case game = 4
    case knowledge = 36
    case tech = 188
    case sports = 234
    case car = 223
    case life = 160
    case food = 221
    case animal = 217
    case kichiku = 119
    case fashion = 115
    case info = 202
    case ent = 5
    case cinephile = 181
    case documentary = 177
    case movie = 23
    case tv = 11

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .all: "全部分区"
        case .douga: "动画"
        case .anime: "番剧"
        case .guochuang: "国创"
        case .music: "音乐"
        case .dance: "舞蹈"
        case .game: "游戏"
        case .knowledge: "知识"
        case .tech: "科技"
        case .sports: "运动"
        case .car: "汽车"
        case .life: "生活"
        case .food: "美食"
        case .animal: "动物"
        case .kichiku: "鬼畜"
        case .fashion: "时尚"
        case .info: "资讯"
        case .ent: "娱乐"
        case .cinephile: "影视"
        case .documentary: "纪录片"
        case .movie: "电影"
        case .tv: "电视剧"
        }
    }
}

nonisolated struct SearchFilterState: Equatable, Sendable {
    var category: SearchCategory = .video
    var sort: SearchSortOrder = .totalrank
    var pubTime: SearchPubTimePreset = .all
    var customStartDate: Date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    var customEndDate: Date = Date()
    var duration: SearchDurationFilter = .all
    var zone: SearchZoneFilter = .all

    var hasActiveDetailFilters: Bool {
        pubTime != .all || duration != .all || zone != .all
    }

    static let pageSize = 20

    func queryParameters(keyword: String, page: Int) -> [String: String] {
        var params: [String: String] = [
            "search_type": category.rawValue,
            "keyword": keyword,
            "page": String(max(1, page)),
            "page_size": String(Self.pageSize),
            "platform": "pc",
            "web_location": "1430654",
        ]
        if category == .video {
            if sort != .totalrank {
                params["order"] = sort.rawValue
            }
        } else if category == .article {
            // 专栏搜索不支持按弹幕(dm)/收藏(stow)排序，避免发送非法 order 参数导致空结果
            if sort == .click || sort == .pubdate {
                params["order"] = sort.rawValue
            }
        }
        if category == .video {
            if duration != .all {
                params["duration"] = String(duration.rawValue)
            }
            if zone != .all {
                params["tids"] = String(zone.rawValue)
            }
            let now = Int(Date().timeIntervalSince1970)
            switch pubTime {
            case .all:
                break
            case .day:
                params["pubtime_begin_s"] = String(now - 86_400)
                params["pubtime_end_s"] = String(now)
            case .week:
                params["pubtime_begin_s"] = String(now - 7 * 86_400)
                params["pubtime_end_s"] = String(now)
            case .halfYear:
                params["pubtime_begin_s"] = String(now - 180 * 86_400)
                params["pubtime_end_s"] = String(now)
            case .custom:
                let start = Int(Calendar.current.startOfDay(for: min(customStartDate, customEndDate)).timeIntervalSince1970)
                let endDay = Calendar.current.startOfDay(for: max(customStartDate, customEndDate))
                let end = Int(endDay.timeIntervalSince1970) + 86_399
                params["pubtime_begin_s"] = String(start)
                params["pubtime_end_s"] = String(end)
            }
        }
        return params
    }
}

// MARK: - 搜索推荐 & 结果模型

nonisolated struct SearchHotwordItem: Identifiable, Hashable, Sendable {
    enum BadgeKind: Sendable {
        case hot
        case topic
        case newRecommend
        case normal
    }

    let id: String
    let keyword: String
    let showName: String
    let badge: BadgeKind
}

nonisolated struct SearchPGCResult: Identifiable, Hashable, Sendable {
    let id: Int
    let seasonID: Int
    let title: String
    let coverURL: URL?
    let seasonTypeName: String
    let areas: String
    let score: String?
    let indexShow: String
}

nonisolated struct SearchLiveResult: Identifiable, Hashable, Sendable {
    let id: Int
    let roomID: Int
    let title: String
    let coverURL: URL?
    let uname: String
    let online: Int
    let areaName: String
    let isLive: Bool
}

nonisolated struct SearchUserResult: Identifiable, Hashable, Sendable {
    let id: Int
    let mid: Int
    let uname: String
    let avatarURL: URL?
    let sign: String
    let fans: Int
    let videos: Int
    let verify: OfficialVerifyKind
}

nonisolated struct SearchArticleResult: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let desc: String
    let coverURL: URL?
    let authorName: String
    let views: Int
    let likes: Int
}

nonisolated enum SearchResultPayload: Sendable {
    case videos([Video])
    case pgc([SearchPGCResult])
    case live([SearchLiveResult])
    case users([SearchUserResult])
    case articles([SearchArticleResult])

    var isEmpty: Bool {
        switch self {
        case .videos(let list): list.isEmpty
        case .pgc(let list): list.isEmpty
        case .live(let list): list.isEmpty
        case .users(let list): list.isEmpty
        case .articles(let list): list.isEmpty
        }
    }

    func appending(_ page: Self) -> Self {
        switch (self, page) {
        case (.videos(let current), .videos(let new)): .videos(Self.merge(current, new))
        case (.pgc(let current), .pgc(let new)): .pgc(Self.merge(current, new))
        case (.live(let current), .live(let new)): .live(Self.merge(current, new))
        case (.users(let current), .users(let new)): .users(Self.merge(current, new))
        case (.articles(let current), .articles(let new)): .articles(Self.merge(current, new))
        default: self
        }
    }

    private static func merge<Item: Identifiable>(_ current: [Item], _ new: [Item]) -> [Item] {
        var seen = Set(current.map(\.id))
        return current + new.filter { seen.insert($0.id).inserted }
    }
}

nonisolated struct SearchResultPage: Sendable {
    let payload: SearchResultPayload
    let nextPage: Int?
}

// MARK: - 搜索服务

actor SearchService {
    static let shared = SearchService()

    private let session: URLSession
    private let apiClient: BilibiliAPIClient
    /// 登录态账号接口；搜索排序与账号个性化相关，登录后优先用它发起搜索。
    private var accountAPI: SignedInAPI?

    init(session: URLSession = .shared, apiClient: BilibiliAPIClient = .shared) {
        self.session = session
        self.apiClient = apiClient
    }

    /// 登录 / 退出后更新账号接口；传 nil 表示回到游客态搜索。
    func setAccount(_ api: SignedInAPI?) {
        accountAPI = api
    }

    /// 搜索热词（橙色火焰图标）。
    func fetchHotwords() async -> [SearchHotwordItem] {
        guard let url = URL(string: "https://s.search.bilibili.com/main/hotword") else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.bilibili.com", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await session.data(for: request),
              let json = try? JSONDecoder().decode(BiliJSON.self, from: data) else {
            return []
        }
        let rows = json["list"].items ?? []
        return rows.prefix(12).compactMap { row in
            guard let keyword = row["keyword"].text, !keyword.isEmpty else { return nil }
            let show = row["show_name"].text ?? keyword
            return SearchHotwordItem(id: "hot_\(keyword)", keyword: keyword, showName: show, badge: .hot)
        }
    }

    /// 今日推荐 / 大家都在搜（区分热门、话题、新推荐与普通项）。
    func fetchTrendingRecommendations() async -> [SearchHotwordItem] {
        if let data = try? await apiClient.getRawData(
            path: "/x/web-interface/wbi/search/square",
            params: ["limit": "20"],
            signWBI: true,
            includeCookie: true
        ),
           let json = try? JSONDecoder().decode(BiliJSON.self, from: data),
           let rows = json["data"]["trending"]["list"].items, !rows.isEmpty {
            return rows.prefix(16).compactMap(Self.parseTrendingRow)
        }

        if let data = try? await apiClient.getRawData(
            path: "/x/v2/search/trending/ranking",
            params: ["limit": "20"],
            signWBI: false,
            includeCookie: true
        ),
           let json = try? JSONDecoder().decode(BiliJSON.self, from: data),
           let rows = json["data"]["list"].items {
            return rows.prefix(16).compactMap(Self.parseTrendingRow)
        }
        return []
    }

    private static func parseTrendingRow(_ row: BiliJSON) -> SearchHotwordItem? {
        guard let keyword = row["keyword"].text, !keyword.isEmpty else { return nil }
        let show = row["show_name"].text ?? keyword
        let iconURL = (row["icon"].text ?? "").lowercased()
        let wordType = row["word_type"].int ?? 0
        let badge: SearchHotwordItem.BadgeKind
        if iconURL.contains("hot") || wordType == 4 {
            badge = .hot
        } else if iconURL.contains("topic") || wordType == 5 || show.hasPrefix("#") {
            badge = .topic
        } else if iconURL.contains("new") || wordType == 1 || row["is_new"].flag == true {
            badge = .newRecommend
        } else {
            badge = .normal
        }
        return SearchHotwordItem(id: "trend_\(keyword)", keyword: keyword, showName: show, badge: badge)
    }

    /// 实时搜索联想建议。
    func fetchSuggestions(term: String) async -> [String] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var comps = URLComponents(string: "https://s.search.bilibili.com/main/suggest")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: trimmed),
            URLQueryItem(name: "main_ver", value: "v1"),
            URLQueryItem(name: "highlight", value: ""),
        ]
        guard let url = comps?.url else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: request),
              let json = try? JSONDecoder().decode(BiliJSON.self, from: data) else {
            return []
        }
        let tags = json["result"]["tag"].items ?? []
        return tags.compactMap { $0["value"].text ?? $0["name"].text }
    }

    /// 按类型、排序与筛选条件执行搜索（复用 BilibiliAPIClient 真实游客 buvid3/4 Cookie 与 WBI 签名）。
    func search(keyword: String, filter: SearchFilterState, page: Int = 1) async throws -> SearchResultPayload {
        try await searchPage(keyword: keyword, filter: filter, page: page).payload
    }

    func searchPage(keyword: String, filter: SearchFilterState, page: Int) async throws -> SearchResultPage {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SearchResultPage(payload: .videos([]), nextPage: nil) }
        let page = max(1, page)
        let baseParams = filter.queryParameters(keyword: trimmed, page: page)
        do {
            let results = try await fetchResults(category: filter.category, parameters: baseParams, page: page, signed: true)
            if !Self.needsUnsignedRetry(category: filter.category, signedResults: results.payload) { return results }
        } catch {
            try Task.checkCancellation()
        }
        return try await fetchResults(category: filter.category, parameters: baseParams, page: page, signed: false)
    }

    /// 影视（media_ft）的 WBI 签名接口对有效目录命中偶尔返回空页，需要回退到普通接口重试。
    /// 其余分类只要签名接口成功返回（哪怕结果为空）都直接采用，避免无谓的二次请求。
    nonisolated static func needsUnsignedRetry(category: SearchCategory, signedResults: SearchResultPayload) -> Bool {
        category == .mediaFT && signedResults.isEmpty
    }

    private func fetchResults(category: SearchCategory, parameters: [String: String], page: Int, signed: Bool) async throws -> SearchResultPage {
        let path = signed ? "/x/web-interface/wbi/search/type" : "/x/web-interface/search/type"
        if let accountAPI {
            do {
                // 参考 PiliPlus：搜索接口挂在登录账号下（其源码注释为「不同账号搜索结果可能不一样」），
                // 用账号 Cookie 请求才能拿到与站内一致的个性化排序。
                let node = try await accountAPI.request(path, query: parameters, signed: signed)
                return try Self.decodePage(node: node, category: category, page: page)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // 账号态失败（风控 / 登录失效 / 接口异常）时回退游客态，避免搜索直接不可用。
            }
        }
        let data = try await apiClient.getRawData(
            path: path,
            params: parameters,
            signWBI: signed,
            includeCookie: true
        )
        return try Self.decodePage(data, category: category, page: page)
    }

    static func decodeResults(_ data: Data, category: SearchCategory) throws -> SearchResultPayload {
        try decodePage(data, category: category, page: 1).payload
    }

    static func decodePage(_ data: Data, category: SearchCategory, page: Int) throws -> SearchResultPage {
        let json = try JSONDecoder().decode(BiliJSON.self, from: data)
        guard let code = json["code"].int else { throw ServiceError.invalidResponse }
        guard code == 0 else {
            throw ServiceError.rejected(code: code, message: json["message"].text ?? "搜索失败")
        }
        return try decodePage(node: json["data"], category: category, page: page)
    }

    /// 解码搜索接口的 `data` 节点（账号态请求已由 `SignedInAPI` 解出该节点）。
    static func decodePage(node: BiliJSON, category: SearchCategory, page: Int) throws -> SearchResultPage {
        let resultNode = node["result"]
        if resultNode.items == nil, resultNode[category.rawValue].items == nil,
           let voucher = node["v_voucher"].text, !voucher.isEmpty {
            throw ServiceError.unavailable
        }
        let rows: [BiliJSON]
        if let direct = resultNode.items {
            rows = direct
        } else if let groupedRows = resultNode[category.rawValue].items {
            rows = groupedRows
        } else {
            rows = []
        }
        let hasMore = node["numPages"].int.map { page < $0 }
            ?? (rows.count >= SearchFilterState.pageSize)
        let payload: SearchResultPayload = switch category {
        case .video: .videos(uniqueResults(rows, parse: Self.parseVideoRow))
        case .bangumi, .mediaFT: .pgc(uniqueResults(rows, parse: Self.parsePGCRow))
        case .liveRoom: .live(uniqueResults(rows, parse: Self.parseLiveRow))
        case .user: .users(uniqueResults(rows, parse: Self.parseUserRow))
        case .article: .articles(uniqueResults(rows, parse: Self.parseArticleRow))
        }
        return SearchResultPage(payload: payload, nextPage: hasMore && page < Int.max ? page + 1 : nil)
    }

    private static func uniqueResults<Result: Identifiable>(
        _ rows: [BiliJSON], parse: (BiliJSON) -> Result?
    ) -> [Result] {
        var seen: Set<Result.ID> = []
        return rows.compactMap(parse).filter { seen.insert($0.id).inserted }
    }

    private static func stripHTML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }

    private static func parseDuration(_ raw: String?) -> TimeInterval {
        guard let raw, !raw.isEmpty else { return 0 }
        let parts = raw.split(separator: ":").compactMap { Double($0) }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        return Double(raw) ?? 0
    }

    private static func parseVideoRow(_ row: BiliJSON) -> Video? {
        guard let bvid = row["bvid"].text, !bvid.isEmpty else { return nil }
        let aid = row["aid"].int ?? row["id"].int ?? 0
        let title = stripHTML(row["title"].text ?? "")
        let cover = row["pic"].mediaURL?.absoluteString
        let ownerName = row["author"].text ?? ""
        let ownerMID = row["mid"].int ?? 0
        let ownerFace = row["upic"].mediaURL?.absoluteString
        let pubdate = row["pubdate"].int ?? 0
        return Video(
            bvid: bvid,
            aid: aid,
            cid: 0,
            pic: cover,
            title: title,
            pubdate: pubdate,
            desc: stripHTML(row["description"].text ?? ""),
            duration: Int(exactly: parseDuration(row["duration"].text).rounded(.towardZero)) ?? 0,
            owner: Owner(mid: ownerMID, name: ownerName, face: ownerFace),
            stat: VideoStat(
                view: row["play"].int ?? 0,
                danmaku: row["video_review"].int ?? row["danmaku"].int ?? 0,
                reply: row["review"].int ?? 0,
                favorite: row["favorites"].int ?? 0,
                coin: 0,
                share: 0,
                like: row["like"].int ?? 0
            ),
            dimension: Dimension(width: 1920, height: 1080)
        )
    }

    private static func parsePGCRow(_ row: BiliJSON) -> SearchPGCResult? {
        guard let seasonID = (row["season_id"].int ?? row["pgc_season_id"].int), seasonID > 0 else { return nil }
        let scoreNum = row["media_score"]["score"].double
        let scoreText = scoreNum.flatMap { $0 > 0 ? "\($0.formatted(.number.precision(.fractionLength(1)))) 分" : nil }
        return SearchPGCResult(
            id: seasonID,
            seasonID: seasonID,
            title: stripHTML(row["title"].text ?? ""),
            coverURL: row["cover"].mediaURL,
            seasonTypeName: row["season_type_name"].text ?? "番剧",
            areas: row["areas"].text ?? "",
            score: scoreText,
            indexShow: row["index_show"].text ?? ""
        )
    }

    private static func parseLiveRow(_ row: BiliJSON) -> SearchLiveResult? {
        guard let roomID = row["roomid"].int, roomID > 0 else { return nil }
        return SearchLiveResult(
            id: roomID,
            roomID: roomID,
            title: stripHTML(row["title"].text ?? ""),
            coverURL: row["user_cover"].mediaURL ?? row["cover"].mediaURL,
            uname: stripHTML(row["uname"].text ?? ""),
            online: row["online"].int ?? 0,
            areaName: row["cate_name"].text ?? row["area_v2_name"].text ?? "直播",
            isLive: (row["live_status"].int ?? 0) == 1
        )
    }

    private static func parseUserRow(_ row: BiliJSON) -> SearchUserResult? {
        guard let mid = row["mid"].int, mid > 0 else { return nil }
        let verifyType = row["official_verify"]["type"].int ?? -1
        return SearchUserResult(
            id: mid,
            mid: mid,
            uname: stripHTML(row["uname"].text ?? ""),
            avatarURL: row["upic"].mediaURL,
            sign: row["usign"].text ?? "",
            fans: row["fans"].int ?? 0,
            videos: row["videos"].int ?? 0,
            verify: OfficialVerifyKind(type: verifyType)
        )
    }

    private static func parseArticleRow(_ row: BiliJSON) -> SearchArticleResult? {
        guard let id = (row["id"].int ?? row["cvid"].int), id > 0 else { return nil }
        let cover = row["image_urls"].items?.first?.mediaURL
        return SearchArticleResult(
            id: id,
            title: stripHTML(row["title"].text ?? ""),
            desc: stripHTML(row["desc"].text ?? ""),
            coverURL: cover,
            authorName: row["author_name"].text ?? row["author"].text ?? row["author"]["name"].text ?? row["category_name"].text ?? "专栏",
            views: row["view"].int ?? 0,
            likes: row["like"].int ?? 0
        )
    }
}
