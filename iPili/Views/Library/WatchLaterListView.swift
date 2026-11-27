import SwiftUI

/// 稍后再看二级页：分页、左滑移除、底部展开搜索栏。
struct WatchLaterListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var entries: [WatchLaterEntry] = []
    @State private var nextCursor: WatchLaterCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[WatchLaterEntry]> = .loading
    @State private var searchText = ""

    private var filteredEntries: [WatchLaterEntry] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return entries }
        return entries.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.authorName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    var body: some View {
        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看稍后再看", systemImage: "clock.badge")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
                    if filteredEntries.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("稍后再看列表为空", systemImage: "clock.badge")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else {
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
        .navigationTitle("稍后再看")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .libraryBottomSearch(text: $searchText, prompt: "搜索稍后再看")
        .onSubmit(of: .search) {
            Task { await loadInitial(keyword: searchText) }
        }
        .onChange(of: searchText) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await loadInitial(keyword: "") }
            }
        }
        .refreshable {
            await Task { await loadInitial(keyword: searchText, isRefresh: true) }.value
        }
        .task(id: services.accountGeneration) {
            await loadInitial(isRefresh: false)
        }
    }

    private func loadInitial(keyword: String = "", isRefresh: Bool = false) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh || entries.isEmpty {
            state = .loading
        }
        do {
            let page = try await services.later.page(keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines), after: nil)
            entries = page.items
            nextCursor = page.next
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
        if let page = try? await services.later.page(keyword: searchText.trimmingCharacters(in: .whitespacesAndNewlines), after: cursor) {
            let existing = Set(entries.map(\.id))
            entries.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(entries)
        }
    }

    private func remove(_ entry: WatchLaterEntry) async {
        do {
            try await services.later.setIncluded(false, video: VideoKey(aid: entry.id, bvid: entry.bvid ?? ""))
            entries.removeAll { $0.id == entry.id }
            state = .loaded(entries)
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "移除失败"))
        }
    }
}
