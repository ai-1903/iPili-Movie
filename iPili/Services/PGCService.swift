import Foundation

nonisolated struct PGCSeasonSummary: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let cover: URL?
    let subtitle: String?
    let badge: String?
    let score: String?
    let yearText: String?
    let stylesText: String?
    let progressText: String?
    let seasonType: Int?

    init(
        id: Int,
        title: String,
        cover: URL?,
        subtitle: String?,
        badge: String? = nil,
        score: String? = nil,
        yearText: String? = nil,
        stylesText: String? = nil,
        progressText: String? = nil,
        seasonType: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.cover = cover
        self.subtitle = subtitle
        self.badge = badge
        self.score = score
        self.yearText = yearText
        self.stylesText = stylesText
        self.progressText = progressText
        self.seasonType = seasonType
    }

    init?(_ row: BiliJSON) {
        guard let id = row["season_id"].int, id > 0, let title = row["title"].text else { return nil }
        self.id = id
        self.title = title
        cover = row["cover"].mediaURL ?? row["square_cover"].mediaURL
        subtitle = row["index_show"].text ?? row["new_ep"]["index_show"].text ?? row["subtitle"].text
        let rawBadge = row["badge"].text ?? row["badge_info"]["text"].text
        badge = (rawBadge?.isEmpty == false) ? rawBadge : nil
        score = row["score"].text ?? row["rating"]["score"].double.map { $0.formatted(.number.precision(.fractionLength(1))) }
        if let release = row["publish"]["release_date_show"].text ?? row["release_date_show"].text,
           let yearRange = release.range(of: #"\d{4}"#, options: .regularExpression) {
            yearText = "\(release[yearRange])年"
        } else {
            yearText = nil
        }
        let stylesList = (row["styles"].items ?? []).compactMap(\.text)
        stylesText = stylesList.isEmpty ? row["season_type_name"].text : stylesList.prefix(2).joined(separator: " · ")
        let progress = row["progress"].text ?? row["user_status"]["progress"]["index_show"].text
        progressText = (progress?.isEmpty == false) ? progress : nil
        seasonType = row["season_type"].int
    }
}

nonisolated struct PGCRelatedSeason: Identifiable, Hashable, Sendable {
    let seasonID: Int
    let mediaID: Int?
    let seasonTitle: String
    var id: Int { seasonID }
}

nonisolated struct PGCEpisode: Identifiable, Hashable, Sendable {
    let id: Int
    let aid: Int?
    let cid: Int
    let shortTitle: String
    let longTitle: String?
    let title: String
    let cover: URL?
    let bvid: String?
    let badge: String?
    let durationSeconds: Int?
    let publishedAt: Date?

    var coverURL: URL? { cover }

    var displayTitle: String {
        if let longTitle, !longTitle.isEmpty, longTitle != shortTitle {
            if Int(shortTitle) != nil {
                return "第\(shortTitle)集 \(longTitle)"
            }
            return "\(shortTitle) \(longTitle)"
        }
        if Int(shortTitle) != nil {
            return "第\(shortTitle)集"
        }
        return title.isEmpty ? shortTitle : title
    }

    init?(_ row: BiliJSON) {
        guard let id = row["id"].int ?? row["ep_id"].int, id > 0,
              let cid = row["cid"].int, cid > 0 else { return nil }
        self.id = id
        self.aid = row["aid"].int
        self.cid = cid
        let rawShort = row["title"].text ?? ""
        let rawLong = row["long_title"].text
        self.shortTitle = rawShort.isEmpty ? String(id) : rawShort
        self.longTitle = (rawLong?.isEmpty == false) ? rawLong : nil
        self.title = self.longTitle ?? rawShort
        self.cover = row["cover"].mediaURL
        self.bvid = row["bvid"].text
        let publicationTimestamp = [row["pub_time"].int, row["release_date"].int]
            .compactMap { $0 }.first { $0 > 0 }
        self.publishedAt = publicationTimestamp.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        let rawBadge = row["badge"].text ?? row["badge_info"]["text"].text
        self.badge = (rawBadge?.isEmpty == false) ? rawBadge : nil
        if let rawDur = row["duration"].int, rawDur > 0 {
            // PGC duration 多为毫秒，兼容秒级
            self.durationSeconds = rawDur > 10_000 ? rawDur / 1000 : rawDur
        } else {
            self.durationSeconds = nil
        }
    }
}

nonisolated struct PGCSeason: Hashable, Sendable {
    let summary: PGCSeasonSummary
    let synopsis: String
    let episodes: [PGCEpisode]
    let extraEpisodes: [PGCEpisode]
    let seasons: [PGCRelatedSeason]
    let badges: [String]
    let ratingScore: Double?
    let ratingCount: Int?
    let styles: [String]
    let areas: [String]
    let publishText: String?
    let releaseYear: String?
    let progressEpisodeID: Int?
    let progressText: String?
    let isFollowed: Bool?

    init(
        summary: PGCSeasonSummary,
        synopsis: String,
        episodes: [PGCEpisode],
        extraEpisodes: [PGCEpisode] = [],
        seasons: [PGCRelatedSeason] = [],
        badges: [String] = [],
        ratingScore: Double? = nil,
        ratingCount: Int? = nil,
        styles: [String] = [],
        areas: [String] = [],
        publishText: String? = nil,
        releaseYear: String? = nil,
        progressEpisodeID: Int? = nil,
        progressText: String? = nil,
        isFollowed: Bool? = nil
    ) {
        self.summary = summary
        self.synopsis = synopsis
        self.episodes = episodes
        self.extraEpisodes = extraEpisodes
        self.seasons = seasons
        self.badges = badges
        self.ratingScore = ratingScore
        self.ratingCount = ratingCount
        self.styles = styles
        self.areas = areas
        self.publishText = publishText
        self.releaseYear = releaseYear
        self.progressEpisodeID = progressEpisodeID
        self.progressText = progressText
        self.isFollowed = isFollowed
    }
}

nonisolated struct PGCTimelineDay: Identifiable, Sendable {
    nonisolated struct Entry: Identifiable, Hashable, Sendable {
        let id: Int
        let seasonID: Int?
        let title: String
        let cover: URL?
        let publication: String?
        let pubIndex: String?
    }

    let id: Int
    let label: String
    let isToday: Bool
    let entries: [Entry]
}

nonisolated struct PGCFilter: Identifiable, Sendable {
    nonisolated struct Option: Identifiable, Sendable {
        let id: String
        let title: String
    }
    let id: String
    let title: String
    let options: [Option]
}

nonisolated enum PGCSelection: Sendable {
    case season(Int), episode(Int)
}

nonisolated enum PGCFollowStatus: Int, CaseIterable, Sendable {
    case planned = 1, watching, completed
}

nonisolated struct PGCIndexQuery: Hashable, Sendable {
    var seasonType: Int? = 1
    var type = 0
    var indexType: Int? = nil
    var filters: [String: String] = [:]

    fileprivate var parameters: [String: String] {
        var result = ["type": String(type)]
        if indexType == nil { result["season_type"] = seasonType.map(String.init) }
        result["index_type"] = indexType.map(String.init)
        return result
    }
}

nonisolated protocol PGCAPI: Sendable {
    func filters(for query: PGCIndexQuery) async throws -> [PGCFilter]
    func index(_ query: PGCIndexQuery, page: Int) async throws -> CursorPage<PGCSeasonSummary, Int>
    func timeline(type: Int, before: Int, after: Int) async throws -> [PGCTimelineDay]
    func season(_ selection: PGCSelection) async throws -> PGCSeason
    func playInfo(for episode: PGCEpisode, quality: Int?) async throws -> PlayInfo
    func following(type: Int, status: PGCFollowStatus?, page: Int) async throws -> CursorPage<PGCSeasonSummary, Int>
    func followState(seasonID: Int) async throws -> Bool
    func setFollowing(_ following: Bool, seasonID: Int) async throws -> Bool
    func setFollowStatus(_ status: PGCFollowStatus, seasonID: Int) async throws
}

nonisolated struct PGCService: PGCAPI {
    let api: SignedInAPI

    func filters(for query: PGCIndexQuery) async throws -> [PGCFilter] {
        let result = try await publicRead("/pgc/season/index/condition", query.parameters)
        let groups = result["filter"].items ?? []
        var filters: [PGCFilter] = groups.compactMap { row in
            guard let id = row["field"].text, let title = row["name"].text else { return nil }
            let options = (row["values"].items ?? []).compactMap { value -> PGCFilter.Option? in
                guard let id = value["keyword"].text ?? value["keyword"].integer.map(String.init),
                      let title = value["name"].text else { return nil }
                return .init(id: id, title: title)
            }
            return .init(id: id, title: title, options: options)
        }
        let orders = (result["order"].items ?? []).compactMap { row -> PGCFilter.Option? in
            guard let id = row["field"].text, let title = row["name"].text else { return nil }
            return .init(id: id, title: title)
        }
        if !orders.isEmpty { filters.append(.init(id: "order", title: "排序", options: orders)) }
        return filters
    }

    func index(_ query: PGCIndexQuery, page: Int) async throws -> CursorPage<PGCSeasonSummary, Int> {
        guard (1..<Int.max).contains(page) else { throw ServiceError.invalidInput }
        var params = query.filters
        params.merge(query.parameters) { _, required in required }
        params["page"] = String(page)
        params["pagesize"] = "21"
        let result = try await publicRead("/pgc/season/index/result", params)
        guard let list = result["list"].items, let more = result["has_next"].flag else {
            throw ServiceError.invalidResponse
        }
        return CursorPage(items: summaries(list), next: more ? page + 1 : nil)
    }

    func timeline(type: Int, before: Int, after: Int) async throws -> [PGCTimelineDay] {
        guard type > 0, before >= 0, after >= 0 else { throw ServiceError.invalidInput }
        let result = try await publicRead("/pgc/web/timeline", [
            "types": String(type), "before": String(before), "after": String(after),
        ])
        guard let days = result.items else { throw ServiceError.invalidResponse }
        return days.compactMap { row in
            guard let id = row["date_ts"].int, let label = row["date"].text else { return nil }
            let entries = (row["episodes"].items ?? []).compactMap { value -> PGCTimelineDay.Entry? in
                guard let id = value["episode_id"].int, id > 0, let title = value["title"].text else { return nil }
                return .init(
                    id: id,
                    seasonID: value["season_id"].int,
                    title: title,
                    cover: value["cover"].mediaURL ?? value["square_cover"].mediaURL,
                    publication: value["pub_time"].text,
                    pubIndex: value["pub_index"].text
                )
            }
            return .init(id: id, label: label, isToday: row["is_today"].flag ?? false, entries: entries)
        }
    }

    func season(_ selection: PGCSelection) async throws -> PGCSeason {
        let key: String
        let id: Int
        switch selection {
        case .season(let value): (key, id) = ("season_id", value)
        case .episode(let value): (key, id) = ("ep_id", value)
        }
        guard id > 0 else { throw ServiceError.invalidInput }
        let result = try await publicRead("/pgc/view/web/season", [key: String(id)])
        return try Self.decodeSeason(result)
    }

    static func decodeSeason(_ result: BiliJSON) throws -> PGCSeason {
        guard let summary = PGCSeasonSummary(result) else { throw ServiceError.invalidResponse }
        var seen = Set<Int>()
        let mainEpisodes = (result["episodes"].items ?? []).compactMap(PGCEpisode.init)
            .filter { seen.insert($0.id).inserted }
        let sectionRows = (result["section"].items ?? []).flatMap { $0["episodes"].items ?? [] }
        let extraEpisodes = sectionRows.compactMap(PGCEpisode.init)
            .filter { seen.insert($0.id).inserted }

        let allEpisodes = mainEpisodes.isEmpty ? extraEpisodes : mainEpisodes
        let trailers = mainEpisodes.isEmpty ? [] : extraEpisodes

        let relatedSeasons: [PGCRelatedSeason] = (result["seasons"].items ?? []).compactMap { item in
            guard let sid = item["season_id"].int, sid > 0 else { return nil }
            let title = item["season_title"].text ?? "第 1 季"
            return PGCRelatedSeason(seasonID: sid, mediaID: item["media_id"].int, seasonTitle: title)
        }

        // 参照 PiliPlus 聚合大会员 / 限免 / 独家 / 付费等标记
        var badges: [String] = []
        if let payBadge = result["badge"].text, !payBadge.isEmpty { badges.append(payBadge) }
        if let badgeInfo = result["badge_info"]["text"].text, !badgeInfo.isEmpty, !badges.contains(badgeInfo) {
            badges.append(badgeInfo)
        }
        if result["rights"]["allow_vip_free"].flag == true, !badges.contains("大会员") {
            badges.append("大会员")
        }
        if result["rights"]["is_started"].int == 0 {
            badges.append("即将上线")
        }
        let epBadges = Set(allEpisodes.compactMap(\.badge).filter { !$0.isEmpty })
        for tag in ["大会员", "限免", "独家", "付费", "会员抢先"] where epBadges.contains(tag) && !badges.contains(tag) {
            badges.append(tag)
        }

        let styles = (result["styles"].items ?? []).compactMap(\.text)
        let areas = (result["areas"].items ?? []).compactMap { $0["name"].text }
        let publishText = result["publish"]["pub_time_show"].text ?? result["new_ep"]["desc"].text
        let releaseRaw = result["publish"]["release_date_show"].text ?? result["publish"]["pub_time"].text
        let releaseYear: String? = releaseRaw.flatMap { str in
            str.range(of: #"\d{4}"#, options: .regularExpression).map { "\(str[$0])年" }
        }
        let progress = result["user_status"]["progress"]
        let progressEpID = progress["last_ep_id"].int
        let progressText = progress["last_ep_index"].text.flatMap { $0.isEmpty ? nil : "第\($0)集" }

        return PGCSeason(
            summary: summary,
            synopsis: result["evaluate"].text ?? "",
            episodes: allEpisodes,
            extraEpisodes: trailers,
            seasons: relatedSeasons,
            badges: badges,
            ratingScore: result["rating"]["score"].double,
            ratingCount: result["rating"]["count"].int,
            styles: styles,
            areas: areas,
            publishText: publishText,
            releaseYear: releaseYear,
            progressEpisodeID: progressEpID,
            progressText: progressText,
            isFollowed: result["user_status"]["follow"].flag
        )
    }

    func playInfo(for episode: PGCEpisode, quality: Int?) async throws -> PlayInfo {
        let qn = String(quality ?? 80)
        var dashQuery: [String: String] = [
            "ep_id": String(episode.id),
            "cid": String(episode.cid),
            "qn": qn,
            "fnval": BilibiliDashParser.dashFnval,
            "fnver": "0",
            "fourk": "1",
            "try_look": "1",
        ]
        var baseQuery: [String: String] = [
            "ep_id": String(episode.id),
            "cid": String(episode.cid),
            "qn": qn,
            "fnval": "1",
            "fnver": "0",
            "fourk": "1",
            "high_quality": "1",
            "try_look": "1",
        ]
        if let aid = episode.aid, aid > 0 {
            dashQuery["avid"] = String(aid)
            baseQuery["avid"] = String(aid)
        }
        if let bvid = episode.bvid, !bvid.isEmpty {
            dashQuery["bvid"] = bvid
            baseQuery["bvid"] = bvid
        }

        let generation = await api.account.generation
        var lastError: Error = ServiceError.unavailable

        let ogvPlaybackParameters = [
            "biz_type": "ogv",
            "scene": "normal",
            "from_client": "BROWSER",
            "drm_tech_type": "0",
            "app_id": "100",
        ]

        // OGV 的 DASH 播放响应同时包含番剧片头片尾的时间点。
        do {
            let query = dashQuery.merging(ogvPlaybackParameters) { current, _ in current }
            let result = try await publicRead("/ogv/player/playview", query, signed: true, generation: generation)
            return try Self.decodePlayInfo(result, cid: episode.cid, quality: quality)
        } catch is CancellationError { throw CancellationError() }
        catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
        catch { lastError = error }

        // 0. 尝试旧版 DASH 接口获取 1080P/1080P+/4K
        do {
            let result = try await publicRead("/pgc/player/web/v2/playurl", dashQuery, signed: true, generation: generation)
            return try Self.decodePlayInfo(result, cid: episode.cid, quality: quality)
        } catch is CancellationError { throw CancellationError() }
        catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
        catch { lastError = error }

        // 1. 回退尝试 /pgc/player/web/playurl（html5 单段 MP4）
        var v1HTML5 = baseQuery
        v1HTML5["platform"] = "html5"
        do {
            let result = try await publicRead("/pgc/player/web/playurl", v1HTML5, signed: false, generation: generation)
            return try Self.decodePlayInfo(result, cid: episode.cid, quality: quality)
        } catch is CancellationError { throw CancellationError() }
        catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
        catch { lastError = error }

        // 2. 尝试 /pgc/player/web/v2/playurl（解析 durls 与 durl）
        do {
            let result = try await publicRead("/pgc/player/web/v2/playurl", baseQuery, signed: true, generation: generation)
            return try Self.decodePlayInfo(result, cid: episode.cid, quality: quality)
        } catch is CancellationError { throw CancellationError() }
        catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
        catch { lastError = error }

        // 3. 尝试 /ogv/player/playview（PiliPlus 同款 OGV 主接口）
        let ogvQuery = baseQuery.merging(ogvPlaybackParameters) { current, _ in current }
        do {
            let result = try await publicRead("/ogv/player/playview", ogvQuery, signed: true, generation: generation)
            return try Self.decodePlayInfo(result, cid: episode.cid, quality: quality)
        } catch is CancellationError { throw CancellationError() }
        catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
        catch { lastError = error }

        // 4. 预告/花絮或带 bvid 剧集兜底：走普通稿件 WBI playurl（html5 MP4）
        if let bvid = episode.bvid, !bvid.isEmpty {
            let ugcQuery: [String: String] = [
                "bvid": bvid,
                "cid": String(episode.cid),
                "qn": qn,
                "fnval": "1",
                "fnver": "0",
                "fourk": "1",
                "platform": "html5",
                "high_quality": "1",
                "try_look": "1",
            ]
            do {
                let result = try await publicRead("/x/player/wbi/playurl", ugcQuery, signed: true, generation: generation)
                return try Self.decodePlayInfo(result, cid: episode.cid, quality: quality)
            } catch is CancellationError { throw CancellationError() }
            catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
            catch { lastError = error }
        }

        throw lastError
    }

    static func decodePlayInfo(_ result: BiliJSON, cid: Int, quality: Int?) throws -> PlayInfo {
        let playURL = result["video_info"].object == nil ? result : result["video_info"]
        let clips = playURL["clip_info_list"].items ?? result["clip_info_list"].items ?? []
        let chapterSkips = clips.enumerated().compactMap { index, clip -> SponsorSegment? in
            let category: SponsorCategory
            switch clip["clipType"].text {
            case "CLIP_TYPE_OP": category = .intro
            case "CLIP_TYPE_ED": category = .outro
            default: return nil
            }
            guard let start = clip["start"].double, let end = clip["end"].double,
                  start.isFinite, end.isFinite, start >= 0, end > start else { return nil }
            return SponsorSegment(id: "pgc-\(index)", category: category, start: start, end: end, isCommunity: false)
        }
        let acceptQuality = (playURL["accept_quality"].items ?? []).compactMap(\.int)
        let acceptDesc = (playURL["accept_description"].items ?? []).map { $0.text ?? "" }

        // 0. 优先解析 DASH 音视频分离流（支持 1080P+ / 4K / HDR）
        if let picked = BilibiliDashParser.selectSource(from: playURL, preferredQuality: quality) {
            let firstDurl = playURL["durl"].items?.first
            let durlURL = firstDurl?["url"].mediaURL
            let durlBackups = (firstDurl?["backup_url"].items ?? []).compactMap(\.mediaURL)
            return PlayInfo(
                url: durlURL,
                backupURLs: durlBackups,
                cid: cid,
                quality: picked.actualQuality,
                acceptQuality: acceptQuality,
                acceptDesc: acceptDesc,
                subtitles: [],
                dash: picked.source,
                chapterSkips: chapterSkips
            )
        }

        // 1. 优先解析 `durl`（兼容单段或多段，取首段及备用地址）
        if let segments = playURL["durl"].items, !segments.isEmpty,
           let url = segments[0]["url"].mediaURL {
            let backups = (segments[0]["backup_url"].items ?? []).compactMap(\.mediaURL)
            return PlayInfo(
                url: url,
                backupURLs: backups,
                cid: cid,
                quality: playURL["quality"].int ?? quality ?? 64,
                acceptQuality: acceptQuality,
                acceptDesc: acceptDesc,
                subtitles: [],
                chapterSkips: chapterSkips
            )
        }

        // 2. 兼容 `/pgc/player/web/v2/playurl` 与 `/ogv/player/playview` 返回的 `durls`（按画质分组）
        if let durlGroups = playURL["durls"].items, !durlGroups.isEmpty {
            let preferred = quality ?? playURL["quality"].int ?? 80
            let chosen = durlGroups.first(where: { $0["quality"].int == preferred })
                ?? durlGroups.max(by: { ($0["quality"].int ?? 0) < ($1["quality"].int ?? 0) })
                ?? durlGroups[0]
            if let segs = chosen["durl"].items, !segs.isEmpty,
               let url = segs[0]["url"].mediaURL {
                let backups = (segs[0]["backup_url"].items ?? []).compactMap(\.mediaURL)
                return PlayInfo(
                    url: url,
                    backupURLs: backups,
                    cid: cid,
                    quality: chosen["quality"].int ?? playURL["quality"].int ?? quality ?? 64,
                    acceptQuality: acceptQuality,
                    acceptDesc: acceptDesc,
                    subtitles: [],
                    chapterSkips: chapterSkips
                )
            }
        }

        throw ServiceError.unavailable
    }

    func following(type: Int, status: PGCFollowStatus?, page: Int) async throws -> CursorPage<PGCSeasonSummary, Int> {
        guard [1, 2].contains(type), (1...Int.max / 20).contains(page) else { throw ServiceError.invalidInput }
        let session = try await api.account.snapshot()
        var params = ["vmid": String(session.mid), "type": String(type), "pn": String(page), "ps": "20"]
        params["follow_status"] = status.map { String($0.rawValue) }
        let result = try await api.request("/x/space/bangumi/follow/list", query: params,
                                           expectedGeneration: session.generation)
        guard let total = result["total"].int else { throw ServiceError.invalidResponse }
        return CursorPage(items: summaries(result["list"].items ?? []), next: page * 20 < total ? page + 1 : nil)
    }

    func followState(seasonID: Int) async throws -> Bool {
        try await followState(seasonID: seasonID, generation: nil)
    }

    func setFollowing(_ following: Bool, seasonID: Int) async throws -> Bool {
        guard seasonID > 0 else { throw ServiceError.invalidInput }
        let session = try await api.account.snapshot()
        let action = following ? "add" : "del"
        _ = try await api.request("/pgc/web/follow/\(action)", form: ["season_id": String(seasonID)],
                                  expectedGeneration: session.generation)
        return following
    }

    func setFollowStatus(_ status: PGCFollowStatus, seasonID: Int) async throws {
        guard seasonID > 0 else { throw ServiceError.invalidInput }
        _ = try await api.request("/pgc/web/follow/status/update",
                                  form: ["season_id": String(seasonID), "status": String(status.rawValue)])
    }

    private func followState(seasonID: Int, generation: Int?) async throws -> Bool {
        guard seasonID > 0 else { throw ServiceError.invalidInput }
        let result = try await api.request("/pgc/view/web/season/user/status",
                                           query: ["season_id": String(seasonID)], expectedGeneration: generation)
        guard let follow = result["follow"].flag else { throw ServiceError.invalidResponse }
        return follow
    }

    private func publicRead(_ path: String, _ query: [String: String], signed: Bool = false,
                            generation expectedGeneration: Int? = nil) async throws -> BiliJSON {
        let generation = await api.account.generation
        if let expectedGeneration, expectedGeneration != generation { throw CancellationError() }
        switch await api.account.state {
        case .authenticated:
            return try await api.request(path, query: query, signed: signed, expectedGeneration: generation)
        case .expired, .guest, .restoring:
            let result = try await api.account.transport.request(path, query: query, signed: signed)
            try await api.account.check(generation)
            return result.data
        }
    }

    private func summaries(_ rows: [BiliJSON]) -> [PGCSeasonSummary] {
        var seen = Set<Int>()
        return rows.compactMap(PGCSeasonSummary.init).filter { seen.insert($0.id).inserted }
    }
}
