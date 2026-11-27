import SwiftUI

/// 浏览记录（观看历史）二级页：分页加载、续播、左滑（删除/收藏/稍后再看）、右滑（App 内置顶）、底部展开页内搜索栏。
struct HistoryListView: View {
    private static let pinnedDefaultsKey = "ipili.history.pinnedIDs"

    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var entries: [HistoryEntry] = []
    @State private var nextCursor: HistoryCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[HistoryEntry]> = .loading
    @State private var searchText = ""
    @State private var remoteSearchResults: [HistoryEntry]?
    @State private var pinnedIDs: [String] = UserDefaults.standard.stringArray(forKey: HistoryListView.pinnedDefaultsKey) ?? []
    @State private var favoriteTarget: HistoryEntry?

    private var displayedEntries: [HistoryEntry] {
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

    var body: some View {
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
                LoadableContent(state: state, retry: { Task { await loadInitial(isRefresh: false) } }) { _ in
                    if displayedEntries.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("暂无浏览记录", systemImage: "clock")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else {
                        List {
                            ForEach(displayedEntries) { entry in
                                let isPinned = pinnedIDs.contains(entry.id)
                                Button {
                                    if entry.playbackKey != nil {
                                        playerRouter.open(entry)
                                    } else {
                                        uiState.showToast("该类型内容暂不支持播放")
                                    }
                                } label: {
                                    LibraryMediaRow(
                                        title: entry.title,
                                        subtitle: entry.authorName,
                                        detail: progressText(for: entry),
                                        coverURL: entry.coverURL,
                                        duration: entry.durationSeconds,
                                        isPlayable: entry.playbackKey != nil,
                                        isPinned: isPinned
                                    )
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("删除", systemImage: "trash", role: .destructive) {
                                        Task { await remove(entry) }
                                    }
                                    if entry.playbackKey != nil {
                                        Button("收藏", systemImage: "star") {
                                            favoriteTarget = entry
                                        }
                                        .tint(.orange)

                                        Button("稍后再看", systemImage: "clock.badge.plus") {
                                            Task { await addToWatchLater(entry) }
                                        }
                                        .tint(.blue)
                                    }
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button(isPinned ? "取消置顶" : "置顶", systemImage: isPinned ? "pin.slash" : "pin") {
                                        togglePin(entry)
                                    }
                                    .tint(.indigo)
                                }
                                .onAppear {
                                    if searchText.isEmpty, entry.id == entries.last?.id, nextCursor != nil {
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
        .navigationTitle("浏览记录")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .libraryBottomSearch(text: $searchText, prompt: "搜索浏览记录")
        .onSubmit(of: .search) {
            Task { await performRemoteSearch() }
        }
        .onChange(of: searchText) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                remoteSearchResults = nil
            }
        }
        .refreshable {
            await Task { await loadInitial(isRefresh: true) }.value
        }
        .task(id: services.accountGeneration) {
            await loadInitial(isRefresh: false)
        }
        .sheet(item: $favoriteTarget) { entry in
            if let key = entry.playbackKey?.video {
                QuickFavoritePickerSheet(videoKey: key, title: entry.title)
                    .presentationDetents([.medium, .large])
            }
        }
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

    private func loadInitial(isRefresh: Bool) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh || entries.isEmpty {
            state = .loading
        }
        do {
            let page = try await services.history.page(after: nil)
            entries = page.items
            nextCursor = page.next
            remoteSearchResults = nil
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

    private func loadMore() async {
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

    private func performRemoteSearch() async {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { remoteSearchResults = nil; return }
        if let results = try? await services.history.search(keyword: trimmed, page: 1) {
            remoteSearchResults = results
        }
    }

    private func remove(_ entry: HistoryEntry) async {
        do {
            try await services.history.remove(entry.id)
            entries.removeAll { $0.id == entry.id }
            remoteSearchResults?.removeAll { $0.id == entry.id }
            pinnedIDs.removeAll { $0 == entry.id }
            UserDefaults.standard.set(pinnedIDs, forKey: Self.pinnedDefaultsKey)
            state = .loaded(entries)
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "删除失败"))
        }
    }

    private func addToWatchLater(_ entry: HistoryEntry) async {
        guard let key = entry.playbackKey?.video else { return }
        do {
            try await services.later.setIncluded(true, video: key)
            uiState.showToast("已加入稍后再看")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "加入稍后再看失败"))
        }
    }

    private func togglePin(_ entry: HistoryEntry) {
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
