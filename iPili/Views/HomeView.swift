//
//  HomeView.swift
//  iPili
//
//  首页 Today：推荐视频流，支持下拉刷新、底部滚动加载更多、收件箱单栈路由、长按仅封面悬浮。
//

import SwiftUI

enum HomeDestination: Hashable {
    case inbox
    case conversation(Conversation)
    case contacts
    case notifications(NotificationKind)
    case member(MemberSpaceRoute)
}

struct HomeView: View {
    @Environment(\.videoRepository) private var repository
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var state: LoadState<[Video]> = .loading
    @State private var hiddenIDs: Set<Video.ID> = []
    @State private var currentPage = 1
    @State private var isLoadingMore = false
    @State private var hasMore = true
    @State private var navPath = NavigationPath()

    private var unreadCount: Int {
        guard services.settings.preferences.showInboxUnreadBadge else { return 0 }
        return uiState.inboxUnread?.totalBadgeCount ?? 0
    }

    var body: some View {
        NavigationStack(path: $navPath) {
            LoadableContent(state: state, retry: { Task { await loadInitial() } }) { videos in
                let visible = videos.filter {
                    !hiddenIDs.contains($0.id)
                        && !uiState.blockedMIDs.contains($0.owner.mid)
                        && !services.settings.blocks($0.owner.name, in: .creators)
                }
                if visible.isEmpty {
                    ContentUnavailableView("暂无推荐", systemImage: "play.rectangle",
                                           description: Text("下拉刷新试试"))
                    .overlay(alignment: .bottom) {
                        if hasMore {
                            Button("加载更多推荐") { Task { await loadMore() } }
                                .disabled(isLoadingMore)
                                .padding()
                        }
                    }
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 20, alignment: .top)], spacing: 24) {
                            ForEach(visible) { video in
                                VideoCard(
                                    video: video,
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
                                            onNotInterested: { hiddenIDs.insert(video.id) },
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
                                .onAppear {
                                    if video.id == visible.last?.id {
                                        Task { await loadMore() }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom)

                        if isLoadingMore {
                            ProgressView("加载更多推荐...")
                                .padding(.vertical, 16)
                        }
                    }
                }
            }
            .navigationTitle("Today")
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
            .refreshable { await loadInitial(showLoading: false) }
        }
        .task {
            if case .loading = state {
                await loadInitial()
            }
        }
    }

    private func loadInitial(showLoading: Bool = true) async {
        if showLoading { state = .loading }
        currentPage = 1
        hasMore = true
        do {
            let items = try await repository.recommendedVideos(page: 1)
            state = .loaded(deduplicated(items))
            hasMore = !items.isEmpty
        } catch {
            if case .loaded = state {
                // 下拉刷新失败时保留现有内容
            } else {
                state = .failed
            }
        }
    }

    private func loadMore() async {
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

#Preview {
    HomeView()
        .environment(PlayerRouter())
        .environment(AppServices.live(persistent: false))
        .environment(AppUIState())
}
