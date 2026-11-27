import SwiftUI

/// 收藏夹列表二级页：展示所有自建收藏夹，底部展开搜索栏。
struct FavoritesListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var folders: [FavoriteFolder] = []
    @State private var state: LoadState<[FavoriteFolder]> = .loading
    @State private var searchText = ""

    private var filteredFolders: [FavoriteFolder] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return folders }
        return folders.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看收藏", systemImage: "star")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LoadableContent(state: state, retry: { Task { await load() } }) { _ in
                    if filteredFolders.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("暂无收藏夹", systemImage: "star")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else {
                        List(filteredFolders) { folder in
                            NavigationLink(value: LibraryView.Route.favoriteFolder(folder)) {
                                HStack(spacing: 12) {
                                    CoverView(assetName: folder.coverURL?.absoluteString)
                                        .frame(width: 96)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(folder.title)
                                            .font(.body.weight(.semibold))
                                            .lineLimit(1)
                                        Text("\(folder.mediaCount) 个内容")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("收藏")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .libraryBottomSearch(text: $searchText, prompt: "搜索收藏夹")
        .refreshable { await load() }
        .task(id: services.accountGeneration) { await load() }
    }

    private func load() async {
        guard services.account.state.isAuthenticated else { return }
        state = .loading
        do {
            folders = try await services.interactions.favoriteFolders()
            state = .loaded(folders)
        } catch {
            state = .failed
        }
    }
}

/// 单个收藏夹内容列表页：分页、底部展开搜索栏、支持播放。
struct FavoriteFolderDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    let folder: FavoriteFolder

    @State private var items: [FavoriteVideo] = []
    @State private var nextCursor: FavoritesCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[FavoriteVideo]> = .loading
    @State private var searchText = ""

    private var filteredItems: [FavoriteVideo] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.upperName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    var body: some View {
        LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
            if filteredItems.isEmpty {
                if searchText.isEmpty {
                    ContentUnavailableView("收藏夹为空", systemImage: "star")
                } else {
                    ContentUnavailableView.search(text: searchText)
                }
            } else {
                List {
                    ForEach(filteredItems) { item in
                        Button {
                            if let key = item.video {
                                playerRouter.open(bvid: key.bvid, title: item.title)
                            } else {
                                uiState.showToast("该稿件已失效或不支持播放")
                            }
                        } label: {
                            LibraryMediaRow(
                                title: item.title,
                                subtitle: item.upperName,
                                detail: item.video == nil ? "已失效" : nil,
                                coverURL: item.coverURL,
                                duration: item.durationSeconds,
                                isPlayable: item.video != nil
                            )
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if item.id == items.last?.id, nextCursor != nil {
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
        .navigationTitle(folder.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .libraryBottomSearch(text: $searchText, prompt: "在\(folder.title)中搜索")
        .onSubmit(of: .search) {
            Task { await loadInitial(keyword: searchText) }
        }
        .onChange(of: searchText) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await loadInitial(keyword: "") }
            }
        }
        .refreshable { await loadInitial(keyword: searchText) }
        .task(id: folder.id) { await loadInitial() }
    }

    private func loadInitial(keyword: String = "") async {
        state = .loading
        nextCursor = nil
        do {
            let page = try await services.interactions.favorites(
                in: folder.id,
                keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines),
                after: nil
            )
            items = page.items
            nextCursor = page.next
            state = .loaded(items)
        } catch {
            state = .failed
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await services.interactions.favorites(
            in: folder.id,
            keyword: searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            after: cursor
        ) {
            let existing = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(items)
        }
    }
}
