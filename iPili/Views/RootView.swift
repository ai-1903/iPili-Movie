//
//  RootView.swift
//  iPili
//
//  主导航：
//  - iPhone 端严格保留原有 5-Tab 底部导航栏与资料库现状；
//  - iPadOS / macOS 端启用 `.tabViewStyle(.sidebarAdaptable)` + `.tabViewCustomization`，
//    侧边栏对齐 Apple Music（左上角编辑按钮，自上而下：搜索、Today、动态、番剧、
//    【资料库：浏览记录、稍后再看、收藏、订阅列表、已下载】、【最近添加】）；
//  - 搜索框支持直接识别 B 站链接 / b23.tv / btv 短链 / BV 号并直达播放器（不计入搜索历史）；
//  - 监听 scenePhase：仅冷启动或真正从后台恢复至 Today 时触发一次剪贴板视频探测。
//

import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import CoreSpotlight
#endif

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(CommentWindowCoordinator.self) private var commentWindowCoordinator: CommentWindowCoordinator?
    @Environment(AppUpdateCoordinator.self) private var updateCoordinator: AppUpdateCoordinator?

    @AppStorage("ipili.tabView.customization.v8") private var tabCustomization = TabViewCustomization()

    @State private var selectedTab: AppTab = .today
    @State private var searchText = ""
    @State private var submittedQuery = ""
    @State private var playerRouter = PlayerRouter()
    @State private var pipManager = PictureInPictureManager()
    @State private var searchHistory = SearchHistoryStore()
    @State private var collectionsStore = LibraryCollectionsStore()
    @State private var clipboardMonitor = ClipboardVideoMonitor()
    @State private var sidebarState = SidebarPresentationState()
    @State private var editingSidebarFolder: FavoriteFolder?

    @State private var libraryPath = NavigationPath()
    #if os(iOS)
    @State private var pendingSpotlightIdentifier: String?

    private struct SpotlightRequest: Hashable {
        let identifier: String?
        let generation: Int?
    }
    #endif

    var body: some View {
        @Bindable var bindableUIState = uiState

        ZStack {
            #if os(iOS)
            GeometryReader { geo in
                let hostSize = pipManager.preferredPiPHostSize(for: geo.size)
                PiPBackgroundHostView(manager: pipManager)
                    .frame(width: hostSize.width, height: hostSize.height)
                    .opacity(0.001)
                    .allowsHitTesting(false)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            #endif

            if DeviceLayoutMode.isPadOrMac {
                adaptableSidebarTabView
            } else {
                compactPhoneTabView
            }

            if let toast = uiState.toastMessage {
                VStack {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: .capsule)
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                        .padding(.top, 56)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        #if os(iOS)
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            pendingSpotlightIdentifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
        }
        .onContinueUserActivity(CSQueryContinuationActionType) { activity in
            guard let query = activity.userInfo?[CSSearchQueryString] as? String else { return }
            let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !keyword.isEmpty else { return }
            selectedTab = .search
            submitSearch(keyword)
        }
        .task(id: SpotlightRequest(identifier: pendingSpotlightIdentifier, generation: services.spotlightGeneration)) {
            guard let identifier = pendingSpotlightIdentifier, services.spotlightGeneration != nil else { return }
            await openSpotlightItem(identifier)
            if !Task.isCancelled, pendingSpotlightIdentifier == identifier { pendingSpotlightIdentifier = nil }
        }
        .task(id: services.spotlightGeneration) { await services.observeSpotlightDownloads() }
        .task(id: services.spotlightGeneration) { await services.refreshSpotlightLibrary() }
        #endif
        .environment(playerRouter)
        .environment(collectionsStore)
        .environment(clipboardMonitor)
        .environment(sidebarState)
        .task(id: services.accountGeneration) {
            await collectionsStore.loadIfNeeded(using: services)
        }
        .task {
            await updateCoordinator?.checkOnLaunchIfNeeded(autoCheckEnabled: services.settings.preferences.autoCheckUpdate)
        }
        .onChange(of: scenePhase) { _, newPhase in
            clipboardMonitor.handleScenePhaseChange(
                newPhase,
                isCurrentlyOnToday: selectedTab == .today && !playerRouter.isPresented,
                repository: repository
            )
        }
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .today && !playerRouter.isPresented {
                clipboardMonitor.handleReturnedToTodayIfNeeded(repository: repository)
            }
        }
        .onChange(of: playerRouter.isPresented) { _, presented in
            if !presented && selectedTab == .today {
                clipboardMonitor.handleReturnedToTodayIfNeeded(repository: repository)
            }
        }
        .environment(pipManager)
        .onAppear {
            commentWindowCoordinator?.registerMainWindow()
            pipManager.router = playerRouter
            pipManager.autoPiPOnBackground = services.settings.preferences.autoPiPOnBackground
        }
        .onDisappear {
            commentWindowCoordinator?.unregisterMainWindow()
            if VideoCommentsWindow.platformBehavior == .followActivePlayer,
               (commentWindowCoordinator?.activeMainWindowCount ?? 0) == 0 {
                dismissWindow(id: VideoCommentsWindow.sceneID, value: VideoCommentsWindow.sharedIPadSceneValue)
            }
        }
        .onChange(of: services.settings.preferences.autoPiPOnBackground) { _, enabled in
            pipManager.autoPiPOnBackground = enabled
        }
        .onChange(of: playerRouter.stack) { _, newStack in
            if !newStack.isEmpty {
                pipManager.recordRouteStack(newStack)
            }
            pipManager.updateAutoStartFromInline()
        }
        .sheet(isPresented: $bindableUIState.isAccountSheetPresented, onDismiss: {
            uiState.handleAccountSheetDismissed()
        }) {
            AccountSheetContainer()
                .environment(playerRouter)
                .environment(pipManager)
        }
        .sheet(item: $editingSidebarFolder) { folder in
            FavoriteFolderEditorSheet(folder: folder) {
                Task { await collectionsStore.refresh(using: services) }
            }
        }
        .fullScreenCover(isPresented: $playerRouter.isPresented) {
            VideoPlayerScreen(router: playerRouter, pipManager: pipManager)
                .id(playerRouter.presentationGeneration)
        }
        .fullScreenCover(item: Binding(
            get: { updateCoordinator?.presentedRelease },
            set: { updateCoordinator?.presentedRelease = $0 }
        )) { release in
            AppUpdateFullScreenView(release: release)
        }
        .sheet(item: Binding(
            get: { uiState.presentedProgramSeasonID.map { IdentifiableSeasonID(id: $0) } },
            set: { uiState.presentedProgramSeasonID = $0?.id }
        )) { wrapped in
            NavigationStack {
                BangumiDetailView(seasonID: wrapped.id, showCloseButton: true)
            }
            .environment(playerRouter)
        }
    }

    // MARK: - iPadOS / macOS 可切换侧边栏主导航（对齐 Apple Music 图 1）

    private var adaptableSidebarTabView: some View {
        TabView(selection: $selectedTab) {
            // 侧边栏首位为搜索，顶栏末尾固定显示放大镜图标；搜索 / Today / 番剧均不可从 Tab 移除（对齐 Apple Music）
            Tab("搜索", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                searchTabContent
            }
            .customizationID("tab.search")
            .customizationBehavior(.disabled, for: .sidebar, .tabBar)

            Tab("Today", systemImage: "text.rectangle.page", value: AppTab.today) {
                HomeView()
                    .id(services.homeRecommendationContext)
            }
            .customizationID("tab.today")
            .customizationBehavior(.disabled, for: .sidebar, .tabBar)

            Tab("动态", systemImage: "bubble.left.and.bubble.right", value: AppTab.dynamics) {
                DynamicsView()
            }
            .customizationID("tab.dynamics")

            Tab("番剧", systemImage: "movieclapper", value: AppTab.bangumi) {
                BangumiView()
            }
            .customizationID("tab.bangumi")
            .customizationBehavior(.disabled, for: .sidebar, .tabBar)

            TabSection("资料库") {
                Tab("浏览记录", systemImage: "clock", value: AppTab.history) {
                    sidebarLibraryTabHost { HistoryListView() }
                }
                .customizationID("tab.library.history")

                Tab("稍后再看", systemImage: "clock.badge", value: AppTab.watchLater) {
                    sidebarLibraryTabHost { WatchLaterListView() }
                }
                .customizationID("tab.library.watchLater")

                Tab("收藏", systemImage: "star", value: AppTab.favorites) {
                    sidebarLibraryTabHost { FavoritesListView() }
                }
                .customizationID("tab.library.favorites")

                Tab("订阅列表", systemImage: "rectangle.stack", value: AppTab.subscriptions) {
                    sidebarLibraryTabHost { SubscriptionsListView() }
                }
                .customizationID("tab.library.subscriptions")

                Tab("已下载", systemImage: "arrow.down.circle", value: AppTab.downloads) {
                    sidebarLibraryTabHost { DownloadsListView() }
                }
                .customizationID("tab.library.downloads")
            }
            // 可见性只在 TabSection 层声明一次，子 Tab 不再重复叠加，避免层级间可见性冲突
            .customizationID("section.library")
            .defaultVisibility(.hidden, for: .tabBar)

            TabSection("最近添加") {
                // 结构恒定：首个子 Tab 永远存在，空态 / 无登录 / 列表差异全部下沉到
                // LibraryView 的内容层处理；快捷卡片 Tab 只做「追加 / 移出」，
                // 不再用 if/else 切换整棵子树，避免 section.recent 被重复注册。
                Tab("最近添加", systemImage: "clock.arrow.circlepath", value: AppTab.libraryOverview) {
                    LibraryView(externalPath: $libraryPath)
                }
                .customizationID("tab.recent.overview")

                ForEach(collectionsStore.recentCollections) { card in
                    Tab(
                        card.title,
                        systemImage: sidebarSymbol(for: card),
                        value: AppTab.recentCollection(card.id)
                    ) {
                        NavigationStack {
                            recentCollectionDestination(card)
                                .toolbar {
                                    ToolbarItem(placement: .topBarTrailing) {
                                        AccountToolbarButton()
                                    }
                                }
                                .libraryNavigationDestinations()
                        }
                    }
                    .customizationID("tab.recent.\(card.id)")
                    .contextMenu {
                        switch card.source {
                        case .favoriteFolder(let folder):
                            Button("编辑收藏夹", systemImage: "pencil") {
                                editingSidebarFolder = folder
                            }
                            if !folder.isDefaultFolder {
                                Button("删除收藏夹", systemImage: "trash", role: .destructive) {
                                    Task {
                                        await collectionsStore.removeCard(card, using: services, uiState: uiState)
                                        if selectedTab == .recentCollection(card.id) {
                                            selectedTab = .favorites
                                        }
                                    }
                                }
                            }
                        case .subscription:
                            Button("取消订阅", systemImage: "trash", role: .destructive) {
                                Task {
                                    await collectionsStore.removeCard(card, using: services, uiState: uiState)
                                    if selectedTab == .recentCollection(card.id) {
                                        selectedTab = .subscriptions
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .customizationID("section.recent")
            .defaultVisibility(.hidden, for: .tabBar)
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($tabCustomization)
        .onChange(of: collectionsStore.recentCollections.map(\.id)) { _, collectionIDs in
            // 账号切换 / 刷新会让快捷卡片整体消失：把悬空的选中项收回入口页，
            // 避免 selection 指向已不存在的 Tab 导致 tab 组反复重建。
            if case let .recentCollection(id) = selectedTab, !collectionIDs.contains(id) {
                selectedTab = .libraryOverview
            }
        }
        #if os(iOS)
        .tabViewSearchActivation(.searchTabSelection)
        #endif
    }

    // MARK: - iPhone 端原样保留 5-Tab 底部导航栏（禁止改动 iPhone 资料库现状）

    private var compactPhoneTabView: some View {
        TabView(selection: $selectedTab) {
            Tab("Today", systemImage: "text.rectangle.page", value: AppTab.today) {
                HomeView()
                    .id(services.homeRecommendationContext)
            }
            Tab("动态", systemImage: "bubble.left.and.bubble.right", value: AppTab.dynamics) {
                DynamicsView()
            }
            Tab("番剧", systemImage: "movieclapper", value: AppTab.bangumi) {
                BangumiView()
            }
            Tab("资料库", systemImage: "rectangle.stack", value: AppTab.libraryOverview) {
                LibraryView(externalPath: $libraryPath)
            }
            Tab("搜索", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                searchTabContent
            }
        }
        #if os(iOS)
        .tabViewSearchActivation(.searchTabSelection)
        #endif
    }

    #if os(iOS)
    private func openSpotlightItem(_ identifier: String) async {
        guard let route = LibrarySpotlightRoute(identifier: identifier),
              services.account.state.profile?.mid == route.owner else {
            uiState.showToast("此聚焦搜索条目不属于当前账号")
            return
        }
        let generation = services.accountGeneration
        do {
            switch route.domain {
            case "downloads":
                guard let id = UUID(uuidString: route.key) else { throw ServiceError.invalidInput }
                var snapshots = await services.downloads.updates().makeAsyncIterator()
                guard let item = await snapshots.next()?.first(where: { $0.id == id && $0.phase == .completed }) else {
                    throw ServiceError.invalidInput
                }
                let url = try await services.downloads.localPlaybackURL(id)
                guard !Task.isCancelled, services.accountGeneration == generation else { return }
                playerRouter.openLocalDownload(title: item.title, bvid: item.key.video.bvid, url: url)
            case "folders":
                guard let id = Int(route.key), id > 0,
                      let library = services.interactions as? LibraryService,
                      let folder = try await library.spotlightFavoriteFolder(id: id) else {
                    throw ServiceError.invalidInput
                }
                guard !Task.isCancelled, services.accountGeneration == generation else { return }
                selectedTab = .libraryOverview
                libraryPath = NavigationPath([LibraryView.Route.favorites, .favoriteFolder(folder)])
            case "collections":
                let parts = route.key.split(separator: "-")
                guard parts.count == 2, let rawKind = Int(parts[0]), let id = Int(parts[1]), id > 0,
                      let kind = SubscriptionItem.Kind(rawValue: rawKind) else { throw ServiceError.invalidInput }
                selectedTab = .libraryOverview
                libraryPath = NavigationPath([LibraryView.Route.subscriptions,
                                              .subscriptionDetail(.init(id: id, title: kind.label, kind: kind))])
            default:
                guard route.domain == "later" || route.domain.hasPrefix("favorites-") || route.domain.hasPrefix("season-"),
                      route.key.hasPrefix("BV") else { throw ServiceError.invalidInput }
                playerRouter.open(bvid: route.key, title: route.key)
            }
        } catch {
            guard !Task.isCancelled, services.accountGeneration == generation else { return }
            selectedTab = .libraryOverview
            libraryPath = route.domain == "downloads" ? NavigationPath([LibraryView.Route.downloads]) : NavigationPath()
            uiState.showToast("此资料库条目暂时无法打开")
        }
    }
    #endif

    // MARK: - 共享搜索 Tab 内容（支持 B 站链接 / BV 号直达且不记入搜索历史）

    @ViewBuilder
    private var searchTabContent: some View {
        if DeviceLayoutMode.isPadOrMac {
            NavigationStack {
                searchInteraction(searchScreen)
            }
        } else {
            // Keep the tab's search presentation on the stack so it does not
            // replace the navigation items supplied by the results screen.
            searchInteraction(NavigationStack { searchScreen })
        }
    }

    private var searchScreen: some View {
        SearchView(
            draftQuery: searchText,
            submittedQuery: submittedQuery,
            historyStore: searchHistory,
            onSelectHistory: submitSearch
        )
        .navigationTitle("搜索")
        #if os(iOS)
        .adaptiveRootTitleDisplayMode(compactDefault: DeviceLayoutMode.isPadOrMac || submittedQuery.isEmpty ? .large : .inline)
        #endif
    }

    @State private var isSubmittingSearch = false

    private func searchInteraction<Content: View>(_ content: Content) -> some View {
        content
            .searchable(text: $searchText, prompt: "搜索视频、UP 主或输入 BV/链接")
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .onSubmit(of: .search) { submitSearch(searchText) }
            .onChange(of: searchText) { _, newValue in
                guard !isSubmittingSearch else { return }
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || (!submittedQuery.isEmpty && trimmed != submittedQuery) {
                    submittedQuery = ""
                }
            }
    }

    private func submitSearch(_ keyword: String) {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            KeyboardHelper.dismiss()
            return
        }
        if BilibiliLinkParser.parse(trimmed) != .none {
            KeyboardHelper.dismiss()
            Task { await openDirectVideoFromSearch(trimmed) }
            return
        }
        isSubmittingSearch = true
        searchText = trimmed
        submittedQuery = trimmed
        if services.settings.preferences.saveSearchHistory {
            searchHistory.record(trimmed)
        }
        KeyboardHelper.dismiss()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            isSubmittingSearch = false
        }
    }

    // MARK: - 侧边栏辅助视图与直达链接打开

    private func sidebarLibraryTabHost<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        AccountToolbarButton()
                    }
                }
                .libraryNavigationDestinations()
        }
    }

    @ViewBuilder
    private func recentCollectionDestination(_ card: RecentCollectionCard) -> some View {
        switch card.source {
        case .favoriteFolder(let folder):
            FavoriteFolderDetailView(folder: folder)
        case .subscription(let sub):
            SubscriptionDetailView(item: sub)
        }
    }

    private func sidebarSymbol(for card: RecentCollectionCard) -> String {
        switch card.source {
        case .favoriteFolder:
            return "star.square.on.square"
        case .subscription(let sub):
            return sub.kind == .season ? "rectangle.stack.fill" : "folder.fill"
        }
    }

    private func openDirectVideoFromSearch(_ rawInput: String) async {
        submittedQuery = ""
        let parsed = BilibiliLinkParser.parse(rawInput)
        if case .shortURL = parsed {
            uiState.showToast("正在解析视频链接…")
        }
        guard let bvid = await BilibiliLinkParser.resolveBVID(from: rawInput) else {
            uiState.showToast("未能识别该链接中的视频")
            return
        }
        playerRouter.open(bvid: bvid, title: bvid)
    }
}

private struct IdentifiableSeasonID: Identifiable {
    let id: Int
}

#Preview {
    RootView()
        .environment(AppServices.live(persistent: false))
        .environment(AppUIState())
}
