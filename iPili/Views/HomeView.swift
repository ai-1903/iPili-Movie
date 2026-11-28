//
//  HomeView.swift
//  iPili
//
//  首页 Today：推荐视频流，支持下拉刷新、底部滚动加载更多、收件箱单栈路由、
//  剪贴板识别视频置顶（Primary 蓝色「来自剪贴板」标记 + 非线性渐变模糊放大浮现动画）、
//  以及顶栏/侧边栏 Large Title 自适应与防闪现 ViewModel。
//

import Observation
import SwiftUI

enum HomeDestination: Hashable {
    case inbox
    case conversation(Conversation)
    case contacts
    case notifications(NotificationKind)
    case member(MemberSpaceRoute)
}

/// Today 页面状态管理器（由 @State 持有，防止侧边栏展开/收起触发重复加载与骨架屏闪现）。
@MainActor
@Observable
final class HomeViewModel {
    var state: LoadState<[Video]> = .loading
    var hiddenIDs: Set<Video.ID> = []
    var currentPage = 1
    var isLoadingMore = false
    var hasMore = true

    @ObservationIgnored private var hasLoadedOnce = false

    func loadIfNeeded(using repository: any VideoRepository) async {
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        await loadInitial(using: repository, showLoading: true)
    }

    func loadInitial(using repository: any VideoRepository, showLoading: Bool = true) async {
        if showLoading {
            if case .loaded = state {
                // 已有内容时不闪回 loading
            } else {
                state = .loading
            }
        }
        currentPage = 1
        hasMore = true
        do {
            let items = try await repository.recommendedVideos(page: 1)
            state = .loaded(deduplicated(items))
            hasMore = !items.isEmpty
            hasLoadedOnce = true
        } catch {
            if case .loaded = state {
                // 下拉刷新失败时保留现有内容
            } else {
                state = .failed
                hasLoadedOnce = false
            }
        }
    }

    func loadMore(using repository: any VideoRepository) async {
        guard !isLoadingMore, hasMore, case .loaded(let existing) = state else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }

        let nextPage = currentPage + 1
        if let more = try? await repository.recommendedVideos(page: nextPage) {
            let existingIDs = Set(existing.map(\.id))
            let fresh = more.filter { !existingIDs.contains($0.id) }
            if fresh.isEmpty {
                hasMore = false
            } else {
                currentPage = nextPage
                state = .loaded(existing + fresh)
            }
        }
    }

    private func deduplicated(_ videos: [Video]) -> [Video] {
        var seen = Set<Video.ID>()
        return videos.filter { seen.insert($0.id).inserted }
    }
}

/// 剪贴板识别视频浮现过渡：非线性渐变（opacity）+ 模糊（blur）+ 放大（scale）。
private struct ClipboardCardEmergeTransition: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .scaleEffect(phase.isIdentity ? 1.0 : 0.84, anchor: .center)
            .blur(radius: phase.isIdentity ? 0 : 14)
    }
}

/// Today 网格条目模型（稳定业务主键：区分剪贴板置顶视频与普通推荐视频）。
private struct TodayFeedEntry: Identifiable, Hashable {
    let video: Video
    let isFromClipboard: Bool

    var id: String { video.id }
}

struct HomeView: View {
    @Environment(\.videoRepository) private var repository
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(ClipboardVideoMonitor.self) private var clipboardMonitor: ClipboardVideoMonitor?

    @State private var viewModel = HomeViewModel()
    @State private var navPath = NavigationPath()

    private var unreadCount: Int {
        guard services.settings.preferences.showInboxUnreadBadge else { return 0 }
        return uiState.inboxUnread?.totalBadgeCount ?? 0
    }

    private var gridColumns: [GridItem] {
        let minWidth: CGFloat = DeviceLayoutMode.isPadOrMac ? 290 : 320
        return [GridItem(.adaptive(minimum: minWidth), spacing: 20, alignment: .top)]
    }

    private var clipboardInsertAnimation: Animation {
        .timingCurve(0.16, 1.0, 0.3, 1.0, duration: 0.62)
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            LoadableContent(state: viewModel.state, retry: {
                Task { await viewModel.loadInitial(using: repository, showLoading: true) }
            }) { videos in
                let clipboardVideo = clipboardMonitor?.detectedVideo
                let visibleRecommended = videos.filter { video in
                    !viewModel.hiddenIDs.contains(video.id)
                        && !uiState.blockedMIDs.contains(video.owner.mid)
                        && !services.settings.blocks(video.owner.name, in: .creators)
                        && video.id != clipboardVideo?.id
                }
                let entries: [TodayFeedEntry] = {
                    var list: [TodayFeedEntry] = []
                    if let clipboardVideo {
                        list.append(TodayFeedEntry(video: clipboardVideo, isFromClipboard: true))
                    }
                    list.append(contentsOf: visibleRecommended.map { TodayFeedEntry(video: $0, isFromClipboard: false) })
                    return list
                }()

                if entries.isEmpty {
                    ContentUnavailableView("暂无推荐", systemImage: "play.rectangle",
                                           description: Text("下拉刷新试试"))
                    .overlay(alignment: .bottom) {
                        if viewModel.hasMore {
                            Button("加载更多推荐") { Task { await viewModel.loadMore(using: repository) } }
                                .disabled(viewModel.isLoadingMore)
                                .padding()
                        }
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: gridColumns, spacing: 24) {
                            ForEach(entries) { entry in
                                let video = entry.video
                                VideoCard(
                                    video: video,
                                    sourceBadgeText: entry.isFromClipboard ? "来自剪贴板" : nil,
                                    onTap: { playerRouter.open(video) },
                                    onTapAuthor: {
                                        navPath.append(HomeDestination.member(
                                            MemberSpaceRoute(
                                                mid: video.owner.mid,
                                                initialName: video.owner.name,
                                                initialFace: video.owner.face
                                            )
                                        ))
                                    },
                                    coverContextMenu: {
                                        if entry.isFromClipboard {
                                            Button("移除剪贴板视频", systemImage: "xmark.circle") {
                                                clipboardMonitor?.dismissDetectedVideo()
                                            }
                                            Divider()
                                        }
                                        VideoContextMenu(
                                            video: video,
                                            onWatchLater: {
                                                Task { await uiState.addWatchLater(video: video, using: services) }
                                            },
                                            onOpenProfile: {
                                                navPath.append(HomeDestination.member(
                                                    MemberSpaceRoute(
                                                        mid: video.owner.mid,
                                                        initialName: video.owner.name,
                                                        initialFace: video.owner.face
                                                    )
                                                ))
                                            },
                                            onNotInterested: entry.isFromClipboard ? nil : {
                                                viewModel.hiddenIDs.insert(video.id)
                                            },
                                            onBlock: {
                                                Task {
                                                    await uiState.blockUser(
                                                        mid: video.owner.mid,
                                                        name: video.owner.name,
                                                        using: services
                                                    )
                                                }
                                            }
                                        )
                                    }
                                )
                                .transition(entry.isFromClipboard ? AnyTransition(ClipboardCardEmergeTransition()) : .identity)
                                .onAppear {
                                    if !entry.isFromClipboard, video.id == visibleRecommended.last?.id {
                                        Task { await viewModel.loadMore(using: repository) }
                                    }
                                }
                            }
                        }
                        .animation(clipboardInsertAnimation, value: clipboardMonitor?.detectedVideo?.id)
                        .padding(.horizontal)
                        .padding(.bottom)

                        if viewModel.isLoadingMore {
                            ProgressView("加载更多推荐...")
                                .padding(.vertical, 16)
                        }
                    }
                }
            }
            .navigationTitle("Today")
            #if os(iOS)
            .adaptiveRootTitleDisplayMode(compactDefault: .large)
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        uiState.requireLogin(services: services) {
                            navPath.append(HomeDestination.inbox)
                        }
                    } label: {
                        Image(systemName: "envelope")
                    }
                    .badge(unreadCount)
                    .accessibilityLabel("收件箱")
                    .accessibilityIdentifier("toolbar.inbox")
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    AccountToolbarButton()
                }
            }
            .navigationDestination(for: HomeDestination.self) { destination in
                switch destination {
                case .inbox:
                    InboxView { next in
                        navPath.append(next)
                    }
                case .conversation(let item):
                    ConversationDetailView(conversation: item) { acknowledgedID in
                        uiState.acknowledgedConversationIDs.insert(acknowledgedID)
                        Task { await uiState.refreshUnread(using: services) }
                    }
                case .contacts:
                    ContactsView(initialTab: .following)
                case .notifications(let kind):
                    NotificationFeedView(kind: kind)
                case .member(let route):
                    MemberSpaceView(
                        mid: route.mid,
                        initialName: route.initialName,
                        initialFace: route.initialFace,
                        fromViewAid: route.fromViewAid
                    )
                }
            }
            .refreshable {
                clipboardMonitor?.clearOnRefresh()
                await viewModel.loadInitial(using: repository, showLoading: false)
            }
        }
        .task {
            clipboardMonitor?.handleTodayColdStartIfNeeded(repository: repository)
            await viewModel.loadIfNeeded(using: repository)
        }
    }
}

#Preview {
    HomeView()
        .environment(PlayerRouter())
        .environment(AppServices.live(persistent: false))
        .environment(AppUIState())
}
