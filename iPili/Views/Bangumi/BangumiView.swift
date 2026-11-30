//
//  BangumiView.swift
//  iPili
//
//  番剧主页（参考图 6～7 Apple TV 风格）：
//  - 四大横排纯海报分区（不显示标题）：最近观看、追番时间表、推荐番剧、推荐影视
//  - 点击任一分区小标题展开为竖排列表，右侧 `...` 菜单支持添加到稍后再看、前往、共享
//  - 右上角固定保留全局「用户」按钮。
//

import SwiftUI

enum BangumiSectionKind: String, Hashable, Identifiable {
    case recentlyWatched = "最近观看"
    case timeline = "追番时间表"
    case recommendedAnime = "推荐番剧"
    case recommendedCinema = "推荐影视"

    var id: String { rawValue }
}

struct BangumiSectionPayload: Hashable {
    let kind: BangumiSectionKind
    let items: [PGCSeasonSummary]
}

enum BangumiRoute: Hashable {
    case section(BangumiSectionPayload)
    case detail(seasonID: Int)
}

struct BangumiView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var recentlyWatched: [PGCSeasonSummary] = []
    @State private var timelineItems: [PGCSeasonSummary] = []
    @State private var recommendedAnime: [PGCSeasonSummary] = []
    @State private var recommendedCinema: [PGCSeasonSummary] = []
    @State private var isLoading = true
    @State private var hasError = false
    @State private var loadedGeneration: Int? = nil

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && timelineItems.isEmpty && recommendedAnime.isEmpty && recommendedCinema.isEmpty {
                    ProgressView("加载番剧与影视...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if hasError && timelineItems.isEmpty && recommendedAnime.isEmpty && recommendedCinema.isEmpty {
                    ContentUnavailableView {
                        Label("加载番剧失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("请检查网络后重试")
                    } actions: {
                        Button("重试") { Task { await loadAll() } }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 26) {
                            if !recentlyWatched.isEmpty {
                                posterRowSection(kind: .recentlyWatched, items: recentlyWatched)
                            }
                            if !timelineItems.isEmpty {
                                posterRowSection(kind: .timeline, items: timelineItems)
                            }
                            if !recommendedAnime.isEmpty {
                                posterRowSection(kind: .recommendedAnime, items: recommendedAnime)
                            }
                            if !recommendedCinema.isEmpty {
                                posterRowSection(kind: .recommendedCinema, items: recommendedCinema)
                            }
                        }
                        .padding(.vertical, 12)
                        #if os(macOS)
                        .frame(maxWidth: 1920)
                        .frame(maxWidth: .infinity)
                        #endif
                    }
                    .refreshable { await loadAll(showSpinner: false) }
                }
            }
            .navigationTitle("番剧")
            #if os(iOS)
            .adaptiveRootTitleDisplayMode(compactDefault: .large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountToolbarButton()
                }
            }
            #endif
            .navigationDestination(for: BangumiRoute.self) { route in
                switch route {
                case .section(let payload):
                    BangumiSectionListView(payload: payload)
                case .detail(let seasonID):
                    BangumiDetailView(seasonID: seasonID)
                }
            }
            .task(id: services.accountGeneration) {
                if loadedGeneration == services.accountGeneration && !isLoading && !hasError {
                    return
                }
                await loadAll()
            }
        }
    }

    // MARK: - Apple TV 横排无标题海报分区（参考图 6）

    private func posterRowSection(kind: BangumiSectionKind, items: [PGCSeasonSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: BangumiRoute.section(BangumiSectionPayload(kind: kind, items: items))) {
                HStack(spacing: 4) {
                    Text(kind.rawValue)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(items) { item in
                        NavigationLink(value: BangumiRoute.detail(seasonID: item.id)) {
                            BangumiPosterCard(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - 数据聚合

    private func loadAll(showSpinner: Bool = true) async {
        guard let pgc = services.pgc else {
            isLoading = false
            hasError = true
            return
        }
        if showSpinner { isLoading = true }
        hasError = false
        defer { isLoading = false }

        async let recentTask: [PGCSeasonSummary] = loadRecentlyWatched(using: pgc)
        async let timelineTask: [PGCSeasonSummary] = loadTimeline(using: pgc)
        async let animeTask: [PGCSeasonSummary] = (try? await pgc.index(PGCIndexQuery(seasonType: 1, type: 0), page: 1).items) ?? []
        async let cinemaTask: [PGCSeasonSummary] = loadRecommendedCinema(using: pgc)

        let (recent, timeline, anime, cinema) = await (recentTask, timelineTask, animeTask, cinemaTask)
        recentlyWatched = recent
        timelineItems = timeline
        recommendedAnime = anime
        recommendedCinema = cinema

        if recent.isEmpty && timeline.isEmpty && anime.isEmpty && cinema.isEmpty {
            hasError = true
        } else {
            loadedGeneration = services.accountGeneration
        }
    }

    private func loadRecentlyWatched(using pgc: any PGCAPI) async -> [PGCSeasonSummary] {
        guard services.account.state.isAuthenticated else { return [] }
        async let watchingAnime = try? await pgc.following(type: 1, status: .watching, page: 1).items
        async let watchingCinema = try? await pgc.following(type: 2, status: .watching, page: 1).items
        async let allAnime = try? await pgc.following(type: 1, status: nil, page: 1).items
        async let allCinema = try? await pgc.following(type: 2, status: nil, page: 1).items

        let primary = (await watchingAnime ?? []) + (await watchingCinema ?? [])
        let secondary = (await allAnime ?? []) + (await allCinema ?? [])
        var seen = Set<Int>()
        // 优先展示在看且有观看进度的订阅番剧/影视剧/电影
        let ordered = (primary + secondary).filter { seen.insert($0.id).inserted }
        let withProgress = ordered.filter { $0.progressText != nil }
        let rest = ordered.filter { $0.progressText == nil }
        return Array((withProgress + rest).prefix(20))
    }

    private func loadTimeline(using pgc: any PGCAPI) async -> [PGCSeasonSummary] {
        guard let days = try? await pgc.timeline(type: 1, before: 2, after: 4) else { return [] }
        // 今日排在最前，再按最近日期排列
        let sortedDays = days.sorted { lhs, rhs in
            if lhs.isToday != rhs.isToday { return lhs.isToday }
            return lhs.id > rhs.id
        }
        var seen = Set<Int>()
        var result: [PGCSeasonSummary] = []
        for day in sortedDays {
            for entry in day.entries {
                guard let sid = entry.seasonID, sid > 0, seen.insert(sid).inserted else { continue }
                let date = Date(timeIntervalSince1970: TimeInterval(day.id))
                var dateStyle = Date.FormatStyle.dateTime.month().day()
                dateStyle.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .autoupdatingCurrent
                let dayLabel = day.isToday ? "今日" : day.id > 0 ? date.formatted(dateStyle) : day.label
                let sub = [dayLabel, entry.publication, entry.pubIndex]
                    .compactMap { $0 }
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                result.append(PGCSeasonSummary(
                    id: sid,
                    title: entry.title,
                    cover: entry.cover,
                    subtitle: sub
                ))
            }
        }
        return result
    }

    private func loadRecommendedCinema(using pgc: any PGCAPI) async -> [PGCSeasonSummary] {
        // 5: 电视剧, 2: 电影, 3: 纪录片
        async let tv = try? await pgc.index(PGCIndexQuery(seasonType: 5, type: 0), page: 1).items
        async let movie = try? await pgc.index(PGCIndexQuery(seasonType: 2, type: 0), page: 1).items
        async let doc = try? await pgc.index(PGCIndexQuery(seasonType: 3, type: 0), page: 1).items

        let merged = (await tv ?? []) + (await movie ?? []) + (await doc ?? [])
        var seen = Set<Int>()
        return merged.filter { seen.insert($0.id).inserted }
    }
}

/// 纯海报卡片（参考图 6：2:3 竖版圆角海报，卡片下方不显示标题）。
private struct BangumiPosterCard: View {
    let item: PGCSeasonSummary

    var body: some View {
        ZStack(alignment: .topTrailing) {
            BilibiliImage(source: item.cover?.absoluteString) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.platformSecondaryFill)
                    .overlay {
                        Image(systemName: "movieclapper")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
            }
            .frame(width: 126, height: 186)
            .clipped()
            .clipShape(.rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }

            if let badge = item.badge, !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(badgeColor(for: badge), in: .capsule)
                    .padding(7)
            }
        }
        .accessibilityLabel(item.title)
    }

    private func badgeColor(for badge: String) -> Color {
        if badge.contains("大会员") || badge.contains("会员") { return .pink }
        if badge.contains("限免") { return .green }
        if badge.contains("独家") { return .blue }
        return .black.opacity(0.72)
    }
}

// MARK: - 分区展开竖排列表页（参考图 7：右侧 `...` 菜单支持添加到稍后再看、前往、共享）

struct BangumiSectionListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let payload: BangumiSectionPayload

    @State private var selectedSeasonID: Int?

    var body: some View {
        List {
            ForEach(payload.items) { item in
                HStack(spacing: 14) {
                    NavigationLink(value: BangumiRoute.detail(seasonID: item.id)) {
                        HStack(spacing: 14) {
                            BilibiliImage(source: item.cover?.absoluteString) {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(Color.platformSecondaryFill)
                            }
                            .frame(width: 58, height: 84)
                            .clipped()
                            .clipShape(.rect(cornerRadius: 10, style: .continuous))

                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)

                                let meta = [item.yearText, item.stylesText ?? item.subtitle, item.progressText]
                                    .compactMap { $0 }
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " · ")
                                if !meta.isEmpty {
                                    Text(meta)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                if let badge = item.badge, !badge.isEmpty {
                                    Text(badge)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(badge.contains("会员") ? Color.pink : Color.blue, in: .capsule)
                                }
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 4)

                    Menu {
                        Button {
                            Task { await addToWatchLater(item) }
                        } label: {
                            Label("添加到稍后再看", systemImage: "clock.badge.plus")
                        }

                        Button {
                            selectedSeasonID = item.id
                        } label: {
                            Label("前往", systemImage: "arrow.forward.circle")
                        }

                        if let url = URL(string: "https://www.bilibili.com/bangumi/play/ss\(item.id)") {
                            ShareLink(item: url, subject: Text(item.title)) {
                                Label("共享", systemImage: "square.and.arrow.up")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 34, height: 34)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("更多操作")
                }
                .padding(.vertical, 4)
            }
        }
        .listStyle(.plain)
        .navigationTitle(payload.kind.rawValue)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationDestination(item: $selectedSeasonID) { sid in
            BangumiDetailView(seasonID: sid)
        }
    }

    private func addToWatchLater(_ item: PGCSeasonSummary) async {
        guard services.account.state.isAuthenticated else {
            uiState.presentAddAccountLoginSheet()
            return
        }
        guard let pgc = services.pgc else { return }
        do {
            let detail = try await pgc.season(.season(item.id))
            guard let ep = detail.episodes.first,
                  let aid = ep.aid, aid > 0,
                  let bvid = ep.bvid, !bvid.isEmpty else {
                uiState.showToast("该节目暂不支持加入稍后再看")
                return
            }
            try await services.later.setIncluded(true, video: VideoKey(aid: aid, bvid: bvid))
            uiState.showToast("已将「\(item.title)」加入稍后再看")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            uiState.presentAddAccountLoginSheet()
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "添加稍后再看失败"))
        }
    }
}
