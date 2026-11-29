import Foundation

nonisolated enum SponsorCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case sponsor, selfpromo, interaction, intro, outro, preview, padding, filler
    case poiHighlight = "poi_highlight"
    case offTopicMusic = "music_offtopic"
    case jumpscare, exclusiveAccess = "exclusive_access"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sponsor: "恰饭/赞助"
        case .selfpromo: "自我推广"
        case .interaction: "三连提醒"
        case .intro: "片头"
        case .outro: "片尾"
        case .preview: "预览/回顾"
        case .padding: "填充内容"
        case .filler: "离题闲聊"
        case .poiHighlight: "精彩时刻"
        case .offTopicMusic: "非音乐片段"
        case .jumpscare: "惊吓片段"
        case .exclusiveAccess: "品牌合作"
        }
    }

    var defaultAction: String { self == .poiHighlight ? "poi" : self == .exclusiveAccess ? "full" : "skip" }
}

nonisolated enum SponsorSkipMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case off, markers, manual, once, always
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: "关闭"
        case .markers: "仅显示标记"
        case .manual: "手动跳过"
        case .once: "自动跳过一次"
        case .always: "每次自动跳过"
        }
    }
}

nonisolated enum SponsorWatermarkKind: Equatable, Sendable {
    case exclusiveAccess
    case sponsor

    var message: String {
        switch self {
        case .exclusiveAccess:
            "本视频为独家抢先体验"
        case .sponsor:
            "本视频包含赞助内容"
        }
    }
}

nonisolated struct SponsorSegment: Identifiable, Equatable, Sendable {
    let id: String
    let category: SponsorCategory
    let start: Double
    let end: Double
    var action = "skip"
    var isCommunity = true

    func contains(_ time: Double) -> Bool {
        action == "skip" && time >= start && time < end
    }

    /// 手动跳过按钮的展示窗口：从片段起点前 1.5 秒开始（最早在视频第 2 秒出现），持续至片段终点。
    func shouldOfferSkipButton(at time: Double) -> Bool {
        guard action == "skip", end > start else { return false }
        let appearTime = max(2.0, start - 1.5)
        return time >= appearTime && time < end
    }

    func skipButtonTitle(videoDuration: Double = 0) -> String {
        switch category {
        case .sponsor, .selfpromo:
            return "跳过推广"
        case .intro:
            return "跳过片头"
        case .outro:
            return "跳过片尾"
        case .padding:
            if videoDuration > 0 && end >= videoDuration - 15 {
                return "跳过片尾"
            }
            return "跳过片头"
        default:
            return "跳过\(category.title)"
        }
    }
}

nonisolated struct SponsorBlockClient: Sendable {
    static let defaultServer = "https://www.bsbsb.top"
    let server: String

    struct ResponseError: LocalizedError {
        let status: Int
        var errorDescription: String? { "内容跳过服务请求失败（HTTP \(status)）" }
    }

    private struct Row: Decodable {
        let UUID: String?
        let category: String?
        let segment: [Double]?
        let actionType: String?

        init(from decoder: any Decoder) throws {
            let fields = try? decoder.container(keyedBy: CodingKeys.self)
            UUID = try? fields?.decode(String.self, forKey: .UUID)
            category = try? fields?.decode(String.self, forKey: .category)
            segment = try? fields?.decode([Double].self, forKey: .segment)
            actionType = try? fields?.decode(String.self, forKey: .actionType)
        }

        private enum CodingKeys: String, CodingKey {
            case UUID, category, segment, actionType
        }
    }

    static func decodeSegments(_ data: Data) throws -> [SponsorSegment] {
        let rows = try JSONDecoder().decode([Row].self, from: data)
        var ids = Set<String>()
        return rows.compactMap { row in
            guard let id = row.UUID, !id.isEmpty,
                  let category = row.category.flatMap(SponsorCategory.init(rawValue:)),
                  let times = row.segment, times.count == 2,
                  times.allSatisfy(\.isFinite), times[0] >= 0, times[1] >= times[0] else { return nil }
            let action = row.actionType ?? category.defaultAction
            guard ["skip", "poi", "full"].contains(action),
                  action != "skip" || times[0] < times[1],
                  ids.insert(id).inserted else { return nil }
            return SponsorSegment(id: id, category: category, start: times[0], end: times[1], action: action)
        }
        .sorted { $0.start < $1.start }
    }

    func segments(bvid: String, cid: Int) async throws -> [SponsorSegment] {
        let query = [URLQueryItem(name: "videoID", value: bvid), URLQueryItem(name: "cid", value: String(cid))]
        let (data, status) = try await request("skipSegments", query: query)
        if status == 404 { return [] }
        try Self.validate(status)
        return try Self.decodeSegments(data)
    }

    func submit(bvid: String, cid: Int, duration: Double, category: SponsorCategory,
                start: Double, end: Double, userID: String) async throws {
        guard bvid.hasPrefix("BV"), cid > 0, !userID.isEmpty,
              duration.isFinite, duration > 0,
              start.isFinite, end.isFinite, start >= 0, end <= duration else { throw URLError(.badURL) }
        let action = category.defaultAction
        let validRange = switch action {
        case "full": start == 0 && end == 0
        case "poi": start == end
        default: start < end
        }
        guard validRange else { throw URLError(.badURL) }
        let (_, status) = try await request("skipSegments", body: [
            "videoID": bvid, "cid": String(cid), "userID": userID,
            "videoDuration": duration, "userAgent": "iPili",
            "segments": [["segment": [start, end], "category": category.rawValue, "actionType": action]]
        ])
        try Self.validate(status)
    }

    func vote(id: String, userID: String, type: Int? = nil, category: SponsorCategory? = nil) async throws {
        guard !id.isEmpty, !userID.isEmpty, (type == nil) != (category == nil),
              type == nil || type == 0 || type == 1 else { throw URLError(.badURL) }
        var query = [URLQueryItem(name: "UUID", value: id), URLQueryItem(name: "userID", value: userID)]
        if let type { query.append(.init(name: "type", value: String(type))) }
        if let category { query.append(.init(name: "category", value: category.rawValue)) }
        let (_, status) = try await request("voteOnSponsorTime", query: query, body: [:])
        try Self.validate(status)
    }

    func track(id: String) async {
        _ = try? await request("viewedVideoSponsorTime", body: ["UUID": id])
    }

    private static func validate(_ status: Int) throws {
        guard (200..<300).contains(status) else { throw ResponseError(status: status) }
    }

    private func request(_ endpoint: String, query: [URLQueryItem] = [],
                         body: [String: Any]? = nil) async throws -> (Data, Int) {
        guard let base = URL(string: server), base.scheme == "https", base.host != nil,
              base.user == nil, base.password == nil, base.query() == nil, base.fragment() == nil,
              var components = URLComponents(url: base.appending(path: "api").appending(path: endpoint),
                                             resolvingAgainstBaseURL: false) else { throw URLError(.badURL) }
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http.statusCode)
    }
}

nonisolated struct SponsorPlaybackSettings: Equatable, Sendable {
    let enabled: Bool
    let server: String
    let modes: [String: SponsorSkipMode]
    let trackSkips: Bool
    let pgcMode: PGCSkipBehaviorOption

    init(_ preferences: ContentPreferences) {
        enabled = preferences.enableSponsorBlock
        server = preferences.sponsorBlockServer
        modes = preferences.sponsorSkipModes
        trackSkips = preferences.sponsorTrackSkips
        pgcMode = preferences.pgcSkipType
    }

    func mode(for segment: SponsorSegment) -> SponsorSkipMode {
        if !segment.isCommunity {
            switch pgcMode {
            case .off: return .off
            case .manual: return .manual
            case .autoSkip: return .always
            }
        }
        guard enabled else { return .off }
        return modes[segment.category.rawValue] ?? Self.defaultMode(for: segment.category)
    }

    static func defaultMode(for category: SponsorCategory) -> SponsorSkipMode {
        .manual
    }
}
