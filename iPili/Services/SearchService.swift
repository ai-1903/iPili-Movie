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

    func queryParameters(keyword: String, page: Int) -> [String: String] {
        var params: [String: String] = [
            "search_type": category.rawValue,
            "keyword": keyword,
            "page": String(max(1, page)),
            "page_size": "20",
            "platform": "pc",
            "web_location": "1430654",
        ]
        if category == .video || category == .article {
            params["order"] = sort.rawValue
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
}

// MARK: - 搜索服务

actor SearchService {
    static let shared = SearchService()

    private let session: URLSession
    private let wbi: WBISigner

    init(session: URLSession = .shared) {
        self.session = session
        self.wbi = WBISigner(session: session)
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
        guard let url = URL(string: "https://api.bilibili.com/x/web-interface/wbi/search/square?limit=20") else { return [] }
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.bilibili.com", forHTTPHeaderField: "Referer")
        if let (data, _) = try? await session.data(for: request),
           let json = try? JSONDecoder().decode(BiliJSON.self, from: data),
           let rows = json["data"]["trending"]["list"].items, !rows.isEmpty {
            return rows.prefix(16).compactMap(Self.parseTrendingRow)
        }

        // 兜底：trending/ranking
        guard let fallbackURL = URL(string: "https://api.bilibili.com/x/v2/search/trending/ranking?limit=20") else { return [] }
        var fallbackReq = URLRequest(url: fallbackURL)
        fallbackReq.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await session.data(for: fallbackReq),
              let json = try? JSONDecoder().decode(BiliJSON.self, from: data),
              let rows = json["data"]["list"].items else {
            return []
        }
        return rows.prefix(16).compactMap(Self.parseTrendingRow)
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

    /// 按类型、排序与筛选条件执行搜索。
    func search(keyword: String, filter: SearchFilterState, page: Int = 1) async throws -> SearchResultPayload {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .videos([]) }

        let baseParams = filter.queryParameters(keyword: trimmed, page: page)
        let cookieHeader = "buvid3=iPili-\(UUID().uuidString.prefix(8))-infoc"
        let url: URL
        if let signed = try? await wbi.signedQuery(for: baseParams, cookieHeader: cookieHeader),
           let signedURL = URL(string: "https://api.bilibili.com/x/web-interface/wbi/search/type?\(signed)") {
            url = signedURL
        } else {
            var comps = URLComponents(string: "https://api.bilibili.com/x/web-interface/wbi/search/type")
            comps?.queryItems = baseParams.sorted(by: { $0.key < $1.key }).map {
                URLQueryItem(name: $0.key, value: $0.value)
            }
            guard let fallbackURL = comps?.url else { throw URLError(.badURL) }
            url = fallbackURL
        }

        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        request.setValue("https://search.bilibili.com", forHTTPHeaderField: "Origin")
        request.setValue("https://search.bilibili.com/\(filter.category.rawValue)?keyword=\(trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")", forHTTPHeaderField: "Referer")
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")

        let (data, _) = try await session.data(for: request)
        let json = try JSONDecoder().decode(BiliJSON.self, from: data)
        if let code = json["code"].int, code != 0 {
            throw ServiceError.rejected(code: code, message: json["message"].text ?? "搜索失败")
        }

        let rows = json["data"]["result"].items ?? []
        switch filter.category {
        case .video:
            let videos = rows.compactMap(Self.parseVideoRow)
            return .videos(videos)
        case .bangumi, .mediaFT:
            let items = rows.compactMap(Self.parsePGCRow)
            return .pgc(items)
        case .liveRoom:
            let items = rows.compactMap(Self.parseLiveRow)
            return .live(items)
        case .user:
            let items = rows.compactMap(Self.parseUserRow)
            return .users(items)
        case .article:
            let items = rows.compactMap(Self.parseArticleRow)
            return .articles(items)
        }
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
            duration: Int(parseDuration(row["duration"].text)),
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
        guard let seasonID = row["season_id"].int, seasonID > 0 else { return nil }
        let scoreNum = row["media_score"]["score"].double
        let scoreText = scoreNum.flatMap { $0 > 0 ? String(format: "%.1f 分", $0) : nil }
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
        guard let id = row["id"].int, id > 0 else { return nil }
        let cover = row["image_urls"].items?.first?.mediaURL
        return SearchArticleResult(
            id: id,
            title: stripHTML(row["title"].text ?? ""),
            desc: stripHTML(row["desc"].text ?? ""),
            coverURL: cover,
            authorName: row["category_name"].text ?? "专栏",
            views: row["view"].int ?? 0,
            likes: row["like"].int ?? 0
        )
    }
}
