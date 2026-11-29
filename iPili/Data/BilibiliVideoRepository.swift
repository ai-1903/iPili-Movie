//
//  BilibiliVideoRepository.swift
//  iPili
//
//  基于 PiliPlus 接口实现的真实 B 站数据仓库（游客态开箱即用）。
//

import Foundation

nonisolated struct BilibiliVideoRepository: VideoRepository {
    private let client: BilibiliAPIClient

    private let accountAPI: SignedInAPI?
    private let library: LibraryService?
    private let settings: SettingsStore?

    init(client: BilibiliAPIClient = .shared, accountAPI: SignedInAPI? = nil,
         library: LibraryService? = nil, settings: SettingsStore? = nil) {
        self.client = client
        self.accountAPI = accountAPI
        self.library = library
        self.settings = settings
    }

    // MARK: - UP 头像补全

    /// App / 桌面端推荐条目不自带头像字段（App feed 的 `args` 只有 `up_id` / `up_name`），
    /// 这里用公开的 card 接口按 mid 补全，避免首页卡片只剩灰色占位。
    private func hydratedFaces(_ videos: [Video], source: RcmdSourceOption) async -> [Video] {
        guard source != .web else { return videos }
        let missing = Set(videos.compactMap { video -> Int? in
            guard (video.owner.face ?? "").isEmpty, video.owner.mid > 0 else { return nil }
            return video.owner.mid
        })
        guard !missing.isEmpty else { return videos }

        let cache = UPFaceCache.shared
        var faces: [Int: String] = [:]
        var pending: [Int] = []
        for mid in missing.sorted() {
            if let cached = await cache.face(for: mid) { faces[mid] = cached } else { pending.append(mid) }
        }

        if !pending.isEmpty {
            let fetched = await withTaskGroup(of: (Int, String?).self, returning: [Int: String].self) { group in
                for mid in pending {
                    group.addTask { (mid, await Self.fetchUPFace(mid: mid, client: client)) }
                }
                var found: [Int: String] = [:]
                for await (mid, face) in group {
                    if let face { found[mid] = face }
                }
                return found
            }
            for (mid, face) in fetched {
                faces[mid] = face
                await cache.store(face, for: mid)
            }
        }

        return Self.applyingFaces(faces, to: videos)
    }

    /// 仅替换缺少头像的条目；已有头像或 UP 未知（mid == 0）的条目保持原样。
    static func applyingFaces(_ faces: [Int: String], to videos: [Video]) -> [Video] {
        guard !faces.isEmpty else { return videos }
        return videos.map { video in
            guard (video.owner.face ?? "").isEmpty, video.owner.mid > 0,
                  let face = faces[video.owner.mid] else { return video }
            return video.replacingOwnerFace(face)
        }
    }

    /// 单个 UP 头像查询；2 秒内没有结果就放弃，避免拖慢首页首屏。
    private static func fetchUPFace(mid: Int, client: BilibiliAPIClient) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask {
                guard let data: BiliJSON = try? await client.getData(
                    path: "/x/web-interface/card", params: ["mid": String(mid)]
                ) else { return nil }
                return data["card"]["face"].mediaURL?.absoluteString
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(2))
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
    }

    private func visible(_ videos: [Video]) async -> [Video] {
        guard let library else { return videos }
        let ids = await library.filterIDs()
        return videos.filter { !ids.contains($0.owner.mid) }
    }

    // MARK: - 首页 Today 推荐流

    func recommendedVideos(page: Int) async throws -> [Video] {
        let context = await MainActor.run {
            (
                source: settings?.preferences.rcmdSource ?? .web,
                generation: accountAPI?.account.generation,
                session: try? accountAPI?.account.snapshot()
            )
        }
        let request = HomeRecommendationRequest(source: context.source, page: page)

        let videos: [Video]
        do {
            let data: BiliJSON
            if request.source == .app {
                let transport = await accountAPI?.account.transport ?? BiliAccountTransport()
                let buvid = await accountAPI?.account.appAuth.buvid
                let accessKey = context.session?.accessKey
                data = try await transport.appSignedGet(
                    request.path, query: request.query, accessKey: accessKey,
                    cookies: accessKey?.isEmpty == false ? nil : context.session?.cookies,
                    buvid: buvid
                )
            } else if let accountAPI, let session = context.session {
                data = try await accountAPI.request(
                    request.path, query: request.query, signed: true, expectedGeneration: session.generation
                )
            } else {
                data = try await client.getData(path: request.path, params: request.query, signWBI: true)
            }
            videos = request.videos(from: data)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            videos = []
        }

        try await checkRecommendationContext(source: context.source, generation: context.generation)
        if !videos.isEmpty {
            var result = await visible(videos)
            result = await hydratedFaces(result, source: request.source)
            try await checkRecommendationContext(source: context.source, generation: context.generation)
            return result
        }

        let popular: PopularListData = try await client.getData(
            path: "/x/web-interface/popular",
            params: ["pn": String(max(1, page)), "ps": "20"]
        )
        let result = await visible((popular.list ?? []).compactMap { $0.toVideo() })
        try await checkRecommendationContext(source: context.source, generation: context.generation)
        return result
    }

    private func checkRecommendationContext(source: RcmdSourceOption, generation: Int?) async throws {
        try Task.checkCancellation()
        if let generation {
            try await accountAPI?.account.check(generation)
        }
        if let settings, await settings.preferences.rcmdSource != source {
            throw CancellationError()
        }
    }

    // MARK: - 视频搜索

    func searchVideos(matching query: String) async throws -> [Video] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let data: SearchTypeData = try await client.getData(
            path: "/x/web-interface/wbi/search/type",
            params: [
                "search_type": "video",
                "keyword": trimmed,
                "page": "1",
                "page_size": "20",
            ],
            signWBI: true
        )
        return await visible((data.result ?? []).compactMap { $0.toVideo() })
    }

    // MARK: - 视频详情（WBI 优先，失败自动回退标准接口）

    func videoDetail(bvid: String) async throws -> Video {
        var resolved: Video
        if let data: VideoDetailDTO = try? await client.getData(
            path: "/x/web-interface/wbi/view",
            params: ["bvid": bvid],
            signWBI: true
        ) {
            resolved = data.toVideo()
        } else {
            let fallback: VideoDetailDTO = try await client.getData(
                path: "/x/web-interface/view",
                params: ["bvid": bvid],
                signWBI: false
            )
            resolved = fallback.toVideo()
        }

        // 仅当主详情接口未返回任何分 P 时，才通过 `/x/player/pagelist` 补齐，避免单 P 视频多一次串行网络等待
        if resolved.pages.isEmpty {
            let pic = resolved.pic
            if let api = accountAPI, let snapshot = try? await api.account.snapshot(),
               let rawPages = try? await api.request(
                   "/x/player/pagelist",
                   query: ["bvid": bvid],
                   signed: false,
                   expectedGeneration: snapshot.generation
               ),
               let items = rawPages.items, items.count > resolved.pages.count {
                resolved.pages = items.enumerated().compactMap { idx, row in
                    guard let cid = row["cid"].int else { return nil }
                    let pageNum = row["page"].int ?? (idx + 1)
                    let part = row["part"].text
                    return VideoPage(
                        cid: cid,
                        page: pageNum,
                        part: (part?.isEmpty == false ? part! : "P\(pageNum)"),
                        duration: row["duration"].int ?? 0,
                        firstFrame: row["first_frame"].mediaURL?.absoluteString ?? pic
                    )
                }
            } else if let pageDTOs: [VideoPageDTO] = try? await client.getData(
                path: "/x/player/pagelist",
                params: ["bvid": bvid],
                signWBI: false
            ), pageDTOs.count > resolved.pages.count {
                resolved.pages = pageDTOs.map {
                    VideoPage(
                        cid: $0.cid,
                        page: $0.page,
                        part: ($0.part?.isEmpty == false ? $0.part! : "P\($0.page)"),
                        duration: $0.duration ?? 0,
                        firstFrame: BilibiliConstants.normalizedHTTPSURL(from: $0.firstFrame)?.absoluteString ?? pic
                    )
                }
            }
        }
        return resolved
    }

    // MARK: - UP 主名片

    func memberCard(mid: Int) async throws -> MemberCard {
        let data: MemberCardResponseDTO = try await client.getData(
            path: "/x/web-interface/card",
            params: [
                "mid": String(mid),
                "photo": "false",
            ],
            signWBI: false
        )
        return MemberCard(
            mid: Int(data.card?.mid ?? "") ?? mid,
            name: data.card?.name ?? "",
            face: BilibiliConstants.normalizedHTTPSURL(from: data.card?.face)?.absoluteString,
            follower: data.follower ?? 0,
            archiveCount: data.archiveCount ?? 0,
            officialVerify: data.card?.resolvedVerify ?? .none
        )
    }

    // MARK: - 互动关系

    func videoRelation(bvid: String) async throws -> VideoRelation {
        guard let library else { return VideoRelation() }
        do { return try await library.relation(for: VideoKey(aid: 0, bvid: bvid)) }
        catch ServiceError.loginRequired { return VideoRelation() }
        catch ServiceError.sessionExpired { return VideoRelation() }
    }

    // MARK: - 播放地址与字幕列表

    func playInfo(bvid: String, cid: Int, quality: Int?) async throws -> PlayInfo {
        async let playURLTask = fetchPlayURL(bvid: bvid, cid: cid, quality: quality)
        // 字幕接口设置 1.5s 宽限上限，避免 `/x/player/wbi/v2` 偶发慢响应拖住视频起播
        async let subtitlesTask: [Subtitle] = await Self.withTimeout(seconds: 1.5, defaultValue: []) {
            (try? await fetchSubtitles(bvid: bvid, cid: cid)) ?? []
        }

        let dto = try await playURLTask
        let subtitles = await subtitlesTask

        let firstDurl = dto.durl?.first
        let mainURL = BilibiliConstants.normalizedHTTPSURL(from: firstDurl?.url)
        let backups = (firstDurl?.backupURL ?? []).compactMap { BilibiliConstants.normalizedHTTPSURL(from: $0) }

        let acceptQuality = dto.acceptQuality ?? []
        let acceptDesc = dto.acceptDescription ?? []
        let actualQuality = dto.selectedDashQuality ?? dto.quality ?? quality ?? acceptQuality.first ?? 64

        return PlayInfo(
            url: mainURL,
            backupURLs: backups,
            cid: cid,
            quality: actualQuality,
            acceptQuality: acceptQuality,
            acceptDesc: acceptDesc,
            subtitles: subtitles,
            dash: dto.dashSource
        )
    }

    private func fetchPlayURL(bvid: String, cid: Int, quality: Int?) async throws -> PlayURLDTO {
        let targetQN = String(quality ?? 80)
        // 参考 PiliPlus `lib/http/video.dart`：优先请求 DASH（fnval=4048）获取 1080P/1080P+/4K，同时保留 durl 兜底与 AirPlay 直连
        let dashParams: [String: String] = [
            "bvid": bvid,
            "cid": String(cid),
            "qn": targetQN,
            "fnval": BilibiliDashParser.dashFnval,
            "fnver": "0",
            "fourk": "1",
            "gaia_source": "pre-load",
            "isGaiaAvoided": "true",
            "web_location": "1315873",
            "try_look": "1",
        ]
        let durlParams: [String: String] = [
            "bvid": bvid,
            "cid": String(cid),
            "qn": targetQN,
            "fnval": "1",
            "fnver": "0",
            "fourk": "1",
            "platform": "html5",
            "high_quality": "1",
            "try_look": "1",
        ]

        if let api = accountAPI, let snapshot = try? await api.account.snapshot() {
            let dashTask = Task<BiliJSON?, Never> {
                try? await api.request(
                    "/x/player/wbi/playurl",
                    query: dashParams,
                    signed: true,
                    expectedGeneration: snapshot.generation
                )
            }
            let durlTask = Task<BiliJSON?, Never> {
                try? await api.request(
                    "/x/player/wbi/playurl",
                    query: durlParams,
                    signed: true,
                    expectedGeneration: snapshot.generation
                )
            }
            let dashData = await dashTask.value
            if let dashData {
                // 若 DASH 已返回，至多再等 300ms 拿 durl 兜底，绝不让慢速 durl 阻塞起播
                let durlData = await Self.withTimeout(seconds: 0.3, defaultValue: nil) {
                    await durlTask.value
                }
                let dto = PlayURLDTO(dashData, preferredQuality: quality, fallbackDurlJSON: durlData)
                if dto.dashSource != nil || dto.durl?.first?.url != nil {
                    durlTask.cancel()
                    return dto
                }
            }
            if let durlData = await durlTask.value {
                return PlayURLDTO(durlData, preferredQuality: quality)
            }
            var fallback = durlParams
            fallback.removeValue(forKey: "platform")
            return try await PlayURLDTO(
                api.request("/x/player/wbi/playurl", query: fallback, signed: true, expectedGeneration: snapshot.generation),
                preferredQuality: quality
            )
        }

        // 游客态：并发请求 DASH 与 durl，DASH 就绪后至多等 300ms 获取 durl 兜底
        let guestDashTask = Task<PlayURLDTO?, Never> {
            try? await client.getData(
                path: "/x/player/wbi/playurl",
                params: dashParams,
                signWBI: true
            )
        }
        let guestDurlTask = Task<PlayURLDTO?, Never> {
            try? await client.getData(
                path: "/x/player/wbi/playurl",
                params: durlParams,
                signWBI: true
            )
        }
        if let dashDTO = await guestDashTask.value {
            let durlDTO = await Self.withTimeout(seconds: 0.3, defaultValue: nil) {
                await guestDurlTask.value
            }
            let resolved = dashDTO.resolvingDash(preferredQuality: quality, fallbackDurl: durlDTO?.durl)
            if resolved.dashSource != nil || resolved.durl?.first?.url != nil {
                guestDurlTask.cancel()
                return resolved
            }
        }
        if let durlDTO = await guestDurlTask.value, let url = durlDTO.durl?.first?.url, !url.isEmpty {
            return durlDTO
        }

        var fallback = durlParams
        fallback.removeValue(forKey: "platform")
        return try await client.getData(
            path: "/x/player/wbi/playurl",
            params: fallback,
            signWBI: true
        )
    }

    private static func withTimeout<T: Sendable>(
        seconds: Double,
        defaultValue: T,
        operation: @escaping @Sendable () async -> T
    ) async -> T {
        await withTaskGroup(of: T.self) { group in
            group.addTask {
                await operation()
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(seconds))
                return defaultValue
            }
            let first = await group.next() ?? defaultValue
            group.cancelAll()
            return first
        }
    }

    private func fetchSubtitles(bvid: String, cid: Int) async throws -> [Subtitle] {
        let params = ["bvid": bvid, "cid": String(cid)]
        // 优先走登录态 SignedInAPI（B 站 AI 字幕与多语言字幕通常仅在登录态返回）
        if let accountAPI,
           let json = try? await accountAPI.request("/x/player/wbi/v2", query: params, signed: true) {
            let rows = json["subtitle"]["subtitles"].items ?? []
            let signedInSubs = rows.enumerated().compactMap { index, item -> Subtitle? in
                guard let url = item["subtitle_url"].mediaURL else { return nil }
                return Subtitle(
                    id: item["id"].int ?? (index + 1),
                    lan: item["lan"].text ?? "",
                    lanDoc: item["lan_doc"].text ?? item["lan"].text ?? "字幕",
                    url: url,
                    cues: []
                )
            }
            if !signedInSubs.isEmpty { return signedInSubs }
        }
        let data: PlayerV2DTO = try await client.getData(
            path: "/x/player/wbi/v2",
            params: params,
            signWBI: true
        )
        return (data.subtitle?.subtitles ?? []).enumerated().compactMap { index, item in
            guard let url = BilibiliConstants.normalizedHTTPSURL(from: item.subtitleURL) else { return nil }
            return Subtitle(
                id: item.id ?? (index + 1),
                lan: item.lan ?? "",
                lanDoc: item.lanDoc ?? item.lan ?? "字幕",
                url: url,
                cues: []
            )
        }
    }

    // MARK: - 字幕文件内容

    func subtitleCues(from url: URL) async throws -> [SubtitleCue] {
        let data = try await client.fetchExternalData(from: url)
        let decoded = try JSONDecoder().decode(SubtitleFileDTO.self, from: data)
        return (decoded.body ?? []).map {
            SubtitleCue(from: $0.from, to: $0.to, content: $0.content)
        }
    }

    // MARK: - 弹幕分片（6 分钟一片，Protobuf）

    func danmakuSegment(cid: Int, segmentIndex: Int) async throws -> [DanmakuItem] {
        if let mobile = try? await client.mobileDanmakuSegment(cid: cid, segmentIndex: max(1, segmentIndex)) {
            let reply = DanmakuProtobufDecoder.decode(mobile)
            if reply.isClosed { return [] }
            if !reply.items.isEmpty { return reply.items }
        }
        try Task.checkCancellation()
        let params: [String: String] = [
            "type": "1",
            "oid": String(cid),
            "segment_index": String(max(1, segmentIndex)),
        ]
        // 优先走 WBI 签名分片接口（避免游客非签名接口弹幕量被限流）
        if let wbiData = try? await client.getRawData(
            path: "/x/v2/dm/wbi/web/seg.so",
            params: params,
            signWBI: true
        ) {
            let reply = DanmakuProtobufDecoder.decode(wbiData)
            if !reply.isClosed && !reply.items.isEmpty {
                return reply.items
            }
        }
        let data = try await client.getRawData(
            path: "/x/v2/dm/web/seg.so",
            params: params,
            signWBI: false
        )
        let reply = DanmakuProtobufDecoder.decode(data)
        return reply.isClosed ? [] : reply.items
    }

    // MARK: - 相关视频

    func relatedVideos(bvid: String, cursor: Int) async throws -> Page<Video> {
        guard cursor == 0 else {
            return Page(items: [], next: cursor, isEnd: true)
        }
        let items: [ArchiveVideoDTO] = try await client.getData(
            path: "/x/web-interface/archive/related",
            params: ["bvid": bvid],
            signWBI: false
        )
        let videos = await visible(items.compactMap { $0.toVideo() })
        return Page(items: videos, next: videos.count, isEnd: true)
    }

    // MARK: - 评论区（已登录走 SignedInAPI `/x/v2/reply`，游客走无 Cookie `/x/v2/reply/main`，彻底解除 3 条限制）

    func replies(
        aid: Int,
        bvid: String,
        sort: ReplySortMode,
        cursor: Int,
        nextOffset: String?
    ) async throws -> Page<Reply> {
        let pageNum = max(1, cursor + 1)

        // 1. 已登录：参照 PiliPlus ReplyHttp.replyList，携带登录态 Cookie 请求 `/x/v2/reply`（每页 20 条）
        if let accountAPI,
           let data = try? await accountAPI.request(
            "/x/v2/reply",
            query: [
                "oid": String(aid),
                "type": "1",
                "sort": sort == .hot ? "2" : "0",
                "pn": String(pageNum),
                "ps": "20",
            ]
           ) {
            return Self.parseSignedInReplyPage(data, pageNum: pageNum)
        }

        // 2. 游客态：参照 PiliPlus ReplyHttp.replyList，以空 Cookie 请求 `/x/v2/reply/main` 避免游客 Cookie 3 条限流
        let offsetValue = nextOffset ?? ""
        let paginationDict: [String: String] = ["offset": offsetValue]
        let paginationData = try JSONSerialization.data(withJSONObject: paginationDict)
        let paginationStr = String(decoding: paginationData, as: UTF8.self)

        if let data: ReplyMainDTO = try? await client.getData(
            path: "/x/v2/reply/main",
            params: [
                "oid": String(aid),
                "type": "1",
                "mode": String(sort.rawValue),
                "pagination_str": paginationStr,
            ],
            signWBI: false,
            includeCookie: false
        ) {
            return mapReplyMain(data, offsetValue: offsetValue, cursor: cursor)
        }

        // 3. 兜底：无 Cookie 经典分页接口 `/x/v2/reply`
        let legacy: ReplyLegacyDTO = try await client.getData(
            path: "/x/v2/reply",
            params: [
                "oid": String(aid),
                "type": "1",
                "sort": sort == .hot ? "2" : "0",
                "pn": String(pageNum),
                "ps": "20",
            ],
            signWBI: false,
            includeCookie: false
        )
        let items = (legacy.replies ?? []).map { $0.toReply() }
        let total = legacy.page?.count ?? items.count
        let isEnd = items.isEmpty || (pageNum * 20 >= total)
        return Page(items: items, next: pageNum, isEnd: isEnd, nextOffset: nil, allCount: total)
    }

    // MARK: - 楼中楼嵌套评论（`/x/v2/reply/reply`）

    func subReplies(aid: Int, rootRPID: Int, page: Int) async throws -> Page<Reply> {
        let safePage = max(1, page)
        let params: [String: String] = [
            "oid": String(aid),
            "type": "1",
            "root": String(rootRPID),
            "pn": String(safePage),
            "ps": "20",
            "sort": "1",
        ]
        if let accountAPI,
           let data = try? await accountAPI.request("/x/v2/reply/reply", query: params, csrfInQuery: false) {
            return Self.parseSignedInReplyPage(data, pageNum: safePage)
        }
        let data: SubReplyDTO = try await client.getData(
            path: "/x/v2/reply/reply",
            params: params,
            signWBI: false,
            includeCookie: false
        )
        let items = (data.replies ?? []).map { $0.toReply() }
        let total = data.page?.count ?? items.count
        let size = max(1, data.page?.size ?? 20)
        let isEnd = items.isEmpty || (safePage * size >= total)
        return Page(items: items, next: safePage + 1, isEnd: isEnd, allCount: total)
    }

    static func parseSignedInReplyPage(_ data: BiliJSON, pageNum: Int) -> Page<Reply> {
        var combined: [Reply] = []
        var seen = Set<Int>()
        if pageNum == 1 {
            let tops = (data["upper"]["top"].object != nil ? [data["upper"]["top"]] : [])
                + (data["top_replies"].items ?? [])
            for row in tops {
                if let reply = parseBiliJSONReply(row), seen.insert(reply.rpid).inserted {
                    combined.append(reply)
                }
            }
        }
        for row in data["replies"].items ?? [] {
            if let reply = parseBiliJSONReply(row), seen.insert(reply.rpid).inserted {
                combined.append(reply)
            }
        }
        let pageSize = max(1, data["page"]["size"].int ?? 20)
        let total = data["page"]["count"].int ?? combined.count
        let rawCount = data["replies"].items?.count ?? 0
        let isEnd = rawCount == 0 || (pageNum * pageSize >= total)
        return Page(items: combined, next: pageNum, isEnd: isEnd, nextOffset: nil, allCount: total)
    }

    static func parseBiliJSONReply(_ row: BiliJSON) -> Reply? {
        guard let rpid = row["rpid"].int else { return nil }
        let member = row["member"]
        let midStr = member["mid"].text ?? member["mid"].integer.map(String.init) ?? "0"
        let contentObj = row["content"]
        var emotes: [String: URL] = [:]
        if let emoteDict = contentObj["emote"].object {
            for (key, value) in emoteDict {
                if let url = value["gif_url"].mediaURL ?? value["url"].mediaURL {
                    emotes[key] = url
                }
            }
        }
        let pictures = (contentObj["pictures"].items ?? []).compactMap { $0["img_src"].mediaURL }
        var jumpURLs: [String: ReplyJumpLink] = [:]
        if let jumpDict = contentObj["jump_url"].object {
            for (key, value) in jumpDict {
                let title = value["title"].text ?? key
                let rawURL = value["url"].text ?? key
                let parsedURL = BilibiliConstants.normalizedHTTPSURL(from: rawURL) ?? URL(string: rawURL)
                let isSearch = (value["extra"]["is_word_search"].flag ?? false)
                    || (value["extra"]["is_word_search"].int == 1)
                jumpURLs[key] = ReplyJumpLink(key: key, title: title, url: parsedURL, isWordSearch: isSearch)
            }
        }
        let previews = (row["replies"].items ?? []).compactMap { parseBiliJSONReply($0) }
        let isVIP = (member["vip"]["vipStatus"].int ?? member["vip"]["status"].int ?? 0) == 1
        let verify = OfficialVerifyKind(
            role: member["official_verify"]["role"].int,
            type: member["official_verify"]["type"].int
        )
        return Reply(
            rpid: rpid,
            ctime: row["ctime"].int ?? 0,
            like: row["like"].int ?? 0,
            member: ReplyMember(
                mid: midStr,
                uname: member["uname"].text ?? "匿名用户",
                avatar: member["avatar"].mediaURL?.absoluteString,
                isVIP: isVIP,
                officialVerify: verify
            ),
            content: ReplyContent(
                message: HTMLEntityDecoder.decode(contentObj["message"].text ?? ""),
                emotes: emotes,
                pictures: pictures,
                jumpURLs: jumpURLs
            ),
            location: row["reply_control"]["location"].text,
            subReplyCount: row["rcount"].int ?? previews.count,
            previewReplies: previews,
            isLiked: row["action"].int == 1,
            dialogID: row["dialog"].int,
            parentRPID: row["parent"].int
        )
    }

    private func mapReplyMain(_ data: ReplyMainDTO, offsetValue: String, cursor: Int) -> Page<Reply> {
        var list: [Reply] = []
        var seen = Set<Int>()
        if offsetValue.isEmpty, let tops = data.topReplies {
            for item in tops {
                let mapped = item.toReply()
                if seen.insert(mapped.rpid).inserted {
                    list.append(mapped)
                }
            }
        }
        for item in data.replies ?? [] {
            let mapped = item.toReply()
            if seen.insert(mapped.rpid).inserted {
                list.append(mapped)
            }
        }

        let newOffset = data.cursor?.paginationReply?.nextOffset
        let isEnd = (data.cursor?.isEnd ?? true) || (newOffset?.isEmpty ?? true) || list.isEmpty
        return Page(
            items: list,
            next: data.cursor?.next ?? (cursor + list.count),
            isEnd: isEnd,
            nextOffset: newOffset,
            allCount: data.cursor?.allCount
        )
    }
}

// MARK: - Decodable DTOs

private nonisolated struct OwnerDTO: Decodable, Sendable {
    let mid: Int?
    let name: String?
    let face: String?

    func toOwner() -> Owner {
        Owner(
            mid: mid ?? 0,
            name: name ?? "未知 UP 主",
            face: BilibiliConstants.normalizedHTTPSURL(from: face)?.absoluteString
        )
    }
}

private nonisolated struct StatDTO: Decodable, Sendable {
    let view: Int?
    let danmaku: Int?
    let reply: Int?
    let favorite: Int?
    let coin: Int?
    let share: Int?
    let like: Int?

    func toStat() -> VideoStat {
        VideoStat(
            view: view ?? 0,
            danmaku: danmaku ?? 0,
            reply: reply ?? 0,
            favorite: favorite ?? 0,
            coin: coin ?? 0,
            share: share ?? 0,
            like: like ?? 0
        )
    }
}

private nonisolated struct DimensionDTO: Decodable, Sendable {
    let width: Int?
    let height: Int?

    func toDimension() -> Dimension {
        Dimension(width: width ?? 1920, height: height ?? 1080)
    }
}

private nonisolated struct PopularListData: Decodable, Sendable {
    let list: [ArchiveVideoDTO]?
}

private nonisolated struct ArchiveVideoDTO: Decodable, Sendable {
    let aid: Int?
    let bvid: String?
    let cid: Int?
    let pic: String?
    let title: String?
    let pubdate: Int?
    let desc: String?
    let duration: Int?
    let owner: OwnerDTO?
    let stat: StatDTO?
    let dimension: DimensionDTO?

    func toVideo() -> Video? {
        guard let bvid, !bvid.isEmpty, let title, !title.isEmpty else { return nil }
        return Video(
            bvid: bvid,
            aid: aid ?? 0,
            cid: cid ?? 0,
            pic: BilibiliConstants.normalizedHTTPSURL(from: pic)?.absoluteString,
            title: title,
            pubdate: pubdate ?? 0,
            desc: desc ?? "",
            duration: duration ?? 0,
            owner: owner?.toOwner() ?? Owner(mid: 0, name: "未知 UP 主", face: nil),
            stat: stat?.toStat() ?? VideoStat(view: 0, danmaku: 0, reply: 0, favorite: 0, coin: 0, share: 0, like: 0),
            dimension: dimension?.toDimension() ?? Dimension(width: 1920, height: 1080)
        )
    }
}

private nonisolated struct SearchTypeData: Decodable, Sendable {
    let result: [SearchVideoDTO]?
}

private nonisolated struct SearchVideoDTO: Decodable, Sendable {
    let aid: Int?
    let bvid: String?
    let pic: String?
    let title: String?
    let pubdate: Int?
    let description: String?
    let duration: String?
    let author: String?
    let mid: Int?
    let upic: String?
    let play: Int?
    let danmaku: Int?
    let review: Int?
    let favorites: Int?
    let like: Int?

    func toVideo() -> Video? {
        guard let bvid, !bvid.isEmpty, let rawTitle = title else { return nil }
        let cleanTitle = rawTitle
            .replacingOccurrences(of: "<em class=\"keyword\">", with: "")
            .replacingOccurrences(of: "</em>", with: "")
        return Video(
            bvid: bvid,
            aid: aid ?? 0,
            cid: 0,
            pic: BilibiliConstants.normalizedHTTPSURL(from: pic)?.absoluteString,
            title: cleanTitle,
            pubdate: pubdate ?? 0,
            desc: description ?? "",
            duration: Self.parseDuration(duration ?? ""),
            owner: Owner(
                mid: mid ?? 0,
                name: author ?? "未知 UP 主",
                face: BilibiliConstants.normalizedHTTPSURL(from: upic)?.absoluteString
            ),
            stat: VideoStat(
                view: play ?? 0,
                danmaku: danmaku ?? 0,
                reply: review ?? 0,
                favorite: favorites ?? 0,
                coin: 0,
                share: 0,
                like: like ?? 0
            ),
            dimension: Dimension(width: 1920, height: 1080)
        )
    }

    private static func parseDuration(_ text: String) -> Int {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        switch parts.count {
        case 2: return parts[0] * 60 + parts[1]
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        default: return parts.first ?? 0
        }
    }
}

private nonisolated struct VideoPageDTO: Decodable, Sendable {
    let cid: Int
    let page: Int
    let part: String?
    let duration: Int?
    let firstFrame: String?

    enum CodingKeys: String, CodingKey {
        case cid, page, part, duration
        case firstFrame = "first_frame"
    }
}

private nonisolated struct UGCSeasonDTO: Decodable, Sendable {
    let title: String?
    let sections: [UGCSeasonSectionDTO]?
}

private nonisolated struct UGCSeasonSectionDTO: Decodable, Sendable {
    let id: Int?
    let title: String?
    let episodes: [UGCSeasonEpisodeDTO]?
}

private nonisolated struct UGCSeasonEpisodeDTO: Decodable, Sendable {
    let bvid: String?
    let aid: Int?
    let cid: Int?
    let title: String?
    let arc: UGCSeasonArcDTO?
}

private nonisolated struct UGCSeasonArcDTO: Decodable, Sendable {
    let pic: String?
    let duration: Int?
}

private nonisolated struct VideoStaffDTO: Decodable, Sendable {
    let mid: Int?
    let title: String?
    let name: String?
    let face: String?
    let follower: Int?
    let vip: ReplyVIPDTO?
    let official: OfficialVerifyDTO?

    func toStaff() -> VideoStaff? {
        guard let mid, mid > 0 else { return nil }
        let isVIP = (vip?.vipStatus ?? vip?.status ?? 0) == 1
        return VideoStaff(
            mid: mid,
            title: title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? title! : "合作成员",
            name: name ?? "UP 主",
            face: BilibiliConstants.normalizedHTTPSURL(from: face)?.absoluteString,
            follower: follower ?? 0,
            isVIP: isVIP,
            officialVerify: OfficialVerifyKind(role: official?.role, type: official?.type)
        )
    }
}

private nonisolated struct VideoDetailDTO: Decodable, Sendable {
    let bvid: String
    let aid: Int
    let cid: Int
    let pic: String?
    let title: String
    let pubdate: Int?
    let desc: String?
    let duration: Int?
    let owner: OwnerDTO?
    let stat: StatDTO?
    let dimension: DimensionDTO?
    let pages: [VideoPageDTO]?
    let ugcSeason: UGCSeasonDTO?
    let staff: [VideoStaffDTO]?

    enum CodingKeys: String, CodingKey {
        case bvid, aid, cid, pic, title, pubdate, desc, duration, owner, stat, dimension, pages, staff
        case ugcSeason = "ugc_season"
    }

    func toVideo() -> Video {
        let normalizedPic = BilibiliConstants.normalizedHTTPSURL(from: pic)?.absoluteString
        let mappedPages = (pages ?? []).map {
            VideoPage(
                cid: $0.cid,
                page: $0.page,
                part: ($0.part?.isEmpty == false ? $0.part! : "P\($0.page)"),
                duration: $0.duration ?? 0,
                firstFrame: BilibiliConstants.normalizedHTTPSURL(from: $0.firstFrame)?.absoluteString ?? normalizedPic
            )
        }
        let mappedSections: [UGCSeasonSection] = (ugcSeason?.sections ?? []).enumerated().compactMap { idx, sec in
            let eps = (sec.episodes ?? []).compactMap { ep -> UGCSeasonEpisode? in
                guard let bvid = ep.bvid, !bvid.isEmpty else { return nil }
                return UGCSeasonEpisode(
                    bvid: bvid,
                    aid: ep.aid ?? 0,
                    cid: ep.cid ?? 0,
                    title: ep.title ?? bvid,
                    cover: BilibiliConstants.normalizedHTTPSURL(from: ep.arc?.pic)?.absoluteString,
                    duration: ep.arc?.duration ?? 0
                )
            }
            guard !eps.isEmpty else { return nil }
            let secTitle = (sec.title?.isEmpty == false ? sec.title! : (ugcSeason?.title ?? "第 \(idx + 1) 季"))
            return UGCSeasonSection(id: sec.id ?? idx, title: secTitle, episodes: eps)
        }
        let seasonEps = mappedSections.flatMap(\.episodes)
        let mappedStaff = (staff ?? []).compactMap { $0.toStaff() }
        return Video(
            bvid: bvid,
            aid: aid,
            cid: cid,
            pic: normalizedPic,
            title: title,
            pubdate: pubdate ?? 0,
            desc: desc ?? "",
            duration: duration ?? 0,
            owner: owner?.toOwner() ?? Owner(mid: 0, name: "未知 UP 主", face: nil),
            stat: stat?.toStat() ?? VideoStat(view: 0, danmaku: 0, reply: 0, favorite: 0, coin: 0, share: 0, like: 0),
            dimension: dimension?.toDimension() ?? Dimension(width: 1920, height: 1080),
            pages: mappedPages,
            ugcSeasonTitle: ugcSeason?.title,
            ugcSeasonEpisodes: seasonEps,
            ugcSeasonSections: mappedSections,
            staff: mappedStaff
        )
    }
}

private nonisolated struct MemberCardResponseDTO: Decodable, Sendable {
    let card: MemberCardInnerDTO?
    let follower: Int?
    let archiveCount: Int?

    enum CodingKeys: String, CodingKey {
        case card
        case follower
        case archiveCount = "archive_count"
    }
}

private nonisolated struct OfficialVerifyDTO: Decodable, Sendable {
    let type: Int?
    let role: Int?
}

private nonisolated struct MemberCardInnerDTO: Decodable, Sendable {
    let mid: String?
    let name: String?
    let face: String?
    let official: OfficialVerifyDTO?
    let officialVerify: OfficialVerifyDTO?

    enum CodingKeys: String, CodingKey {
        case mid, name, face
        case official = "Official"
        case officialVerify = "official_verify"
    }

    var resolvedVerify: OfficialVerifyKind {
        OfficialVerifyKind(
            role: official?.role ?? officialVerify?.role,
            type: officialVerify?.type ?? official?.type
        )
    }
}

private nonisolated struct PlayURLDTO: Decodable, Sendable {
    let quality: Int?
    let acceptQuality: [Int]?
    let acceptDescription: [String]?
    let durl: [DurlDTO]?
    let dash: DashContainerDTO?
    var dashSource: DashPlaybackSource? = nil
    var selectedDashQuality: Int? = nil

    init(_ data: BiliJSON, preferredQuality: Int? = nil, fallbackDurlJSON: BiliJSON? = nil) {
        quality = data["quality"].int
        acceptQuality = data["accept_quality"].items?.compactMap(\.int)
        acceptDescription = data["accept_description"].items?.compactMap(\.text)
        let directDurl = data["durl"].items?.map {
            DurlDTO(url: $0["url"].text, backupURL: $0["backup_url"].items?.compactMap(\.text))
        }
        let fallbackDurl = fallbackDurlJSON?["durl"].items?.map {
            DurlDTO(url: $0["url"].text, backupURL: $0["backup_url"].items?.compactMap(\.text))
        }
        durl = (directDurl?.isEmpty == false) ? directDurl : fallbackDurl
        dash = nil
        if let picked = BilibiliDashParser.selectSource(from: data, preferredQuality: preferredQuality) {
            dashSource = picked.source
            selectedDashQuality = picked.actualQuality
        }
    }

    func resolvingDash(preferredQuality: Int?, fallbackDurl: [DurlDTO]?) -> PlayURLDTO {
        var copy = self
        if copy.durl == nil || copy.durl?.isEmpty == true {
            copy = PlayURLDTO(
                quality: quality,
                acceptQuality: acceptQuality,
                acceptDescription: acceptDescription,
                durl: fallbackDurl,
                dash: dash,
                dashSource: nil,
                selectedDashQuality: nil
            )
        }
        if let dash, let picked = dash.selectSource(preferredQuality: preferredQuality ?? quality) {
            copy.dashSource = picked.source
            copy.selectedDashQuality = picked.actualQuality
        }
        return copy
    }

    init(
        quality: Int?,
        acceptQuality: [Int]?,
        acceptDescription: [String]?,
        durl: [DurlDTO]?,
        dash: DashContainerDTO?,
        dashSource: DashPlaybackSource?,
        selectedDashQuality: Int?
    ) {
        self.quality = quality
        self.acceptQuality = acceptQuality
        self.acceptDescription = acceptDescription
        self.durl = durl
        self.dash = dash
        self.dashSource = dashSource
        self.selectedDashQuality = selectedDashQuality
    }

    enum CodingKeys: String, CodingKey {
        case quality
        case acceptQuality = "accept_quality"
        case acceptDescription = "accept_description"
        case durl
        case dash
    }
}

private nonisolated struct DashContainerDTO: Decodable, Sendable {
    let duration: Double?
    let video: [DashStreamDTO]?
    let audio: [DashStreamDTO]?

    func selectSource(preferredQuality: Int?) -> (source: DashPlaybackSource, actualQuality: Int)? {
        let videos = (video ?? []).compactMap(\.toDomain)
        guard !videos.isEmpty else { return nil }
        let compatible = videos.filter(BilibiliDashParser.isAVPlayerCompatibleVideo)
        let pool = compatible.isEmpty ? videos : compatible
        let target = preferredQuality ?? 80
        let uniqueQNs = Array(Set(pool.map(\.id))).sorted(by: >)
        let chosenQN = uniqueQNs.contains(target)
            ? target
            : (uniqueQNs.first(where: { $0 <= target }) ?? uniqueQNs.first ?? target)
        let candidates = pool.filter { $0.id == chosenQN }
        let chosenVideo = candidates.first(where: { $0.codecs.lowercased().hasPrefix("hev") || $0.codecs.lowercased().hasPrefix("hvc") })
            ?? candidates.first(where: { $0.codecs.lowercased().hasPrefix("avc") })
            ?? candidates[0]
        let audios = (audio ?? []).compactMap(\.toDomain)
        let aacAudios = audios.filter { $0.codecs.lowercased().hasPrefix("mp4a") || [30216, 30232, 30280].contains($0.id) }
        let chosenAudio = (aacAudios.isEmpty ? audios : aacAudios).max(by: { $0.bandwidth < $1.bandwidth })
        return (
            DashPlaybackSource(durationSeconds: max(duration ?? 1, 1), video: chosenVideo, audio: chosenAudio),
            chosenQN
        )
    }
}

private nonisolated struct DashStreamDTO: Decodable, Sendable {
    let id: Int?
    let baseUrl: String?
    let base_url: String?
    let backupUrl: [String]?
    let backup_url: [String]?
    let bandwidth: Int?
    let codecs: String?
    let width: Int?
    let height: Int?
    let frameRate: String?
    let frame_rate: String?
    let mimeType: String?
    let mime_type: String?
    let SegmentBase: SegmentBaseDTO?
    let segment_base: SegmentBaseDTO?

    var toDomain: DashMediaStream? {
        guard let id,
              let url = BilibiliConstants.normalizedHTTPSURL(from: baseUrl ?? base_url) else { return nil }
        let backups = (backupUrl ?? backup_url ?? []).compactMap { BilibiliConstants.normalizedHTTPSURL(from: $0) }
        let seg = SegmentBase ?? segment_base
        return DashMediaStream(
            id: id,
            url: url,
            backupURLs: backups,
            bandwidth: bandwidth ?? 0,
            codecs: codecs ?? "",
            width: width ?? 0,
            height: height ?? 0,
            frameRate: frameRate ?? frame_rate ?? "",
            initRange: seg?.Initialization ?? seg?.initialization ?? "",
            indexRange: seg?.indexRange ?? seg?.index_range ?? "",
            mimeType: mimeType ?? mime_type ?? ""
        )
    }
}

private nonisolated struct SegmentBaseDTO: Decodable, Sendable {
    let Initialization: String?
    let initialization: String?
    let indexRange: String?
    let index_range: String?
}

private nonisolated struct DurlDTO: Decodable, Sendable {
    let url: String?
    let backupURL: [String]?

    enum CodingKeys: String, CodingKey {
        case url
        case backupURL = "backup_url"
    }
}

private nonisolated struct PlayerV2DTO: Decodable, Sendable {
    let subtitle: PlayerV2SubtitleWrapper?
}

private nonisolated struct PlayerV2SubtitleWrapper: Decodable, Sendable {
    let subtitles: [PlayerV2SubtitleItem]?
}

private nonisolated struct PlayerV2SubtitleItem: Decodable, Sendable {
    let id: Int?
    let lan: String?
    let lanDoc: String?
    let subtitleURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case lan
        case lanDoc = "lan_doc"
        case subtitleURL = "subtitle_url"
    }
}

private nonisolated struct SubtitleFileDTO: Decodable, Sendable {
    let body: [SubtitleBodyItemDTO]?
}

private nonisolated struct SubtitleBodyItemDTO: Decodable, Sendable {
    let from: Double
    let to: Double
    let content: String
}

private nonisolated struct ReplyMainDTO: Decodable, Sendable {
    let cursor: ReplyCursorDTO?
    let replies: [ReplyItemDTO]?
    let topReplies: [ReplyItemDTO]?

    enum CodingKeys: String, CodingKey {
        case cursor
        case replies
        case topReplies = "top_replies"
    }
}

private nonisolated struct ReplyCursorDTO: Decodable, Sendable {
    let allCount: Int?
    let isEnd: Bool?
    let next: Int?
    let paginationReply: ReplyPaginationDTO?

    enum CodingKeys: String, CodingKey {
        case allCount = "all_count"
        case isEnd = "is_end"
        case next
        case paginationReply = "pagination_reply"
    }
}

private nonisolated struct ReplyPaginationDTO: Decodable, Sendable {
    let nextOffset: String?

    enum CodingKeys: String, CodingKey {
        case nextOffset = "next_offset"
    }
}

private nonisolated struct ReplyLegacyDTO: Decodable, Sendable {
    let page: ReplyPageDTO?
    let replies: [ReplyItemDTO]?
}

private nonisolated struct SubReplyDTO: Decodable, Sendable {
    let page: ReplyPageDTO?
    let replies: [ReplyItemDTO]?
}

private nonisolated struct ReplyPageDTO: Decodable, Sendable {
    let num: Int?
    let size: Int?
    let count: Int?
}

private nonisolated struct ReplyItemDTO: Decodable, Sendable {
    let rpid: Int
    let ctime: Int?
    let like: Int?
    let rcount: Int?
    let action: Int?
    let dialog: Int?
    let parent: Int?
    let member: ReplyMemberDTO?
    let content: ReplyContentDTO?
    let replyControl: ReplyControlDTO?
    let replies: [ReplyItemDTO]?

    enum CodingKeys: String, CodingKey {
        case rpid
        case ctime
        case like
        case rcount
        case action
        case dialog
        case parent
        case member
        case content
        case replyControl = "reply_control"
        case replies
    }

    func toReply() -> Reply {
        Reply(
            rpid: rpid,
            ctime: ctime ?? 0,
            like: like ?? 0,
            member: ReplyMember(
                mid: member?.midString ?? "0",
                uname: member?.uname ?? "匿名用户",
                avatar: BilibiliConstants.normalizedHTTPSURL(from: member?.avatar)?.absoluteString,
                isVIP: member?.isVIP ?? false,
                officialVerify: member?.resolvedVerify ?? .none
            ),
            content: ReplyContent(
                message: HTMLEntityDecoder.decode(content?.message ?? ""),
                emotes: content?.resolvedEmotes ?? [:],
                pictures: content?.resolvedPictures ?? [],
                jumpURLs: content?.resolvedJumpURLs ?? [:]
            ),
            location: replyControl?.location,
            subReplyCount: rcount ?? (replies?.count ?? 0),
            previewReplies: (replies ?? []).map { $0.toReply() },
            isLiked: action == 1,
            dialogID: dialog,
            parentRPID: parent
        )
    }
}

private nonisolated struct ReplyVIPDTO: Decodable, Sendable {
    let vipStatus: Int?
    let status: Int?
}

private nonisolated struct ReplyMemberDTO: Decodable, Sendable {
    let midString: String?
    let uname: String?
    let avatar: String?
    let vip: ReplyVIPDTO?
    let officialVerify: OfficialVerifyDTO?

    var isVIP: Bool {
        (vip?.vipStatus ?? vip?.status ?? 0) == 1
    }

    var resolvedVerify: OfficialVerifyKind {
        OfficialVerifyKind(role: officialVerify?.role, type: officialVerify?.type)
    }

    enum CodingKeys: String, CodingKey {
        case mid
        case uname
        case avatar
        case vip
        case officialVerify = "official_verify"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let str = try? container.decode(String.self, forKey: .mid) {
            self.midString = str
        } else if let num = try? container.decode(Int.self, forKey: .mid) {
            self.midString = String(num)
        } else {
            self.midString = nil
        }
        self.uname = try? container.decode(String.self, forKey: .uname)
        self.avatar = try? container.decode(String.self, forKey: .avatar)
        self.vip = try? container.decode(ReplyVIPDTO.self, forKey: .vip)
        self.officialVerify = try? container.decode(OfficialVerifyDTO.self, forKey: .officialVerify)
    }
}

private nonisolated struct ReplyEmoteDTO: Decodable, Sendable {
    let url: String?
    let gifURL: String?

    enum CodingKeys: String, CodingKey {
        case url
        case gifURL = "gif_url"
    }
}

private nonisolated struct ReplyPictureDTO: Decodable, Sendable {
    let imgSrc: String?

    enum CodingKeys: String, CodingKey {
        case imgSrc = "img_src"
    }
}

private nonisolated struct ReplyJumpExtraDTO: Decodable, Sendable {
    let isWordSearch: Bool?

    enum CodingKeys: String, CodingKey {
        case isWordSearch = "is_word_search"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let flag = try? c.decode(Bool.self, forKey: .isWordSearch) {
            isWordSearch = flag
        } else if let num = try? c.decode(Int.self, forKey: .isWordSearch) {
            isWordSearch = num != 0
        } else {
            isWordSearch = nil
        }
    }
}

private nonisolated struct ReplyJumpURLDTO: Decodable, Sendable {
    let title: String?
    let url: String?
    let extra: ReplyJumpExtraDTO?
}

private nonisolated struct ReplyContentDTO: Decodable, Sendable {
    let message: String?
    let emote: [String: ReplyEmoteDTO]?
    let pictures: [ReplyPictureDTO]?
    let jumpURL: [String: ReplyJumpURLDTO]?

    enum CodingKeys: String, CodingKey {
        case message, emote, pictures
        case jumpURL = "jump_url"
    }

    var resolvedEmotes: [String: URL] {
        guard let emote else { return [:] }
        var map: [String: URL] = [:]
        for (key, value) in emote {
            if let url = BilibiliConstants.normalizedHTTPSURL(from: value.gifURL ?? value.url) {
                map[key] = url
            }
        }
        return map
    }

    var resolvedPictures: [URL] {
        (pictures ?? []).compactMap { BilibiliConstants.normalizedHTTPSURL(from: $0.imgSrc) }
    }

    var resolvedJumpURLs: [String: ReplyJumpLink] {
        guard let jumpURL else { return [:] }
        var map: [String: ReplyJumpLink] = [:]
        for (key, value) in jumpURL {
            let rawURL = value.url ?? key
            let parsedURL = BilibiliConstants.normalizedHTTPSURL(from: rawURL) ?? URL(string: rawURL)
            map[key] = ReplyJumpLink(
                key: key,
                title: value.title ?? key,
                url: parsedURL,
                isWordSearch: value.extra?.isWordSearch ?? false
            )
        }
        return map
    }
}

private nonisolated struct ReplyControlDTO: Decodable, Sendable {
    let location: String?
}

/// UP 头像（`/x/web-interface/card`）进程内缓存，翻页时避免重复请求。
/// 头像可能更换，因此条目带 TTL；同时按容量上限淘汰最旧条目，避免长期占用内存。
actor UPFaceCache {
    static let shared = UPFaceCache()

    private struct Entry {
        let face: String
        let storedAt: Date
    }

    private let ttl: TimeInterval
    private let capacity: Int
    private var entries: [Int: Entry] = [:]
    private var insertionOrder: [Int] = []

    init(ttl: TimeInterval = 30 * 60, capacity: Int = 256) {
        self.ttl = max(1, ttl)
        self.capacity = max(1, capacity)
    }

    var count: Int { entries.count }

    func face(for mid: Int, now: Date = Date()) -> String? {
        guard let entry = entries[mid] else { return nil }
        guard now.timeIntervalSince(entry.storedAt) < ttl else {
            remove(mid)
            return nil
        }
        return entry.face
    }

    func store(_ face: String, for mid: Int, now: Date = Date()) {
        if entries[mid] == nil { insertionOrder.append(mid) }
        entries[mid] = Entry(face: face, storedAt: now)
        pruneExpired(now: now)
        while entries.count > capacity, let oldest = insertionOrder.first {
            remove(oldest)
        }
    }

    private func remove(_ mid: Int) {
        entries[mid] = nil
        if let index = insertionOrder.firstIndex(of: mid) {
            insertionOrder.remove(at: index)
        }
    }

    private func pruneExpired(now: Date) {
        guard !entries.isEmpty else { return }
        let expired = entries.filter { now.timeIntervalSince($0.value.storedAt) >= ttl }.map(\.key)
        for mid in expired { remove(mid) }
    }
}

private extension Video {
    func replacingOwnerFace(_ face: String) -> Video {
        var copy = Video(
            bvid: bvid, aid: aid, cid: cid, pic: pic, title: title, pubdate: pubdate,
            desc: desc, duration: duration,
            owner: Owner(mid: owner.mid, name: owner.name, face: face),
            stat: stat, dimension: dimension
        )
        copy.pages = pages
        copy.ugcSeasonTitle = ugcSeasonTitle
        copy.ugcSeasonEpisodes = ugcSeasonEpisodes
        copy.ugcSeasonSections = ugcSeasonSections
        copy.staff = staff
        return copy
    }
}
