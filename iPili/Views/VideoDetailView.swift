//
//  VideoDetailView.swift
//  iPili
//

import SwiftUI

struct VideoDetailData {
    let video: Video
    let commentCount: Int
    let related: [Video]
}

/// 通过视频 ID 向数据层取数，保证从任何入口进入都显示对应视频。
struct VideoDetailView: View {
    let videoID: Video.ID
    @Environment(\.videoRepository) private var repository
    @State private var state: LoadState<VideoDetailData> = .loading

    var body: some View {
        LoadableContent(state: state, retry: { Task { await load() } }) { data in
            VideoDetailContent(data: data)
        }
        .navigationTitle("视频详情")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: videoID) { await load() }
    }

    private func load() async {
        state = .loading
        do {
            async let video = repository.video(id: videoID)
            async let comments = repository.comments(forVideoID: videoID)
            async let related = repository.relatedVideos(toVideoID: videoID)
            state = .loaded(VideoDetailData(video: try await video,
                                            commentCount: try await comments.count,
                                            related: try await related))
        } catch { state = .failed }
    }
}

/// 纯展示：全部内容来自 `data`，便于 Preview 与后续替换数据源。
struct VideoDetailContent: View {
    let data: VideoDetailData
    private var video: Video { data.video }

    var body: some View {
        VStack(spacing: 0) {
            // 播放区固定在顶部，下方内容独立滚动。
            VideoPlayerSection(video: video)
                .id(video.id)
            List {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(video.title).font(.title3.weight(.semibold))
                        HStack(spacing: 10) {
                            AvatarView(assetName: video.uploader.avatarAsset, size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(video.uploader.name).font(.subheadline.weight(.medium)).lineLimit(2)
                                Text(video.publishedAt, format: .relative(presentation: .named))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        VideoStatsView(playCount: video.playCount, danmakuCount: video.danmakuCount)
                        Text(video.summary).font(.body)
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    NavigationLink(value: AppRoute.comments(video.id)) {
                        LabeledContent {
                            Text(data.commentCount == 0 ? "暂无评论" : Format.count(data.commentCount))
                        } label: {
                            Label("评论", systemImage: "text.bubble")
                        }
                    }
                    .accessibilityIdentifier("detail.comments")
                }
                Section("相关视频") {
                    ForEach(data.related.prefix(3)) { item in
                        NavigationLink(value: AppRoute.video(item.id)) { VideoRow(video: item) }
                    }
                    NavigationLink(value: AppRoute.related(video.id)) {
                        Label("全部相关视频", systemImage: "rectangle.stack")
                    }
                    .accessibilityIdentifier("detail.related")
                }
            }
        }
    }
}

#Preview("详情") {
    NavigationStack {
        VideoDetailContent(data: VideoDetailData(video: SampleData.videos[1], commentCount: 2,
                                                 related: Array(SampleData.videos.suffix(3))))
    }
}
