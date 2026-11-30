//
//  PlayerPanels.swift
//  iPili
//
//  播放器底部展开面板：
//  - 简介（支持自由选择拷贝标题/详情/BV号、合作视频多 UP 块+合作职责胶囊、多 P/合集选集、离线下载与从头播放）
//  - 相关视频（竖屏原生 List 侧滑操作：右滑保存封面快速操作，左滑稍后再看快速操作/收藏/拉黑；保留长按操作）
//  - 评论（真实互动、拷贝/选择拷贝…、长按悬浮不透明圆角背景、BV/B站视频卡片与普通链接 Safari Sheet 打开）
//

import SwiftUI
#if os(iOS)
import UIKit
#endif

enum PlayerPanelTab: String, CaseIterable, Identifiable {
    case info = "简介"
    case episodes = "剧集"
    case related = "相关视频"
    case comments = "评论"

    var id: String { rawValue }

    var orderIndex: Int {
        switch self {
        case .info: return 0
        case .episodes: return 1
        case .related: return 2
        case .comments: return 3
        }
    }
}

// MARK: - 简介面板

struct PlayerInfoPanel: View {
    let video: Video
    let memberCard: MemberCard?
    let relation: VideoRelation
    var staffFollowState: [Int: Bool] = [:]
    let currentCID: Int
    let isLandscape: Bool
    let topContentInset: CGFloat
    var pgcEpisodes: [PGCEpisode] = []
    var currentPGCEpisodeID: Int? = nil
    var onOpenProgram: (() -> Void)? = nil
    var onSelectPGCEpisode: ((PGCEpisode) -> Void)? = nil
    var onSelectUGCEpisode: ((UGCSeasonEpisode) -> Void)? = nil
    var onOpenAuthor: ((MemberSpaceRoute) -> Void)? = nil
    let onRestart: () -> Void
    let onDownload: () -> Void
    let onToggleFollow: () -> Void
    var onToggleFollowStaff: ((VideoStaff) -> Void)? = nil
    let onSelectPage: (VideoPage) -> Void
    var onOpenVideo: ((String, String) -> Void)? = nil
    var onTapURL: ((URL) -> Void)? = nil
    var onScrollOffsetChanged: ((CGFloat) -> Void)? = nil

    @State private var showCollection = false

    @State private var isDescExpanded = false
    @State private var isSeriesExpanded = true

    private var isPGCMode: Bool { onOpenProgram != nil }

    private var isPadLandscape: Bool {
        #if os(iOS)
        return isLandscape && UIDevice.current.userInterfaceIdiom == .pad
        #else
        return false
        #endif
    }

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
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top
        } action: { _, offset in
            onScrollOffsetChanged?(offset)
        }
    }

    private var portraitLayout: some View {
        VStack(alignment: .leading, spacing: 16) {
            titleAndDescription

            metadataLine

            if !isPGCMode {
                upSection
            }

            HStack(spacing: 12) {
                restartButton
                    .frame(maxWidth: .infinity)
                secondaryActionButton
                    .frame(maxWidth: .infinity)
            }

            if isPGCMode && !pgcEpisodes.isEmpty {
                pgcEpisodesSection
            } else {
                if !video.ugcSeasonSections.isEmpty || video.ugcSeasonEpisodes.count > 1 {
                    unifiedUGCSeasonSection
                }
                if video.pages.count > 1 {
                    unifiedPagesSection
                }
            }
        }
    }

    private var landscapeLayout: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
                CoverView(assetName: video.pic)
                    .frame(width: 196)

                VStack(alignment: .leading, spacing: 8) {
                    titleAndDescription
                    metadataLine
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

            if !isPGCMode && isPadLandscape {
                upSection
            }

            // iPad 横屏保持原有简介内联选集逻辑；iPhone 横屏选集已独立至「剧集」页签
            if isPadLandscape {
                if isPGCMode && !pgcEpisodes.isEmpty {
                    pgcEpisodesSection
                } else {
                    if !video.ugcSeasonSections.isEmpty || video.ugcSeasonEpisodes.count > 1 {
                        unifiedUGCSeasonSection
                    }
                    if video.pages.count > 1 {
                        unifiedPagesSection
                    }
                }
            }
        }
    }

    /// 合作视频自上而下罗列多个 UP 块（带合作职责胶囊）；普通视频展示单 UP 块。
    @ViewBuilder
    private var upSection: some View {
        if !video.staff.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(video.staff) { staff in
                    staffInfoRow(staff)
                }
            }
        } else if let card = memberCard {
            upInfoRow(card: card)
        } else {
            upInfoRow(card: MemberCard(
                mid: video.owner.mid,
                name: video.owner.name,
                face: video.owner.face,
                follower: 0,
                archiveCount: 0
            ))
        }
    }

    /// 统一横向 Season 选集：普通多 P 视频（对齐番剧详情页样式）
    private var unifiedPagesSection: some View {
        let group = CarouselSeasonGroup(
            id: "pages",
            title: "分 P 选集（共 \(Format.count(video.pages.count)) P）",
            items: video.pages.map { page in
                CarouselSeasonGroup.Item(
                    id: "p-\(page.cid)",
                    indexLabel: "P\(page.page)",
                    title: page.part,
                    coverURL: page.firstFrame ?? video.pic,
                    durationSeconds: page.duration > 0 ? page.duration : nil,
                    badge: nil,
                    isCurrent: page.cid == currentCID
                )
            }
        )
        return EpisodeCarouselSection(seasons: [group], initialSeasonID: "pages") { _, item in
            if let page = video.pages.first(where: { "p-\($0.cid)" == item.id }) {
                onSelectPage(page)
            }
        }
    }

    /// 统一横向 Season 选集：UP 主合集（每个 section 作为一个可切换 Season）
    private var unifiedUGCSeasonSection: some View {
        let sections: [CarouselSeasonGroup] = {
            if !video.ugcSeasonSections.isEmpty {
                return video.ugcSeasonSections.map { sec in
                    CarouselSeasonGroup(
                        id: "sec-\(sec.id)",
                        title: sec.title,
                        items: sec.episodes.enumerated().map { idx, ep in
                            CarouselSeasonGroup.Item(
                                id: ep.id,
                                indexLabel: "第 \(idx + 1) 集",
                                title: ep.title,
                                coverURL: ep.cover ?? video.pic,
                                durationSeconds: ep.duration > 0 ? ep.duration : nil,
                                badge: nil,
                                isCurrent: ep.bvid == video.bvid
                            )
                        }
                    )
                }
            }
            return [CarouselSeasonGroup(
                id: "ugc-all",
                title: video.ugcSeasonTitle ?? "视频合集",
                items: video.ugcSeasonEpisodes.enumerated().map { idx, ep in
                    CarouselSeasonGroup.Item(
                        id: ep.id,
                        indexLabel: "第 \(idx + 1) 集",
                        title: ep.title,
                        coverURL: ep.cover ?? video.pic,
                        durationSeconds: ep.duration > 0 ? ep.duration : nil,
                        badge: nil,
                        isCurrent: ep.bvid == video.bvid
                    )
                }
            )]
        }()
        let currentSecID = sections.first(where: { $0.items.contains(where: \.isCurrent) })?.id ?? sections.first?.id
        let episodes = video.ugcSeasonSections.isEmpty
            ? video.ugcSeasonEpisodes : video.ugcSeasonSections.flatMap(\.episodes)
        return VStack(alignment: .leading, spacing: 8) {
            Button("查看合集列表", systemImage: "list.bullet") { showCollection = true }
                .font(.subheadline)
            EpisodeCarouselSection(seasons: sections, initialSeasonID: currentSecID) { _, item in
                if let episode = episodes.first(where: { $0.id == item.id }) {
                    onSelectUGCEpisode?(episode)
                }
            }
        }
        .sheet(isPresented: $showCollection) {
            CollectionEpisodesSheet(video: video) { episode in
                showCollection = false
                onSelectUGCEpisode?(episode)
            }
        }
    }

    /// 统一横向 Season 选集：番剧当前季度全集（与外部番剧详情页一致）
    private var pgcEpisodesSection: some View {
        let group = CarouselSeasonGroup(
            id: "pgc-current",
            title: "本季剧集（共 \(Format.count(pgcEpisodes.count)) 集）",
            items: pgcEpisodes.map { ep in
                CarouselSeasonGroup.Item(
                    id: "ep-\(ep.id)",
                    indexLabel: Int(ep.shortTitle) != nil ? "第\(ep.shortTitle)集" : ep.shortTitle,
                    title: ep.longTitle ?? ep.displayTitle,
                    coverURL: ep.coverURL?.absoluteString ?? video.pic,
                    durationSeconds: ep.durationSeconds,
                    badge: ep.badge,
                    isCurrent: ep.id == currentPGCEpisodeID
                )
            }
        )
        return EpisodeCarouselSection(seasons: [group], initialSeasonID: "pgc-current") { _, item in
            if let ep = pgcEpisodes.first(where: { "ep-\($0.id)" == item.id }) {
                onSelectPGCEpisode?(ep)
            }
        }
    }

    private var titleAndDescription: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if os(iOS)
            AutoSizingSelectableText(
                text: video.title,
                font: UIFont.preferredFont(forTextStyle: .title3).withWeight(.bold),
                textColor: .white,
                lineSpacing: 3,
                detectLinks: false
            )
            #else
            Text(video.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
            #endif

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
                VStack(alignment: .leading, spacing: 8) {
                    let detailHeader: String = {
                        var parts: [String] = []
                        if !video.bvid.isEmpty && !video.bvid.hasPrefix("ep:") {
                            parts.append(video.bvid)
                        }
                        if video.aid > 0 && !video.bvid.hasPrefix("ep:") {
                            parts.append("av\(video.aid)")
                        }
                        return parts.joined(separator: "  ·  ")
                    }()
                    let descExtraction = BiliCommentLinkAnalyzer.extractRichContent(
                        in: video.desc,
                        stripLinksFromText: true
                    )
                    let fullDetailText: String = {
                        let body: String
                        if !descExtraction.cleanedText.isEmpty {
                            body = descExtraction.cleanedText
                        } else if !descExtraction.cards.isEmpty {
                            body = ""
                        } else {
                            body = "暂无简介"
                        }
                        if detailHeader.isEmpty { return body }
                        return body.isEmpty ? detailHeader : "\(detailHeader)\n\n\(body)"
                    }()

                    if !fullDetailText.isEmpty {
                        #if os(iOS)
                        AutoSizingSelectableText(
                            text: fullDetailText,
                            font: .preferredFont(forTextStyle: .subheadline),
                            textColor: UIColor.white.withAlphaComponent(0.82),
                            lineSpacing: 4,
                            detectLinks: false,
                            onTapURL: onTapURL
                        )
                        .accessibilityIdentifier("info.description")
                        #else
                        Text(fullDetailText)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.leading)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("info.description")
                        #endif
                    }

                    if !descExtraction.cards.isEmpty {
                        RichLinkCardsStackView(
                            cards: descExtraction.cards,
                            style: .darkPlayer,
                            onOpenVideo: { bvid, title in
                                onOpenVideo?(bvid, title)
                            },
                            onTapURL: { url in
                                onTapURL?(url)
                            }
                        )
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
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
                }
                publicationDate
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
        publicationDate.fixedSize()
    }

    @ViewBuilder
    private var publicationDate: some View {
        if let date = video.publishedAt {
            Text(Format.videoDate(date))
        }
    }

    private func upInfoRow(card: MemberCard) -> some View {
        HStack(spacing: 12) {
            Button {
                guard card.mid > 0 else { return }
                onOpenAuthor?(MemberSpaceRoute(
                    mid: card.mid,
                    initialName: card.name,
                    initialFace: card.face,
                    fromViewAid: video.aid > 0 ? String(video.aid) : nil
                ))
            } label: {
                HStack(spacing: 12) {
                    AvatarView(assetName: card.face, size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(card.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            OfficialVerifyBadge(kind: card.officialVerify, font: .caption)
                        }
                        Text("\(Format.count(card.follower)) 粉丝 · \(Format.count(card.archiveCount)) 视频")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看 \(card.name) 主页")

            followPillButton(isFollowing: relation.attention, action: onToggleFollow)
                .accessibilityIdentifier("info.follow")
        }
        .padding(12)
        .background {
            if isPadLandscape {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                    )
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            }
        }
    }

    /// 合作视频单成员块：头像 + 用户名 + 认证标记 + 合作职责胶囊 + 粉丝数 + 独立关注按钮。
    private func staffInfoRow(_ staff: VideoStaff) -> some View {
        let isFollowed = staffFollowState[staff.mid] ?? (staff.mid == video.owner.mid ? relation.attention : false)

        return HStack(spacing: 12) {
            AvatarView(assetName: staff.face, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(staff.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(staff.isVIP ? Color.pink : Color.white)
                        .lineLimit(1)
                    OfficialVerifyBadge(kind: staff.officialVerify, font: .caption)
                    if !staff.title.isEmpty {
                        Text(staff.title)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.16), in: .capsule)
                            .fixedSize()
                    }
                }
                if staff.follower > 0 {
                    Text("\(Format.count(staff.follower)) 粉丝")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)

            followPillButton(isFollowing: isFollowed) {
                if let onToggleFollowStaff {
                    onToggleFollowStaff(staff)
                } else if staff.mid == video.owner.mid {
                    onToggleFollow()
                }
            }
        }
        .padding(12)
        .background {
            if isPadLandscape {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.5)
                    )
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            }
        }
    }

    private func followPillButton(isFollowing: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(isFollowing ? "已关注" : "关注")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .glassEffect(
            isFollowing
                ? .regular.interactive()
                : .regular.tint(.accentColor.opacity(0.55)).interactive(),
            in: .capsule
        )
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

#if os(iOS)
private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight],
        ])
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}
#endif

// MARK: - iPhone 横屏独立「剧集」面板（与横屏相关视频一致的横向卡片样式）

struct PlayerEpisodesPanel: View {
    let video: Video
    let currentCID: Int
    var pgcEpisodes: [PGCEpisode] = []
    var currentPGCEpisodeID: Int? = nil
    var onSelectPage: ((VideoPage) -> Void)? = nil
    var onSelectPGCEpisode: ((PGCEpisode) -> Void)? = nil
    var onSelectUGCEpisode: ((UGCSeasonEpisode) -> Void)? = nil

    private struct EpisodeCardItem: Identifiable {
        let id: String
        let indexLabel: String
        let title: String
        let coverURL: String?
        let durationSeconds: Int?
        let badge: String?
        let isCurrent: Bool
        let onSelect: () -> Void
    }

    private var items: [EpisodeCardItem] {
        if !pgcEpisodes.isEmpty {
            return pgcEpisodes.map { ep in
                EpisodeCardItem(
                    id: "pgc-\(ep.id)",
                    indexLabel: Int(ep.shortTitle) != nil ? "第\(ep.shortTitle)集" : ep.shortTitle,
                    title: ep.longTitle ?? ep.displayTitle,
                    coverURL: ep.coverURL?.absoluteString ?? video.pic,
                    durationSeconds: ep.durationSeconds,
                    badge: ep.badge,
                    isCurrent: ep.id == currentPGCEpisodeID,
                    onSelect: { onSelectPGCEpisode?(ep) }
                )
            }
        }
        if video.pages.count > 1 {
            return video.pages.map { page in
                EpisodeCardItem(
                    id: "page-\(page.cid)",
                    indexLabel: "P\(page.page)",
                    title: page.part,
                    coverURL: page.firstFrame ?? video.pic,
                    durationSeconds: page.duration > 0 ? page.duration : nil,
                    badge: nil,
                    isCurrent: page.cid == currentCID,
                    onSelect: { onSelectPage?(page) }
                )
            }
        }
        let ugcEps = video.ugcSeasonSections.isEmpty
            ? video.ugcSeasonEpisodes
            : video.ugcSeasonSections.flatMap(\.episodes)
        return ugcEps.enumerated().map { idx, ep in
            EpisodeCardItem(
                id: "ugc-\(ep.id)",
                indexLabel: "第 \(idx + 1) 集",
                title: ep.title,
                coverURL: ep.cover ?? video.pic,
                durationSeconds: ep.duration > 0 ? ep.duration : nil,
                badge: nil,
                isCurrent: ep.bvid == video.bvid,
                onSelect: { onSelectUGCEpisode?(ep) }
            )
        }
    }

    var body: some View {
        let cardItems = items
        if cardItems.isEmpty {
            ContentUnavailableView("暂无分集", systemImage: "film.stack")
                .environment(\.colorScheme, .dark)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(cardItems) { item in
                            Button(action: item.onSelect) {
                                episodeCard(item)
                                    .padding(8)
                                    .background(
                                        item.isCurrent ? Color.accentColor.opacity(0.22) : Color.white.opacity(0.06),
                                        in: .rect(cornerRadius: 14, style: .continuous)
                                    )
                                    .overlay {
                                        if item.isCurrent {
                                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                                .strokeBorder(Color.accentColor.opacity(0.85), lineWidth: 1.2)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                }
                .onAppear {
                    if let current = cardItems.first(where: \.isCurrent) {
                        proxy.scrollTo(current.id, anchor: .center)
                    }
                }
            }
        }
    }

    private func episodeCard(_ item: EpisodeCardItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topLeading) {
                CoverView(
                    assetName: item.coverURL,
                    duration: item.durationSeconds.map { TimeInterval($0) }
                )
                .frame(width: 196)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))

                HStack(spacing: 4) {
                    Text(item.indexLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(item.isCurrent ? Color.accentColor : Color.black.opacity(0.68), in: .capsule)

                    if let badge = item.badge, !badge.isEmpty {
                        Text(badge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.pink.opacity(0.85), in: .capsule)
                    }
                }
                .padding(6)
            }

            Text(item.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(item.isCurrent ? Color.accentColor : .white)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: 196, alignment: .leading)

            if item.isCurrent {
                Label("正在播放", systemImage: "waveform")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            }
        }
    }
}

// MARK: - 相关视频面板（竖屏原生 List 支持侧滑操作 + 长按操作）

struct PlayerRelatedPanel: View {
    let videos: [Video]
    let isLoadingMore: Bool
    let isEnd: Bool
    let loadFailed: Bool
    let isActive: Bool
    let loadPosition: Int
    let isLandscape: Bool
    let topContentInset: CGFloat
    let onSelect: (Video) -> Void
    let onSaveCover: (Video) -> Void
    let onWatchLater: (Video) -> Void
    let onFavorite: (Video) -> Void
    let onBlock: (Video) -> Void
    let onLoadMore: () -> Void
    var onScrollOffsetChanged: ((CGFloat) -> Void)? = nil

    var body: some View {
        if videos.isEmpty && isEnd && !isLoadingMore {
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
                                onFavorite: { onFavorite(item) },
                                onWatchLater: { onWatchLater(item) },
                                onSaveCover: { onSaveCover(item) },
                                onBlock: { onBlock(item) }
                            )
                        }
                    }
                    if !isEnd || isLoadingMore {
                        paginationFooter
                            .frame(minWidth: 60, minHeight: 120)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        } else {
            List {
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
                            onFavorite: { onFavorite(item) },
                            onWatchLater: { onWatchLater(item) },
                            onSaveCover: { onSaveCover(item) },
                            onBlock: { onBlock(item) }
                        )
                    }
                    // 右滑菜单：保存封面（快速操作）
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button("保存封面", systemImage: "photo.badge.arrow.down") {
                            onSaveCover(item)                        }
                        .tint(.blue)
                    }
                    // 左滑操作：稍后再看（快速操作）、收藏、拉黑 UP 主
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button("稍后再看", systemImage: "clock.badge.plus") {
                            onWatchLater(item)
                        }
                        .tint(.blue)

                        Button("收藏", systemImage: "star") {
                            onFavorite(item)
                        }
                        .tint(.orange)

                        Button("拉黑 UP 主", systemImage: "nosign", role: .destructive) {
                            onBlock(item)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                if !isEnd || isLoadingMore {
                    paginationFooter
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                } else if !videos.isEmpty {
                    Text("没有更多相关视频了")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .accessibilityIdentifier("player.related.list")
            .scrollContentBackground(.hidden)
            .contentMargins(.top, topContentInset, for: .scrollContent)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top
            } action: { _, offset in
                onScrollOffsetChanged?(offset)
            }
        }
    }

    private var paginationFooter: some View {
        Group {
            if loadFailed {
                Button("重试加载相关视频", action: onLoadMore)
            } else if isActive && isLoadingMore {
                ProgressView("加载更多…")
                    .tint(.white)
                    .foregroundStyle(.white.opacity(0.7))
            } else {
                Color.clear.frame(width: 1, height: 24)
                    .accessibilityHidden(true)
            }
        }
        .task(id: isActive) {
            if isActive && !isLoadingMore && !loadFailed { onLoadMore() }
        }
        .id(loadPosition)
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
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.leading)
                .frame(width: 210, alignment: .leading)
            Text(item.owner.name)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.75))
                .lineLimit(1)
                .frame(width: 210, alignment: .leading)
        }
        .padding(10)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title)，\(item.owner.name)")
    }
}

struct RelatedVideoRow: View {
    let video: Video

    var body: some View {
        let item = video
        HStack(alignment: .top, spacing: 12) {
            CoverView(assetName: item.pic, duration: TimeInterval(item.duration))
                .frame(width: 124)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.owner.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                VideoStatsView(playCount: item.stat.view, danmakuCount: item.stat.danmaku)

            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 14))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.title)，\(item.owner.name)")
    }

}

// MARK: - 评论面板（真实互动、拷贝/选择拷贝…、不透明圆角长按预览、视频卡片与普通链接识别）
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
    var isLandscape: Bool = false
    var containerWidth: CGFloat = 360
    let topContentInset: CGFloat
    let onToggleLike: () -> Void
    let onToggleDislike: () -> Void
    let onTapCoin: () -> Void
    let onTapFavorite: () -> Void
    let onChangeSort: (ReplySortMode) -> Void
    let onCopyText: (String, String) -> Void
    var onSelectCopyReply: ((Reply) -> Void)? = nil
    var onTapURL: ((URL) -> Void)? = nil
    var onOpenVideo: ((String, String) -> Void)? = nil
    let onBlockReplyAuthor: (ReplyMember) -> Void
    let onRetry: () -> Void
    let onSelectReply: (Reply) -> Void
    let onTapRootReply: () -> Void
    var onToggleLikeReply: ((Reply) -> Void)? = nil
    var onTapReplyImage: (([URL], Int) -> Void)? = nil
    var onOpenCommentAuthor: ((MemberSpaceRoute) -> Void)? = nil
    let onLoadMore: () -> Void
    var onScrollOffsetChanged: ((CGFloat) -> Void)? = nil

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

                    // 2. 评论数（Medium 标题）与右侧 44pt 液态玻璃排序菜单按钮
                    HStack(alignment: .center) {
                        Text(totalCount > 0 ? "评论 \(Format.count(totalCount))" : "评论")
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.white)
                        Spacer()
                        Menu {
                            ForEach(ReplySortMode.allCases) { mode in
                                Button {
                                    onChangeSort(mode)
                                } label: {
                                    if sortMode == mode {
                                        Label(mode.title, systemImage: "checkmark")
                                    } else {
                                        Text(mode.title)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(sortMode.title)
                                    .font(.subheadline.weight(.medium))
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .buttonStyle(.plain)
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
                        ProgressView("加载评论中...")                            .tint(.white)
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
                            Group {
                                if isLandscape {
                                    replyRow(reply)
                                        .padding(14)
                                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18, style: .continuous))
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 6)
                                } else {
                                    replyRow(reply)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                }
                            }
                            .contentShape(.rect)
                            .onTapGesture {
                                onSelectReply(reply)
                            }
                            .contextMenu {
                                Button("拷贝", systemImage: "doc.on.doc") {
                                    onCopyText(reply.content.message, "已拷贝评论")
                                }
                                Button("选择拷贝…", systemImage: "character.cursor.ibeam") {
                                    onSelectCopyReply?(reply)
                                }
                                if Int(reply.member.mid) != nil {
                                    Divider()
                                    Button("拉黑 \(reply.member.uname)", systemImage: "nosign", role: .destructive) {
                                        onBlockReplyAuthor(reply.member)
                                    }
                                }
                            } preview: {
                                replyRow(reply)
                                    .padding(16)
                                    .frame(width: max(280, min(containerWidth - 24, 520)), alignment: .leading)
                                    .background(Color(white: 0.14), in: .rect(cornerRadius: 16, style: .continuous))
                            }
                            .onAppear {
                                if reply.id == visibleReplies.last?.id && !isEnd { onLoadMore() }
                            }
                            if !isLandscape {
                                Divider().overlay(Color.white.opacity(0.1)).padding(.leading, 64)
                            }
                        }

                        if isLoadingMore {
                            ProgressView("加载更多评论...")
                                .tint(.white)
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(maxWidth: .infinity)
                                .padding()
                        } else if isEnd && !visibleReplies.isEmpty {
                            Text("已显示全部 \(Format.count(max(totalCount, visibleReplies.count))) 条评论")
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
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top
            } action: { _, offset in
                onScrollOffsetChanged?(offset)
            }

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
        return VStack(alignment: .leading, spacing: 8) {
            // 头像 + 用户名/大会员粉色/认证徽章 + IP 属地（放用户名下方）
            HStack(alignment: .top, spacing: 12) {
                Button {
                    if let mid = Int(reply.member.mid), mid > 0 {
                        onOpenCommentAuthor?(MemberSpaceRoute(
                            mid: mid,
                            initialName: reply.member.uname,
                            initialFace: reply.member.avatar
                        ))
                    }
                } label: {
                    AvatarView(assetName: reply.member.avatar, size: 38)
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 5) {
                        Text(reply.member.uname)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(reply.member.isVIP ? Color.pink : Color.white)
                            .lineLimit(1)
                        OfficialVerifyBadge(kind: reply.member.officialVerify, font: .caption)
                        Spacer(minLength: 8)
                        Text(reply.postedAt, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    if let location = reply.location, !location.isEmpty {
                        Text(location)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.48))
                    }
                }
            }

            // 正文（自动解码 HTML 实体 + 隐藏已转卡片的链接本体）、B 站视频卡片、SEO 链接卡片、图片、点赞/回复组件与楼中楼
            VStack(alignment: .leading, spacing: 8) {
                BiliRichContentWithCardsView(
                    text: reply.content.message,
                    emotes: reply.content.emotes,
                    jumpURLs: reply.content.jumpURLs,
                    emoteSize: 19,
                    style: .darkPlayer,
                    onOpenVideo: { bvid, title in
                        onOpenVideo?(bvid, title)
                    },
                    onTapURL: onTapURL
                )
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.92))
                .multilineTextAlignment(.leading)
                if !reply.content.pictures.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(reply.content.pictures.enumerated()), id: \.offset) { idx, url in
                                Button {
                                    onTapReplyImage?(reply.content.pictures, idx)
                                } label: {
                                    BilibiliImage(source: url.absoluteString) {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color.white.opacity(0.08))
                                    }
                                    .frame(width: 92, height: 92)
                                    .clipped()
                                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                                    .contentShape(.rect(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .imageLightboxSource(url)
                            }
                        }
                    }
                }

                // 放大的点赞与回复操作区
                HStack(spacing: 22) {
                    Button {
                        onToggleLikeReply?(reply)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: reply.isLiked ? "heart.fill" : "heart")
                                .font(.subheadline)
                            Text(reply.like > 0 ? Format.count(reply.like) : "赞")
                                .font(.footnote.monospacedDigit())
                        }
                        .foregroundStyle(reply.isLiked ? Color.pink : Color.white.opacity(0.68))
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)

                    Button {
                        onSelectReply(reply)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "bubble.right")
                                .font(.subheadline)
                            Text(reply.subReplyCount > 0 ? "\(Format.count(reply.subReplyCount)) 条回复" : "回复")
                                .font(.footnote)
                        }
                        .foregroundStyle(.white.opacity(0.68))
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }

                // 层叠预览回复（「共 X 条回复」保持中性灰白，不再变蓝色）
                if !visiblePreviews.isEmpty || reply.subReplyCount > 0 {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(visiblePreviews.prefix(2)) { sub in
                            HStack(alignment: .top, spacing: 0) {
                                Text("\(sub.member.uname)：")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(sub.member.isVIP ? Color.pink.opacity(0.9) : Color.white.opacity(0.8))
                                BiliRichTextView(text: sub.content.message, emotes: sub.content.emotes, emoteSize: 15)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.68))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        if reply.subReplyCount > 0 {
                            HStack(spacing: 3) {
                                Text("共 \(Format.count(reply.subReplyCount)) 条回复")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.top, 2)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.07), in: .rect(cornerRadius: 10))
                }
            }
            .padding(.leading, 4)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct CollectionEpisodesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppServices.self) private var services
    let video: Video
    let onSelect: (UGCSeasonEpisode) -> Void

    @State private var favoriteEpisode: UGCSeasonEpisode?
    @State private var status: String?

    var body: some View {
        NavigationStack {
            List {
                if video.ugcSeasonSections.isEmpty {
                    episodeRows(video.ugcSeasonEpisodes)
                } else {
                    ForEach(video.ugcSeasonSections) { section in
                        Section(section.title) { episodeRows(section.episodes) }
                    }
                }
            }
            .navigationTitle(video.ugcSeasonTitle ?? "视频合集")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            .sheet(item: $favoriteEpisode) { episode in
                FavoriteFoldersSheet(key: key(for: episode), services: services) { _ in
                    status = "收藏已更新"
                }
            }
            .alert("合集", isPresented: Binding(
                get: { status != nil },
                set: { if !$0 { status = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(status ?? "")
            }
        }
    }

    private func episodeRows(_ episodes: [UGCSeasonEpisode]) -> some View {
        ForEach(episodes) { episode in
            Button { onSelect(episode) } label: {
                LibraryMediaRow(
                    title: episode.title, subtitle: nil, detail: nil,
                    coverURL: episode.cover.flatMap { URL(string: $0) },
                    duration: episode.duration, isPlayable: true
                )
            }
            .buttonStyle(.plain)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button {
                    Task { await addWatchLater(episode) }
                } label: {
                    Label("稍后再看", systemImage: "clock")
                }
                .tint(.blue)
                Button {
                    favoriteEpisode = episode
                } label: {
                    Label("添加到收藏", systemImage: "star")
                }
                .tint(.orange)
            }
        }
    }

    private func key(for episode: UGCSeasonEpisode) -> VideoKey {
        VideoKey(aid: episode.aid, bvid: episode.bvid)
    }

    private func addWatchLater(_ episode: UGCSeasonEpisode) async {
        do {
            try await services.later.setIncluded(true, video: key(for: episode))
            status = "已加入稍后再看"
        } catch {
            status = AppUIState.errorMessage(for: error, fallback: "添加稍后再看失败")
        }
    }
}
