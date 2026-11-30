//
//  BangumiDetailView.swift
//  iPili
//
//  Apple TV 风格番剧详情页（参考图 8～9）：
//  - 顶部全出血 Hero 海报 + 渐变遮罩 + 居中标题、播放按钮与追番按钮
//  - 元信息区标示大会员、限免、独家等角标（参照 PiliPlus）与可展开简介
//  - 封面下方横向分集卡片 + `Season X ⌄` Menu 选季 + 跨季左右连续滑动（滑入相邻季自动切换 Season 标题）。
//

import SwiftUI

private struct CrossSeasonEpisodeItem: Identifiable, Hashable {
    let seasonID: Int
    let seasonTitle: String
    let seasonIndex: Int
    let episode: PGCEpisode
    var id: String { "\(seasonID)-\(episode.id)" }
}

struct BangumiDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.dismiss) private var dismiss

    let seasonID: Int
    var showCloseButton: Bool = false

    @State private var currentSeasonID: Int
    @State private var seasonCache: [Int: PGCSeason] = [:]
    @State private var loadingSeasonIDs: Set<Int> = []
    @State private var isLoadingInitial = true
    @State private var loadError = false

    @State private var isFollowed = false
    @State private var isTogglingFollow = false
    @State private var isSynopsisExpanded = false
    @State private var scrolledEpisodeID: String?
    @State private var isSuppressingScrollSync = false
    @State private var pendingScrollTargetID: String?

    init(seasonID: Int, showCloseButton: Bool = false) {
        self.seasonID = seasonID
        self.showCloseButton = showCloseButton
        self._currentSeasonID = State(initialValue: seasonID)
    }

    private var activeSeason: PGCSeason? {
        seasonCache[currentSeasonID] ?? seasonCache[seasonID]
    }

    private var orderedSeasons: [PGCRelatedSeason] {
        guard let activeSeason else { return [] }
        if !activeSeason.seasons.isEmpty {
            return activeSeason.seasons
        }
        return [PGCRelatedSeason(seasonID: activeSeason.summary.id, mediaID: nil, seasonTitle: "第 1 季")]
    }

    private var currentSeasonTitle: String {
        if let match = orderedSeasons.first(where: { $0.seasonID == currentSeasonID }) {
            return match.seasonTitle
        }
        return "第 1 季"
    }

    /// 跨季扁平化分集时间轴：支持横向无缝滑过季度边界并自动切换 Season 小标题。
    private var crossSeasonItems: [CrossSeasonEpisodeItem] {
        var list: [CrossSeasonEpisodeItem] = []
        for (idx, rel) in orderedSeasons.enumerated() {
            if let loaded = seasonCache[rel.seasonID] {
                for ep in loaded.episodes {
                    list.append(CrossSeasonEpisodeItem(
                        seasonID: rel.seasonID,
                        seasonTitle: rel.seasonTitle,
                        seasonIndex: idx,
                        episode: ep
                    ))
                }
            }
        }
        return list
    }

    var body: some View {
        Group {
            if isLoadingInitial && activeSeason == nil {
                ProgressView("加载节目详情...")
                    .tint(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
            } else if loadError && activeSeason == nil {
                ContentUnavailableView {
                    Label("加载节目详情失败", systemImage: "wifi.exclamationmark")
                } actions: {
                    Button("重试") { Task { await loadSeason(currentSeasonID, isInitial: true) } }
                        .buttonStyle(.borderedProminent)
                }
                .background(Color.black)
            } else if let season = activeSeason {
                detailContent(season)
            }
        }
        .preferredColorScheme(.dark)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        #endif
        .toolbar {
            if showCloseButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            if let season = activeSeason,
               let shareURL = URL(string: "https://www.bilibili.com/bangumi/play/ss\(season.summary.id)") {
                ToolbarItem(placement: .adaptiveTrailing) {
                    ShareLink(item: shareURL, subject: Text(season.summary.title)) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .task(id: seasonID) {
            await loadSeason(seasonID, isInitial: true)
        }
    }

    private func detailContent(_ season: PGCSeason) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroSection(season)

                // 分季标题 Menu + 跨季横向滑动分集卡片（参考图 8～9）
                if !crossSeasonItems.isEmpty {
                    episodesCarouselSection(season)
                }

                // 预告 / 番外（参考图 9 Trailers）
                if !season.extraEpisodes.isEmpty {
                    trailersSection(season)
                }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.black)
    }

    // MARK: - 顶部全出血 Hero 封面与操作区（参考图 8）

    private func heroSection(_ season: PGCSeason) -> some View {
        ZStack(alignment: .bottom) {
            BilibiliImage(source: season.summary.cover?.absoluteString) {
                Rectangle().fill(Color.white.opacity(0.08))
            }
            .frame(height: 490)
            .frame(maxWidth: .infinity)
            .clipped()
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.28), location: 0.0),
                        .init(color: .clear, location: 0.25),
                        .init(color: .black.opacity(0.65), location: 0.65),
                        .init(color: .black, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

            VStack(spacing: 12) {
                if let pub = season.publishText, !pub.isEmpty {
                    Text(pub)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: .capsule)
                }

                Text(season.summary.title)
                    .font(.system(size: 30, weight: .heavy))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .padding(.horizontal, 20)

                let subLine = (season.styles.prefix(3) + season.areas.prefix(1)).joined(separator: " · ")
                if !subLine.isEmpty {
                    Text(subLine)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                }

                // 主播放按钮 + 追番圆形液态玻璃按钮
                HStack(spacing: 14) {
                    Button {
                        playPrimaryEpisode(in: season)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                            Text(primaryPlayLabel(for: season))
                                .font(.body.weight(.bold))
                        }
                        .foregroundStyle(.black)
                        .padding(.horizontal, 28)
                        .frame(height: 48)
                        .background(Color.white, in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .disabled(season.episodes.isEmpty)

                    Button {
                        Task { await toggleFollow(seasonID: season.summary.id) }
                    } label: {
                        Group {
                            if isTogglingFollow {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: isFollowed ? "checkmark" : "plus")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .frame(width: 48, height: 48)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(
                        isFollowed ? .regular.tint(.accentColor.opacity(0.6)).interactive() : .regular.interactive(),
                        in: .circle
                    )
                    .accessibilityLabel(isFollowed ? "取消追番" : "追番")
                }
                .padding(.top, 4)

                // 简介（可点击「更多」展开）
                if !season.synopsis.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(season.synopsis)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                            .lineLimit(isSynopsisExpanded ? nil : 2)
                            .multilineTextAlignment(.leading)

                        Button(isSynopsisExpanded ? "收起" : "更多") {
                            withAnimation(.snappy(duration: 0.25)) {
                                isSynopsisExpanded.toggle()
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.16), in: .capsule)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.top, 4)
                }

                // 元信息与角标行（年份 · 评分 · 大会员 / 限免 / 独家）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if let year = season.releaseYear {
                            Text(year)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        if let subtitle = season.summary.subtitle, !subtitle.isEmpty {
                            Text("· \(subtitle)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        if let score = season.ratingScore, score > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                    .foregroundStyle(.yellow)
                                Text(score.formatted(.number.precision(.fractionLength(1))))
                                    .foregroundStyle(.white.opacity(0.9))
                            }
                            .font(.caption.weight(.semibold))
                        }
                        ForEach(season.badges, id: \.self) { badge in
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(badgeForeground(badge))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(badgeBackground(badge), in: .rect(cornerRadius: 5))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(badgeForeground(badge).opacity(0.45), lineWidth: 0.75)
                                }
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
            .padding(.bottom, 16)
            #if os(macOS)
            .frame(maxWidth: 760)
            #endif
        }
    }

    // MARK: - 跨季横向分集卡片 + Season Menu 切换（参考图 8～9）

    private func episodesCarouselSection(_ season: PGCSeason) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollViewReader { proxy in
                HStack {
                    if orderedSeasons.count > 1 {
                        Menu {
                            ForEach(orderedSeasons) { rel in
                                Button {
                                    Task {
                                        await selectSeasonFromMenu(rel.seasonID, proxy: proxy)
                                    }
                                } label: {
                                    HStack {
                                        Text(rel.seasonTitle)
                                        if rel.seasonID == currentSeasonID {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(currentSeasonTitle)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(.white)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                        }
                    } else {
                        Text(currentSeasonTitle)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(crossSeasonItems) { entry in
                            episodeCard(entry)
                                .id(entry.id)
                                .onAppear {
                                    // 滑近本季末端时自动预加载相邻季度，实现无缝跨季左右滑动
                                    preloadAdjacentSeasons(around: entry.seasonIndex)
                                }
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 18)
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $scrolledEpisodeID)
                .onChange(of: scrolledEpisodeID) { _, newID in
                    guard !isSuppressingScrollSync,
                          let newID,
                          let match = crossSeasonItems.first(where: { $0.id == newID }),
                          match.seasonID != currentSeasonID else { return }
                    withAnimation(.snappy(duration: 0.2)) {
                        currentSeasonID = match.seasonID
                    }
                    preloadAdjacentSeasons(around: match.seasonIndex)
                }
                .onChange(of: pendingScrollTargetID) { _, targetID in
                    guard let targetID else { return }
                    scrollToEpisode(targetID, proxy: proxy, animated: true)
                    pendingScrollTargetID = nil
                }
                .onChange(of: crossSeasonItems.count) { _, _ in
                    // 当较早的季度异步预加载完成并前插到列表时，保持视口停留在当前季度对应集数，不跳回第一季
                    if let anchor = scrolledEpisodeID ?? defaultEpisodeID(for: currentSeasonID) {
                        scrollToEpisode(anchor, proxy: proxy, animated: false)
                    }
                }
                .onAppear {
                    if let initialID = defaultEpisodeID(for: currentSeasonID) {
                        scrollToEpisode(initialID, proxy: proxy, animated: false)
                    }
                }
            }
        }
    }

    private func defaultEpisodeID(for sid: Int) -> String? {
        guard let loaded = seasonCache[sid] else { return nil }
        if let progID = loaded.progressEpisodeID,
           loaded.episodes.contains(where: { $0.id == progID }) {
            return "\(sid)-\(progID)"
        }
        return loaded.episodes.first.map { "\(sid)-\($0.id)" }
    }

    private func scrollToEpisode(_ targetID: String, proxy: ScrollViewProxy, animated: Bool) {
        isSuppressingScrollSync = true
        Task { @MainActor in
            if animated {
                withAnimation(.snappy(duration: 0.28)) {
                    scrolledEpisodeID = targetID
                    proxy.scrollTo(targetID, anchor: .leading)
                }
            } else {
                scrolledEpisodeID = targetID
                proxy.scrollTo(targetID, anchor: .leading)
            }
            try? await Task.sleep(for: .milliseconds(260))
            isSuppressingScrollSync = false
        }
    }

    private func episodeCard(_ entry: CrossSeasonEpisodeItem) -> some View {
        let ep = entry.episode
        let seasonForEp = seasonCache[entry.seasonID] ?? activeSeason
        return Button {
            if let s = seasonForEp {
                playerRouter.openPGC(seasonID: s.summary.id, episodeID: ep.id, title: "\(s.summary.title) \(ep.displayTitle)", season: s)
            }
        } label: {
            ZStack(alignment: .bottomLeading) {
                BilibiliImage(source: ep.coverURL?.absoluteString ?? seasonForEp?.summary.cover?.absoluteString) {
                    Rectangle().fill(Color.white.opacity(0.1))
                }
                .frame(width: 268, height: 214)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.45), .black.opacity(0.92)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 右上角大会员 / 限免等角标
                if let badge = ep.badge, !badge.isEmpty {
                    VStack {
                        HStack {
                            Spacer()
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(badge.contains("会员") ? Color.pink : Color.blue, in: .capsule)
                                .padding(10)
                        }
                        Spacer()
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(Int(ep.shortTitle) != nil ? "第\(ep.shortTitle)集" : ep.shortTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))

                    Text(ep.longTitle ?? ep.displayTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.caption2)
                            if let dur = ep.durationSeconds, dur > 0 {
                                Text("\(max(1, dur / 60)) 分钟")
                            } else {
                                Text("播放")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))

                        Spacer()
                    }
                    .padding(.top, 2)
                }
                .padding(14)
            }
            .frame(width: 268, height: 214)
            .clipShape(.rect(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - 预告与番外（参考图 9）

    private func trailersSection(_ season: PGCSeason) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("预告与花絮")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(season.extraEpisodes) { ep in
                        Button {
                            playerRouter.openPGC(seasonID: season.summary.id, episodeID: ep.id, title: ep.displayTitle, season: season)
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                BilibiliImage(source: ep.coverURL?.absoluteString ?? season.summary.cover?.absoluteString) {
                                    Rectangle().fill(Color.white.opacity(0.1))
                                }
                                .frame(width: 224, height: 136)
                                .clipped()

                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.85)],
                                    startPoint: .center,
                                    endPoint: .bottom
                                )

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(ep.displayTitle)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                    if let dur = ep.durationSeconds, dur > 0 {
                                        Text(Format.duration(TimeInterval(dur)))
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.72))
                                    }
                                }
                                .padding(10)
                            }
                            .frame(width: 224, height: 136)
                            .clipShape(.rect(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    // MARK: - 逻辑与网络

    private func primaryPlayLabel(for season: PGCSeason) -> String {
        if let progress = season.progressText, !progress.isEmpty {
            return "继续播放 \(progress)"
        }
        if let first = season.episodes.first {
            if Int(first.shortTitle) != nil {
                return "播放第\(first.shortTitle)集"
            }
            return "立即播放"
        }
        return "暂无正片"
    }

    private func playPrimaryEpisode(in season: PGCSeason) {
        let target: PGCEpisode? = {
            if let progID = season.progressEpisodeID,
               let match = season.episodes.first(where: { $0.id == progID }) {
                return match
            }
            return season.episodes.first
        }()
        guard let ep = target else { return }
        playerRouter.openPGC(
            seasonID: season.summary.id,
            episodeID: ep.id,
            title: "\(season.summary.title) \(ep.displayTitle)",
            season: season
        )
    }

    private func loadSeason(_ targetID: Int, isInitial: Bool = false) async {
        guard let pgc = services.pgc else {
            if isInitial {
                isLoadingInitial = false
                loadError = true
            }
            return
        }
        guard !loadingSeasonIDs.contains(targetID) else { return }
        loadingSeasonIDs.insert(targetID)
        defer {
            loadingSeasonIDs.remove(targetID)
            if isInitial { isLoadingInitial = false }
        }

        do {
            let loaded = try await pgc.season(.season(targetID))
            seasonCache[targetID] = loaded
            if targetID == currentSeasonID {
                if let followed = loaded.isFollowed {
                    isFollowed = followed
                } else if services.account.state.isAuthenticated {
                    isFollowed = (try? await pgc.followState(seasonID: targetID)) ?? false
                }
            }
            if isInitial {
                loadError = false
                if let idx = orderedSeasons.firstIndex(where: { $0.seasonID == targetID }) {
                    preloadAdjacentSeasons(around: idx)
                }
            }
        } catch {
            if isInitial { loadError = true }
        }
    }

    private func preloadAdjacentSeasons(around index: Int) {
        let candidates = [index - 1, index + 1].filter { orderedSeasons.indices.contains($0) }
        for idx in candidates {
            let sid = orderedSeasons[idx].seasonID
            if seasonCache[sid] == nil && !loadingSeasonIDs.contains(sid) {
                Task { await loadSeason(sid) }
            }
        }
    }

    private func selectSeasonFromMenu(_ targetSeasonID: Int, proxy: ScrollViewProxy) async {
        isSuppressingScrollSync = true
        currentSeasonID = targetSeasonID
        if seasonCache[targetSeasonID] == nil {
            await loadSeason(targetSeasonID)
        }
        if let firstEp = seasonCache[targetSeasonID]?.episodes.first {
            let targetItemID = "\(targetSeasonID)-\(firstEp.id)"
            // 等待 SwiftUI 渲染新季卡片后再精准定位
            try? await Task.sleep(for: .milliseconds(60))
            scrollToEpisode(targetItemID, proxy: proxy, animated: true)
        } else {
            isSuppressingScrollSync = false
        }
        if let idx = orderedSeasons.firstIndex(where: { $0.seasonID == targetSeasonID }) {
            preloadAdjacentSeasons(around: idx)
        }
    }

    private func toggleFollow(seasonID: Int) async {
        guard services.account.state.isAuthenticated else {
            uiState.presentAddAccountLoginSheet()
            return
        }
        guard let pgc = services.pgc, !isTogglingFollow else { return }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        let target = !isFollowed
        do {
            let updated = try await pgc.setFollowing(target, seasonID: seasonID)
            isFollowed = updated
            uiState.showToast(updated ? "已追番" : "已取消追番")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "追番操作失败"))
        }
    }

    private func badgeForeground(_ badge: String) -> Color {
        if badge.contains("会员") { return .pink }
        if badge.contains("限免") { return .green }
        if badge.contains("独家") { return .cyan }
        return .white
    }

    private func badgeBackground(_ badge: String) -> Color {
        if badge.contains("会员") { return .pink.opacity(0.22) }
        if badge.contains("限免") { return .green.opacity(0.22) }
        if badge.contains("独家") { return .cyan.opacity(0.22) }
        return .white.opacity(0.14)
    }
}
