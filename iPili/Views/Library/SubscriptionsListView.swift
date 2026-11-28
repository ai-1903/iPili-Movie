import SwiftUI

/// 订阅列表二级页：展示收藏的合集与订阅的收藏夹，支持左滑取消订阅、底部展开搜索栏。
struct SubscriptionsListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var items: [SubscriptionItem] = []
    @State private var nextCursor: SubscriptionCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[SubscriptionItem]> = .loading
    @State private var searchText = ""

    private var filteredItems: [SubscriptionItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.upperName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    var body: some View {
        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看订阅列表", systemImage: "rectangle.stack")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
                    if filteredItems.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("暂无订阅列表", systemImage: "rectangle.stack")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else {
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
                                        Task { await unsubscribe(item) }
                                    }
                                }
                                .onAppear {
                                    if searchText.isEmpty, item.id == items.last?.id, nextCursor != nil {
                                        Task { await loadMore() }
                                    }
                                }
                            }

                            if isLoadingMore {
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
            }
        }
        .navigationTitle("订阅列表")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .libraryBottomSearch(text: $searchText, prompt: "搜索订阅列表")
        .refreshable {
            await Task { await loadInitial(isRefresh: true) }.value
        }
        .task(id: services.accountGeneration) { await loadInitial(isRefresh: false) }
    }

    private func loadInitial(isRefresh: Bool = false) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh || items.isEmpty {
            state = .loading
        }
        do {
            let page = try await services.subscriptions.subscriptions(after: nil)
            items = page.items
            nextCursor = page.next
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

    private func loadMore() async {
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

    private func unsubscribe(_ item: SubscriptionItem) async {
        do {
            try await services.subscriptions.cancelSubscription(item)
            items.removeAll { $0.id == item.id }
            state = .loaded(items)
            uiState.showToast("已取消订阅")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "取消订阅失败"))
        }
    }
}

/// 单个订阅合集 / 订阅收藏夹的详情页。
struct SubscriptionDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    let item: SubscriptionItem

    @State private var videos: [FavoriteVideo] = []
    @State private var currentPage = 1
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var state: LoadState<[FavoriteVideo]> = .loading
    @State private var searchText = ""
    @State private var favoriteTarget: FavoriteVideo?

    private var filteredVideos: [FavoriteVideo] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return videos }
        return videos.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.upperName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    var body: some View {
        LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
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
                            if let key = video.video {
                                playerRouter.open(bvid: key.bvid, title: video.title)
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
                                    Task { await addWatchLater(key) }
                                } label: {
                                    Label("稍后再看", systemImage: "clock")
                                }
                                .tint(.blue)
                                Button {
                                    favoriteTarget = video
                                } label: {
                                    Label("添加到收藏", systemImage: "star")
                                }
                                .tint(.orange)
                            }
                        }
                        .onAppear {
                            if video.id == videos.last?.id, hasMore {
                                Task { await loadMore() }
                            }
                        }
                    }

                    if isLoadingMore {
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
        .sheet(item: $favoriteTarget) { video in
            if let key = video.video {
                QuickFavoritePickerSheet(videoKey: key, title: video.title)
            }
        }
        .navigationTitle(item.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .libraryBottomSearch(text: $searchText, prompt: "在\(item.title)中搜索")
        .refreshable {
            await Task { await loadInitial(isRefresh: true) }.value
        }
        .task(id: item.id) { await loadInitial(isRefresh: false) }
    }

    private func addWatchLater(_ key: VideoKey) async {
        do {
            try await services.later.setIncluded(true, video: key)
            uiState.showToast("已加入稍后再看")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "添加稍后再看失败"))
        }
    }

    private func loadInitial(isRefresh: Bool = false) async {
        if !isRefresh || videos.isEmpty {
            state = .loading
        }
        do {
            let result = try await services.subscriptions.subscriptionVideos(for: item, page: 1)
            videos = result.items
            hasMore = result.hasMore
            currentPage = 1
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

    private func loadMore() async {
        guard !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = currentPage + 1
        if let result = try? await services.subscriptions.subscriptionVideos(for: item, page: next) {
            let existing = Set(videos.map(\.id))
            videos.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            currentPage = next
            hasMore = result.hasMore
            state = .loaded(videos)
        }
    }
}
