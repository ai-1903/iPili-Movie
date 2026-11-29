#if os(macOS)
import AppKit
import SwiftUI

/// Mac 桌面外壳：
/// - 左栏用 `List(selection:)` 承载与 iPadOS 一致的 `AppTab` 分组
///   （浏览：搜索、Today、动态、番剧；资料库：浏览记录、稍后再看、收藏、订阅列表、已下载；最近添加：直接展示收藏夹/合集卡片）；
/// - 右栏承载页面内容，资料库 / 动态 / 番剧页面复用同一批共享视图与导航目的地；
/// - 底部固定紧凑账户入口（未登录打开 HIG 扫码弹窗，已登录打开 `AccountSheetView`）。
struct MacRootView: View {
    private enum DetailKind {
        case browse
        case dynamics
        case bangumi
        case library
    }

    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(AppUpdateCoordinator.self) private var updateCoordinator: AppUpdateCoordinator?
    @Environment(SearchHistoryStore.self) private var history
    @Environment(LibraryCollectionsStore.self) private var collectionsStore
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var selection: AppTab
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var libraryPath = NavigationPath()
    @State private var searchText = ""
    @State private var searchRequest: MacSearchView.Request?
    @State private var searchFocusRequest = 0
    @State private var todayRefreshRequest = 0
    @State private var clipboardMonitor = ClipboardVideoMonitor()
    @State private var confirmsSignOut = false
    @State private var editingSidebarFolder: FavoriteFolder?

    init(initialSelection: AppTab = .today) {
        _selection = State(initialValue: initialSelection)
    }

    private var detailKind: DetailKind {
        switch selection {
        case .today, .search:
            return .browse
        case .dynamics:
            return .dynamics
        case .bangumi:
            return .bangumi
        default:
            return .library
        }
    }

    private var isShowingToday: Bool {
        selection == .today && !playerRouter.isPresented
    }

    var body: some View {
        @Bindable var bindableUIState = uiState

        return NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
                .navigationSplitViewColumnWidth(min: 185, ideal: 224, max: 300)
        } detail: {
            detail
                .frame(minWidth: 520, minHeight: 400)
                .toolbar {
                    if selection == .search {
                        ToolbarItem(placement: .principal) { searchField }
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .overlay(alignment: .top) {
            if let toast = uiState.toastMessage {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: .capsule)
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .focusedSceneValue(\.macSearchAction, focusSearch)
        .focusedSceneValue(\.macRefreshAction, refreshActiveView)
        .onChange(of: selection) { _, newValue in
            libraryPath = NavigationPath()
            if playerRouter.isPresented {
                playerRouter.dismiss()
            }
            if newValue == .search { searchFocusRequest += 1 }
        }
        .onChange(of: isShowingToday, initial: true) { _, isShowing in
            guard isShowing else { return }
            clipboardMonitor.handleTodayColdStartIfNeeded(repository: repository)
            clipboardMonitor.handleReturnedToTodayIfNeeded(repository: repository)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            clipboardMonitor.handleScenePhaseChange(.background, isCurrentlyOnToday: isShowingToday, repository: repository)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            clipboardMonitor.handleScenePhaseChange(.active, isCurrentlyOnToday: isShowingToday, repository: repository)
        }
        .onChange(of: collectionsStore.recentCollections.map(\.id)) { _, ids in
            if case let .recentCollection(id) = selection, !ids.contains(id) {
                selection = .today
            }
        }
        .sheet(isPresented: $bindableUIState.isAccountSheetPresented, onDismiss: {
            uiState.handleAccountSheetDismissed()
        }) {
            if !uiState.forceLoginSheet, let profile = services.account.state.profile {
                AccountSheetView(profile: profile)
            } else {
                QRLoginSheetView { _ in
                    uiState.handleLoginSucceeded()
                }
            }
        }
        .sheet(item: $editingSidebarFolder) { folder in
            FavoriteFolderEditorSheet(folder: folder) {
                Task { await collectionsStore.refresh(using: services) }
            }
        }
        .confirmationDialog("退出登录？", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                Task { await services.account.signOut() }
            }
            Button("取消", role: .cancel) {}
        }
        .task {
            await updateCoordinator?.checkOnLaunchIfNeeded(autoCheckEnabled: services.settings.preferences.autoCheckUpdate)
        }
        .sheet(item: Binding(
            get: { updateCoordinator?.presentedRelease },
            set: { updateCoordinator?.presentedRelease = $0 }
        )) { release in
            AppUpdateFullScreenView(release: release)
                .frame(minWidth: 420, minHeight: 540)
        }
    }

    // MARK: - 右栏

    @ViewBuilder
    private var detail: some View {
        let showingPlayer = playerRouter.isPresented

        ZStack {
            // 常规浏览 / 动态 / 番剧 / 资料库内容保留在底层，从播放器返回时恢复原页面与滚动位置
            ZStack {
                VStack(alignment: .leading, spacing: 0) {
                    if detailKind == .browse {
                        pageHeader(title: pageTitle)
                    }
                    browseDetail
                }
                .opacity(detailKind == .browse ? 1 : 0)
                .allowsHitTesting(detailKind == .browse)
                .accessibilityHidden(detailKind != .browse)

                if detailKind == .dynamics {
                    DynamicsView()
                } else if detailKind == .bangumi {
                    BangumiView()
                } else if detailKind == .library {
                    libraryDetail
                }
            }
            .opacity(showingPlayer ? 0 : 1)
            .allowsHitTesting(!showingPlayer)
            .accessibilityHidden(showingPlayer)

            if showingPlayer {
                MacVideoPlayerView()
                    .transition(.opacity)
            }
        }
    }

    private func pageHeader(title: String) -> some View {
        Text(title)
            .font(.largeTitle.bold())
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: 1920, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 20)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
    }

    /// 侧边栏选中项对应的页面标题。
    private var pageTitle: String {
        switch selection {
        case .search:
            return "搜索"
        case .today:
            return "Today"
        case .dynamics:
            return "动态"
        case .bangumi:
            return "番剧"
        case .history:
            return "浏览记录"
        case .watchLater:
            return "稍后再看"
        case .favorites:
            return "收藏"
        case .subscriptions:
            return "订阅列表"
        case .downloads:
            return "已下载"
        case .libraryOverview:
            return "资料库"
        case let .recentCollection(id):
            return collectionsStore.recentCollections.first { $0.id == id }?.title ?? "最近添加"
        }
    }

    /// 浏览页保持 Today 滚动位置与搜索关键词。
    private var browseDetail: some View {
        ZStack {
            MacHomeView(refreshRequest: todayRefreshRequest, clipboardMonitor: clipboardMonitor)
                .id(services.homeRecommendationContext)
                .opacity(selection == .today ? 1 : 0)
                .allowsHitTesting(selection == .today)
                .accessibilityHidden(selection != .today)
            MacSearchView(history: history, draft: searchText, request: searchRequest, submit: submitSearch) {
                searchRequest = $0
            }
            .opacity(selection == .search ? 1 : 0)
            .allowsHitTesting(selection == .search)
            .accessibilityHidden(selection != .search)
        }
    }

    /// 资料库页：复用同一批共享视图，详情路由由 `libraryNavigationDestinations()` 注册。
    private var libraryDetail: some View {
        NavigationStack(path: $libraryPath) {
            VStack(alignment: .leading, spacing: 0) {
                if libraryPath.isEmpty {
                    pageHeader(title: pageTitle)
                }
                libraryPage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .libraryNavigationDestinations()
        }
    }

    @ViewBuilder
    private var libraryPage: some View {
        switch selection {
        case .libraryOverview:
            LibraryView()
        case .history:
            HistoryListView()
        case .watchLater:
            WatchLaterListView()
        case .favorites:
            FavoritesListView()
        case .subscriptions:
            SubscriptionsListView()
        case .downloads:
            DownloadsListView()
        case .recentCollection(let id):
            if let card = collectionsStore.recentCollections.first(where: { $0.id == id }) {
                recentCollectionDestination(card)
            } else {
                ContentUnavailableView("未找到该收藏内容", systemImage: "tray")
            }
        default:
            EmptyView()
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

    // MARK: - 侧边栏

    private var sidebar: some View {
        List(selection: $selection) {
            Section("浏览") {
                sidebarRow(title: "搜索", symbol: "magnifyingglass", tab: .search)
                sidebarRow(title: "Today", symbol: "text.rectangle.page", tab: .today)
                sidebarRow(title: "动态", symbol: "bubble.left.and.bubble.right", tab: .dynamics)
                sidebarRow(title: "番剧", symbol: "tv", tab: .bangumi)
            }

            Section("资料库") {
                sidebarRow(title: "浏览记录", symbol: "clock", tab: .history)
                sidebarRow(title: "稍后再看", symbol: "clock.badge", tab: .watchLater)
                sidebarRow(title: "收藏", symbol: "star", tab: .favorites)
                sidebarRow(title: "订阅列表", symbol: "rectangle.stack", tab: .subscriptions)
                sidebarRow(title: "已下载", symbol: "arrow.down.circle", tab: .downloads)
            }

            Section("最近添加") {
                if !services.account.state.isAuthenticated {
                    Text("登录后显示最近添加")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                } else if collectionsStore.isLoading && collectionsStore.recentCollections.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在加载…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                } else if collectionsStore.recentCollections.isEmpty {
                    Text("暂无最近添加")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 2)
                } else {
                    ForEach(collectionsStore.recentCollections) { card in
                        recentCollectionRow(card)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            sidebarAccountFooter
        }
    }

    private var sidebarAccountFooter: some View {
        VStack(spacing: 0) {
            Divider()
            accountButton
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .background(.bar)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func sidebarRow(title: String, symbol: String, tab: AppTab) -> some View {
        Label(title, systemImage: symbol)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .simultaneousGesture(TapGesture().onEnded {
                if tab == .search, selection == .search { searchFocusRequest += 1 }
            })
            .tag(tab)
            .accessibilityIdentifier("mac.sidebar.\(identifier(for: tab))")
    }

    private func recentCollectionRow(_ card: RecentCollectionCard) -> some View {
        sidebarRow(title: card.title, symbol: sidebarSymbol(for: card), tab: .recentCollection(card.id))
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
                                if selection == .recentCollection(card.id) { selection = .favorites }
                            }
                        }
                    }
                case .subscription:
                    Button("取消订阅", systemImage: "trash", role: .destructive) {
                        Task {
                            await collectionsStore.removeCard(card, using: services, uiState: uiState)
                            if selection == .recentCollection(card.id) { selection = .subscriptions }
                        }
                    }
                }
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

    private func identifier(for tab: AppTab) -> String {
        switch tab {
        case .search: return "search"
        case .today: return "today"
        case .dynamics: return "dynamics"
        case .bangumi: return "bangumi"
        case .libraryOverview: return "libraryOverview"
        case .history: return "history"
        case .watchLater: return "watchLater"
        case .favorites: return "favorites"
        case .subscriptions: return "subscriptions"
        case .downloads: return "downloads"
        case let .recentCollection(id): return "recent.\(id)"
        }
    }

    // MARK: - 搜索栏

    private var searchField: some View {
        MacToolbarSearchField(text: $searchText, focusRequest: searchFocusRequest) {
            submitSearch(searchText)
        }
        .frame(minWidth: 160, idealWidth: 300, maxWidth: 360)
        .onChange(of: searchText) {
            if searchText.isEmpty { searchRequest = nil }
        }
    }

    // MARK: - 账户入口（固定紧凑高度，避免 macOS Menu 在 safeAreaInset 中异常撑高）

    private var accountButton: some View {
        let profile = services.account.state.profile
        return Button {
            uiState.presentAccountSheet()
        } label: {
            HStack(spacing: 10) {
                AvatarView(assetName: profile?.avatarURL?.absoluteString, size: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(profile?.name ?? "登录账户")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let level = profile?.level {
                        Text("LV\(level)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 36)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if profile != nil {
                Button("账户中心", systemImage: "person.crop.circle") {
                    uiState.presentAccountSheet()
                }
                Divider()
                Button("退出登录", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                    confirmsSignOut = true
                }
            } else {
                Button("扫码登录", systemImage: "qrcode") {
                    uiState.presentAccountSheet()
                }
            }
        }
        .accessibilityLabel(profile.map { "用户：\($0.name)" } ?? "用户")
        .accessibilityIdentifier("mac.sidebar.account")
    }

    // MARK: - 动作

    private func focusSearch() {
        if selection == .search {
            searchFocusRequest += 1
        } else {
            selection = .search
        }
    }

    private func refreshActiveView() {
        switch selection {
        case .today:
            todayRefreshRequest += 1
        case .search:
            if let query = searchRequest?.query {
                searchRequest = MacSearchView.Request(query: query)
            }
        default:
            Task { await collectionsStore.refresh(using: services) }
        }
    }

    private func submitSearch(_ text: String) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        searchText = query
        guard !query.isEmpty else {
            searchRequest = nil
            return
        }
        history.record(query)
        searchRequest = MacSearchView.Request(query: query)
    }
}

private struct MacToolbarSearchField: NSViewRepresentable {
    @Binding var text: String
    let focusRequest: Int
    let submit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> SearchField {
        let field = SearchField()
        field.placeholderString = "搜索视频"
        field.setAccessibilityIdentifier("mac.search.field")
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.submitSearch(_:))
        field.sendsWholeSearchString = true
        return field
    }

    func updateNSView(_ field: SearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        field.focusRequest = focusRequest
    }

    final class SearchField: NSSearchField {
        var focusRequest: Int? {
            didSet {
                if oldValue != focusRequest { requestFocus() }
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            requestFocus()
        }

        private func requestFocus() {
            guard window != nil, focusRequest != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: MacToolbarSearchField

        init(_ parent: MacToolbarSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField {
                parent.text = field.stringValue
            }
        }

        @objc func submitSearch(_ field: NSSearchField) {
            parent.text = field.stringValue
            parent.submit()
        }
    }
}

extension FocusedValues {
    @Entry var macSearchAction: (() -> Void)?
    @Entry var macRefreshAction: (() -> Void)?
}

struct MacSearchCommands: Commands {
    @FocusedValue(\.macSearchAction) private var search
    @FocusedValue(\.macRefreshAction) private var refresh

    var body: some Commands {
        CommandGroup(after: .textEditing) {
            Button("搜索") { search?() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(search == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("刷新") { refresh?() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(refresh == nil)
        }
    }
}

#Preview("Mac 桌面外壳 · Today") {
    MacRootViewPreview(previewSelection: .today)
}

#Preview("Mac 桌面外壳 · 动态") {
    MacRootViewPreview(previewSelection: .dynamics)
}

#Preview("Mac 桌面外壳 · 番剧") {
    MacRootViewPreview(previewSelection: .bangumi)
}

#Preview("Mac 桌面外壳 · 浏览记录") {
    MacRootViewPreview(previewSelection: .history)
}

/// 预览专用宿主：装配与 App 一致的运行环境，仅供 Xcode 预览与快照核验。
private struct MacRootViewPreview: View {
    let previewSelection: AppTab

    var body: some View {
        let services = AppServices.live(persistent: false)
        MacRootView(initialSelection: previewSelection)
            .environment(\.videoRepository, SampleVideoRepository())
            .environment(services)
            .environment(AppUIState())
            .environment(SearchHistoryStore())
            .environment(LibraryCollectionsStore())
            .environment(PlayerRouter())
            .frame(width: 1180, height: 760)
    }
}
#endif
