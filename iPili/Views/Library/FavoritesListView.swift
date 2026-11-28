import Observation
import SwiftUI

/// 收藏夹列表状态管理器（@State 持有，防侧边栏切换闪烁）。
@MainActor
@Observable
final class FavoritesListViewModel {
    var folders: [FavoriteFolder] = []
    var state: LoadState<[FavoriteFolder]> = .loading

    @ObservationIgnored private var loadedGeneration: Int? = nil

    func filteredFolders(searchText: String) -> [FavoriteFolder] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return folders }
        return folders.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    func loadIfNeeded(using services: AppServices, uiState: AppUIState) async {
        let generation = services.accountGeneration
        guard services.account.state.isAuthenticated else {
            folders = []
            loadedGeneration = generation
            return
        }
        if loadedGeneration == generation, case .loaded = state {
            return
        }
        await load(isRefresh: false, using: services, uiState: uiState)
    }

    func load(isRefresh: Bool = false, using services: AppServices, uiState: AppUIState) async {
        guard services.account.state.isAuthenticated else { return }
        if !isRefresh && folders.isEmpty {
            state = .loading
        }
        do {
            folders = try await services.interactions.favoriteFolders()
            loadedGeneration = services.accountGeneration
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

    func deleteFolder(
        _ folder: FavoriteFolder,
        using services: AppServices,
        uiState: AppUIState,
        collectionsStore: LibraryCollectionsStore?
    ) async {
        do {
            try await services.interactions.deleteFavoriteFolder(id: folder.id)
            folders.removeAll { $0.id == folder.id }
            state = .loaded(folders)
            collectionsStore?.removeFavoriteFolderLocally(id: folder.id)
            uiState.showToast("已删除收藏夹")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "删除失败"))
        }
    }
}

/// 收藏夹列表：
/// - iPhone 端原样保留 List + 底部搜索栏；
/// - iPadOS / macOS 端使用自适应卡片网格 + 完整长按菜单（编辑/保存封面/删除）。
struct FavoritesListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(LibraryCollectionsStore.self) private var collectionsStore: LibraryCollectionsStore?

    @State private var viewModel = FavoritesListViewModel()
    @State private var searchText = ""
    @State private var editingFolder: FavoriteFolder?

    var body: some View {
        let filteredFolders = viewModel.filteredFolders(searchText: searchText)

        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看收藏", systemImage: "star")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LoadableContent(state: viewModel.state, retry: {
                    Task { await viewModel.load(isRefresh: false, using: services, uiState: uiState) }
                }) { _ in
                    if filteredFolders.isEmpty {
                        if searchText.isEmpty {
                            ContentUnavailableView("暂无收藏夹", systemImage: "star")
                        } else {
                            ContentUnavailableView.search(text: searchText)
                        }
                    } else if DeviceLayoutMode.isPadOrMac {
                        cardGridContent(filteredFolders)
                    } else {
                        compactListContent(filteredFolders)
                    }
                }
            }
        }
        .navigationTitle("收藏")
        #if os(iOS)
        .adaptiveRootTitleDisplayMode(compactDefault: .inline)
        #endif
        .adaptiveLibrarySearch(text: $searchText, prompt: "搜索收藏夹")
        .refreshable {
            await Task { await viewModel.load(isRefresh: true, using: services, uiState: uiState) }.value
        }
        .task(id: services.accountGeneration) {
            await viewModel.loadIfNeeded(using: services, uiState: uiState)
        }
        .sheet(item: $editingFolder) { folder in
            FavoriteFolderEditorSheet(folder: folder) {
                Task {
                    await viewModel.load(isRefresh: true, using: services, uiState: uiState)
                    await collectionsStore?.refresh(using: services)
                }
            }
        }
    }

    // MARK: - iPadOS / macOS 自适应卡片网格

    private func cardGridContent(_ filteredFolders: [FavoriteFolder]) -> some View {
        ScrollView {
            AdaptiveCardGrid(minColumnWidth: 250, maxColumnWidth: 360) {
                ForEach(filteredFolders) { folder in
                    NavigationLink(value: LibraryView.Route.favoriteFolder(folder)) {
                        AdaptiveCardSurface(descriptor: cardDescriptor(for: folder))
                    }
                    .buttonStyle(.plain)
                    .adaptiveCardContextMenu {
                        Button("编辑收藏夹", systemImage: "pencil") {
                            editingFolder = folder
                        }
                        if let cover = folder.coverURL {
                            Button("保存封面", systemImage: "photo.badge.arrow.down") {
                                Task { await uiState.saveCoverImage(urlString: cover.absoluteString, title: folder.title) }
                            }
                        }
                        if !folder.isDefaultFolder {
                            Divider()
                            Button("删除收藏夹", systemImage: "trash", role: .destructive) {
                                Task {
                                    await viewModel.deleteFolder(
                                        folder,
                                        using: services,
                                        uiState: uiState,
                                        collectionsStore: collectionsStore
                                    )
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    private func cardDescriptor(for folder: FavoriteFolder) -> AdaptiveCardDescriptor {
        let subtitle: String? = {
            let trimmed = folder.intro.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return folder.isPrivate ? "私密收藏夹" : "公开收藏夹"
        }()
        return AdaptiveCardDescriptor(
            kind: .favoriteFolder,
            title: folder.title,
            subtitle: subtitle,
            footnote: "\(folder.mediaCount) 个内容",
            coverURL: folder.coverURL,
            placeholderSymbol: "star.fill",
            countBadgeText: "\(folder.mediaCount) 个内容",
            topTrailingBadge: folder.isPrivate ? .init("私密", systemImage: "lock.fill", tint: .secondary) : nil
        )
    }

    // MARK: - iPhone 原生列表（严格保留现状）

    private func compactListContent(_ filteredFolders: [FavoriteFolder]) -> some View {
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

/// 单个收藏夹详情页状态管理器。
@MainActor
@Observable
final class FavoriteFolderDetailViewModel {
    var items: [FavoriteVideo] = []
    var headerInfo: CollectionHeaderInfo? = nil
    var nextCursor: FavoritesCursor? = nil
    var isLoadingMore = false
    var state: LoadState<[FavoriteVideo]> = .loading

    @ObservationIgnored private var loadedFolderID: Int? = nil

    func filteredItems(searchText: String) -> [FavoriteVideo] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.upperName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    func loadIfNeeded(folderID: Int, using services: AppServices, uiState: AppUIState) async {
        if loadedFolderID == folderID, case .loaded = state {
            return
        }
        await loadInitial(folderID: folderID, keyword: "", isRefresh: false, using: services, uiState: uiState)
    }

    func loadInitial(
        folderID: Int,
        keyword: String = "",
        isRefresh: Bool = false,
        using services: AppServices,
        uiState: AppUIState
    ) async {
        if !isRefresh && items.isEmpty {
            state = .loading
        }
        do {
            let result = try await services.interactions.favoriteFolderDetail(
                folderID: folderID,
                keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines),
                after: nil
            )
            if let info = result.info {
                headerInfo = info
            }
            items = result.page.items
            nextCursor = result.page.next
            loadedFolderID = folderID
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

    func loadMore(folderID: Int, searchText: String, using services: AppServices, playerRouter: PlayerRouter) async {
        guard !isLoadingMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let result = try? await services.interactions.favoriteFolderDetail(
            folderID: folderID,
            keyword: searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            after: cursor
        ) {
            let existing = Set(items.map(\.id))
            let fresh = result.page.items.filter { !existing.contains($0.id) }
            items.append(contentsOf: fresh)
            nextCursor = result.page.next
            state = .loaded(items)
            // 若当前播放器队列正来自本收藏夹，同步追加后续分页
            if case .favoriteFolder(let qID, _) = playerRouter.queue.source, qID == folderID {
                playerRouter.queue.appendUnique(fresh.compactMap(PlaybackQueueItem.init))
            }
        }
    }

    func remove(
        _ item: FavoriteVideo,
        key: VideoKey,
        folderID: Int,
        using services: AppServices,
        uiState: AppUIState
    ) async {
        do {
            _ = try await services.interactions.updateFavorites(for: key, add: [], remove: [folderID])
            items.removeAll { $0.id == item.id }
            state = .loaded(items)
            uiState.showToast("已移出收藏夹")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "移除失败"))
        }
    }
}

/// 单个收藏夹内容页：
/// - iPhone 端原样保留 List + 左滑移除 + 底部搜索栏；
/// - iPadOS / macOS 端顶部显示 Hero 头部（左封面，右名称/作者/简介/播放按钮）+ 下方自适应卡片网格与长按菜单。
struct FavoriteFolderDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(LibraryCollectionsStore.self) private var collectionsStore: LibraryCollectionsStore?

    let folder: FavoriteFolder

    @State private var viewModel = FavoriteFolderDetailViewModel()
    @State private var searchText = ""
    @State private var editingFolder: FavoriteFolder?
    @State private var favoritePickerTarget: FavoriteVideo?
    @State private var selectedAuthorRoute: MemberSpaceRoute?

    private var resolvedTitle: String {
        viewModel.headerInfo?.title ?? folder.title
    }

    private var resolvedCoverURL: URL? {
        viewModel.headerInfo?.coverURL ?? folder.coverURL ?? viewModel.items.first?.coverURL
    }

    private var resolvedAuthorName: String? {
        viewModel.headerInfo?.upperName
            ?? folder.upperName
            ?? services.account.state.profile?.name
    }

    private var resolvedAuthorMid: Int? {
        viewModel.headerInfo?.upperMid ?? folder.upperMid
    }

    private var resolvedAuthorFace: URL? {
        viewModel.headerInfo?.upperFaceURL
            ?? folder.upperFaceURL
            ?? (resolvedAuthorMid == nil ? services.account.state.profile?.avatarURL : nil)
    }

    private var resolvedIntro: String {
        let infoIntro = viewModel.headerInfo?.intro.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return infoIntro.isEmpty ? folder.intro : infoIntro
    }

    private var resolvedMediaCount: Int {
        viewModel.headerInfo?.mediaCount ?? max(folder.mediaCount, viewModel.items.count)
    }

    private var resolvedIsPrivate: Bool {
        viewModel.headerInfo?.isPrivate ?? folder.isPrivate
    }

    var body: some View {
        let filteredItems = viewModel.filteredItems(searchText: searchText)

        LoadableContent(state: viewModel.state, retry: {
            Task { await viewModel.loadInitial(folderID: folder.id, using: services, uiState: uiState) }
        }) { _ in
            if DeviceLayoutMode.isPadOrMac {
                padCardContent(filteredItems)
            } else {
                compactListContent(filteredItems)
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
        .onSubmit(of: .search) {
            Task { await viewModel.loadInitial(folderID: folder.id, keyword: searchText, using: services, uiState: uiState) }
        }
        .onChange(of: searchText) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Task { await viewModel.loadInitial(folderID: folder.id, keyword: "", isRefresh: true, using: services, uiState: uiState) }
            }
        }
        .refreshable {
            await Task { await viewModel.loadInitial(folderID: folder.id, keyword: searchText, isRefresh: true, using: services, uiState: uiState) }.value
        }
        .task(id: folder.id) {
            await viewModel.loadIfNeeded(folderID: folder.id, using: services, uiState: uiState)
        }
        .sheet(item: $editingFolder) { target in
            FavoriteFolderEditorSheet(folder: target) {
                Task {
                    await viewModel.loadInitial(folderID: folder.id, keyword: searchText, isRefresh: true, using: services, uiState: uiState)
                    await collectionsStore?.refresh(using: services)
                }
            }
        }
        .sheet(item: $favoritePickerTarget) { target in
            if let key = target.video {
                QuickFavoritePickerSheet(videoKey: key, title: target.title)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    // MARK: - iPadOS / macOS Hero 头部 + 自适应卡片网格

    private func padCardContent(_ filteredItems: [FavoriteVideo]) -> some View {
        let queueItems = filteredItems.compactMap(PlaybackQueueItem.init)

        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                CollectionDetailHeaderView(
                    title: resolvedTitle,
                    coverURL: resolvedCoverURL,
                    kindLabel: "收藏夹",
                    authorName: resolvedAuthorName,
                    authorFaceURL: resolvedAuthorFace,
                    intro: resolvedIntro,
                    mediaCount: resolvedMediaCount,
                    isPrivate: resolvedIsPrivate,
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
                        playQueue(from: filteredItems, startingAt: nil)
                    },
                    secondaryActions: {
                        Button("编辑", systemImage: "pencil") {
                            editingFolder = folder
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.regular)

                        if !resolvedIsPrivate, let shareURL = URL(string: "https://www.bilibili.com/medialist/detail/ml\(folder.id)") {
                            ShareLink(item: shareURL, subject: Text(resolvedTitle)) {
                                Label("分享", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                        }
                    }
                )

                if filteredItems.isEmpty {
                    if searchText.isEmpty {
                        ContentUnavailableView("收藏夹为空", systemImage: "star")
                            .padding(.vertical, 32)
                    } else {
                        ContentUnavailableView.search(text: searchText)
                            .padding(.vertical, 32)
                    }
                } else {
                    AdaptiveCardGrid(minColumnWidth: 250, maxColumnWidth: 360) {
                        ForEach(filteredItems) { item in
                            AdaptiveContentCard(
                                descriptor: AdaptiveCardDescriptor(
                                    kind: .video,
                                    title: item.title,
                                    subtitle: item.upperName,
                                    footnote: item.video == nil ? "已失效" : nil,
                                    coverURL: item.coverURL,
                                    durationSeconds: item.durationSeconds,
                                    topTrailingBadge: item.video == nil ? .init("已失效", tint: .gray) : nil,
                                    isPlayable: item.video != nil
                                ),
                                onTap: {
                                    if item.video != nil {
                                        playQueue(from: filteredItems, startingAt: item)
                                    } else {
                                        uiState.showToast("该稿件已失效或不支持播放")
                                    }
                                },
                                contextMenu: {
                                    if let key = item.video {
                                        Button("稍后再看", systemImage: "clock.badge.plus") {
                                            Task { await uiState.addWatchLater(videoKey: key, using: services) }
                                        }
                                        Button("添加到其他收藏夹", systemImage: "star") {
                                            favoritePickerTarget = item
                                        }
                                        Divider()
                                        ShareLink(
                                            item: VideoShareHelper.videoURL(bvid: key.bvid),
                                            subject: Text(item.title)
                                        ) {
                                            Label("分享视频", systemImage: "square.and.arrow.up")
                                        }
                                        Button("复制视频链接", systemImage: "link") {
                                            VideoShareHelper.copyToPasteboard(VideoShareHelper.videoURL(bvid: key.bvid).absoluteString)
                                            uiState.showToast("已复制链接")
                                        }
                                    }
                                    if let cover = item.coverURL {
                                        Button("保存封面", systemImage: "photo.badge.arrow.down") {
                                            Task { await uiState.saveCoverImage(urlString: cover.absoluteString, title: item.title) }
                                        }
                                    }
                                    if let key = item.video {
                                        Divider()
                                        Button("移除", systemImage: "trash", role: .destructive) {
                                            Task { await viewModel.remove(item, key: key, folderID: folder.id, using: services, uiState: uiState) }
                                        }
                                    }
                                }
                            )
                            .onAppear {
                                if item.id == viewModel.items.last?.id, viewModel.nextCursor != nil {
                                    Task { await viewModel.loadMore(folderID: folder.id, searchText: searchText, using: services, playerRouter: playerRouter) }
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
    private func compactListContent(_ filteredItems: [FavoriteVideo]) -> some View {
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
                        if item.video != nil {
                            playQueue(from: filteredItems, startingAt: item)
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
                                Task { await viewModel.remove(item, key: key, folderID: folder.id, using: services, uiState: uiState) }
                            } label: {
                                Label("移除", systemImage: "trash")
                            }
                        }
                    }
                    .onAppear {
                        if item.id == viewModel.items.last?.id, viewModel.nextCursor != nil {
                            Task { await viewModel.loadMore(folderID: folder.id, searchText: searchText, using: services, playerRouter: playerRouter) }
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
            uiState.showToast("收藏夹中暂无可播放视频")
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
            source: .favoriteFolder(id: folder.id, title: resolvedTitle),
            items: queueItems,
            startIndex: startIndex
        )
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

/// 轻量级收藏夹选择器（供浏览记录左滑/长按收藏等场景复用）。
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
