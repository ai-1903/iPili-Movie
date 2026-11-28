import Observation
import SwiftUI

/// 稍后再看状态管理器（@State 持有，避免侧边栏展开/收起时重置为 Loading）。
@MainActor
@Observable
final class WatchLaterViewModel {
    var entries: [WatchLaterEntry] = []
    var nextCursor: WatchLaterCursor? = nil
    var isLoadingMore = false
    var state: LoadState<[WatchLaterEntry]> = .loading

    @ObservationIgnored private var loadedGeneration: Int? = nil

    func filteredEntries(searchText: String) -> [WatchLaterEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        return entries.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.authorName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    func loadIfNeeded(using services: AppServices, uiState: AppUIState) async {
        let generation = services.accountGeneration
        guard services.account.state.isAuthenticated else {
            entries = []
            nextCursor = nil
            loadedGeneration = generation
            return
        }
        if loadedGeneration == generation, case .loaded = state {
            return
        }
        await loadInitial(keyword: "", isRefresh: false, using: services, uiState: uiState)
    }

    func loadInitial(keyword: String = "", isRefresh: Bool = false, using services: AppServices, uiState: AppUIState) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh && entries.isEmpty {
            state = .loading
        }
        do {
            let page = try await services.later.page(keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines), after: nil)
            entries = page.items
            nextCursor = page.next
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

    func loadMore(searchText: String, using services: AppServices) async {
        guard !isLoadingMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await services.later.page(keyword: searchText.trimmingCharacters(in: .whitespacesAndNewlines), after: cursor) {
            let existing = Set(entries.map(\.id))
            entries.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(entries)
        }
    }

    func remove(_ entry: WatchLaterEntry, using services: AppServices, uiState: AppUIState) async {
        do {
            try await services.later.setIncluded(false, video: VideoKey(aid: entry.id, bvid: entry.bvid ?? ""))
            entries.removeAll { $0.id == entry.id }
            state = .loaded(entries)
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "移除失败"))
        }
    }
}

/// 稍后再看：
/// - iPhone 端原样保留 List + 左滑移除 + 底部搜索栏；
/// - iPadOS / macOS 端使用自适应卡片网格 + 完整长按菜单 + 连播队列播放。
struct WatchLaterListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var viewModel = WatchLaterViewModel()
    @State private var searchText = ""
    @State private var favoriteTarget: WatchLaterEntry?

    var body: some View {
        let filteredEntries = viewModel.filteredEntries(searchText: searchText)

        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看稍后再看", systemImage: "clock.badge")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LoadableContent(state: viewModel.state, retry: {
                    Task { await viewModel.loadInitial(using: services, uiState: uiState) }
                }) { _ in
                    if filteredEntries.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("稍后再看列表为空", systemImage: "clock.badge")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else if DeviceLayoutMode.isPadOrMac {
                        cardGridContent(filteredEntries)
                    } else {
                        compactListContent(filteredEntries)
                    }
                }
            }
        }
        .navigationTitle("稍后再看")
        #if os(iOS)
        .adaptiveRootTitleDisplayMode(compactDefault: .inline)
        #endif
        .adaptiveLibrarySearch(text: $searchText, prompt: "搜索稍后再看")
        .toolbar {
            if DeviceLayoutMode.isPadOrMac && !filteredEntries.isEmpty {
                ToolbarItem(placement: .adaptiveTrailing) {
                    Button {
                        playQueue(from: filteredEntries, startEntry: nil)
                    } label: {
                        Label("全部播放", systemImage: "play.fill")
                    }
                }
            }
        }
        .onSubmit(of: .search) {
            Task { await viewModel.loadInitial(keyword: searchText, using: services, uiState: uiState) }
        }
        .onChange(of: searchText) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await viewModel.loadInitial(keyword: "", isRefresh: true, using: services, uiState: uiState) }
            }
        }
        .refreshable {
            await Task { await viewModel.loadInitial(keyword: searchText, isRefresh: true, using: services, uiState: uiState) }.value
        }
        .task(id: services.accountGeneration) {
            await viewModel.loadIfNeeded(using: services, uiState: uiState)
        }
        .sheet(item: $favoriteTarget) { entry in
            if let bvid = entry.bvid, !bvid.isEmpty {
                QuickFavoritePickerSheet(videoKey: VideoKey(aid: entry.id, bvid: bvid), title: entry.title)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - iPadOS / macOS 自适应卡片网格

    private func cardGridContent(_ filteredEntries: [WatchLaterEntry]) -> some View {
        ScrollView {
            AdaptiveCardGrid(minColumnWidth: 250, maxColumnWidth: 360) {
                ForEach(filteredEntries) { entry in
                    AdaptiveContentCard(
                        descriptor: cardDescriptor(for: entry),
                        onTap: {
                            if entry.isPlayable, entry.bvid != nil {
                                playQueue(from: filteredEntries, startEntry: entry)
                            } else {
                                uiState.showToast("该视频暂不可播放")
                            }
                        },
                        contextMenu: {
                            if entry.isPlayable, let bvid = entry.bvid, !bvid.isEmpty {
                                Button("添加到收藏夹", systemImage: "star") {
                                    favoriteTarget = entry
                                }
                                Divider()
                                ShareLink(
                                    item: VideoShareHelper.videoURL(bvid: bvid),
                                    subject: Text(entry.title)
                                ) {
                                    Label("分享视频", systemImage: "square.and.arrow.up")
                                }
                                Button("复制视频链接", systemImage: "link") {
                                    VideoShareHelper.copyToPasteboard(VideoShareHelper.videoURL(bvid: bvid).absoluteString)
                                    uiState.showToast("已复制链接")
                                }
                            }
                            if let cover = entry.coverURL {
                                Button("保存封面", systemImage: "photo.badge.arrow.down") {
                                    Task { await uiState.saveCoverImage(urlString: cover.absoluteString, title: entry.title) }
                                }
                            }
                            Divider()
                            Button("移除", systemImage: "trash", role: .destructive) {
                                Task { await viewModel.remove(entry, using: services, uiState: uiState) }
                            }
                        }
                    )
                    .onAppear {
                        if searchText.isEmpty, entry.id == viewModel.entries.last?.id, viewModel.nextCursor != nil {
                            Task { await viewModel.loadMore(searchText: searchText, using: services) }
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

    private func compactListContent(_ filteredEntries: [WatchLaterEntry]) -> some View {
        List {
            ForEach(filteredEntries) { entry in
                Button {
                    if entry.isPlayable, let bvid = entry.bvid {
                        playerRouter.open(bvid: bvid, title: entry.title)
                    } else {
                        uiState.showToast("该视频暂不可播放")
                    }
                } label: {
                    LibraryMediaRow(
                        title: entry.title,
                        subtitle: entry.authorName,
                        detail: entry.progressSeconds.flatMap { $0 > 0 ? "看到 \(Format.duration(TimeInterval($0)))" : nil },
                        coverURL: entry.coverURL,
                        duration: entry.durationSeconds,
                        isPlayable: entry.isPlayable
                    )
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button("移除", systemImage: "trash", role: .destructive) {
                        Task { await viewModel.remove(entry, using: services, uiState: uiState) }
                    }
                }
                .onAppear {
                    if searchText.isEmpty, entry.id == viewModel.entries.last?.id, viewModel.nextCursor != nil {
                        Task { await viewModel.loadMore(searchText: searchText, using: services) }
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

    private func cardDescriptor(for entry: WatchLaterEntry) -> AdaptiveCardDescriptor {
        let ratio: Double? = {
            guard let sec = entry.progressSeconds, sec > 0,
                  let dur = entry.durationSeconds, dur > 0 else { return nil }
            return Double(sec) / Double(dur)
        }()
        return AdaptiveCardDescriptor(
            kind: .video,
            title: entry.title,
            subtitle: entry.authorName,
            footnote: entry.progressSeconds.flatMap { $0 > 0 ? "看到 \(Format.duration(TimeInterval($0)))" : nil },
            coverURL: entry.coverURL,
            durationSeconds: entry.durationSeconds,
            topTrailingBadge: entry.isPlayable ? nil : .init("已失效", tint: .gray),
            progress: ratio,
            isPlayable: entry.isPlayable
        )
    }

    private func playQueue(from entries: [WatchLaterEntry], startEntry: WatchLaterEntry?) {
        let playable = entries.compactMap { entry -> PlaybackQueueItem? in
            guard entry.isPlayable, let bvid = entry.bvid, !bvid.isEmpty else { return nil }
            return PlaybackQueueItem(
                id: "wl-\(entry.id)-\(bvid)",
                bvid: bvid,
                aid: entry.id,
                title: entry.title,
                authorName: entry.authorName,
                coverURL: entry.coverURL,
                durationSeconds: entry.durationSeconds
            )
        }
        guard !playable.isEmpty else {
            uiState.showToast("暂无可播放视频")
            return
        }
        let startIndex: Int
        if let startEntry, let bvid = startEntry.bvid,
           let idx = playable.firstIndex(where: { $0.bvid == bvid }) {
            startIndex = idx
        } else {
            startIndex = 0
        }
        playerRouter.openQueue(source: .watchLater, items: playable, startIndex: startIndex)
    }
}
