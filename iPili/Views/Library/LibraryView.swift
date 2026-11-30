import SwiftUI

/// 资料库主页面（参考图 4 Apple Music 资料库布局）：
/// - 5 个列表项：浏览记录、稍后再看、收藏、订阅列表、已下载
/// - 下方「最近添加」：最近添加的收藏列表与最近新建/添加内容的收藏夹，最多 20 个，一行 2 个。
struct LibraryView: View {
    enum Route: Hashable {
        case history
        case watchLater
        case favorites
        case subscriptions
        case downloads
        case favoriteFolder(FavoriteFolder)
        case subscriptionDetail(SubscriptionItem)
    }

    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(LibraryCollectionsStore.self) private var collectionsStore: LibraryCollectionsStore?

    var externalPath: Binding<NavigationPath>? = nil
    @State private var localPath = NavigationPath()

    @State private var localRecentCollections: [RecentCollectionCard] = []
    @State private var localIsLoadingRecent = false
    @State private var editingFolder: FavoriteFolder?

    private var recentCollections: [RecentCollectionCard] {
        collectionsStore?.recentCollections ?? localRecentCollections
    }

    private var isLoadingRecent: Bool {
        collectionsStore?.isLoading ?? localIsLoadingRecent
    }

    private let gridColumns = [
        GridItem(.flexible(), spacing: 14, alignment: .top),
        GridItem(.flexible(), spacing: 14, alignment: .top),
    ]

    var body: some View {
        NavigationStack(path: externalPath ?? $localPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // 1. 资料库五大入口（参考图 4 无框清爽列表 + 分割线）
                    VStack(spacing: 0) {
                        libraryRow(title: "浏览记录", systemImage: "clock", route: .history)
                        rowDivider
                        libraryRow(title: "稍后再看", systemImage: "clock.badge", route: .watchLater)
                        rowDivider
                        libraryRow(title: "收藏", systemImage: "star", route: .favorites)
                        rowDivider
                        libraryRow(title: "订阅列表", systemImage: "rectangle.stack", route: .subscriptions)
                        rowDivider
                        libraryRow(title: "已下载", systemImage: "arrow.down.circle", route: .downloads)
                    }
                    .padding(.horizontal, 16)

                    // 2. 最近添加（收藏列表 + 新建/更新的收藏夹，最多 20 个，一行 2 个）
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("最近添加")
                                .font(.title2.weight(.bold))
                            Spacer()
                            if isLoadingRecent {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .padding(.horizontal, 16)

                        if !services.account.state.isAuthenticated {
                            Button {
                                uiState.presentAccountSheet()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "person.crop.circle.badge.plus")
                                        .font(.title2)
                                        .foregroundStyle(Color.accentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("登录查看最近添加")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text("同步你最近新建或添加内容的收藏夹与订阅列表")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(14)
                                .background(Color(.secondarySystemFill), in: .rect(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 16)
                        } else if recentCollections.isEmpty && !isLoadingRecent {
                            Text("暂无最近添加的收藏夹或订阅列表")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 18) {
                                ForEach(recentCollections) { card in
                                    NavigationLink(value: destination(for: card)) {
                                        recentCardView(card)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        switch card.source {
                                        case .favoriteFolder(let folder):
                                            Button("编辑", systemImage: "pencil") {
                                                editingFolder = folder
                                            }
                                            Button("删除", systemImage: "trash", role: .destructive) {
                                                Task { await deleteRecentCard(card) }
                                            }
                                        case .subscription:
                                            Button("删除", systemImage: "trash", role: .destructive) {
                                                Task { await deleteRecentCard(card) }
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .navigationTitle("资料库")
            #if os(iOS)
            .adaptiveRootTitleDisplayMode(compactDefault: .large)
            #endif
            #if !os(macOS)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    AccountToolbarButton()
                }
            }
            #endif
            .libraryNavigationDestinations()
            .refreshable {
                await Task { await loadRecent(forceRefresh: true) }.value
            }
            .task(id: services.accountGeneration) {
                await loadRecent(forceRefresh: false)
            }
            .sheet(item: $editingFolder) { folder in
                FavoriteFolderEditorSheet(folder: folder) {
                    Task { await loadRecent(forceRefresh: true) }
                }
            }
        }
    }

    private func libraryRow(title: String, systemImage: String, route: Route) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 16) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .regular))
                    .foregroundStyle(.primary)
                    .frame(width: 28, alignment: .center)

                Text(title)
                    .font(.title3.weight(.regular))
                    .foregroundStyle(.primary)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 13)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 44)
    }

    private func destination(for card: RecentCollectionCard) -> Route {
        switch card.source {
        case .favoriteFolder(let folder): .favoriteFolder(folder)
        case .subscription(let sub): .subscriptionDetail(sub)
        }
    }

    private func recentCardView(_ card: RecentCollectionCard) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color(.secondarySystemFill)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay {
                    BilibiliImage(source: card.coverURL?.absoluteString) {
                        Image(systemName: "rectangle.stack.fill")
                            .font(.title)
                            .foregroundStyle(.secondary)
                    }
                }
                .clipShape(.rect(cornerRadius: 12, style: .continuous))

            Text(card.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(card.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contentShape(.rect)
    }

    private func loadRecent(forceRefresh: Bool = false) async {
        if let collectionsStore {
            if forceRefresh {
                await collectionsStore.refresh(using: services)
            } else {
                await collectionsStore.loadIfNeeded(using: services)
            }
            return
        }
        guard services.account.state.isAuthenticated else {
            localRecentCollections = []
            return
        }
        localIsLoadingRecent = true
        defer { localIsLoadingRecent = false }
        if let cards = try? await services.subscriptions.recentCollections(limit: 20) {
            localRecentCollections = cards
        }
    }

    private func deleteRecentCard(_ card: RecentCollectionCard) async {
        if let collectionsStore {
            await collectionsStore.removeCard(card, using: services, uiState: uiState)
            return
        }
        do {
            switch card.source {
            case .favoriteFolder(let folder):
                try await services.interactions.deleteFavoriteFolder(id: folder.id)
                uiState.showToast("已删除收藏夹")
            case .subscription(let sub):
                try await services.subscriptions.cancelSubscription(sub)
                uiState.showToast("已取消订阅")
            }
            localRecentCollections.removeAll { $0.id == card.id }
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "操作失败"))
        }
    }
}

/// 判断是否为 SwiftUI / URLSession 取消错误（如 `.refreshable` 手势结束时的任务取消）。
func isCancellationError(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    if let urlError = error as? URLError, urlError.code == .cancelled { return true }
    let nsError = error as NSError
    return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
}

/// 资料库二级页通用「隐藏 TabBar + 底部展开搜索框」修饰器（采用 Apple iOS 26/27 原生 DefaultToolbarItem(kind: .search, placement: .bottomBar)）。
extension View {
    @ViewBuilder
    func libraryBottomSearch(text: Binding<String>, prompt: String) -> some View {
        #if os(iOS)
        self
            .toolbarVisibility(.hidden, for: .tabBar)
            .searchable(text: text, prompt: prompt)
            .toolbar {
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
            .scrollDismissesKeyboard(.immediately)
        #else
        self
            .searchable(text: text, prompt: prompt)
        #endif
    }
}

/// 资料库视频列表复用行组件。
struct LibraryMediaRow: View {
    let title: String
    let subtitle: String?
    let detail: String?
    let coverURL: URL?
    let duration: Int?
    let isPlayable: Bool
    var isPinned: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CoverView(
                assetName: coverURL?.absoluteString,
                duration: duration.flatMap { $0 > 0 ? TimeInterval($0) : nil }
            )
            .frame(width: 136)
            .opacity(isPlayable ? 1 : 0.5)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 4) {
                    if isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.indigo)
                            .padding(.top, 3)
                    }
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isPlayable ? .primary : .secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}
