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
        .refreshable {
            await Task { await load(isRefresh: true) }.value
        }
        .task(id: services.accountGeneration) { await load(isRefresh: false) }
    }

    private func load(isRefresh: Bool = false) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh || folders.isEmpty {
            state = .loading
        }
        do {
            folders = try await services.interactions.favoriteFolders()
            state = .loaded(folders)
        } catch {
            if isCancellationError(error) { return }
            if folders.isEmpty {
                state = .failed
            } else {
                uiState.showToast(AppUIState.errorMessage(for: error, fallback: "刷新失败"))
            }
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if let key = item.video {
                                Button(role: .destructive) {
                                    Task { await remove(item, key: key) }
                                } label: {
                                    Label("移除", systemImage: "trash")
                                }
                            }
                        }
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
        .refreshable {
            await Task { await loadInitial(keyword: searchText, isRefresh: true) }.value
        }
        .task(id: folder.id) { await loadInitial(isRefresh: false) }
    }

    private func loadInitial(keyword: String = "", isRefresh: Bool = false) async {
        if !isRefresh || items.isEmpty {
            state = .loading
        }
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
            if isCancellationError(error) { return }
            if items.isEmpty {
                state = .failed
            } else {
                uiState.showToast(AppUIState.errorMessage(for: error, fallback: "刷新失败"))
            }
        }
    }

    private func remove(_ item: FavoriteVideo, key: VideoKey) async {
        do {
            _ = try await services.interactions.updateFavorites(for: key, add: [], remove: [folder.id])
            items.removeAll { $0.id == item.id }
            state = .loaded(items)
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "移除失败"))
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

/// 收藏夹编辑 Medium Detent（名称、简介、公开/私密）。
struct FavoriteFolderEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let folder: FavoriteFolder
    let onSaved: () -> Void

    @State private var title: String
    @State private var intro: String
    @State private var isPrivate: Bool
    @State private var isSaving = false

    init(folder: FavoriteFolder, onSaved: @escaping () -> Void) {
        self.folder = folder
        self.onSaved = onSaved
        _title = State(initialValue: folder.title)
        _intro = State(initialValue: folder.intro)
        _isPrivate = State(initialValue: folder.isPrivate)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("收藏夹名称") {
                    TextField("请输入收藏夹名称", text: $title)
                }
                Section("简介") {
                    TextField("可选简介", text: $intro, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section {
                    Toggle("仅自己可见（私密收藏夹）", isOn: $isPrivate)
                }
            }
            .navigationTitle("编辑收藏夹")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task { await save() }
                    }
                    .disabled(isSaving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await services.interactions.editFavoriteFolder(
                id: folder.id,
                title: title,
                intro: intro,
                isPrivate: isPrivate
            )
            uiState.showToast("收藏夹已更新")
            onSaved()
            dismiss()
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "保存失败"))
        }
    }
}

/// 轻量级收藏夹选择器（供浏览记录左滑收藏等场景复用）。
struct QuickFavoritePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let videoKey: VideoKey
    let title: String

    @State private var folders: [FavoriteFolder] = []
    @State private var initialSelected: Set<Int> = []
    @State private var selected: Set<Int> = []
    @State private var isLoading = true
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("正在加载收藏夹…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if folders.isEmpty {
                    ContentUnavailableView("暂无收藏夹", systemImage: "star")
                } else {
                    List(folders) { folder in
                        Button {
                            if selected.contains(folder.id) {
                                selected.remove(folder.id)
                            } else {
                                selected.insert(folder.id)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(folder.title)
                                        .foregroundStyle(.primary)
                                    Text("\(folder.mediaCount) 个内容")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selected.contains(folder.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(folder.id) ? Color.accentColor : .secondary)
                                    .font(.title3)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("添加到收藏夹")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        Task { await commit() }
                    }
                    .disabled(isSaving || isLoading)
                }
            }
            .task {
                await load()
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        if let list = try? await services.interactions.folders(for: videoKey) {
            folders = list
            let existing = Set(list.filter(\.containsVideo).map(\.id))
            initialSelected = existing
            selected = existing
        }
    }

    private func commit() async {
        let add = selected.subtracting(initialSelected)
        let remove = initialSelected.subtracting(selected)
        guard !add.isEmpty || !remove.isEmpty else {
            dismiss()
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await services.interactions.updateFavorites(for: videoKey, add: add, remove: remove)
            uiState.showToast("收藏已更新")
            dismiss()
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "收藏失败"))
        }
    }
}
