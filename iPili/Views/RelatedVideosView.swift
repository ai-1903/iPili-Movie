//
//  RelatedVideosView.swift
//  iPili
//

import SwiftUI

struct RelatedVideosView: View {
    let videoID: Video.ID
    @Environment(\.videoRepository) private var repository
    @State private var state: LoadState<[Video]> = .loading

    var body: some View {
        LoadableContent(state: state, retry: { Task { await load() } }) { videos in
            if videos.isEmpty {
                ContentUnavailableView("暂无相关视频", systemImage: "rectangle.stack")
            } else {
                List(videos) { video in
                    NavigationLink(value: AppRoute.video(video.id)) { VideoRow(video: video) }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("相关视频")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: videoID) { await load() }
    }

    private func load() async {
        state = .loading
        do { state = .loaded(try await repository.relatedVideos(toVideoID: videoID)) }
        catch { state = .failed }
    }
}

#Preview { NavigationStack { RelatedVideosView(videoID: "v1") } }
