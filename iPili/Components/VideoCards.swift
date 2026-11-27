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
        ShareLink(
            item: VideoShareHelper.videoURL(bvid: video.bvid),
            subject: Text(video.title),
            message: Text(VideoShareHelper.shareText(title: video.title, ownerName: video.owner.name, bvid: video.bvid))
        ) {
            Label("分享视频", systemImage: "square.and.arrow.up")
        }
        Button("复制视频链接", systemImage: "link") {
            VideoShareHelper.copyToPasteboard(VideoShareHelper.videoURL(bvid: video.bvid).absoluteString)
        }
        Divider()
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
            CoverView(assetName: video.pic, duration: TimeInterval(video.duration))
            HStack(alignment: .top, spacing: 10) {
                AvatarView(assetName: video.owner.face, size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.title)
                        .font(.headline)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Text(video.owner.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack(spacing: 12) {
                        VideoStatsView(playCount: video.stat.view, danmakuCount: video.stat.danmaku)
                        Text(video.publishedAt, format: .relative(presentation: .named))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(video.title)，\(video.owner.name)，时长 \(Format.duration(TimeInterval(video.duration)))")
    }
}

/// 搜索结果横向行。
struct VideoRow: View {
    let video: Video

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CoverView(assetName: video.pic, duration: TimeInterval(video.duration))
                .frame(width: 148)
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                Text(video.owner.name)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                VideoStatsView(playCount: video.stat.view, danmakuCount: video.stat.danmaku)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(video.title)，\(video.owner.name)，时长 \(Format.duration(TimeInterval(video.duration)))")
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
