import Observation
import SwiftUI

/// 订阅列表状态管理器（@State 持有，防侧边栏切换闪烁）。
@MainActor
@Observable
final class SubscriptionsListViewModel {
    var items: [SubscriptionItem] = []
    var nextCursor: SubscriptionCursor? = nil
    var isLoadingMore = false
    var state: LoadState<[SubscriptionItem]> = .loading

    @ObservationIgnored private var loadedGeneration: Int? = nil

    func filteredItems(searchText: String) -> [SubscriptionItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.upperName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    func loadIfNeeded(using services: AppServices, uiState: AppUIState) async {
        let generation = services.accountGeneration
        guard services.account.state.isAuthenticated else {
            items = []
            nextCursor = nil
            loadedGeneration = generation
            return
        }
        if loadedGeneration == generation, case .loaded = state {
            return
        }
        await loadInitial(isRefresh: false, using: services, uiState: uiState)
    }

    func loadInitial(isRefresh: Bool = false, using services: AppServices, uiState: AppUIState) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh && items.isEmpty {
            state = .loading
        }
        do {
            let page = try await services.subscriptions.subscriptions(after: nil)
            items = page.items
            nextCursor = page.next
            loadedGeneration = services.accountGeneration
            state = .loaded(items)
        } catch {
            if isCancellationError(error) { return }
            if items.isEmpty {
                state = .failed
            } else {
                uiState.showToast(AppUIState.errorMessage(for: error, fallback: "刷新失败"))
            }
        }
    }

    func loadMore(using services: AppServices) async {
        guard !isLoadingMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await services.subscriptions.subscriptions(after: cursor) {
            let existing = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(items)
        }
    }

    func unsubscribe(
        _ item: SubscriptionItem,
        using services: AppServices,
        uiState: AppUIState,
        collectionsStore: LibraryCollectionsStore?
    ) async {
        do {
            try await services.subscriptions.cancelSubscription(item)
            items.removeAll { $0.id == item.id }
            state = .loaded(items)
            collectionsStore?.removeSubscriptionLocally(id: item.id)
            uiState.showToast("已取消订阅")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "取消订阅失败"))
        }
    }
}

/// 订阅列表：
/// - iPhone 端原样保留 List + 左滑取消订阅 + 底部搜索栏；
/// - iPadOS / macOS 端使用自适应卡片网格 + 完整长按菜单。
struct SubscriptionsListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(LibraryCollectionsStore.self) private var collectionsStore: LibraryCollectionsStore?

    @State private var viewModel = SubscriptionsListViewModel()
    @State private var searchText = ""

    var body: some View {
        let filteredItems = viewModel.filteredItems(searchText: searchText)

        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看订阅列表", systemImage: "rectangle.stack")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LoadableContent(state: viewModel.state, retry: {
                    Task { await viewModel.loadInitial(using: services, uiState: uiState) }
                }) { _ in
                    if filteredItems.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("暂无订阅列表", systemImage: "rectangle.stack")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else if DeviceLayoutMode.isPadOrMac {
                        cardGridContent(filteredItems)
                    } else {
                        compactListContent(filteredItems)
                    }
                }
            }
        }
        .navigationTitle("订阅列表")
        #if os(iOS)
        .adaptiveRootTitleDisplayMode(compactDefault: .inline)
        #endif
        .adaptiveLibrarySearch(text: $searchText, prompt: "搜索订阅列表")
        .refreshable {
            await Task { await viewModel.loadInitial(isRefresh: true, using: services, uiState: uiState) }.value
        }
        .task(id: services.accountGeneration) {
            await viewModel.loadIfNeeded(using: services, uiState: uiState)
        }
    }

    // MARK: - iPadOS / macOS 自适应卡片网格

    private func cardGridContent(_ filteredItems: [SubscriptionItem]) -> some View {
        ScrollView {
            AdaptiveCardGrid(minColumnWidth: 250, maxColumnWidth: 360) {
                ForEach(filteredItems) { item in
                    NavigationLink(value: LibraryView.Route.subscriptionDetail(item)) {
                        AdaptiveCardSurface(descriptor: cardDescriptor(for: item))
                    }
                    .buttonStyle(.plain)
                    .adaptiveCardContextMenu {
                        if let cover = item.coverURL {
                            Button("保存封面", systemImage: "photo.badge.arrow.down") {
                                Task { await uiState.saveCoverImage(urlString: cover.absoluteString, title: item.title) }
                            }
                            Divider()
                        }
                        Button("取消订阅", systemImage: "trash", role: .destructive) {
                            Task {
                                await viewModel.unsubscribe(
                                    item,
                                    using: services,
                                    uiState: uiState,
                                    collectionsStore: collectionsStore
                                )
                            }
                        }
                    }
                    .onAppear {
                        if searchText.isEmpty, item.id == viewModel.items.last?.id, viewModel.nextCursor != nil {
                            Task { await viewModel.loadMore(using: services) }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            if viewModel.isLoadingMore {
                ProgressView()
                    .padding(.vertical, 16)
            }
        }
    }

    private func cardDescriptor(for item: SubscriptionItem) -> AdaptiveCardDescriptor {
        let badgeTint: Color = item.kind == .season ? .indigo : .blue
        return AdaptiveCardDescriptor(
            kind: item.kind == .season ? .collection : .subscription,
            title: item.title,
            subtitle: item.upperName,
            footnote: "\(item.kind.label) · \(item.mediaCount) 个内容",
            coverURL: item.coverURL,
            placeholderSymbol: "rectangle.stack.fill",
            countBadgeText: "\(item.mediaCount) 个内容",
            topTrailingBadge: .init(item.kind.label, tint: badgeTint)
        )
    }

    // MARK: - iPhone 原生列表（严格保留现状）

    private func compactListContent(_ filteredItems: [SubscriptionItem]) -> some View {
        List {
            ForEach(filteredItems) { item in
                NavigationLink(value: LibraryView.Route.subscriptionDetail(item)) {
                    HStack(spacing: 12) {
                        CoverView(assetName: item.coverURL?.absoluteString)
                            .frame(width: 96)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.body.weight(.semibold))
                                .lineLimit(2)
                            HStack(spacing: 6) {
                                Text(item.kind.label)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(.tertiarySystemFill), in: .capsule)
                                Text("\(item.mediaCount) 个内容")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let upper = item.upperName, !upper.isEmpty {
                                Text(upper)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .swipeActions(edge: .trailing) {
                    Button("取消订阅", role: .destructive) {
                        Task {
                            await viewModel.unsubscribe(
                                item,
                                using: services,
                                uiState: uiState,
                                collectionsStore: collectionsStore
                            )
                        }
                    }
                }
                .onAppear {
                    if searchText.isEmpty, item.id == viewModel.items.last?.id, viewModel.nextCursor != nil {
                        Task { await viewModel.loadMore(using: services) }
                    }
                }
            }

            if viewModel.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
    }
}

/// 单个订阅合集/收藏夹详情页状态管理器。
@MainActor
@Observable
final class SubscriptionDetailViewModel {
    var videos: [FavoriteVideo] = []
    var headerInfo: CollectionHeaderInfo? = nil
    var currentPage = 1
    var hasMore = false
    var isLoadingMore = false
    var state: LoadState<[FavoriteVideo]> = .loading

    @ObservationIgnored private var loadedItemID: Int? = nil

    func filteredVideos(searchText: String) -> [FavoriteVideo] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return videos }
        return videos.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.upperName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    func loadIfNeeded(item: SubscriptionItem, using services: AppServices, uiState: AppUIState) async {
        if loadedItemID == item.id, case .loaded = state {
            return
        }
        await loadInitial(item: item, isRefresh: false, using: services, uiState: uiState)
    }

    func loadInitial(item: SubscriptionItem, isRefresh: Bool = false, using services: AppServices, uiState: AppUIState) async {
        if !isRefresh && videos.isEmpty {
            state = .loading
        }
        do {
            let result = try await services.subscriptions.subscriptionDetail(for: item, page: 1)
            if let info = result.info {
                headerInfo = info
            }
            videos = result.items
            hasMore = result.hasMore
            currentPage = 1
            loadedItemID = item.id
            state = .loaded(videos)
        } catch {
            if isCancellationError(error) { return }
            if videos.isEmpty {
                state = .failed
            } else {
                uiState.showToast(AppUIState.errorMessage(for: error, fallback: "刷新失败"))
            }
        }
    }

    func loadMore(item: SubscriptionItem, using services: AppServices, playerRouter: PlayerRouter) async {
        guard !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = currentPage + 1
        if let result = try? await services.subscriptions.subscriptionDetail(for: item, page: next) {
            let existing = Set(videos.map(\.id))
            let fresh = result.items.filter { !existing.contains($0.id) }
            videos.append(contentsOf: fresh)
            currentPage = next
            hasMore = result.hasMore
            state = .loaded(videos)
            if case .subscription(let qID, _) = playerRouter.queue.source, qID == item.id {
                playerRouter.queue.appendUnique(fresh.compactMap(PlaybackQueueItem.init))
            }
        }
    }
}

/// 单个订阅合集 / 订阅收藏夹详情页：
/// - iPhone 端原样保留 List + 底部搜索栏；
/// - iPadOS / macOS 端顶部显示 Hero 头部（左封面，右名称/作者/简介/播放按钮）+ 下方自适应卡片网格与长按菜单。
struct SubscriptionDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(LibraryCollectionsStore.self) private var collectionsStore: LibraryCollectionsStore?

    let item: SubscriptionItem

    @State private var viewModel = SubscriptionDetailViewModel()
    @State private var searchText = ""
    @State private var favoritePickerTarget: FavoriteVideo?
    @State private var selectedAuthorRoute: MemberSpaceRoute?

    private var resolvedTitle: String {
        viewModel.headerInfo?.title ?? item.title
    }

    private var resolvedCoverURL: URL? {
        viewModel.headerInfo?.coverURL ?? item.coverURL ?? viewModel.videos.first?.coverURL
    }

    private var resolvedAuthorName: String? {
        viewModel.headerInfo?.upperName ?? item.upperName
    }

    private var resolvedAuthorMid: Int? {
        viewModel.headerInfo?.upperMid ?? item.upperMid
    }

    private var resolvedAuthorFace: URL? {
        viewModel.headerInfo?.upperFaceURL ?? item.upperFaceURL
    }

    private var resolvedIntro: String {
        let infoIntro = viewModel.headerInfo?.intro.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return infoIntro.isEmpty ? item.intro : infoIntro
    }

    private var resolvedMediaCount: Int {
        viewModel.headerInfo?.mediaCount ?? max(item.mediaCount, viewModel.videos.count)
    }

    private var resolvedViewCount: Int? {
        viewModel.headerInfo?.viewCount ?? item.viewCount
    }

    var body: some View {
        let filteredVideos = viewModel.filteredVideos(searchText: searchText)

        LoadableContent(state: viewModel.state, retry: {
            Task { await viewModel.loadInitial(item: item, using: services, uiState: uiState) }
        }) { _ in
            if DeviceLayoutMode.isPadOrMac {
                padCardContent(filteredVideos)
            } else {
                compactListContent(filteredVideos)
            }
        }
        .navigationTitle(resolvedTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .adaptiveLibrarySearch(text: $searchText, prompt: "在\(resolvedTitle)中搜索")
        #if !os(macOS)
        .navigationDestination(item: $selectedAuthorRoute) { route in
            MemberSpaceView(
                mid: route.mid,
                initialName: route.initialName,
                initialFace: route.initialFace
            )
        }
        #endif
        .refreshable {
            await Task { await viewModel.loadInitial(item: item, isRefresh: true, using: services, uiState: uiState) }.value
        }
        .task(id: item.id) {
            await viewModel.loadIfNeeded(item: item, using: services, uiState: uiState)
        }
        .sheet(item: $favoritePickerTarget) { target in
            if let key = target.video {
                QuickFavoritePickerSheet(videoKey: key, title: target.title)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - iPadOS / macOS Hero 头部 + 自适应卡片网格

    private func padCardContent(_ filteredVideos: [FavoriteVideo]) -> some View {
        let queueItems = filteredVideos.compactMap(PlaybackQueueItem.init)

        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                CollectionDetailHeaderView(
                    title: resolvedTitle,
                    coverURL: resolvedCoverURL,
                    kindLabel: item.kind.label,
                    authorName: resolvedAuthorName,
                    authorFaceURL: resolvedAuthorFace,
                    intro: resolvedIntro,
                    mediaCount: resolvedMediaCount,
                    viewCount: resolvedViewCount,
                    canPlay: !queueItems.isEmpty,
                    onTapAuthor: resolvedAuthorMid.flatMap { mid in
                        mid > 0 ? {
                            #if os(macOS)
                            // macOS 尚未迁移 `MemberSpaceView`，先交给系统浏览器打开个人空间。
                            MacExternalLink.openMemberSpace(mid: mid)
                            #else
                            selectedAuthorRoute = MemberSpaceRoute(
                                mid: mid,
                                initialName: resolvedAuthorName,
                                initialFace: resolvedAuthorFace?.absoluteString
                            )
                            #endif
                        } : nil
                    },
                    onPlayAll: {
                        playQueue(from: filteredVideos, startingAt: nil)
                    },
                    secondaryActions: {
                        Button("取消订阅", systemImage: "bookmark.slash", role: .destructive) {
                            Task {
                                do {
                                    try await services.subscriptions.cancelSubscription(item)
                                    collectionsStore?.removeSubscriptionLocally(id: item.id)
                                    uiState.showToast("已取消订阅")
                                    dismiss()
                                } catch {
                                    uiState.showToast(AppUIState.errorMessage(for: error, fallback: "取消订阅失败"))
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                    }
                )

                if filteredVideos.isEmpty {
                    if searchText.isEmpty {
                        ContentUnavailableView("暂无内容", systemImage: "rectangle.stack")
                            .padding(.vertical, 32)
                    } else {
                        ContentUnavailableView.search(text: searchText)
                            .padding(.vertical, 32)
                    }
                } else {
                    AdaptiveCardGrid(minColumnWidth: 250, maxColumnWidth: 360) {
                        ForEach(filteredVideos) { video in
                            AdaptiveContentCard(
                                descriptor: AdaptiveCardDescriptor(
                                    kind: .video,
                                    title: video.title,
                                    subtitle: video.upperName,
                                    footnote: video.video == nil ? "已失效" : nil,
                                    coverURL: video.coverURL,
                                    durationSeconds: video.durationSeconds,
                                    topTrailingBadge: video.video == nil ? .init("已失效", tint: .gray) : nil,
                                    isPlayable: video.video != nil
                                ),
                                onTap: {
                                    if video.video != nil {
                                        playQueue(from: filteredVideos, startingAt: video)
                                    } else {
                                        uiState.showToast("该视频暂不可播放")
                                    }
                                },
                                contextMenu: {
                                    if let key = video.video {
                                        Button("添加到收藏夹", systemImage: "star") {
                                            favoritePickerTarget = video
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
                                if video.id == viewModel.videos.last?.id, viewModel.hasMore {
                                    Task { await viewModel.loadMore(item: item, using: services, playerRouter: playerRouter) }
                                }
                            }
                        }
                    }

                    if viewModel.isLoadingMore {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .padding(.vertical, 12)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    // MARK: - iPhone 原生列表（严格保留现状）

    @ViewBuilder
    private func compactListContent(_ filteredVideos: [FavoriteVideo]) -> some View {
        if filteredVideos.isEmpty {
            if searchText.isEmpty {
                ContentUnavailableView("暂无内容", systemImage: "rectangle.stack")
            } else {
                ContentUnavailableView.search(text: searchText)
            }
        } else {
            List {
                ForEach(filteredVideos) { video in
                    Button {
                        if video.video != nil {
                            playQueue(from: filteredVideos, startingAt: video)
                        } else {
                            uiState.showToast("该视频暂不可播放")
                        }
                    } label: {
                        LibraryMediaRow(
                            title: video.title,
                            subtitle: video.upperName,
                            detail: nil,
                            coverURL: video.coverURL,
                            duration: video.durationSeconds,
                            isPlayable: video.video != nil
                        )
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if item.kind == .season, let key = video.video {
                            Button {
                                Task { await uiState.addWatchLater(videoKey: key, using: services) }
                            } label: {
                                Label("稍后再看", systemImage: "clock")
                            }
                            .tint(.blue)
                            Button {
                                favoritePickerTarget = video
                            } label: {
                                Label("添加到收藏", systemImage: "star")
                            }
                            .tint(.orange)
                        }
                    }
                    .onAppear {
                        if video.id == viewModel.videos.last?.id, viewModel.hasMore {
                            Task { await viewModel.loadMore(item: item, using: services, playerRouter: playerRouter) }
                        }
                    }
                }

                if viewModel.isLoadingMore {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
        }
    }

    private func playQueue(from list: [FavoriteVideo], startingAt target: FavoriteVideo?) {
        let queueItems = list.compactMap(PlaybackQueueItem.init)
        guard !queueItems.isEmpty else {
            uiState.showToast("该合集暂无可播放视频")
            return
        }
        let startIndex: Int
        if let targetBVID = target?.video?.bvid,
           let idx = queueItems.firstIndex(where: { $0.bvid == targetBVID }) {
            startIndex = idx
        } else {
            startIndex = 0
        }
        playerRouter.openQueue(
            title: resolvedTitle,
            source: .subscription(id: item.id, title: resolvedTitle),
            items: queueItems,
            startIndex: startIndex
        )
    }
}
