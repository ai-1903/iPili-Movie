//
//  VideoCards.swift
//  iPili
//

import SwiftUI

/// 视频长按菜单（取代右下角操作按钮）。未提供回调的动作显示为禁用。
struct VideoContextMenu: View {
    let video: Video
    var onNotInterested: (() -> Void)? = nil

    var body: some View {
        Button("稍后再看", systemImage: "clock.badge") {}.disabled(true)
        Button("访问 UP 主", systemImage: "person.circle") {}.disabled(true)
        Button("不感兴趣", systemImage: "hand.thumbsdown") { onNotInterested?() }
            .disabled(onNotInterested == nil)
        Button("拉黑", systemImage: "nosign", role: .destructive) {}.disabled(true)
    }
}

/// 首页推荐卡片：大封面 + 头像 + 标题 + 元信息。
struct VideoCard: View {
    let video: Video

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CoverView(assetName: video.coverAsset, duration: video.duration)
            HStack(alignment: .top, spacing: 10) {
                AvatarView(assetName: video.uploader.avatarAsset, size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.title)
                        .font(.headline)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Text(video.uploader.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack(spacing: 12) {
                        VideoStatsView(playCount: video.playCount, danmakuCount: video.danmakuCount)
                        Text(video.publishedAt, format: .relative(presentation: .named))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(video.title)，\(video.uploader.name)，时长 \(Format.duration(video.duration))")
    }
}

/// 搜索结果 / 相关视频横向行。
struct VideoRow: View {
    let video: Video

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CoverView(assetName: video.coverAsset, duration: video.duration)
                .frame(width: 148)
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Text(video.uploader.name)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                VideoStatsView(playCount: video.playCount, danmakuCount: video.danmakuCount)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(video.title)，\(video.uploader.name)，时长 \(Format.duration(video.duration))")
    }
}

#Preview("Card & Row") {
    ScrollView {
        VStack(spacing: 20) {
            ForEach(SampleData.videos.prefix(4)) { VideoCard(video: $0) }
            ForEach(SampleData.videos.prefix(4)) { VideoRow(video: $0) }
        }.padding()
    }
}
