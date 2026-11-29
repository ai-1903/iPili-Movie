import Observation
import SwiftUI

/// 浏览记录页面状态管理器（@State 持有，防止侧边栏展开/收起触发重复加载与白屏闪现）。
@MainActor
@Observable
final class HistoryViewModel {
    private static let pinnedDefaultsKey = "ipili.history.pinnedIDs"

    var entries: [HistoryEntry] = []
    var nextCursor: HistoryCursor? = nil
    var isLoadingMore = false
    var state: LoadState<[HistoryEntry]> = .loading
    var remoteSearchResults: [HistoryEntry]? = nil
    var pinnedIDs: [String] = UserDefaults.standard.stringArray(forKey: HistoryViewModel.pinnedDefaultsKey) ?? []

    @ObservationIgnored private var loadedGeneration: Int? = nil

    func displayedEntries(searchText: String) -> [HistoryEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [HistoryEntry]
        if trimmed.isEmpty {
            base = entries
        } else if let remoteSearchResults {
            base = remoteSearchResults
        } else {
            base = entries.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed)
                    || ($0.authorName?.localizedCaseInsensitiveContains(trimmed) ?? false)
            }
        }
        guard !pinnedIDs.isEmpty else { return base }
        let pinnedRank = Dictionary(uniqueKeysWithValues: pinnedIDs.enumerated().map { ($1, $0) })
        let pinned = base.filter { pinnedRank[$0.id] != nil }
            .sorted { (pinnedRank[$0.id] ?? 0) < (pinnedRank[$1.id] ?? 0) }
        let normal = base.filter { pinnedRank[$0.id] == nil }
        return pinned + normal
    }

    func loadIfNeeded(using services: AppServices, uiState: AppUIState) async {
        let generation = services.accountGeneration
        guard services.account.state.isAuthenticated else {
            entries = []
            nextCursor = nil
            remoteSearchResults = nil
            loadedGeneration = generation
            return
        }
        if loadedGeneration == generation, case .loaded = state {
            return
        }
        await loadInitial(isRefresh: false, using: services, uiState: uiState)
    }

    func loadInitial(isRefresh: Bool, using services: AppServices, uiState: AppUIState) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh && entries.isEmpty {
            state = .loading
        }
        do {
            let page = try await services.history.page(after: nil)
            entries = page.items
            nextCursor = page.next
            remoteSearchResults = nil
            loadedGeneration = services.accountGeneration
            state = .loaded(entries)
        } catch {
            if isCancellationError(error) { return }
            if entries.isEmpty {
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
        if let page = try? await services.history.page(after: cursor) {
            let existing = Set(entries.map(\.id))
            entries.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(entries)
        }
    }

    func performRemoteSearch(keyword: String, using services: AppServices) async {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { remoteSearchResults = nil; return }
        if let results = try? await services.history.search(keyword: trimmed, page: 1) {
            remoteSearchResults = results
        }
    }

    func remove(_ entry: HistoryEntry, using services: AppServices, uiState: AppUIState) async {
        do {
            try await services.history.remove(entry.deleteKey)
            entries.removeAll { $0.id == entry.id }
            remoteSearchResults?.removeAll { $0.id == entry.id }
            pinnedIDs.removeAll { $0 == entry.id }
            UserDefaults.standard.set(pinnedIDs, forKey: Self.pinnedDefaultsKey)
            state = .loaded(entries)
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "删除失败"))
        }
    }

    func addToWatchLater(_ entry: HistoryEntry, using services: AppServices, uiState: AppUIState) async {
        guard let key = entry.playbackKey?.video else { return }
        do {
            try await services.later.setIncluded(true, video: key)
            uiState.showToast("已加入稍后再看")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "加入稍后再看失败"))
        }
    }

    func togglePin(_ entry: HistoryEntry, uiState: AppUIState) {
        if let index = pinnedIDs.firstIndex(of: entry.id) {
            pinnedIDs.remove(at: index)
            uiState.showToast("已取消置顶")
        } else {
            pinnedIDs.insert(entry.id, at: 0)
            uiState.showToast("已在 App 内置顶")
        }
        UserDefaults.standard.set(pinnedIDs, forKey: Self.pinnedDefaultsKey)
    }
}

/// 浏览记录（观看历史）：
/// - iPhone 端原样保留 List + 左右滑动操作与底部搜索栏；
/// - iPadOS / macOS 端使用通用自适应内容卡片网格 + 不透明圆角矩形悬浮长按菜单（完整映射原左右滑操作）。
struct HistoryListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var viewModel = HistoryViewModel()
    @State private var searchText = ""
    @State private var favoriteTarget: HistoryEntry?

    var body: some View {
        let displayedEntries = viewModel.displayedEntries(searchText: searchText)

        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看浏览记录", systemImage: "clock")
                } description: {
                    Text("登录 BiliBili 账户以同步观看进度与历史记录")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LoadableContent(state: viewModel.state, retry: {
                    Task { await viewModel.loadInitial(isRefresh: false, using: services, uiState: uiState) }
                }) { _ in
                    if displayedEntries.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("暂无浏览记录", systemImage: "clock")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else if DeviceLayoutMode.isPadOrMac {
                        cardGridContent(displayedEntries)
                    } else {
                        compactListContent(displayedEntries)
                    }
                }
            }
        }
        .navigationTitle("浏览记录")
        #if os(iOS)
        .adaptiveRootTitleDisplayMode(compactDefault: .inline)
        #endif
        .adaptiveLibrarySearch(text: $searchText, prompt: "搜索浏览记录")
        .onSubmit(of: .search) {
            Task { await viewModel.performRemoteSearch(keyword: searchText, using: services) }
        }
        .onChange(of: searchText) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                viewModel.remoteSearchResults = nil
            }
        }
        .refreshable {
            await Task { await viewModel.loadInitial(isRefresh: true, using: services, uiState: uiState) }.value
        }
        .task(id: services.accountGeneration) {
            await viewModel.loadIfNeeded(using: services, uiState: uiState)
        }
        .sheet(item: $favoriteTarget) { entry in
            if let key = entry.playbackKey?.video {
                QuickFavoritePickerSheet(videoKey: key, title: entry.title)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - iPadOS / macOS 自适应卡片网格

    private func cardGridContent(_ displayedEntries: [HistoryEntry]) -> some View {
        ScrollView {
            AdaptiveCardGrid(minColumnWidth: 250, maxColumnWidth: 360) {
                ForEach(displayedEntries) { entry in
                    let isPinned = viewModel.pinnedIDs.contains(entry.id)
                    AdaptiveContentCard(
                        descriptor: cardDescriptor(for: entry, isPinned: isPinned),
                        onTap: {
                            if entry.canOpen {
                                playerRouter.open(entry)
                            } else {
                                uiState.showToast("该类型内容暂不支持播放")
                            }
                        },
                        contextMenu: {
                            Button(
                                isPinned ? "取消置顶" : "置顶",
                                systemImage: isPinned ? "pin.slash" : "pin"
                            ) {
                                viewModel.togglePin(entry, uiState: uiState)
                            }

                            if let key = entry.playbackKey?.video {
                                Button("添加到收藏夹", systemImage: "star") {
                                    favoriteTarget = entry
                                }
                                Button("稍后再看", systemImage: "clock.badge.plus") {
                                    Task { await viewModel.addToWatchLater(entry, using: services, uiState: uiState) }
                                }
                                Divider()
                                ShareLink(
                                    item: VideoShareHelper.videoURL(bvid: key.bvid),
                                    subject: Text(entry.title)
                                ) {
                                    Label("分享视频", systemImage: "square.and.arrow.up")
                                }
                                Button("复制视频链接", systemImage: "link") {
                                    VideoShareHelper.copyToPasteboard(VideoShareHelper.videoURL(bvid: key.bvid).absoluteString)
                                    uiState.showToast("已复制链接")
                                }
                            }

                            if let cover = entry.coverURL {
                                Button("保存封面", systemImage: "photo.badge.arrow.down") {
                                    Task { await uiState.saveCoverImage(urlString: cover.absoluteString, title: entry.title) }
                                }
                            }

                            Divider()
                            Button("删除", systemImage: "trash", role: .destructive) {
                                Task { await viewModel.remove(entry, using: services, uiState: uiState) }
                            }
                        }
                    )
                    .onAppear {
                        if searchText.isEmpty, entry.id == viewModel.entries.last?.id, viewModel.nextCursor != nil {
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

    // MARK: - iPhone 原生列表（严格保留现状）

    private func compactListContent(_ displayedEntries: [HistoryEntry]) -> some View {
        List {
            ForEach(displayedEntries) { entry in
                let isPinned = viewModel.pinnedIDs.contains(entry.id)
                Button {
                    if entry.canOpen {
                        playerRouter.open(entry)
                    } else {
                        uiState.showToast("该类型内容暂不支持播放")
                    }
                } label: {
                    LibraryMediaRow(
                        title: entry.title,
                        subtitle: entry.subtitle,
                        detail: progressText(for: entry),
                        coverURL: entry.coverURL,
                        duration: entry.durationSeconds,
                        isPlayable: entry.canOpen,
                        isPinned: isPinned
                    )
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("删除", systemImage: "trash", role: .destructive) {
                        Task { await viewModel.remove(entry, using: services, uiState: uiState) }
                    }
                    if entry.playbackKey != nil {
                        Button("收藏", systemImage: "star") {
                            favoriteTarget = entry
                        }
                        .tint(.orange)

                        Button("稍后再看", systemImage: "clock.badge.plus") {
                            Task { await viewModel.addToWatchLater(entry, using: services, uiState: uiState) }
                        }
                        .tint(.blue)
                    }
                }
                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                    Button(isPinned ? "取消置顶" : "置顶", systemImage: isPinned ? "pin.slash" : "pin") {
                        viewModel.togglePin(entry, uiState: uiState)
                    }
                    .tint(.indigo)
                }
                .onAppear {
                    if searchText.isEmpty, entry.id == viewModel.entries.last?.id, viewModel.nextCursor != nil {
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

    private func cardDescriptor(for entry: HistoryEntry, isPinned: Bool) -> AdaptiveCardDescriptor {
        let ratio: Double? = {
            if entry.isComplete { return 1.0 }
            guard let sec = entry.resumeSeconds, sec > 0,
                  let dur = entry.durationSeconds, dur > 0 else { return nil }
            return Double(sec) / Double(dur)
        }()
        return AdaptiveCardDescriptor(
            kind: .video,
            title: entry.title,
            subtitle: entry.subtitle,
            footnote: progressText(for: entry),
            coverURL: entry.coverURL,
            durationSeconds: entry.durationSeconds,
            topLeadingBadge: isPinned ? .init("置顶", systemImage: "pin.fill", tint: .indigo) : nil,
            topTrailingBadge: trailingBadge(for: entry),
            progress: ratio,
            isPlayable: entry.canOpen
        )
    }

    /// 右上角角标：番剧 / 课程 / 直播 / 专栏显示类型，仅真正不可播的条目才提示「暂不可播」。
    private func trailingBadge(for entry: HistoryEntry) -> AdaptiveCardDescriptor.Badge? {
        if let label = entry.typeLabel {
            return .init(label, tint: entry.canOpen ? .accentColor : .gray)
        }
        return entry.canOpen ? nil : .init("暂不可播", tint: .gray)
    }

    private func progressText(for entry: HistoryEntry) -> String {
        var parts: [String] = []
        if entry.isComplete {
            parts.append("已看完")
        } else if let sec = entry.resumeSeconds, sec > 0 {
            parts.append("看到 \(Format.duration(TimeInterval(sec)))")
        }
        if let viewedAt = entry.viewedAt {
            parts.append(viewedAt.formatted(.relative(presentation: .named)))
        }
        return parts.joined(separator: " · ")
    }
}
