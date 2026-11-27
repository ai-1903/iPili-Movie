import SwiftUI

/// 浏览记录（观看历史）二级页：分页加载、续播、左滑删除、底部展开页内搜索栏。
struct HistoryListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var entries: [HistoryEntry] = []
    @State private var nextCursor: HistoryCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[HistoryEntry]> = .loading
    @State private var searchText = ""
    @State private var remoteSearchResults: [HistoryEntry]?

    private var displayedEntries: [HistoryEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        if let remoteSearchResults { return remoteSearchResults }
        return entries.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.authorName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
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
                LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
                    if displayedEntries.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("暂无浏览记录", systemImage: "clock")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else {
                        List {
                            ForEach(displayedEntries) { entry in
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
                                        isPlayable: entry.playbackKey != nil
                                    )
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button("删除", systemImage: "trash", role: .destructive) {
                                        Task { await remove(entry) }
                                    }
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
        .refreshable { await loadInitial() }
        .task(id: services.accountGeneration) {
            await loadInitial()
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

    private func loadInitial() async {
        guard services.account.state.isAuthenticated else { return }
        state = .loading
        nextCursor = nil
        remoteSearchResults = nil
        do {
            let page = try await services.history.page(after: nil)
            entries = page.items
            nextCursor = page.next
            state = .loaded(entries)
        } catch {
            state = .failed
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
            state = .loaded(entries)
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "删除失败"))
        }
    }
}
