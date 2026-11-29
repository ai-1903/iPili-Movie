//
//  VideoCommentsWindowView.swift
//  iPili
//
//  独立评论窗口：
//  - iPadOS 横屏下由主播放器点击「评论」唤出，系统优先分配侧边分屏窗口，与视频同屏展示；
//  - 复用 PlayerCommentsPanel、ReplyDetailSheet、RootReplyComposerSheet、CoinActionSheet、FavoriteFoldersSheet；
//  - macOS 预留按 videoID 独立开窗入口，不启用 iPadOS 的原地跟随/自动关闭逻辑。
//

import SwiftUI

struct VideoCommentsWindowView: View {
    let windowValue: String?

    var body: some View {
        #if os(iOS)
        IPadCommentsWindowContent(windowValue: windowValue)
        #else
        MacCommentsWindowPlaceholder(videoID: windowValue)
        #endif
    }
}

#if os(iOS)
private struct IPadCommentsWindowContent: View {
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(AppUIState.self) private var uiState: AppUIState?
    @Environment(CommentWindowCoordinator.self) private var coordinator: CommentWindowCoordinator?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    let windowValue: String?

    @State private var video: Video?
    @State private var currentPage: Int?
    @State private var relation = VideoRelation()
    @State private var isLoadingVideo = false
    @State private var videoLoadError = false

    @State private var replies: [Reply] = []
    @State private var replySort: ReplySortMode = .hot
    @State private var replyCursor = 0
    @State private var replyNextOffset: String?
    @State private var replyIsEnd = false
    @State private var replyTotalCount = 0
    @State private var isLoadingReplies = false
    @State private var replyLoadError = false

    @State private var selectedRootReply: Reply?
    @State private var showRootReplySheet = false
    @State private var showCoinSheet = false
    @State private var showFavoriteSheet = false
    @State private var showLoginSheet = false
    @State private var lightboxPayload: ImageLightboxPayload?
    @State private var presentedMemberSpace: MemberSpaceRoute?
    @State private var selectableCopyPayload: SelectableCopyPayload?
    @State private var safariURL: URL?
    @State private var toastMessage: String?

    private var isFollowingActivePlayer: Bool {
        windowValue == nil || windowValue == VideoCommentsWindow.sharedIPadSceneValue
    }

    private var targetBVID: String {
        if isFollowingActivePlayer {
            return coordinator?.activeContext?.video.bvid ?? ""
        }
        return windowValue ?? ""
    }

    private var currentPlaybackTime: Double {
        if isFollowingActivePlayer {
            return coordinator?.currentPlaybackTime ?? 0
        }
        return 0
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack(alignment: .top) {
                    Color(.systemBackground).ignoresSafeArea()

                    if let video {
                        PlayerCommentsPanel(
                            video: video,
                            currentPage: currentPage,
                            currentTime: currentPlaybackTime,
                            relation: relation,
                            replies: services?.settings.visibleReplies(replies) ?? replies,
                            blockedMIDs: uiState?.blockedMIDs ?? [],
                            totalCount: replyTotalCount,
                            sortMode: replySort,
                            isLoadingMore: isLoadingReplies,
                            isEnd: replyIsEnd,
                            loadError: replyLoadError,
                            isLandscape: false,
                            containerWidth: geo.size.width,
                            topContentInset: 0,
                            onToggleLike: { Task { await toggleLike() } },
                            onToggleDislike: { Task { await toggleDislike() } },
                            onTapCoin: { openCoinSheet() },
                            onTapFavorite: { openFavoriteSheet() },
                            onChangeSort: { newSort in
                                guard newSort != replySort else { return }
                                replySort = newSort
                                Task { await reloadReplies() }
                            },
                            onCopyText: { text, message in
                                VideoShareHelper.copyToPasteboard(text)
                                showToast(message)
                            },
                            onSelectCopyReply: { reply in
                                selectableCopyPayload = SelectableCopyPayload(title: "选择拷贝", text: reply.content.message)
                            },
                            onTapURL: { url in
                                safariURL = url
                            },
                            onOpenVideo: { bvid, title in
                                coordinator?.requestOpenVideo(bvid: bvid, title: title)
                            },
                            onBlockReplyAuthor: { member in
                                guard let mid = Int(member.mid), mid > 0 else { return }
                                Task { await blockUser(mid: mid, name: member.uname) }
                            },
                            onRetry: {
                                Task { await reloadReplies() }
                            },
                            onSelectReply: { reply in
                                selectedRootReply = reply
                            },
                            onTapRootReply: {
                                guard requireSignedIn() != nil else { return }
                                showRootReplySheet = true
                            },
                            onToggleLikeReply: { targetReply in
                                Task { await toggleLikeComment(targetReply) }
                            },
                            onTapReplyImage: { urls, index in
                                lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: index)
                            },
                            onOpenCommentAuthor: { route in
                                presentedMemberSpace = route
                            },
                            onLoadMore: {
                                Task { await loadMoreReplies() }
                            }
                        )
                    } else if isLoadingVideo {
                        ProgressView("加载评论中...")
                            .tint(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if videoLoadError {
                        ContentUnavailableView {
                            Label("加载评论失败", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text("请检查网络后重试")
                        } actions: {
                            Button("重试") {
                                Task { await loadForCurrentTarget() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        ContentUnavailableView(
                            "暂无活跃视频",
                            systemImage: "text.bubble",
                            description: Text("在播放页面点击「评论」即可在此同步查看")
                        )
                    }

                    if let toastMessage {
                        Text(toastMessage)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: .capsule)
                            .padding(.top, 12)
                            .transition(.move(edge: .top).combined(with: .opacity))
                            .allowsHitTesting(false)
                    }
                }
            }
            .navigationTitle("评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            if isFollowingActivePlayer {
                if (coordinator?.activeMainWindowCount ?? 0) == 0 {
                    // 若系统在无主窗口时单独恢复了评论窗口，立即拉起主窗口并销毁孤立评论窗口
                    openWindow(id: "main-window")
                    dismiss()
                    return
                }
                coordinator?.isFollowWindowOpen = true
            }
        }
        .onDisappear {
            if isFollowingActivePlayer {
                coordinator?.isFollowWindowOpen = false
            }
        }
        .onChange(of: coordinator?.activeMainWindowCount) { _, count in
            if isFollowingActivePlayer, (count ?? 0) == 0 {
                dismiss()
            }
        }
        .task(id: targetBVID) {
            await loadForCurrentTarget()
        }
        .onChange(of: coordinator?.activeContext) { _, newContext in
            guard isFollowingActivePlayer, let newContext else { return }
            if video?.bvid == newContext.video.bvid {
                video = newContext.video
                currentPage = newContext.currentPage
                relation = newContext.relation
            }
        }
        .onChange(of: services?.accountGeneration) { _, _ in
            Task { await refreshVideoRelation() }
        }
        .sheet(item: $selectedRootReply) { root in
            if let video {
                ReplyDetailSheet(
                    aid: video.aid,
                    rootReply: root,
                    currentVideoContext: (video.bvid, video.title, currentPlaybackTime),
                    onRequireLogin: { showLoginSheet = true },
                    onReplyPublished: { _ in
                        if let idx = replies.firstIndex(where: { $0.rpid == root.rpid }) {
                            replies[idx].subReplyCount += 1
                        }
                    },
                    onOpenVideo: { bvid, title in
                        selectedRootReply = nil
                        coordinator?.requestOpenVideo(bvid: bvid, title: title)
                    }
                )
            }
        }
        .sheet(isPresented: $showRootReplySheet) {
            if let video, let services {
                RootReplyComposerSheet(
                    aid: video.aid,
                    videoTitle: video.title,
                    currentVideoContext: (video.bvid, video.title, currentPlaybackTime),
                    services: services,
                    onPublished: { newReply in
                        replies.insert(newReply, at: 0)
                        replyTotalCount += 1
                        showToast("评论已发布")
                    },
                    onError: { msg in
                        showToast(msg)
                    }
                )
            }
        }
        .sheet(isPresented: $showCoinSheet) {
            if let video {
                CoinActionSheet(video: video, existingCoins: relation.coin) { amount, alsoLike in
                    await performAddCoins(amount: amount, alsoLike: alsoLike, for: video)
                }
            }
        }
        .sheet(isPresented: $showFavoriteSheet) {
            if let video, let services {
                FavoriteFoldersSheet(key: VideoKey(video), services: services) { updated in
                    applyRelation(updated)
                    showToast("收藏已更新")
                }
            }
        }
        .sheet(isPresented: $showLoginSheet) {
            LoginSheetView()
        }
        .imageLightbox(item: $lightboxPayload)
        .sheet(item: $presentedMemberSpace) { route in
            NavigationStack {
                MemberSpaceView(
                    mid: route.mid,
                    initialName: route.initialName,
                    initialFace: route.initialFace,
                    fromViewAid: route.fromViewAid,
                    showCloseButton: true,
                    onOpenVideoFromSheet: { bvid, title in
                        presentedMemberSpace = nil
                        coordinator?.requestOpenVideo(bvid: bvid, title: title)
                    }
                )
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $selectableCopyPayload) { payload in
            SelectableTextCopySheet(payload: payload)
        }
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
    }

    // MARK: - 数据加载（iPadOS 原地跟随主播放器刷新；支持按 bvid 独立加载兜底）

    private func loadForCurrentTarget() async {
        selectedRootReply = nil
        showRootReplySheet = false
        showCoinSheet = false
        showFavoriteSheet = false
        replies = []
        replyCursor = 0
        replyNextOffset = nil
        replyIsEnd = false
        replyTotalCount = 0
        replyLoadError = false
        videoLoadError = false
        replySort = services?.settings.preferences.defaultReplySort ?? .hot

        let bvid = targetBVID
        guard !bvid.isEmpty else {
            video = nil
            currentPage = nil
            relation = VideoRelation()
            isLoadingVideo = false
            isLoadingReplies = false
            return
        }

        if isFollowingActivePlayer, let ctx = coordinator?.activeContext, ctx.video.bvid == bvid {
            video = ctx.video
            currentPage = ctx.currentPage
            relation = ctx.relation
            isLoadingVideo = false
            await reloadReplies()
            return
        }

        // 兜底：独立按 bvid 拉取详情、互动状态与评论
        isLoadingVideo = true
        defer { isLoadingVideo = false }
        do {
            async let detailTask = repository.videoDetail(bvid: bvid)
            async let relationTask = repository.videoRelation(bvid: bvid)
            let loadedVideo = try await detailTask
            guard !Task.isCancelled, targetBVID == bvid else { return }
            video = loadedVideo
            currentPage = loadedVideo.pages.count > 1 ? loadedVideo.pages.first?.page : nil
            relation = (try? await relationTask) ?? VideoRelation()
            await reloadReplies()
        } catch {
            guard !Task.isCancelled, targetBVID == bvid else { return }
            video = nil
            videoLoadError = true
        }
    }

    private func reloadReplies() async {
        guard let video else { return }
        let bvid = video.bvid
        isLoadingReplies = true
        replyLoadError = false
        defer { isLoadingReplies = false }
        replies = []
        replyCursor = 0
        replyNextOffset = nil
        replyIsEnd = false
        do {
            let page = try await repository.replies(
                aid: video.aid,
                bvid: bvid,
                sort: replySort,
                cursor: 0,
                nextOffset: nil
            )
            guard !Task.isCancelled, self.video?.bvid == bvid else { return }
            replies = page.items
            replyCursor = page.next
            replyNextOffset = page.nextOffset
            replyIsEnd = page.isEnd
            if let total = page.allCount {
                replyTotalCount = total
            } else {
                replyTotalCount = page.items.count
            }
        } catch {
            guard !Task.isCancelled, self.video?.bvid == bvid else { return }
            replyLoadError = true
        }
    }

    private func loadMoreReplies() async {
        guard !isLoadingReplies, !replyIsEnd, let video else { return }
        let bvid = video.bvid
        isLoadingReplies = true
        defer { isLoadingReplies = false }
        if let page = try? await repository.replies(
            aid: video.aid,
            bvid: bvid,
            sort: replySort,
            cursor: replyCursor,
            nextOffset: replyNextOffset
        ), self.video?.bvid == bvid {
            let existingIDs = Set(replies.map(\.id))
            let fresh = page.items.filter { !existingIDs.contains($0.id) }
            replies.append(contentsOf: fresh)
            replyCursor = page.next
            replyNextOffset = page.nextOffset
            replyIsEnd = page.isEnd || fresh.isEmpty
            if let total = page.allCount {
                replyTotalCount = total
            }
        }
    }

    // MARK: - 互动与同步

    private func requireSignedIn() -> AppServices? {
        guard let services else { return nil }
        guard services.account.state.isAuthenticated else {
            showLoginSheet = true
            return nil
        }
        return services
    }

    private func toggleLike() async {
        guard let video, let services = requireSignedIn() else { return }
        let target = !relation.like
        do {
            let updated = try await services.interactions.setLiked(target, for: VideoKey(video))
            applyRelation(updated)
            showToast(updated.like ? "已点赞" : "已取消点赞")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            showLoginSheet = true
        } catch ServiceError.outcomeUnknown {
            await refreshVideoRelation()
            showToast("网络超时，已刷新最新状态")
        } catch {
            showToast(AppUIState.errorMessage(for: error, fallback: "点赞操作失败"))
        }
    }

    private func toggleDislike() async {
        guard let video, let services = requireSignedIn() else { return }
        let target = !relation.dislike
        do {
            let updated = try await services.interactions.setDisliked(target, for: VideoKey(video))
            applyRelation(updated)
            showToast(updated.dislike ? "已点踩" : "已取消点踩")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            showLoginSheet = true
        } catch ServiceError.outcomeUnknown {
            await refreshVideoRelation()
            showToast("网络超时，已刷新最新状态")
        } catch {
            showToast(AppUIState.errorMessage(for: error, fallback: "点踩操作失败"))
        }
    }

    private func openCoinSheet() {
        guard requireSignedIn() != nil else { return }
        if relation.coin >= 2 {
            showToast("已投满 2 枚硬币")
            return
        }
        showCoinSheet = true
    }

    private func performAddCoins(amount: CoinAmount, alsoLike: Bool, for video: Video) async -> Bool {
        guard let services = requireSignedIn() else { return false }
        do {
            let updated = try await services.interactions.addCoins(amount, alsoLike: alsoLike, to: VideoKey(video))
            applyRelation(updated)
            showToast("投币成功")
            return true
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            showLoginSheet = true
            return false
        } catch ServiceError.outcomeUnknown {
            await refreshVideoRelation()
            showToast("投币结果待确认，已刷新状态")
            return true
        } catch {
            showToast(AppUIState.errorMessage(for: error, fallback: "投币失败"))
            return false
        }
    }

    private func openFavoriteSheet() {
        guard requireSignedIn() != nil else { return }
        showFavoriteSheet = true
    }

    private func toggleLikeComment(_ reply: Reply) async {
        guard let video, let services = requireSignedIn(),
              let idx = replies.firstIndex(where: { $0.rpid == reply.rpid }) else { return }
        let target = !replies[idx].isLiked
        replies[idx].isLiked = target
        replies[idx].like = max(0, replies[idx].like + (target ? 1 : -1))
        do {
            try await ReplyPublisher.setReplyLiked(using: services, oid: video.aid, rpid: reply.rpid, liked: target)
        } catch {
            replies[idx].isLiked = !target
            replies[idx].like = max(0, replies[idx].like + (target ? -1 : 1))
            showToast(AppUIState.errorMessage(for: error, fallback: "点赞失败"))
        }
    }

    private func blockUser(mid: Int, name: String) async {
        guard let services = requireSignedIn(), let uiState else { return }
        let succeeded = await uiState.blockUser(mid: mid, name: name, using: services)
        if succeeded {
            showToast("已拉黑 \(name)")
        }
    }

    private func applyRelation(_ updated: VideoRelation) {
        let old = relation
        relation = updated
        if var v = video {
            if old.like != updated.like {
                v.stat.like = max(0, v.stat.like + (updated.like ? 1 : -1))
            }
            if old.favorite != updated.favorite {
                v.stat.favorite = max(0, v.stat.favorite + (updated.favorite ? 1 : -1))
            }
            if updated.coin > old.coin {
                v.stat.coin += (updated.coin - old.coin)
            }
            video = v
            coordinator?.publishRelationUpdate(for: v, relation: updated)
        }
    }

    private func refreshVideoRelation() async {
        guard let video, let services, services.account.state.isAuthenticated else { return }
        if let rel = try? await services.interactions.relation(for: VideoKey(video)) {
            relation = rel
            coordinator?.publishRelationUpdate(for: video, relation: rel)
        }
    }

    private func showToast(_ message: String) {
        withAnimation(.snappy(duration: 0.2)) {
            toastMessage = message
        }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.snappy(duration: 0.2)) {
                if toastMessage == message {
                    toastMessage = nil
                }
            }
        }
    }
}
#else
/// macOS 独立评论窗口预留入口（批次 4 迁移评论组件后直接按 `videoID` 独立加载，不启用 iPadOS 原地替换逻辑）。
private struct MacCommentsWindowPlaceholder: View {
    let videoID: String?

    var body: some View {
        NavigationStack {
            ContentUnavailableView(
                "评论窗口",
                systemImage: "text.bubble",
                description: Text(videoID.map { "视频：\($0)" } ?? "未指定视频")
            )
            .navigationTitle("评论")
        }
    }
}
#endif
