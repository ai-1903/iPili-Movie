//
//  MemberSubViews.swift
//  iPili
//
//  用户主页通用卡片、单栏投稿行（支持左滑收藏/稍后再看）、多栏网格卡（支持长按菜单），
//  以及合集/系列详情页、最近投币/点赞视频二级页。
//

import SwiftUI

// MARK: - 单栏投稿视频行（供投稿流、合集/系列详情、搜索与网页投稿复用）

struct MemberVideoListRow: View {
    let item: SpaceArchiveItem
    var palette: MemberThemePalette? = nil
    var isLastWatched: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack(alignment: .topLeading) {
                CoverView(
                    assetName: item.coverURL?.absoluteString,
                    duration: item.durationSeconds > 0 ? TimeInterval(item.durationSeconds) : nil
                )
                .frame(width: 148)

                if let badge = item.badges.first {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badge.contains("充电") ? Color.pink : Color.accentColor, in: .capsule)
                        .padding(6)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette?.primaryText ?? Color.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if isLastWatched {
                    Text("上次看到这里")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14), in: .capsule)
                }

                Spacer(minLength: 2)

                HStack(spacing: 10) {
                    HStack(spacing: 3) {
                        Image(systemName: "play.circle")
                        Text(Format.count(item.playCount))
                    }
                    HStack(spacing: 3) {
                        Image(systemName: "quote.bubble")
                        Text(Format.count(item.danmakuCount))
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette?.secondaryText ?? Color.secondary)

                if let timeText = item.publishTimeText, !timeText.isEmpty {
                    Text(timeText)
                        .font(.caption2)
                        .foregroundStyle(palette?.tertiaryText ?? Color.secondary)
                        .lineLimit(1)
                } else if let date = item.publishDate {
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption2)
                        .foregroundStyle(palette?.tertiaryText ?? Color.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title)，播放 \(Format.count(item.playCount))")
    }
}

// MARK: - 多栏视频卡片（主页视频 / 最近投币 / 最近点赞，支持长按操作）

struct MemberVideoGridCard: View {
    let item: SpaceArchiveItem
    let fallbackOwner: Owner
    let palette: MemberThemePalette
    let onTap: () -> Void
    let onFavorite: () -> Void
    let onWatchLater: () -> Void

    private var videoModel: Video {
        item.toVideo(fallbackOwner: fallbackOwner)
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topLeading) {
                    CoverView(
                        assetName: item.coverURL?.absoluteString,
                        duration: item.durationSeconds > 0 ? TimeInterval(item.durationSeconds) : nil
                    )

                    if let badge = item.badges.first {
                        Text(badge)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(badge.contains("充电") ? Color.pink : Color.accentColor, in: .capsule)
                            .padding(6)
                    }
                }

                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Image(systemName: "play.circle")
                        Text(Format.count(item.playCount))
                    }
                    HStack(spacing: 3) {
                        Image(systemName: "quote.bubble")
                        Text(Format.count(item.danmakuCount))
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(palette.secondaryText)
            }
            .padding(8)
            .background(palette.cardSurface, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        #if !os(macOS)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
        #endif
        .contextMenu {
            VideoContextMenu(
                video: videoModel,
                onFavorite: onFavorite,
                onWatchLater: onWatchLater
            )
        }
    }
}

// MARK: - 音频 / 专栏 / 图文 / 合集 / 追番 / 课堂行卡片

struct MemberAudioRow: View {
    let item: SpaceAudioItem
    let palette: MemberThemePalette

    var body: some View {
        HStack(spacing: 12) {
            BilibiliImage(source: item.coverURL?.absoluteString) {
                RoundedRectangle(cornerRadius: 10).fill(palette.cardSurface)
            }
            .frame(width: 60, height: 60)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                HStack(spacing: 10) {
                    if item.playCount > 0 {
                        Label(Format.count(item.playCount), systemImage: "headphones")
                    }
                    if item.commentCount > 0 {
                        Label(Format.count(item.commentCount), systemImage: "bubble.left")
                    }
                    if let date = item.createdAt {
                        Text(date, format: .relative(presentation: .named))
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(palette.secondaryText)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.circle.fill")
                .font(.title3)
                .foregroundStyle(palette.secondaryText)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

struct MemberArticleRow: View {
    let item: SpaceArticleItem
    let palette: MemberThemePalette

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let cover = item.coverURL {
                CoverView(assetName: cover.absoluteString)
                    .frame(width: 112)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                if !item.summary.isEmpty {
                    Text(item.summary)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(2)
                }
                HStack(spacing: 10) {
                    Text("\(Format.count(item.viewCount)) 阅读")
                    Text("\(Format.count(item.likeCount)) 赞")
                    if let date = item.publishDate {
                        Text(date, format: .relative(presentation: .named))
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(palette.tertiaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

struct MemberOpusGridCard: View {
    let item: SpaceOpusItem
    let palette: MemberThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let cover = item.coverURL {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 132)
                    .overlay {
                        BilibiliImage(source: cover.absoluteString) {
                            Rectangle().fill(palette.cardSurface)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
            }
            Text(item.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let like = item.likeText, !like.isEmpty {
                Label(like, systemImage: "heart")
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardSurface, in: .rect(cornerRadius: 14, style: .continuous))
    }
}

struct MemberSeasonSeriesRow: View {
    let item: SpaceSeasonSeriesItem
    let palette: MemberThemePalette

    var body: some View {
        HStack(spacing: 12) {
            CoverView(assetName: item.coverURL?.absoluteString)
                .frame(width: 124)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(item.isSeason ? "合集" : "系列")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(palette.chipBackground, in: .capsule)
                    Text("\(item.total) 个视频")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                }
                if !item.description.isEmpty {
                    Text(item.description)
                        .font(.caption2)
                        .foregroundStyle(palette.tertiaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.tertiaryText)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

struct MemberBangumiGridCard: View {
    let item: SpaceBangumiItem
    let palette: MemberThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .topTrailing) {
                Color.clear
                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                    .overlay {
                        BilibiliImage(source: item.coverURL?.absoluteString) {
                            RoundedRectangle(cornerRadius: 10).fill(palette.cardSurface)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))

                if let badge = item.badge, !badge.isEmpty {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badge.contains("会员") ? Color.pink : Color.accentColor, in: .capsule)
                        .padding(5)
                }
            }
            Text(item.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primaryText)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let sub = item.progressText ?? item.subtitle, !sub.isEmpty {
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }
        }
    }
}

struct MemberCheeseRow: View {
    let item: SpaceCheeseItem
    let palette: MemberThemePalette

    var body: some View {
        HStack(spacing: 12) {
            CoverView(assetName: item.coverURL?.absoluteString)
                .frame(width: 124)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(2)
                }
                if let status = item.statusText, !status.isEmpty {
                    Text(status)
                        .font(.caption2)
                        .foregroundStyle(palette.tertiaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}

// MARK: - 合集 / 系列详情视频列表（单栏支持左滑收藏与稍后再看）

struct MemberSeasonSeriesDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    let mid: Int
    let item: SpaceSeasonSeriesItem
    var authorName: String? = nil
    var authorFaceURL: URL? = nil
    var onOpenVideo: ((String, String) -> Void)? = nil

    @State private var videos: [SpaceArchiveItem] = []
    @State private var sortAsc = false
    @State private var nextCursor: Int?
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var state: LoadState<[SpaceArchiveItem]> = .loading
    @State private var favoriteTarget: VideoKey?

    var body: some View {
        LoadableContent(state: state, retry: { Task { await loadInitial() } }) { list in
            if DeviceLayoutMode.isPadOrMac {
                padCardContent(list)
            } else if list.isEmpty {
                ContentUnavailableView("暂无视频", systemImage: "film")
            } else {
                List {
                    ForEach(list) { video in
                        Button {
                            openVideo(video, in: list)
                        } label: {
                            MemberVideoListRow(item: video)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if let key = video.videoKey {
                                Button {
                                    Task { await uiState.addWatchLater(videoKey: key, using: services) }
                                } label: {
                                    Label("稍后再看", systemImage: "clock.badge")
                                }
                                .tint(.blue)

                                Button {
                                    uiState.requireLogin(services: services) {
                                        favoriteTarget = key
                                    }
                                } label: {
                                    Label("收藏", systemImage: "star")
                                }
                                .tint(.orange)
                            }
                        }
                        .onAppear {
                            if video.id == list.last?.id, hasMore, !isLoadingMore {
                                Task { await loadMore() }
                            }
                        }
                    }

                    if isLoadingMore {
                        HStack { Spacer(); ProgressView(); Spacer() }
                            .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .refreshable { await loadInitial(showLoading: false) }
            }
        }
        .navigationTitle(item.name)
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
        .toolbar {
            ToolbarItem(placement: .adaptiveTrailing) {
                Button {
                    sortAsc.toggle()
                } label: {
                    Label(sortAsc ? "正序" : "倒序", systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .sheet(item: $favoriteTarget) { key in
            FavoriteFoldersSheet(videoKey: key, services: services) { _ in
                uiState.showToast("收藏已更新")
            }
        }
        .task(id: sortAsc) {
            await loadInitial()
        }
    }

    private func padCardContent(_ list: [SpaceArchiveItem]) -> some View {
        let resolvedAuthor = authorName ?? list.first?.authorName
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                CollectionDetailHeaderView(
                    title: item.name,
                    coverURL: item.coverURL ?? list.first?.coverURL,
                    kindLabel: item.isSeason ? "合集" : "系列",
                    authorName: resolvedAuthor,
                    authorFaceURL: authorFaceURL,
                    intro: item.description,
                    mediaCount: max(item.total, list.count),
                    canPlay: !list.isEmpty,
                    onPlayAll: {
                        playQueue(from: list, startingAt: nil)
                    }
                )

                if list.isEmpty {
                    ContentUnavailableView("暂无视频", systemImage: "film")
                        .padding(.vertical, 32)
                } else {
                    AdaptiveCardGrid(minColumnWidth: 250, maxColumnWidth: 360) {
                        ForEach(list) { video in
                            AdaptiveContentCard(
                                descriptor: AdaptiveCardDescriptor(
                                    kind: .video,
                                    title: video.title,
                                    subtitle: video.authorName ?? resolvedAuthor,
                                    footnote: "\(Format.count(video.playCount)) 播放 · \(Format.count(video.danmakuCount)) 弹幕",
                                    coverURL: video.coverURL,
                                    durationSeconds: video.durationSeconds > 0 ? video.durationSeconds : nil,
                                    topLeadingBadge: video.badges.first.map {
                                        .init($0, tint: $0.contains("充电") ? .pink : .accentColor)
                                    }
                                ),
                                onTap: {
                                    openVideo(video, in: list)
                                },
                                contextMenu: {
                                    if let key = video.videoKey {
                                        Button("添加到收藏夹", systemImage: "star") {
                                            uiState.requireLogin(services: services) {
                                                favoriteTarget = key
                                            }
                                        }
                                        Button("稍后再看", systemImage: "clock.badge.plus") {
                                            Task { await uiState.addWatchLater(videoKey: key, using: services) }
                                        }
                                        Divider()
                                        ShareLink(
                                            item: VideoShareHelper.videoURL(bvid: key.bvid),
                                            subject: Text(video.title)
                                        ) {
                                            Label("分享视频", systemImage: "square.and.arrow.up")
                                        }
                                        Button("复制视频链接", systemImage: "link") {
                                            VideoShareHelper.copyToPasteboard(VideoShareHelper.videoURL(bvid: key.bvid).absoluteString)
                                            uiState.showToast("已复制链接")
                                        }
                                    }
                                    if let cover = video.coverURL {
                                        Button("保存封面", systemImage: "photo.badge.arrow.down") {
                                            Task { await uiState.saveCoverImage(urlString: cover.absoluteString, title: video.title) }
                                        }
                                    }
                                }
                            )
                            .onAppear {
                                if video.id == list.last?.id, hasMore, !isLoadingMore {
                                    Task { await loadMore() }
                                }
                            }
                        }
                    }

                    if isLoadingMore {
                        HStack { Spacer(); ProgressView(); Spacer() }
                            .padding(.vertical, 12)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .refreshable { await loadInitial(showLoading: false) }
    }

    private func openVideo(_ video: SpaceArchiveItem, in list: [SpaceArchiveItem]) {
        if let onOpenVideo {
            onOpenVideo(video.bvid, video.title)
        } else {
            playQueue(from: list, startingAt: video)
        }
    }

    private func playQueue(from list: [SpaceArchiveItem], startingAt target: SpaceArchiveItem?) {
        let queueItems = list.compactMap { PlaybackQueueItem(archiveItem: $0, fallbackAuthor: authorName) }
        guard !queueItems.isEmpty else { return }
        let startIndex: Int
        if let target, let idx = queueItems.firstIndex(where: { $0.bvid == target.bvid }) {
            startIndex = idx
        } else {
            startIndex = 0
        }
        playerRouter.openQueue(
            title: item.name,
            source: .seasonSeries(id: item.id, title: item.name),
            items: queueItems,
            startIndex: startIndex
        )
    }

    private func loadInitial(showLoading: Bool = true) async {
        guard let member = services.member else { state = .failed; return }
        if showLoading { state = .loading }
        nextCursor = nil
        do {
            let page = try await member.fetchArchive(
                mid: mid,
                kind: item.isSeason ? .season : .series,
                aid: nil,
                order: nil,
                sortAsc: sortAsc,
                page: nil,
                next: nil,
                seasonID: item.isSeason ? item.rawID : nil,
                seriesID: item.isSeason ? nil : item.rawID,
                includeCursor: false
            )
            videos = page.items
            nextCursor = page.nextCursor
            hasMore = page.hasNext
            state = .loaded(videos)
        } catch {
            if !isCancellationError(error) { state = .failed }
        }
    }

    private func loadMore() async {
        guard let member = services.member, !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await member.fetchArchive(
            mid: mid,
            kind: item.isSeason ? .season : .series,
            aid: nil,
            order: nil,
            sortAsc: sortAsc,
            page: nil,
            next: nextCursor,
            seasonID: item.isSeason ? item.rawID : nil,
            seriesID: item.isSeason ? nil : item.rawID,
            includeCursor: false
        ) {
            let existing = Set(videos.map(\.id))
            videos.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.nextCursor
            hasMore = page.hasNext
            state = .loaded(videos)
        }
    }
}

// MARK: - 最近投币 / 最近点赞视频二级页（2 列网格，长按操作）

struct MemberCoinLikeArchiveListView: View {
    enum Mode: Hashable {
        case coin
        case like
        var title: String { self == .coin ? "最近投币的视频" : "最近点赞的视频" }
    }

    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.colorScheme) private var colorScheme

    let mid: Int
    let owner: Owner
    let mode: Mode
    var onOpenVideo: ((String, String) -> Void)? = nil

    @State private var items: [SpaceArchiveItem] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var state: LoadState<[SpaceArchiveItem]> = .loading
    @State private var favoriteTarget: VideoKey?

    private let columns = [
        GridItem(.flexible(), spacing: 12, alignment: .top),
        GridItem(.flexible(), spacing: 12, alignment: .top),
    ]

    var body: some View {
        let palette = MemberThemePalette.fallback(for: colorScheme)
        LoadableContent(state: state, retry: { Task { await loadInitial() } }) { list in
            if list.isEmpty {
                ContentUnavailableView("暂无视频", systemImage: "film")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(list) { item in
                            MemberVideoGridCard(
                                item: item,
                                fallbackOwner: owner,
                                palette: palette,
                                onTap: {
                                    if let onOpenVideo {
                                        onOpenVideo(item.bvid, item.title)
                                    } else {
                                        playerRouter.open(bvid: item.bvid, title: item.title)
                                    }
                                },
                                onFavorite: {
                                    guard let key = item.videoKey else { return }
                                    uiState.requireLogin(services: services) {
                                        favoriteTarget = key
                                    }
                                },
                                onWatchLater: {
                                    guard let key = item.videoKey else { return }
                                    Task { await uiState.addWatchLater(videoKey: key, using: services) }
                                }
                            )
                            .onAppear {
                                if item.id == list.last?.id, hasMore, !isLoadingMore {
                                    Task { await loadMore() }
                                }
                            }
                        }
                    }
                    .padding(16)

                    if isLoadingMore {
                        ProgressView().padding(.vertical, 12)
                    }
                }
                .refreshable { await loadInitial(showLoading: false) }
            }
        }
        .navigationTitle(mode.title)
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
        .sheet(item: $favoriteTarget) { key in
            FavoriteFoldersSheet(videoKey: key, services: services) { _ in
                uiState.showToast("收藏已更新")
            }
        }
        .task { await loadInitial() }
    }

    private func loadInitial(showLoading: Bool = true) async {
        guard let member = services.member else { state = .failed; return }
        if showLoading { state = .loading }
        page = 1
        do {
            let res = mode == .coin
                ? try await member.fetchCoinArchives(mid: mid, page: 1)
                : try await member.fetchLikeArchives(mid: mid, page: 1)
            items = res.items
            hasMore = res.hasMore
            state = .loaded(items)
        } catch {
            if !isCancellationError(error) { state = .failed }
        }
    }

    private func loadMore() async {
        guard let member = services.member, !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = page + 1
        let res = mode == .coin
            ? try? await member.fetchCoinArchives(mid: mid, page: next)
            : try? await member.fetchLikeArchives(mid: mid, page: next)
        if let res {
            let existing = Set(items.map(\.id))
            items.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            page = next
            hasMore = res.hasMore
            state = .loaded(items)
        }
    }
}
