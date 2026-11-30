//
//  DynamicsView.swift
//  iPili
//
//  动态主页面（参考 X 信息流布局与交互）：
//  - 顶部 Segmented Picker：全部、投稿、番剧、专栏
//  - 右上角 line.3.horizontal.decrease.circle 筛选按钮（展开可拖动 Detent，底部带搜索框，
//    支持搜索并筛选已关注的 UP 主或已订阅的番剧）+ 全局「用户」按钮
//  - X 风格卡片（头像、作者/时间、表情混排正文、图片网格、视频/番剧/专栏卡、引用转发、点赞/评论/转发/分享）。
//

import SwiftUI

enum DynamicsSegment: String, CaseIterable, Identifiable {
    case all = "全部"
    case video = "投稿"
    case pgc = "番剧"
    case article = "专栏"

    var id: String { rawValue }

    var feed: DynamicsFeed {
        switch self {
        case .all: .all
        case .video: .video
        case .pgc: .pgc
        case .article: .article
        }
    }
}

enum DynamicsActiveFilter: Equatable {
    case none
    case creator(mid: Int, name: String)
    case bangumi(seasonID: Int, title: String)

    var label: String? {
        switch self {
        case .none: nil
        case .creator(_, let name): "UP：\(name)"
        case .bangumi(_, let title): "番剧：\(title)"
        }
    }
}

struct DynamicsView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var segment: DynamicsSegment = .all
    @State private var activeFilter: DynamicsActiveFilter = .none
    @State private var posts: [DynamicPost] = []
    @State private var nextCursor: DynamicsCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[DynamicPost]> = .loading
    @State private var loadedKey: String? = nil

    @State private var showFilterSheet = false
    @State private var selectedPostForDetail: DynamicPost?
    @State private var selectedSafariURL: URL?
    @State private var lightboxPayload: ImageLightboxPayload?
    @State private var selectedMember: MemberSpaceRoute?

    private var effectiveFeed: DynamicsFeed {
        switch activeFilter {
        case .none: return segment.feed
        case .creator(let mid, _): return .creator(mid)
        case .bangumi: return .pgc
        }
    }

    private var visiblePosts: [DynamicPost] {
        posts.filter { post in
            if let mid = post.authorID, uiState.blockedMIDs.contains(mid) { return false }
            if let name = post.authorName, services.settings.blocks(name, in: .creators) { return false }
            if case .bangumi(let sid, let title) = activeFilter {
                if let postSID = post.seasonID, postSID == sid { return true }
                let hay = "\(post.authorName ?? "") \(post.mediaTitle ?? "") \(post.text)"
                return hay.localizedCaseInsensitiveContains(title)
            }
            return true
        }
    }

    private var reloadKey: String {
        "\(services.accountGeneration)-\(segment.rawValue)-\(activeFilter.label ?? "all")"
    }

    var body: some View {
        NavigationStack {
            Group {
                if !services.account.state.isAuthenticated {
                    ContentUnavailableView {
                        Label("登录后查看动态", systemImage: "bubble.left.and.bubble.right")
                    } description: {
                        Text("登录 BiliBili 账户即可同步关注 UP 主投稿、追番更新与专栏动态")
                    } actions: {
                        Button("立即登录") {
                            uiState.presentAddAccountLoginSheet()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    VStack(spacing: 0) {
                        // 顶部 Segmented Picker + 当前筛选提示胶囊
                        VStack(spacing: 8) {
                            Picker("动态分类", selection: $segment) {
                                ForEach(DynamicsSegment.allCases) { seg in
                                    Text(seg.rawValue).tag(seg)
                                }
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .onChange(of: segment) { _, _ in
                                if activeFilter != .none {
                                    activeFilter = .none
                                }
                            }

                            if let filterLabel = activeFilter.label {
                                HStack {
                                    HStack(spacing: 6) {
                                        Image(systemName: "line.3.horizontal.decrease.circle.fill")
                                            .font(.caption)
                                        Text(filterLabel)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        Button {
                                            withAnimation(.snappy) { activeFilter = .none }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Color.accentColor, in: .capsule)
                                    Spacer()
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                        .padding(.bottom, 8)
                        .frame(maxWidth: DeviceLayoutMode.isPadOrMac ? 740 : .infinity)
                        .frame(maxWidth: .infinity)

                        Divider()

                        LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
                            if visiblePosts.isEmpty {
                                ContentUnavailableView(
                                    "暂无动态",
                                    systemImage: "sparkles",
                                    description: Text(activeFilter == .none ? "下拉刷新看看最新动态" : "当前筛选条件下暂无动态")
                                )
                            } else {
                                ScrollView {
                                    LazyVStack(spacing: 0) {
                                        ForEach(visiblePosts) { post in
                                            DynamicXPostRow(
                                                post: post,
                                                onTapVideo: { bvid, title in
                                                    playerRouter.open(bvid: bvid, title: title)
                                                },
                                                onTapBangumi: { epID, seasonID, title in
                                                    if let epID, epID > 0 {
                                                        playerRouter.openPGC(seasonID: seasonID, episodeID: epID, title: title)
                                                    } else if let url = post.mediaJumpURL {
                                                        selectedSafariURL = url
                                                    }
                                                },
                                                onTapLink: { url in
                                                    selectedSafariURL = url
                                                },
                                                onTapImages: { urls, index in
                                                    lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: index)
                                                },
                                                onTapAuthor: { route in
                                                    selectedMember = route
                                                },
                                                onTapComment: {
                                                    selectedPostForDetail = post
                                                },
                                                onRepost: {
                                                    Task { await repostDynamic(post) }
                                                },
                                                onToggleLike: {
                                                    Task { await toggleLike(post) }
                                                }
                                            )
                                            .onAppear {
                                                if post.id == visiblePosts.last?.id, nextCursor != nil {
                                                    Task { await loadMore() }
                                                }
                                            }
                                            Divider()
                                        }

                                        if isLoadingMore {
                                            ProgressView("加载更多动态...")
                                                .padding(.vertical, 16)
                                        }
                                    }
                                    .frame(maxWidth: DeviceLayoutMode.isPadOrMac ? 740 : .infinity)
                                    .frame(maxWidth: .infinity)
                                }
                                .refreshable { await loadInitial(showLoading: false) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("动态")
            #if os(iOS)
            .adaptiveRootTitleDisplayMode(compactDefault: .inline)
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .adaptiveTrailing) {
                    Button {
                        uiState.requireLogin(services: services) {
                            showFilterSheet = true
                        }
                    } label: {
                        Image(systemName: activeFilter == .none
                              ? "line.3.horizontal.decrease.circle"
                              : "line.3.horizontal.decrease.circle.fill")
                            .foregroundStyle(activeFilter == .none ? Color.primary : Color.accentColor)
                    }
                    .accessibilityLabel("筛选关注的 UP 或订阅的番")
                    .accessibilityIdentifier("toolbar.dynamicsFilter")
                }
                #if !os(macOS)
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    AccountToolbarButton()
                }
                #endif
            }
            .sheet(isPresented: $showFilterSheet) {
                DynamicsFilterSheet(activeFilter: $activeFilter)
            }
            .sheet(item: $selectedPostForDetail) { post in
                DynamicDetailSheet(post: post)
            }
            .imageLightbox(item: $lightboxPayload)
            .navigationDestination(item: $selectedMember) { route in
                MemberSpaceView(
                    mid: route.mid,
                    initialName: route.initialName,
                    initialFace: route.initialFace
                )
            }
            #if os(iOS)
            .sheet(item: $selectedSafariURL) { url in
                SafariSheetView(url: url)
                    .ignoresSafeArea()
            }
            #endif
            .task(id: reloadKey) {
                guard services.account.state.isAuthenticated else { return }
                if loadedKey == reloadKey, case .loaded = state { return }
                await loadInitial()
            }
        }
    }

    private func loadInitial(showLoading: Bool = true) async {
        guard let dynamics = services.dynamics else {
            state = .failed
            return
        }
        if showLoading && (posts.isEmpty || loadedKey != reloadKey) { state = .loading }
        nextCursor = nil
        do {
            let page = try await dynamics.page(effectiveFeed, after: nil)
            posts = page.items
            nextCursor = page.next
            loadedKey = reloadKey
            state = .loaded(posts)
        } catch {
            if case .loaded = state {
                // 下拉刷新失败保留原内容
            } else {
                state = .failed
            }
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = nextCursor, let dynamics = services.dynamics else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await dynamics.page(effectiveFeed, after: cursor) {
            let existing = Set(posts.map(\.id))
            posts.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(posts)
        }
    }

    private func repostDynamic(_ post: DynamicPost) async {
        guard let dynamics = services.dynamics else { return }
        do {
            try await dynamics.publish(text: "转发动态", reposting: post.id)
            uiState.showToast("已转发到动态")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "转发动态失败"))
        }
    }

    private func toggleLike(_ post: DynamicPost) async {
        guard let dynamics = services.dynamics,
              let idx = posts.firstIndex(where: { $0.id == post.id }) else { return }
        let target = !(posts[idx].isLiked ?? false)
        posts[idx].isLiked = target
        posts[idx].likeCount = max(0, posts[idx].likeCount + (target ? 1 : -1))
        do {
            try await dynamics.setLiked(target, id: post.id)
        } catch {
            // 回滚
            posts[idx].isLiked = !target
            posts[idx].likeCount = max(0, posts[idx].likeCount + (target ? -1 : 1))
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "点赞操作失败"))
        }
    }
}

// MARK: - X 风格单条动态卡片

struct DynamicXPostRow: View {
    let post: DynamicPost
    let onTapVideo: (String, String) -> Void
    let onTapBangumi: (Int?, Int?, String) -> Void
    let onTapLink: (URL) -> Void
    var onTapImages: (([URL], Int) -> Void)? = nil
    var onTapAuthor: ((MemberSpaceRoute) -> Void)? = nil
    let onTapComment: () -> Void
    var onRepost: (() -> Void)? = nil
    let onToggleLike: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let onTapAuthor, let mid = post.authorID, mid > 0 {
                Button {
                    onTapAuthor(MemberSpaceRoute(
                        mid: mid,
                        initialName: post.authorName,
                        initialFace: post.authorFaceURL?.absoluteString
                    ))
                } label: {
                    AvatarView(assetName: post.authorFaceURL?.absoluteString, size: 42)
                }
                .buttonStyle(.plain)
            } else {
                AvatarView(assetName: post.authorFaceURL?.absoluteString, size: 42)
            }

            VStack(alignment: .leading, spacing: 8) {
                // 作者名 + 认证徽章 + 动态动作 + 时间
                HStack(alignment: .center, spacing: 5) {
                    if let onTapAuthor, let mid = post.authorID, mid > 0 {
                        Button {
                            onTapAuthor(MemberSpaceRoute(
                                mid: mid,
                                initialName: post.authorName,
                                initialFace: post.authorFaceURL?.absoluteString
                            ))
                        } label: {
                            Text(post.authorName ?? "UP 主")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(post.authorIsVIP ? Color.pink : Color.primary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(post.authorName ?? "UP 主")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(post.authorIsVIP ? Color.pink : Color.primary)
                            .lineLimit(1)
                    }

                    OfficialVerifyBadge(kind: post.authorVerify, font: .caption)

                    if let action = post.pubAction, !action.isEmpty {
                        Text(action)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    if let date = post.publishedAt {
                        Text(date, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let pubText = post.pubTimeText, !pubText.isEmpty {
                        Text(pubText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                // 话题胶囊
                if let topic = post.topicName, !topic.isEmpty {
                    Text("#\(topic)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }

                // 正文（支持 B 站表情、HTML 实体解码、B 站视频卡片与 SEO 网页链接卡片）
                if !post.text.isEmpty {
                    BiliRichContentWithCardsView(
                        text: post.text,
                        emotes: post.emotes,
                        emoteSize: 19,
                        style: .adaptive
                    )
                    .font(.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                }

                // 媒体内容区
                mediaAttachment(for: post)

                // 引用转发卡片（X Quote Style）
                if let orig = post.originPost?.value {
                    quoteCard(orig)
                }

                // 放大版三联操作栏（评论、单转发菜单含转发到动态+系统分享、点赞）
                HStack(spacing: 0) {
                    Button(action: onTapComment) {
                        Label(post.commentCount > 0 ? Format.count(post.commentCount) : "评论",
                              systemImage: "bubble.left")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Menu {
                        if let onRepost {
                            Button {
                                onRepost()
                            } label: {
                                Label("转发到动态", systemImage: "arrow.2.squarepath")
                            }
                        }
                        if let shareURL = URL(string: "https://t.bilibili.com/\(post.id)") {
                            ShareLink(item: shareURL) {
                                Label("系统分享", systemImage: "square.and.arrow.up")
                            }
                        }
                    } label: {
                        Label(post.forwardCount > 0 ? Format.count(post.forwardCount) : "转发",
                              systemImage: "arrow.2.squarepath")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button(action: onToggleLike) {
                        Label(post.likeCount > 0 ? Format.count(post.likeCount) : "赞",
                              systemImage: (post.isLiked == true) ? "heart.fill" : "heart")
                            .font(.subheadline)
                            .foregroundStyle((post.isLiked == true) ? Color.pink : Color.secondary)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .onTapGesture {
            onTapComment()
        }
    }

    @ViewBuilder
    private func mediaAttachment(for item: DynamicPost) -> some View {
        if let bvid = item.videoID, !bvid.isEmpty {
            Button {
                onTapVideo(bvid, item.mediaTitle ?? bvid)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomTrailing) {
                        CoverView(assetName: item.mediaCoverURL?.absoluteString)
                            .frame(maxWidth: .infinity)
                        HStack(spacing: 6) {
                            if let count = item.mediaPlayCount {
                                Text("\(Format.count(count))观看")
                            } else if let play = item.mediaPlayText, !play.isEmpty {
                                Text("\(play)观看")
                            }
                            if let dur = item.mediaDurationText, !dur.isEmpty {
                                Text(dur)
                            }
                        }
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.65), in: .rect(cornerRadius: 6))
                        .padding(8)
                    }

                    if let title = item.mediaTitle, !title.isEmpty {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .padding(10)
                    }
                }
                .background(Color.platformGroupedBackground, in: .rect(cornerRadius: 14, style: .continuous))
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.platformSeparator.opacity(0.35), lineWidth: 0.5)
                }
            }
            .buttonStyle(.plain)
        } else if item.episodeID != nil || item.seasonID != nil {
            Button {
                onTapBangumi(item.episodeID, item.seasonID, item.mediaTitle ?? "番剧更新")
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    CoverView(assetName: item.mediaCoverURL?.absoluteString)
                        .frame(maxWidth: .infinity)
                    if let title = item.mediaTitle, !title.isEmpty {
                        HStack {
                            Text(title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Spacer()
                            Image(systemName: "play.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                        }
                        .padding(10)
                    }
                }
                .background(Color.platformGroupedBackground, in: .rect(cornerRadius: 14, style: .continuous))
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.platformSeparator.opacity(0.35), lineWidth: 0.5)
                }
            }
            .buttonStyle(.plain)
        } else if !item.images.isEmpty {
            imageGrid(item.images)
        } else if let title = item.mediaTitle, !title.isEmpty {
            Button {
                if let url = item.mediaJumpURL { onTapLink(url) }
            } label: {
                HStack(spacing: 10) {
                    if let cover = item.mediaCoverURL {
                        CoverView(assetName: cover.absoluteString)
                            .frame(width: 96)
                            .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text("专栏 / 图文")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.platformGroupedBackground, in: .rect(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private func imageGrid(_ urls: [URL]) -> some View {
        let cols = urls.count == 1 ? 1 : (urls.count == 2 || urls.count == 4 ? 2 : 3)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: cols)
        let cellHeight: CGFloat = cols == 1 ? 210 : (cols == 2 ? 136 : 98)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Array(urls.prefix(9).enumerated()), id: \.element.absoluteString) { idx, url in
                Button {
                    onTapImages?(urls, idx)
                } label: {
                    // 使用 Color.clear 约束严格容器宽度 + overlay 裁切，彻底避免图片超出屏幕右侧
                    Color.platformTertiaryFill
                        .frame(maxWidth: .infinity)
                        .frame(height: cellHeight)
                        .overlay {
                            BilibiliImage(source: url.absoluteString) {
                                Color.platformTertiaryFill
                            }
                            .scaledToFill()
                        }
                        .clipped()
                        .clipShape(.rect(cornerRadius: 10, style: .continuous))
                        .contentShape(.rect(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .contentShape(.rect(cornerRadius: 10, style: .continuous))
                .imageLightboxSource(url)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func quoteCard(_ orig: DynamicPost) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                AvatarView(assetName: orig.authorFaceURL?.absoluteString, size: 20)
                Text(orig.authorName ?? "原动态作者")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                if let action = orig.pubAction, !action.isEmpty {
                    Text(action)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if !orig.text.isEmpty {
                BiliRichContentWithCardsView(
                    text: orig.text,
                    emotes: orig.emotes,
                    emoteSize: 16,
                    style: .adaptive,
                    lineLimit: 4
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            mediaAttachment(for: orig)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.platformGroupedBackground.opacity(0.65), in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.platformSeparator.opacity(0.45), lineWidth: 0.75)
        }
    }
}

// MARK: - 右上角筛选可展开 Detent（底部搜索框，搜索已关注的 UP 或已订阅的番）

private struct DynamicsFilterSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    @Binding var activeFilter: DynamicsActiveFilter

    @State private var searchText = ""
    @State private var ups: [FollowedUpItem] = []
    @State private var bangumis: [PGCSeasonSummary] = []
    @State private var isLoading = true

    private var filteredUps: [FollowedUpItem] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return ups }
        return ups.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    private var filteredBangumis: [PGCSeasonSummary] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return bangumis }
        return bangumis.filter { $0.title.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if activeFilter != .none {
                    Section {
                        Button {
                            activeFilter = .none
                            dismiss()
                        } label: {
                            Label("显示全部动态", systemImage: "arrow.uturn.backward.circle")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }

                if isLoading && ups.isEmpty && bangumis.isEmpty {
                    HStack {
                        Spacer()
                        ProgressView("加载关注的 UP 与订阅番剧...")
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                } else {
                    if !filteredUps.isEmpty {
                        Section("已关注的 UP 主") {
                            ForEach(filteredUps) { up in
                                Button {
                                    activeFilter = .creator(mid: up.mid, name: up.name)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        AvatarView(assetName: up.avatarURL?.absoluteString, size: 38)
                                        Text(up.name)
                                            .font(.body)
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if up.hasUpdate {
                                            Circle()
                                                .fill(Color.accentColor)
                                                .frame(width: 8, height: 8)
                                        }
                                        if case .creator(let mid, _) = activeFilter, mid == up.mid {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if !filteredBangumis.isEmpty {
                        Section("已订阅的番剧与影视") {
                            ForEach(filteredBangumis) { item in
                                Button {
                                    activeFilter = .bangumi(seasonID: item.id, title: item.title)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        BilibiliImage(source: item.cover?.absoluteString) {
                                            RoundedRectangle(cornerRadius: 6).fill(Color.platformTertiaryFill)
                                        }
                                        .frame(width: 34, height: 46)
                                        .clipShape(.rect(cornerRadius: 6, style: .continuous))

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.body)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if let sub = item.subtitle, !sub.isEmpty {
                                                Text(sub)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        if case .bangumi(let sid, _) = activeFilter, sid == item.id {
                                            Image(systemName: "checkmark")
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if filteredUps.isEmpty && filteredBangumis.isEmpty {
                        ContentUnavailableView.search(text: searchText)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .platformInsetGroupedListStyle()
            .navigationTitle("筛选动态")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索已关注的 UP 或已订阅的番")
            .scrollDismissesKeyboard(.immediately)
            #else
            .searchable(text: $searchText, prompt: "搜索已关注的 UP 或已订阅的番")
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                #if os(iOS)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
                #endif
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await loadOptions() }
    }

    private func loadOptions() async {
        isLoading = true
        defer { isLoading = false }

        async let portalTask: [FollowedUpItem] = (try? await services.dynamics?.followedUps()) ?? []
        async let followTask: [ContactUser] = (try? await services.inbox.followings(page: 1).items) ?? []
        async let animeTask: [PGCSeasonSummary] = (try? await services.pgc?.following(type: 1, status: nil, page: 1).items) ?? []
        async let cinemaTask: [PGCSeasonSummary] = (try? await services.pgc?.following(type: 2, status: nil, page: 1).items) ?? []

        let (portalUps, followings, animes, cinemas) = await (portalTask, followTask, animeTask, cinemaTask)
        var mergedUps = portalUps
        var seenMIDs = Set(portalUps.map(\.mid))
        for contact in followings where seenMIDs.insert(contact.mid).inserted {
            mergedUps.append(FollowedUpItem(mid: contact.mid, name: contact.name, avatarURL: contact.avatarURL, hasUpdate: false))
        }
        ups = mergedUps

        var seenSeasons = Set<Int>()
        bangumis = (animes + cinemas).filter { seenSeasons.insert($0.id).inserted }
    }
}

// MARK: - 动态详情弹窗（加载完整正文与全部多图，复用视频评论嵌套回复与图片灯箱）

private struct DynamicDetailSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.dismiss) private var dismiss

    let post: DynamicPost

    @State private var fullPost: DynamicPost?
    @State private var replies: [Reply] = []
    @State private var nextPage: Int? = 1
    @State private var isLoading = false
    @State private var selectedRootReply: Reply?
    @State private var showRootReplySheet = false
    @State private var lightboxPayload: ImageLightboxPayload?
    @State private var selectedMember: MemberSpaceRoute?

    private var displayedPost: DynamicPost { fullPost ?? post }
    private var commentOID: Int? { displayedPost.commentID.flatMap(Int.init) }
    private var commentType: Int { displayedPost.commentType ?? 17 }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        DynamicXPostRow(
                            post: displayedPost,
                            onTapVideo: { bvid, title in
                                dismiss()
                                playerRouter.open(bvid: bvid, title: title)
                            },
                            onTapBangumi: { epID, seasonID, title in
                                if let epID, epID > 0 {
                                    dismiss()
                                    playerRouter.openPGC(seasonID: seasonID, episodeID: epID, title: title)
                                }
                            },
                            onTapLink: { _ in },
                            onTapImages: { urls, idx in
                                lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: idx)
                            },
                            onTapAuthor: { route in
                                selectedMember = route
                            },
                            onTapComment: {},
                            onToggleLike: {}
                        )

                        Divider()

                        Text("评论")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                        if isLoading && replies.isEmpty {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                        } else if replies.isEmpty {
                            Text("暂无评论")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                        } else {
                            ForEach(replies) { reply in
                                Button {
                                    selectedRootReply = reply
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(alignment: .top, spacing: 10) {
                                            AvatarView(assetName: reply.member.avatar, size: 34)
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 5) {
                                                    Text(reply.member.uname)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(reply.member.isVIP ? Color.pink : Color.primary)
                                                    OfficialVerifyBadge(kind: reply.member.officialVerify, font: .caption2)
                                                    Spacer()
                                                    Text(reply.postedAt, format: .relative(presentation: .named))
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                                if let loc = reply.location, !loc.isEmpty {
                                                    Text(loc)
                                                        .font(.caption2)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                        }
                                        ReplyRichContentView(content: reply.content, emoteSize: 18) { video in
                                            dismiss()
                                            playerRouter.open(video)
                                        }
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .multilineTextAlignment(.leading)

                                        if !reply.content.pictures.isEmpty {
                                            ScrollView(.horizontal, showsIndicators: false) {
                                                HStack(spacing: 8) {
                                                    ForEach(Array(reply.content.pictures.enumerated()), id: \.offset) { idx, url in
                                                        Button {
                                                            lightboxPayload = ImageLightboxPayload(urls: reply.content.pictures, initialIndex: idx)
                                                        } label: {
                                                            BilibiliImage(source: url.absoluteString) {
                                                                Color.platformTertiaryFill
                                                            }
                                                            .frame(width: 84, height: 84)
                                                            .clipped()
                                                            .clipShape(.rect(cornerRadius: 8, style: .continuous))
                                                            .contentShape(.rect(cornerRadius: 8, style: .continuous))
                                                        }
                                                        .buttonStyle(.plain)
                                                        .contentShape(.rect(cornerRadius: 8, style: .continuous))
                                                        .imageLightboxSource(url)
                                                    }
                                                }
                                            }
                                        }

                                        HStack(spacing: 18) {
                                            Button {
                                                Task { await toggleLikeDynamicReply(reply) }
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Image(systemName: reply.isLiked ? "heart.fill" : "heart")
                                                        .font(.caption)
                                                    Text(reply.like > 0 ? Format.count(reply.like) : "赞")
                                                        .font(.caption.monospacedDigit())
                                                }
                                                .foregroundStyle(reply.isLiked ? Color.pink : Color.secondary)
                                                .padding(.vertical, 2)
                                            }
                                            .buttonStyle(.plain)

                                            if reply.subReplyCount > 0 {
                                                Text("共 \(Format.count(reply.subReplyCount)) 条回复 ›")
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                Divider().padding(.leading, 56)
                            }
                        }
                    }
                    .padding(.bottom, 76)
                }

                #if !os(macOS)
                if commentOID != nil {
                    Button {
                        showRootReplySheet = true
                    } label: {
                        Image(systemName: "arrowshape.turn.up.left.2.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 50, height: 50)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .padding(.trailing, 18)
                    .padding(.bottom, 18)
                }
                #endif
            }
            .navigationTitle("动态详情")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            #if !os(macOS)
            .sheet(item: $selectedRootReply) { root in
                if let oid = commentOID {
                    ReplyDetailSheet(
                        aid: oid,
                        commentType: commentType,
                        rootReply: root,
                        onReplyPublished: { _ in
                            if let idx = replies.firstIndex(where: { $0.rpid == root.rpid }) {
                                replies[idx].subReplyCount += 1
                            }
                        }
                    )
                }
            }
            .sheet(isPresented: $showRootReplySheet) {
                if let oid = commentOID {
                    RootReplyComposerSheet(
                        aid: oid,
                        commentType: commentType,
                        videoTitle: displayedPost.authorName ?? "动态",
                        currentVideoContext: nil,
                        services: services,
                        onPublished: { newReply in
                            replies.insert(newReply, at: 0)
                            uiState.showToast("评论已发布")
                        },
                        onError: { msg in uiState.showToast(msg) }
                    )
                }
            }
            #endif
            .imageLightbox(item: $lightboxPayload)
            .navigationDestination(item: $selectedMember) { route in
                MemberSpaceView(
                    mid: route.mid,
                    initialName: route.initialName,
                    initialFace: route.initialFace
                )
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            await loadDetailAndReplies()
        }
    }

    private func toggleLikeDynamicReply(_ reply: Reply) async {
        guard let oid = commentOID,
              let idx = replies.firstIndex(where: { $0.rpid == reply.rpid }) else { return }
        guard services.account.state.isAuthenticated else {
            uiState.presentAddAccountLoginSheet()
            return
        }
        let target = !replies[idx].isLiked
        replies[idx].isLiked = target
        replies[idx].like = max(0, replies[idx].like + (target ? 1 : -1))
        do {
            try await ReplyPublisher.setReplyLiked(
                using: services,
                oid: oid,
                type: commentType,
                rpid: reply.rpid,
                liked: target
            )
        } catch {
            replies[idx].isLiked = !target
            replies[idx].like = max(0, replies[idx].like + (target ? -1 : 1))
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "点赞失败"))
        }
    }

    private func loadDetailAndReplies() async {
        guard let dynamics = services.dynamics else { return }
        isLoading = true
        defer { isLoading = false }
        async let detailTask = try? await dynamics.detail(id: post.id)
        async let repliesTask = try? await dynamics.replies(for: post, sort: .hot, page: 1)
        if let loaded = await detailTask {
            fullPost = loaded
        }
        if let page = await repliesTask {
            replies = page.items
            nextPage = page.next
        }
    }
}

/// 个人动态页（供账户中心「动态」胶囊直接跳转）。
struct CreatorDynamicsView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter: PlayerRouter?

    let mid: Int
    let title: String

    @State private var lightboxPayload: ImageLightboxPayload?
    @State private var posts: [DynamicPost] = []
    @State private var nextCursor: DynamicsCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[DynamicPost]> = .loading
    @State private var selectedPostForDetail: DynamicPost?
    @State private var selectedSafariURL: URL?

    var body: some View {
        LoadableContent(state: state, retry: { Task { await load() } }) { _ in
            if posts.isEmpty {
                ContentUnavailableView("暂无动态", systemImage: "bubble.left.and.bubble.right")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(posts) { post in
                            DynamicXPostRow(
                                post: post,
                                onTapVideo: { bvid, title in
                                    openFromAccountSheet {
                                        playerRouter?.open(bvid: bvid, title: title)
                                    }
                                },
                                onTapBangumi: { epID, seasonID, title in
                                    if let epID, epID > 0 {
                                        openFromAccountSheet {
                                            playerRouter?.openPGC(seasonID: seasonID, episodeID: epID, title: title)
                                        }
                                    } else if let url = post.mediaJumpURL {
                                        selectedSafariURL = url
                                    }
                                },
                                onTapLink: { url in
                                    selectedSafariURL = url
                                },
                                onTapImages: { urls, index in
                                    lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: index)
                                },
                                onTapComment: {
                                    selectedPostForDetail = post
                                },
                                onToggleLike: {
                                    Task { await toggleLike(post) }
                                }                            )
                            .onAppear {
                                if post.id == posts.last?.id, nextCursor != nil {
                                    Task { await loadMore() }
                                }
                            }
                            Divider()
                        }

                        if isLoadingMore {
                            ProgressView("加载更多动态...")
                                .padding(.vertical, 16)
                        }
                    }
                }
                .refreshable {
                    await Task { await load(showLoading: false) }.value
                }
            }
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedSafariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
        #endif
        .sheet(item: $selectedPostForDetail) { post in
            DynamicDetailSheet(post: post)
        }
        #if os(iOS)
        .fullScreenCover(item: $lightboxPayload) { payload in
            ImageLightboxView(payload: payload)
        }
        #else
        .imageLightbox(item: $lightboxPayload)
        #endif
        .task(id: mid) { await load() }    }

    private func openFromAccountSheet(_ action: @escaping () -> Void) {
        if uiState.isAccountSheetPresented {
            uiState.isAccountSheetPresented = false
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                action()
            }
        } else {
            action()
        }
    }

    private func load(showLoading: Bool = true) async {
        guard let dynamics = services.dynamics, mid > 0 else { state = .failed; return }
        if showLoading || posts.isEmpty { state = .loading }
        nextCursor = nil
        do {
            // 优先走个人空间动态接口（参照 PiliPlus Api.memberDynamic /x/polymer/web-dynamic/v1/feed/space），失败回退关注流筛选
            let page: CursorPage<DynamicPost, DynamicsCursor>
            do {
                page = try await dynamics.page(.space(mid), after: nil)
            } catch {
                if isCancellationError(error) { return }
                page = try await dynamics.page(.creator(mid), after: nil)
            }
            posts = page.items
            nextCursor = page.next
            state = .loaded(posts)
        } catch {
            if isCancellationError(error) { return }
            if posts.isEmpty {
                state = .failed
            }
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = nextCursor, let dynamics = services.dynamics else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await dynamics.page(.space(mid), after: cursor) {
            let existing = Set(posts.map(\.id))
            posts.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(posts)
        }
    }

    private func toggleLike(_ post: DynamicPost) async {
        guard let dynamics = services.dynamics,
              let idx = posts.firstIndex(where: { $0.id == post.id }) else { return }
        let target = !(posts[idx].isLiked ?? false)
        posts[idx].isLiked = target
        posts[idx].likeCount = max(0, posts[idx].likeCount + (target ? 1 : -1))
        do {
            try await dynamics.setLiked(target, id: post.id)
        } catch {
            posts[idx].isLiked = !target
            posts[idx].likeCount = max(0, posts[idx].likeCount + (target ? -1 : 1))
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "点赞操作失败"))
        }
    }
}
