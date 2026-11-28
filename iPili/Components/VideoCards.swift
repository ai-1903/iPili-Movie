//
//  VideoCards.swift
//  iPili
//

import SwiftUI

/// 视频长按菜单（支持分享、复制链接、保存封面、收藏、稍后再看、查看 UP 主页、不感兴趣与拉黑）。
struct VideoContextMenu: View {
    @Environment(AppUIState.self) private var uiState: AppUIState?

    let video: Video
    var onFavorite: (() -> Void)? = nil
    var onWatchLater: (() -> Void)? = nil
    var onOpenProfile: (() -> Void)? = nil
    var onSaveCover: (() -> Void)? = nil
    var onNotInterested: (() -> Void)? = nil
    var onBlock: (() -> Void)? = nil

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
            uiState?.showToast("已复制链接")
        }
        if video.pic != nil {
            Button("保存封面", systemImage: "photo.badge.arrow.down") {
                if let onSaveCover {
                    onSaveCover()
                } else {
                    Task {
                        await uiState?.saveCoverImage(urlString: video.pic, title: video.title)
                    }
                }
            }
        }
        Divider()
        if let onFavorite {
            Button("添加到收藏夹", systemImage: "star", action: onFavorite)
        }
        if let onWatchLater {
            Button("稍后再看", systemImage: "clock.badge", action: onWatchLater)
        }
        if let onOpenProfile, video.owner.mid > 0 {
            Button("查看 UP 主页", systemImage: "person.crop.circle", action: onOpenProfile)
        }
        if let onNotInterested {
            Button("不感兴趣", systemImage: "hand.thumbsdown", action: onNotInterested)
        }
        if let onBlock {
            Button("拉黑 UP 主", systemImage: "nosign", role: .destructive, action: onBlock)
        }
    }
}

/// 通用 Today 风格视频卡片组件（无标题底色：16:9 圆角封面 + 可选头像 + 标题 + 元信息）。
/// 供 Today 首页推荐（`VideoCard`）与消息页视频卡片共用。
struct TodayStyleVideoCard<MenuContent: View>: View {
    let coverURLString: String?
    let duration: TimeInterval?
    let title: String
    var subtitle: String? = nil
    var avatarURLString: String? = nil
    var showAvatar: Bool = false
    var sourceBadgeText: String? = nil
    var attachText: String? = nil
    var playCount: Int? = nil
    var danmakuCount: Int? = nil
    var publishedAt: Date? = nil
    let onTap: () -> Void
    var onTapAuthor: (() -> Void)? = nil
    @ViewBuilder let coverContextMenu: () -> MenuContent

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CoverView(assetName: coverURLString, duration: duration)
                #if !os(macOS)
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
                #endif
                .contextMenu {
                    coverContextMenu()
                }
                .onTapGesture(perform: onTap)

            HStack(alignment: .top, spacing: 10) {
                if showAvatar {
                    if let onTapAuthor {
                        Button(action: onTapAuthor) {
                            AvatarView(assetName: avatarURLString, size: 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查看 \(subtitle ?? "作者") 主页")
                    } else {
                        AvatarView(assetName: avatarURLString, size: 36)
                    }
                }

                Button(action: onTap) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let sourceBadgeText, !sourceBadgeText.isEmpty {
                            Label(sourceBadgeText, systemImage: "doc.on.clipboard.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.accentColor.opacity(0.12), in: .capsule)
                        }
                        Text(title)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if let attachText, !attachText.isEmpty {
                            Text(attachText)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        if let playCount, let danmakuCount {
                            HStack(spacing: 12) {
                                VideoStatsView(playCount: playCount, danmakuCount: danmakuCount)
                                if let publishedAt {
                                    Text(publishedAt, format: .relative(presentation: .named))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 首页推荐卡片：复用通用 Today 风格视频卡片组件。
struct VideoCard<MenuContent: View>: View {
    let video: Video
    var sourceBadgeText: String? = nil
    let onTap: () -> Void
    var onTapAuthor: (() -> Void)? = nil
    @ViewBuilder let coverContextMenu: () -> MenuContent

    var body: some View {
        TodayStyleVideoCard(
            coverURLString: video.pic,
            duration: TimeInterval(video.duration),
            title: video.title,
            subtitle: video.owner.name,
            avatarURLString: video.owner.face,
            showAvatar: true,
            sourceBadgeText: sourceBadgeText,
            playCount: video.stat.view,
            danmakuCount: video.stat.danmaku,
            publishedAt: video.publishedAt,
            onTap: onTap,
            onTapAuthor: video.owner.mid > 0 ? onTapAuthor : nil,
            coverContextMenu: coverContextMenu
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(sourceBadgeText.map { "\($0)，" } ?? "")\(video.title)，\(video.owner.name)，时长 \(Format.duration(TimeInterval(video.duration)))")
    }
}

extension VideoCard where MenuContent == EmptyView {
    init(video: Video, sourceBadgeText: String? = nil, onTap: @escaping () -> Void = {}, onTapAuthor: (() -> Void)? = nil) {
        self.video = video
        self.sourceBadgeText = sourceBadgeText
        self.onTap = onTap
        self.onTapAuthor = onTapAuthor
        self.coverContextMenu = { EmptyView() }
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
