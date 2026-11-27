//
//  HomeView.swift
//  iPili
//

import SwiftUI

struct HomeView: View {
    @Environment(\.videoRepository) private var repository
    @Environment(PlayerRouter.self) private var playerRouter
    @State private var state: LoadState<[Video]> = .loading
    @State private var hiddenIDs: Set<Video.ID> = []

    var body: some View {
        NavigationStack {
            LoadableContent(state: state, retry: { Task { await load() } }) { videos in
                let visible = videos.filter { !hiddenIDs.contains($0.id) }
                if visible.isEmpty {
                    ContentUnavailableView("暂无推荐", systemImage: "play.rectangle",
                                           description: Text("下拉刷新试试"))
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
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom)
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
            .refreshable { await load() }
        }
        .task { await load() }
    }

    private func load() async {
        do { state = .loaded(try await repository.recommendedVideos()) }
        catch { state = .failed }
    }
}

/// 导航栏头像位：有图片时裁成 32pt 圆形，无图片时回退到系统图标。
struct AvatarToolbarView: View {
    let imageAsset: String?

    var body: some View {
        Group {
            if let imageAsset {
                Image(imageAsset).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle").resizable().scaledToFit()
            }
        }
        .frame(width: 32, height: 32)
        .clipShape(Circle())
    }
}

#Preview {
    HomeView()
        .environment(PlayerRouter())
}
