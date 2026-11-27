import Foundation

nonisolated struct PGCSeasonSummary: Identifiable, Sendable {
    let id: Int
    let title: String
    let cover: URL?
    let subtitle: String?

    init?(_ row: BiliJSON) {
        guard let id = row["season_id"].int, id > 0, let title = row["title"].text else { return nil }
        self.id = id
        self.title = title
        cover = row["cover"].mediaURL
        subtitle = row["index_show"].text
    }
}

nonisolated struct PGCEpisode: Identifiable, Hashable, Sendable {
    let id: Int
    let cid: Int
    let title: String
    let cover: URL?
    let bvid: String?

    init?(_ row: BiliJSON) {
        guard let id = row["id"].int ?? row["ep_id"].int, id > 0,
              let cid = row["cid"].int, cid > 0 else { return nil }
        self.id = id
        self.cid = cid
        title = row["long_title"].text.flatMap { $0.isEmpty ? nil : $0 } ?? row["title"].text ?? ""
        cover = row["cover"].mediaURL
        bvid = row["bvid"].text
    }
}

nonisolated struct PGCSeason: Sendable {
    let summary: PGCSeasonSummary
    let synopsis: String
    let episodes: [PGCEpisode]
}

nonisolated struct PGCTimelineDay: Identifiable, Sendable {
    nonisolated struct Entry: Identifiable, Sendable {
        let id: Int
        let seasonID: Int?
        let title: String
        let cover: URL?
        let publication: String?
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
                return .init(id: id, seasonID: value["season_id"].int, title: title,
                             cover: value["cover"].mediaURL, publication: value["pub_time"].text)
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
        guard let summary = PGCSeasonSummary(result) else { throw ServiceError.invalidResponse }
        let sections = (result["section"].items ?? []).flatMap { $0["episodes"].items ?? [] }
        var seen = Set<Int>()
        let episodes = ((result["episodes"].items ?? []) + sections).compactMap(PGCEpisode.init)
            .filter { seen.insert($0.id).inserted }
        return PGCSeason(summary: summary, synopsis: result["evaluate"].text ?? "", episodes: episodes)
    }

    func playInfo(for episode: PGCEpisode, quality: Int?) async throws -> PlayInfo {
        var query = [
            "ep_id": String(episode.id), "cid": String(episode.cid), "qn": String(quality ?? 80),
            "fnval": "1", "fnver": "0", "platform": "html5", "high_quality": "1", "fourk": "1",
        ]
        query["bvid"] = episode.bvid
        let primary = query.merging(["biz_type": "ogv", "scene": "normal", "from_client": "BROWSER",
                                     "drm_tech_type": "0", "app_id": "100"]) { current, _ in current }
        let generation = await api.account.generation
        do {
            let result = try await publicRead("/ogv/player/playview", primary, signed: true,
                                              generation: generation)
            return try Self.decodePlayInfo(result, cid: episode.cid, quality: quality)
        } catch ServiceError.unavailable {
            // 旧接口可能提供原生播放器可读取的单文件流。
        } catch ServiceError.rejected(let code, _) where code == -404 || code == 404 {
            // 接口未提供该资源时尝试旧接口。
        }
        let fallback = try await publicRead("/pgc/player/web/v2/playurl", query, signed: true,
                                            generation: generation)
        return try Self.decodePlayInfo(fallback, cid: episode.cid, quality: quality)
    }

    static func decodePlayInfo(_ result: BiliJSON, cid: Int, quality: Int?) throws -> PlayInfo {
        let playURL = result["video_info"].object == nil ? result : result["video_info"]
        guard let segments = playURL["durl"].items, segments.count == 1,
              let url = segments[0]["url"].mediaURL else { throw ServiceError.unavailable }
        let segment = segments[0]
        return PlayInfo(url: url, backupURLs: (segment["backup_url"].items ?? []).compactMap(\.mediaURL),
                        cid: cid, quality: playURL["quality"].int ?? quality ?? 64,
                        acceptQuality: (playURL["accept_quality"].items ?? []).compactMap(\.int),
                        acceptDesc: (playURL["accept_description"].items ?? []).map { $0.text ?? "" },
                        subtitles: [])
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
        do { return try await followState(seasonID: seasonID, generation: session.generation) }
        catch is CancellationError { throw CancellationError() }
        catch ServiceError.sessionExpired { throw ServiceError.sessionExpired }
        catch { throw ServiceError.outcomeUnknown }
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
