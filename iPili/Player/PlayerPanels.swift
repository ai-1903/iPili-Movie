//
//  PlayerPanels.swift
//  iPili
//
//  播放器底部展开面板：
//  - 简介（含多 P 选集、液态玻璃关注按钮、离线下载与从头播放）
//  - 相关视频（移除省略号按钮，统一长按操作并带安全内边距背景，支持稍后再看与拉黑）
//  - 评论（接入真实点赞/点踩/投币/收藏、支持长按拉黑并即时无重载隐藏评论）
//

import SwiftUI

enum PlayerPanelTab: String, CaseIterable, Identifiable {
    case info = "简介"
    case related = "相关视频"
    case comments = "评论"

    var id: String { rawValue }

    var orderIndex: Int {
        switch self {
        case .info: return 0
        case .related: return 1
        case .comments: return 2
        }
    }
}

// MARK: - 简介面板

struct PlayerInfoPanel: View {
    let video: Video
    let memberCard: MemberCard?
    let relation: VideoRelation
    let currentCID: Int
    let isLandscape: Bool
    let topContentInset: CGFloat
    var pgcEpisodes: [PGCEpisode] = []
    var currentPGCEpisodeID: Int? = nil
    var onOpenProgram: (() -> Void)? = nil
    var onSelectPGCEpisode: ((PGCEpisode) -> Void)? = nil
    var onSelectUGCEpisode: ((UGCSeasonEpisode) -> Void)? = nil
    let onRestart: () -> Void
    let onDownload: () -> Void
    let onToggleFollow: () -> Void
    let onSelectPage: (VideoPage) -> Void

    @State private var isDescExpanded = false
    @State private var isSeriesExpanded = true

    private var isPGCMode: Bool { onOpenProgram != nil }

    var body: some View {
        ScrollView {
            if isLandscape {
                landscapeLayout
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            } else {
                portraitLayout
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
            }
        }
        .contentMargins(.top, topContentInset, for: .scrollContent)
    }

    private var portraitLayout: some View {
        VStack(alignment: .leading, spacing: 16) {
            titleAndDescription

            metadataLine

            if !isPGCMode {
                if let card = memberCard {
                    upInfoRow(card: card)
                } else {
                    upInfoRow(card: MemberCard(mid: video.owner.mid, name: video.owner.name,
                                               face: video.owner.face, follower: 0, archiveCount: 0))
                }
            }

            HStack(spacing: 12) {
                restartButton
                    .frame(maxWidth: .infinity)
                secondaryActionButton
                    .frame(maxWidth: .infinity)
            }

            if isPGCMode && !pgcEpisodes.isEmpty {
                pgcEpisodesSection
            } else if video.pages.count > 1 {
                collapsiblePagesSection
            } else if video.ugcSeasonEpisodes.count > 1 {
                collapsibleUGCSeasonSection
            }
        }
    }

    private var landscapeLayout: some View {
        HStack(alignment: .top, spacing: 18) {
            CoverView(assetName: video.pic)
                .frame(width: 196)

            VStack(alignment: .leading, spacing: 8) {
                titleAndDescription
                metadataLine
                if isPGCMode && !pgcEpisodes.isEmpty {
                    pgcEpisodesSection
                        .padding(.top, 4)
                } else if video.pages.count > 1 {
                    collapsiblePagesSection
                        .padding(.top, 4)
                } else if video.ugcSeasonEpisodes.count > 1 {
                    collapsibleUGCSeasonSection
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 10) {
                restartButton
                    .frame(maxWidth: .infinity)
                secondaryActionButton
                    .frame(maxWidth: .infinity)
            }
            .frame(width: 180)
        }
    }

    /// 分 P 视频可折叠小标题区域：带封面缩略图与自动换行完整标题。
    private var collapsiblePagesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    isSeriesExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("分 P 选集（共 \(video.pages.count) P）")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Image(systemName: isSeriesExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(.vertical, 6)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if isSeriesExpanded {
                LazyVStack(spacing: 10) {
                    ForEach(video.pages) { page in
                        let isCurrent = page.cid == currentCID
                        Button {
                            onSelectPage(page)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                CoverView(
                                    assetName: page.firstFrame ?? video.pic,
                                    duration: page.duration > 0 ? TimeInterval(page.duration) : nil
                                )
                                .frame(width: 112)
                                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    if isCurrent {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.accentColor, lineWidth: 2)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("P\(page.page) \(page.part)")
                                        .font(.subheadline.weight(isCurrent ? .semibold : .medium))
                                        .foregroundStyle(isCurrent ? Color.accentColor : Color.white)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)

                                    if isCurrent {
                                        Text("正在播放")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(8)
                            .background(
                                isCurrent ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.06),
                                in: .rect(cornerRadius: 12, style: .continuous)
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var collapsibleUGCSeasonSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    isSeriesExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("\(video.ugcSeasonTitle ?? "系列合集")（共 \(video.ugcSeasonEpisodes.count) 集）")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: isSeriesExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(.vertical, 6)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if isSeriesExpanded {
                LazyVStack(spacing: 10) {
                    ForEach(video.ugcSeasonEpisodes) { ep in
                        let isCurrent = ep.bvid == video.bvid
                        Button {
                            onSelectUGCEpisode?(ep)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                CoverView(
                                    assetName: ep.cover ?? video.pic,
                                    duration: ep.duration > 0 ? TimeInterval(ep.duration) : nil
                                )
                                .frame(width: 112)
                                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                                .overlay {
                                    if isCurrent {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(Color.accentColor, lineWidth: 2)
                                    }
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ep.title)
                                        .font(.subheadline.weight(isCurrent ? .semibold : .medium))
                                        .foregroundStyle(isCurrent ? Color.accentColor : Color.white)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)

                                    if isCurrent {
                                        Text("正在播放")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(8)
                            .background(
                                isCurrent ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.06),
                                in: .rect(cornerRadius: 12, style: .continuous)
                            )
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var pgcEpisodesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本季剧集（共 \(pgcEpisodes.count) 集）")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)

            LazyVStack(spacing: 10) {
                ForEach(pgcEpisodes) { ep in
                    let isCurrent = ep.id == currentPGCEpisodeID
                    Button {
                        onSelectPGCEpisode?(ep)
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            CoverView(
                                assetName: ep.coverURL?.absoluteString ?? video.pic,
                                duration: ep.durationSeconds.map { TimeInterval($0) }
                            )
                            .frame(width: 112)
                            .clipShape(.rect(cornerRadius: 8, style: .continuous))
                            .overlay {
                                if isCurrent {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(Color.accentColor, lineWidth: 2)
                                }
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(ep.displayTitle)
                                    .font(.subheadline.weight(isCurrent ? .semibold : .medium))
                                    .foregroundStyle(isCurrent ? Color.accentColor : Color.white)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)

                                HStack(spacing: 6) {
                                    if let badge = ep.badge, !badge.isEmpty {
                                        Text(badge)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.pink.opacity(0.85), in: .capsule)
                                    }
                                    if isCurrent {
                                        Text("正在播放")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(8)
                        .background(
                            isCurrent ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.06),
                            in: .rect(cornerRadius: 12, style: .continuous)
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var titleAndDescription: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(video.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)

            Button {
                withAnimation(.snappy(duration: 0.25)) {
                    isDescExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Text(isDescExpanded ? "收起视频详情" : "显示视频详情")
                    Image(systemName: isDescExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("info.toggleDesc")

            if isDescExpanded {
                Text(video.desc.isEmpty ? "暂无简介" : video.desc)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
                    .multilineTextAlignment(.leading)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .accessibilityIdentifier("info.description")
            }
        }
    }

    private var metadataLine: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { metadataItems }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                        Text(Format.duration(TimeInterval(video.duration)))
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "play.circle")
                        Text(Format.count(video.stat.view))
                    }
                }
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        Image(systemName: "quote.bubble")
                        Text(Format.count(video.stat.danmaku))
                    }
                    Text(video.publishedAt, format: .relative(presentation: .named))
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.65))
    }

    @ViewBuilder
    private var metadataItems: some View {
        HStack(spacing: 4) {
            Image(systemName: "clock")
            Text(Format.duration(TimeInterval(video.duration)))
        }.fixedSize()
        HStack(spacing: 4) {
            Image(systemName: "play.circle")
            Text(Format.count(video.stat.view))
        }.fixedSize()
        HStack(spacing: 4) {
            Image(systemName: "quote.bubble")
            Text(Format.count(video.stat.danmaku))
        }.fixedSize()
        Text(video.publishedAt, format: .relative(presentation: .named)).fixedSize()
    }

    private func upInfoRow(card: MemberCard) -> some View {
        HStack(spacing: 12) {
            AvatarView(assetName: card.face, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("\(Format.count(card.follower)) 粉丝 · \(card.archiveCount) 视频")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)

            // 液态玻璃关注按钮
            Button(action: onToggleFollow) {
                Text(relation.attention ? "已关注" : "关注")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .glassEffect(
                relation.attention
                    ? .regular.interactive()
                    : .regular.tint(.accentColor.opacity(0.55)).interactive(),
                in: .capsule
            )
            .accessibilityIdentifier("info.follow")
        }
        .padding(12)
        .background(Color.white.opacity(0.08), in: .rect(cornerRadius: 14))
    }

    private var restartButton: some View {
        Button(action: onRestart) {
            Label("从头开始", systemImage: "play.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityIdentifier("info.restart")
    }

    @ViewBuilder
    private var secondaryActionButton: some View {
        if let onOpenProgram {
            Button(action: onOpenProgram) {
                Label("前往节目", systemImage: "tv")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityIdentifier("info.openProgram")
        } else {
            Button(action: onDownload) {
                Label("离线下载", systemImage: "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityIdentifier("info.download")
        }
    }
}

// MARK: - 相关视频面板（删除省略号按钮，统一长按并带安全内边距背景，支持稍后再看与拉黑）

struct PlayerRelatedPanel: View {
    let videos: [Video]
    let isLoadingMore: Bool
    let isEnd: Bool
    let isLandscape: Bool
    let topContentInset: CGFloat
    let onSelect: (Video) -> Void
    let onWatchLater: (Video) -> Void
    let onBlock: (Video) -> Void
    let onLoadMore: () -> Void

    var body: some View {
        if videos.isEmpty && !isLoadingMore && !isEnd {
            Button("加载更多相关推荐", action: onLoadMore)
        } else if videos.isEmpty && !isLoadingMore {
            ContentUnavailableView("暂无相关视频", systemImage: "rectangle.stack")
                .environment(\.colorScheme, .dark)
        } else if isLandscape {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(videos) { item in
                        Button { onSelect(item) } label: {
                            landscapeRelatedCard(item)
                                .padding(8)
                                .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contextMenu {
                            VideoContextMenu(
                                video: item,
                                onWatchLater: { onWatchLater(item) },
                                onBlock: { onBlock(item) }
                            )
                        }
                        .onAppear {
                            if item.id == videos.last?.id && !isEnd { onLoadMore() }
                        }
                    }
                    if isLoadingMore {
                        ProgressView()
                            .tint(.white)
                            .frame(width: 60, height: 120)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(videos) { item in
                        Button { onSelect(item) } label: {
                            portraitRelatedRow(item)
                                .padding(8)
                                .background(Color.white.opacity(0.05), in: .rect(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contextMenu {
                            VideoContextMenu(
                                video: item,
                                onWatchLater: { onWatchLater(item) },
                                onBlock: { onBlock(item) }
                            )
                        }
                        .padding(.horizontal, 12)
                        .onAppear {
                            if item.id == videos.last?.id && !isEnd { onLoadMore() }
                        }
                    }

                    if isLoadingMore {
                        ProgressView("加载更多...")
                            .tint(.white)
                            .foregroundStyle(.white.opacity(0.7))
                            .padding()
                    } else if isEnd && !videos.isEmpty {
                        Text("没有更多相关视频了")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.45))
                            .padding(.vertical, 12)
                    }
                }
                .padding(.bottom, 16)
            }
            .contentMargins(.top, topContentInset, for: .scrollContent)
        }
    }

    private func portraitRelatedRow(_ item: Video) -> some View {
        HStack(alignment: .top, spacing: 12) {
            CoverView(assetName: item.pic, duration: TimeInterval(item.duration))
                .frame(width: 124)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.owner.name)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                VideoStatsView(playCount: item.stat.view, danmakuCount: item.stat.danmaku)
                    .environment(\.colorScheme, .dark)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title)，\(item.owner.name)")
    }

    private func landscapeRelatedCard(_ item: Video) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            CoverView(assetName: item.pic, duration: TimeInterval(item.duration))
                .frame(width: 210)
            Text(item.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 210, alignment: .leading)
            Text(item.owner.name)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.65))
                .lineLimit(1)
                .frame(width: 210, alignment: .leading)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title)，\(item.owner.name)")
    }
}

// MARK: - 评论面板（真实互动、排序切换、重试、长按拉黑并即时无重载隐藏评论）

struct PlayerCommentsPanel: View {
    let video: Video
    let currentPage: Int?
    let currentTime: Double
    let relation: VideoRelation
    let replies: [Reply]
    let blockedMIDs: Set<Int>
    let totalCount: Int
    let sortMode: ReplySortMode
    let isLoadingMore: Bool
    let isEnd: Bool
    let loadError: Bool
    let topContentInset: CGFloat
    let onToggleLike: () -> Void
    let onToggleDislike: () -> Void
    let onTapCoin: () -> Void
    let onTapFavorite: () -> Void
    let onChangeSort: (ReplySortMode) -> Void
    let onCopyText: (String, String) -> Void
    let onBlockReplyAuthor: (ReplyMember) -> Void
    let onRetry: () -> Void
    let onSelectReply: (Reply) -> Void
    let onTapRootReply: () -> Void
    let onLoadMore: () -> Void

    private var visibleReplies: [Reply] {
        replies.filter { reply in
            guard let mid = Int(reply.member.mid) else { return true }
            return !blockedMIDs.contains(mid)
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                // 1. 互动按钮行放入 ScrollView 内，随内容自然滚动（不置顶）
                interactionBar
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                Divider().overlay(Color.white.opacity(0.14))

                // 2. 评论数与排序切换栏
                HStack {
                    Text(totalCount > 0 ? "评论 \(Format.count(totalCount))" : "评论")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer()
                    HStack(spacing: 4) {
                        ForEach(ReplySortMode.allCases) { mode in
                            Button {
                                onChangeSort(mode)
                            } label: {
                                Text(mode.title)
                                    .font(.caption.weight(sortMode == mode ? .semibold : .regular))
                                    .foregroundStyle(sortMode == mode ? .white : .white.opacity(0.5))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(
                                        sortMode == mode ? Color.white.opacity(0.16) : Color.clear,
                                        in: .capsule
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                // 3. 评论列表内容
                if loadError && visibleReplies.isEmpty {
                    ContentUnavailableView {
                        Label("加载评论失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("请检查网络后重试")
                    } actions: {
                        Button("重试", action: onRetry)
                            .buttonStyle(.borderedProminent)
                    }
                    .environment(\.colorScheme, .dark)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else if isLoadingMore && visibleReplies.isEmpty {
                    ProgressView("加载评论中...")
                        .tint(.white)
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if visibleReplies.isEmpty && !isEnd {
                    Button("加载更多评论", action: onLoadMore)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                } else if visibleReplies.isEmpty {
                    ContentUnavailableView("暂无评论", systemImage: "text.bubble",
                                           description: Text("这个视频还没有评论"))
                        .environment(\.colorScheme, .dark)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else {
                    ForEach(visibleReplies) { reply in
                        Button {
                            onSelectReply(reply)
                        } label: {
                            replyRow(reply)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(Color.black.opacity(0.001))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("复制评论", systemImage: "doc.on.doc") {
                                onCopyText(reply.content.message, "已复制评论")
                            }
                            if Int(reply.member.mid) != nil {
                                Divider()
                                Button("拉黑 \(reply.member.uname)", systemImage: "nosign", role: .destructive) {
                                    onBlockReplyAuthor(reply.member)
                                }
                            }
                        }
                        .onAppear {
                            if reply.id == visibleReplies.last?.id && !isEnd { onLoadMore() }
                        }
                        Divider().overlay(Color.white.opacity(0.1)).padding(.leading, 64)
                    }

                    if isLoadingMore {
                        ProgressView("加载更多评论...")
                            .tint(.white)
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding()
                    } else if isEnd && !visibleReplies.isEmpty {
                        Text("已显示全部 \(max(totalCount, visibleReplies.count)) 条评论")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.45))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                }
            }
            .padding(.bottom, 76)
        }
        .contentMargins(.top, topContentInset, for: .scrollContent)

            // 评论区右下角固定液态玻璃根回复悬浮按钮
            Button(action: onTapRootReply) {
                Image(systemName: "arrowshape.turn.up.left.2.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .padding(.trailing, 18)
            .padding(.bottom, 18)
            .accessibilityLabel("发表评论")
            .accessibilityIdentifier("comments.rootReply")
        }
    }

    private var interactionBar: some View {
        HStack(spacing: 0) {
            actionButton(
                title: Format.count(video.stat.like),
                systemImage: relation.like ? "heart.fill" : "heart",
                isActive: relation.like,
                id: "action.like",
                action: onToggleLike
            )

            actionButton(
                title: "点踩",
                systemImage: relation.dislike ? "heart.slash.fill" : "heart.slash",
                isActive: relation.dislike,
                id: "action.dislike",
                action: onToggleDislike
            )

            actionButton(
                title: Format.count(video.stat.coin),
                systemImage: relation.coin > 0 ? "b.circle.fill" : "b.circle",
                isActive: relation.coin > 0,
                id: "action.coin",
                action: onTapCoin
            )

            actionButton(
                title: Format.count(video.stat.favorite),
                systemImage: relation.favorite ? "star.fill" : "star",
                isActive: relation.favorite,
                id: "action.favorite",
                action: onTapFavorite
            )

            Menu {
                let standardURL = VideoShareHelper.videoURL(bvid: video.bvid, page: currentPage)
                ShareLink(
                    item: standardURL,
                    subject: Text(video.title),
                    message: Text(VideoShareHelper.shareText(title: video.title, ownerName: video.owner.name, bvid: video.bvid, page: currentPage))
                ) {
                    Label("系统分享", systemImage: "square.and.arrow.up")
                }
                Button("复制视频链接", systemImage: "link") {
                    onCopyText(standardURL.absoluteString, "已复制链接")
                }
                if currentTime >= 1 {
                    let timedURL = VideoShareHelper.videoURL(bvid: video.bvid, page: currentPage, timestamp: currentTime)
                    Button("复制当前时间点链接（\(Format.duration(currentTime))）", systemImage: "clock.arrow.circlepath") {
                        onCopyText(timedURL.absoluteString, "已复制时间点链接")
                    }
                }
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.title3)
                    Text(Format.count(video.stat.share))
                        .font(.caption2)
                        .lineLimit(1)
                }
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("action.share")
        }
    }

    private func actionButton(title: String, systemImage: String, isActive: Bool, id: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.title3)
                Text(title)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? Color.accentColor : Color.white.opacity(0.85))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func replyRow(_ reply: Reply) -> some View {
        let visiblePreviews = reply.previewReplies.filter { sub in
            guard let mid = Int(sub.member.mid) else { return true }
            return !blockedMIDs.contains(mid)
        }
        return HStack(alignment: .top, spacing: 12) {
            AvatarView(assetName: reply.member.avatar, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(reply.member.uname)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(reply.postedAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }
                BiliRichTextView(text: reply.content.message, emotes: reply.content.emotes, emoteSize: 19)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.leading)

                if !reply.content.pictures.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(reply.content.pictures, id: \.self) { url in
                                BilibiliImage(source: url.absoluteString) {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.white.opacity(0.08))
                                }
                                .frame(width: 84, height: 84)
                                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }
                    .padding(.top, 4)
                }

                HStack(spacing: 12) {
                    if reply.like > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "heart")
                            Text(Format.count(reply.like))
                        }
                    }
                    if reply.subReplyCount > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "bubble.right")
                            Text("\(reply.subReplyCount) 条回复")
                        }
                        .foregroundStyle(Color.accentColor.opacity(0.9))
                    }
                    if let location = reply.location, !location.isEmpty {
                        Text(location)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 2)

                if !visiblePreviews.isEmpty || reply.subReplyCount > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(visiblePreviews.prefix(2)) { sub in
                            HStack(alignment: .top, spacing: 0) {
                                Text("\(sub.member.uname)：")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.75))
                                BiliRichTextView(text: sub.content.message, emotes: sub.content.emotes, emoteSize: 15)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.65))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        if reply.subReplyCount > 0 {
                            HStack(spacing: 2) {
                                Text("共 \(reply.subReplyCount) 条回复")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                            .padding(.top, 1)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 8))
                    .padding(.top, 4)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
