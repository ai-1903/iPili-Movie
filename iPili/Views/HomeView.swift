//
//  HomeView.swift
//  iPili
//
//  首页 Today：推荐视频流，支持下拉刷新与底部滚动加载更多。
//

import SwiftUI

struct HomeView: View {
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(\.videoRepository) private var repository
    @Environment(PlayerRouter.self) private var playerRouter
    @State private var state: LoadState<[Video]> = .loading
    @State private var hiddenIDs: Set<Video.ID> = []
    @State private var currentPage = 1
    @State private var isLoadingMore = false
    @State private var hasMore = true

    var body: some View {
        NavigationStack {
            LoadableContent(state: state, retry: { Task { await loadInitial() } }) { videos in
                let visible = videos.filter { !hiddenIDs.contains($0.id) && services?.settings.blocks($0.owner.name, in: .creators) != true }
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
                                Button {
                                    playerRouter.open(video)
                                } label: {
                                    VideoCard(video: video)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    VideoContextMenu(video: video) { hiddenIDs.insert(video.id) }
                                }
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
                    Button("消息", systemImage: "envelope.badge") {}
                    Button("更多", systemImage: "ellipsis") {}
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button { } label: { AvatarToolbarView(imageAsset: nil) }
                        .accessibilityLabel("个人中心")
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

/// 导航栏头像位：有图片时裁成 32pt 圆形，无图片时回退到系统图标。
struct AvatarToolbarView: View {
    let imageAsset: String?

    var body: some View {
        BilibiliImage(source: imageAsset) {
            Image(systemName: "person.crop.circle").resizable().scaledToFit()
        }
        .frame(width: 32, height: 32)
        .clipShape(Circle())
    }
}

#Preview {
    HomeView()
        .environment(PlayerRouter())
}
