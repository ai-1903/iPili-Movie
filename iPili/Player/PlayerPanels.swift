//
//  PlayerPanels.swift
//  iPili
//
//  播放器底部展开面板：简介（含多 P 选集）、相关视频（流加载）、
//  评论（点赞投币收藏随内容滚动不置顶、排序切换、错误重试、点击展开嵌套楼中楼）。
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
    @Binding var relation: VideoRelation
    let currentCID: Int
    let isLandscape: Bool
    let onRestart: () -> Void
    let onSelectPage: (VideoPage) -> Void

    @State private var isDescExpanded = false

    var body: some View {
        ScrollView {
            if isLandscape {
                landscapeLayout
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            } else {
                portraitLayout
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
    }

    private var portraitLayout: some View {
        VStack(alignment: .leading, spacing: 16) {
            titleAndDescription

            metadataLine

            if video.pages.count > 1 {
                pagesSection
            }

            if let card = memberCard {
                upInfoRow(card: card)
            } else {
                upInfoRow(card: MemberCard(mid: video.owner.mid, name: video.owner.name,
                                           face: video.owner.face, follower: 0, archiveCount: 0))
            }

            HStack(spacing: 12) {
                restartButton
                    .frame(maxWidth: .infinity)
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 1)
                    .accessibilityHidden(true)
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
                if video.pages.count > 1 {
                    pagesSection
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 10) {
                restartButton
                    .frame(maxWidth: .infinity)
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .accessibilityHidden(true)
            }
            .frame(width: 180)
        }
    }

    private var pagesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("选集（共 \(video.pages.count) P）")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(video.pages) { page in
                        let isCurrent = page.cid == currentCID
                        Button {
                            onSelectPage(page)
                        } label: {
                            Text("P\(page.page) \(page.part)")
                                .font(.caption.weight(isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? .black : .white)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(
                                    isCurrent ? Color.white : Color.white.opacity(0.12),
                                    in: .rect(cornerRadius: 8)
                                )
                        }
                        .buttonStyle(.plain)
                    }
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
            Button {
                relation.attention.toggle()
            } label: {
                Text(relation.attention ? "已关注" : "关注")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
            }
            .buttonStyle(.borderedProminent)
            .tint(relation.attention ? Color.white.opacity(0.22) : Color.accentColor)
            .buttonBorderShape(.capsule)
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
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityIdentifier("info.restart")
    }
}

// MARK: - 相关视频面板（支持流加载）

struct PlayerRelatedPanel: View {
    let videos: [Video]
    let isLoadingMore: Bool
    let isEnd: Bool
    let isLandscape: Bool
    let onSelect: (Video) -> Void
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
                        }
                        .buttonStyle(.plain)
                        .contextMenu { VideoContextMenu(video: item) }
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
                LazyVStack(spacing: 12) {
                    ForEach(videos) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Button { onSelect(item) } label: {
                                portraitRelatedRow(item)
                            }
                            .buttonStyle(.plain)

                            Menu {
                                VideoContextMenu(video: item)
                            } label: {
                                Image(systemName: "ellipsis")
                                    .foregroundStyle(.white.opacity(0.7))
                                    .frame(width: 32, height: 32)
                            }
                            .accessibilityLabel("更多操作")
                        }
                        .padding(.horizontal, 16)
                        .onAppear {
                            if item.id == videos.last?.id && !isEnd { onLoadMore() }
                        }
                        Divider().overlay(Color.white.opacity(0.12)).padding(.leading, 152)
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
                .padding(.vertical, 10)
            }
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

// MARK: - 评论面板（互动栏随滚动不置顶、排序切换、重试、点击展开嵌套楼中楼）

struct PlayerCommentsPanel: View {
    let video: Video
    let currentPage: Int?
    let currentTime: Double
    @Binding var relation: VideoRelation
    let replies: [Reply]
    let totalCount: Int
    let sortMode: ReplySortMode
    let isLoadingMore: Bool
    let isEnd: Bool
    let loadError: Bool
    let onChangeSort: (ReplySortMode) -> Void
    let onCopyLink: (String) -> Void
    let onRetry: () -> Void
    let onSelectReply: (Reply) -> Void
    let onLoadMore: () -> Void

    var body: some View {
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
                if loadError && replies.isEmpty {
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
                } else if isLoadingMore && replies.isEmpty {
                    ProgressView("加载评论中...")
                        .tint(.white)
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if replies.isEmpty && !isEnd {
                    Button("加载更多评论", action: onLoadMore)
                        .padding(.vertical, 32)
                } else if replies.isEmpty {
                    ContentUnavailableView("暂无评论", systemImage: "text.bubble",
                                           description: Text("这个视频还没有评论"))
                        .environment(\.colorScheme, .dark)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else {
                    ForEach(replies) { reply in
                        Button {
                            onSelectReply(reply)
                        } label: {
                            replyRow(reply)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if reply.id == replies.last?.id && !isEnd { onLoadMore() }
                        }
                        Divider().overlay(Color.white.opacity(0.1)).padding(.leading, 64)
                    }

                    if isLoadingMore {
                        ProgressView("加载更多评论...")
                            .tint(.white)
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding()
                    } else if isEnd && !replies.isEmpty {
                        Text("已显示全部 \(max(totalCount, replies.count)) 条评论")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.45))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                }
            }
        }
    }

    private var interactionBar: some View {
        HStack(spacing: 0) {
            actionButton(
                title: Format.count(video.stat.like + (relation.like ? 1 : 0)),
                systemImage: relation.like ? "heart.fill" : "heart",
                isActive: relation.like,
                id: "action.like"
            ) {
                relation.like.toggle()
                if relation.like { relation.dislike = false }
            }

            actionButton(
                title: "点踩",
                systemImage: relation.dislike ? "heart.slash.fill" : "heart.slash",
                isActive: relation.dislike,
                id: "action.dislike"
            ) {
                relation.dislike.toggle()
                if relation.dislike { relation.like = false }
            }

            actionButton(
                title: Format.count(video.stat.coin + relation.coin),
                systemImage: relation.coin > 0 ? "b.circle.fill" : "b.circle",
                isActive: relation.coin > 0,
                id: "action.coin"
            ) {
                relation.coin = relation.coin > 0 ? 0 : 1
            }

            actionButton(
                title: Format.count(video.stat.favorite + (relation.favorite ? 1 : 0)),
                systemImage: relation.favorite ? "star.fill" : "star",
                isActive: relation.favorite,
                id: "action.favorite"
            ) {
                relation.favorite.toggle()
            }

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
                    onCopyLink(standardURL.absoluteString)
                }
                if currentTime >= 1 {
                    let timedURL = VideoShareHelper.videoURL(bvid: video.bvid, page: currentPage, timestamp: currentTime)
                    Button("复制当前时间点链接（\(Format.duration(currentTime))）", systemImage: "clock.arrow.circlepath") {
                        onCopyLink(timedURL.absoluteString)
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
        HStack(alignment: .top, spacing: 12) {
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
                Text(reply.content.message)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.leading)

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

                // 若接口返回了楼中楼预览，展示紧凑预览卡片，点击整条评论即可展开 Sheet
                if !reply.previewReplies.isEmpty || reply.subReplyCount > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(reply.previewReplies.prefix(2)) { sub in
                            (Text("\(sub.member.uname)：").fontWeight(.medium).foregroundStyle(.white.opacity(0.75))
                             + Text(sub.content.message).foregroundStyle(.white.opacity(0.65)))
                                .font(.caption)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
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
