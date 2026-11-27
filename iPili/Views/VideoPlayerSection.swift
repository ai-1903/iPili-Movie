//
//  VideoPlayerSection.swift
//  iPili
//
//  播放区：未播放时展示封面与播放按钮；点击后使用 AVKit 系统播放器（自带播放/暂停/拖动进度）。
//  资源缺失或加载失败时展示明确的不可用状态并可重试。
//

import SwiftUI
import AVKit
import Combine

struct VideoPlayerSection: View {
    let video: Video
    @State private var player: AVPlayer?
    @State private var isUnavailable = false

    var body: some View {
        Color.black
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let player {
                    VideoPlayer(player: player)
                        .accessibilityIdentifier("player.view")
                } else {
                    idleOrUnavailable
                }
            }
            .task(id: player) { await watchStatus() }
            .onDisappear { player?.pause() }
    }

    private var idleOrUnavailable: some View {
        ZStack {
            if let asset = video.coverAsset {
                Image(asset).resizable().scaledToFill().opacity(isUnavailable ? 0.25 : 1)
            } else {
                Color(.secondarySystemFill)
            }
            if isUnavailable {
                ContentUnavailableView {
                    Label("视频暂不可用", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("没有可播放的资源")
                } actions: {
                    Button("重试", action: start).buttonStyle(.borderedProminent)
                }
                .environment(\.colorScheme, .dark)
                .accessibilityIdentifier("player.unavailable")
            } else {
                Button(action: start) {
                    Image(systemName: "play.fill").font(.title).padding(8)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .accessibilityLabel("播放")
                .accessibilityIdentifier("player.play")
            }
        }
        .clipped()
    }

    private func start() {
        guard let url = video.playbackURL else { isUnavailable = true; return }
        isUnavailable = false
        let newPlayer = AVPlayer(url: url)
        player = newPlayer
        newPlayer.play()
    }

    /// 监听播放项状态；失败时退回不可用状态。
    private func watchStatus() async {
        guard let item = player?.currentItem else { return }
        for await status in item.publisher(for: \.status).values {
            if status == .failed {
                player = nil
                isUnavailable = true
                return
            }
            if status == .readyToPlay { return }
        }
    }
}

#Preview("可播放") { VideoPlayerSection(video: SampleData.videos[0]) }
#Preview("资源缺失") { VideoPlayerSection(video: SampleData.videos[4]) }
