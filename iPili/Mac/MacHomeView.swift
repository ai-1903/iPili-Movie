#if os(macOS)
import SwiftUI

struct MacHomeView: View {
    let refreshRequest: Int
    let clipboardMonitor: ClipboardVideoMonitor

    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services
    @State private var state: LoadState<[Video]> = .loading
    @State private var page = 0
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var pageFailed = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 22, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LoadableContent(state: state, retry: { Task { await load(refresh: true) } }) { videos in
                let clipboardVideo = clipboardMonitor.detectedVideo
                let visible = videos.filter {
                    $0.id != clipboardVideo?.id && !services.settings.blocks($0.owner.name, in: .creators)
                }
                if visible.isEmpty && clipboardVideo == nil {
                    ContentUnavailableView("暂无推荐", systemImage: "play.rectangle")
                        .padding(.vertical, 80)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 28) {
                        ForEach(clipboardVideo.map { [$0] + visible } ?? visible) { video in
                            MacVideoLink(video: video)
                        }
                    }
                }
                if isLoading && page > 0 {
                    ProgressView().padding(.top, 24)
                } else if hasMore {
                    Button(pageFailed ? "重试加载更多" : "加载更多") {
                        Task { await load(refresh: false) }
                    }
                    .padding(.top, 24)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 32)
            .frame(maxWidth: 1920)
            .frame(maxWidth: .infinity)
        }
        .task {
            if page == 0 {
                await load(refresh: true)
            }
        }
        .onChange(of: refreshRequest) { _, _ in
            clipboardMonitor.clearOnRefresh()
            Task { await load(refresh: true) }
        }
    }

    private func load(refresh: Bool) async {
        guard !isLoading else { return }
        let nextPage = refresh ? 1 : page + 1
        isLoading = true
        pageFailed = false
        if refresh { state = .loading }
        defer { isLoading = false }

        do {
            let batch = try await repository.recommendedVideos(page: nextPage)
            var existing: [Video] = []
            if !refresh, case .loaded(let videos) = state { existing = videos }
            var ids = Set(existing.map(\.id))
            let fresh = batch.filter { ids.insert($0.id).inserted }
            state = .loaded(existing + fresh)
            page = nextPage
            hasMore = !fresh.isEmpty
        } catch {
            if refresh {
                state = .failed
                hasMore = false
            } else {
                pageFailed = true
            }
        }
    }
}

struct MacVideoLink: View {
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let video: Video

    var body: some View {
        Button {
            playerRouter.open(video)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                CoverView(assetName: video.pic, duration: TimeInterval(video.duration))
                Text(video.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text(video.owner.name)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                VideoStatsView(playCount: video.stat.view, danmakuCount: video.stat.danmaku)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            VideoContextMenu(
                video: video,
                onWatchLater: {
                    Task { await uiState.addWatchLater(video: video, using: services) }
                }
            )
            Divider()
            Button("在浏览器中打开", systemImage: "safari") {
                MacExternalLink.openVideo(bvid: video.bvid)
            }
        }
        .accessibilityLabel(video.title)
    }
}
#endif
