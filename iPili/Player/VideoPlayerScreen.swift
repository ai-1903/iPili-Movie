//
//  VideoPlayerScreen.swift
//  iPili
//
//  视频详情 / 播放器页面：
//  - 横屏全屏无底部黑边（PlayerSurfaceView 忽略安全区全出血渲染）
//  - 竖屏展开面板：视频底边与面板顶边间保留 16pt 纯黑不透明区，按钮组悬浮透明覆盖在滚动内容之上（参考图 6）
//  - 竖屏视频展开面板时高度严格限制 ≤ 屏幕高度 1/3
//  - 横屏视频支持竖屏右下角省略号「全屏」强转横屏、横屏右下角「全屏」退出横屏
//  - 接入真实点赞、点踩、投币、收藏、关注、离线下载与评论/相关视频拉黑。
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct VideoPlayerScreen: View {
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(AppUIState.self) private var uiState: AppUIState?
    @Environment(CommentWindowCoordinator.self) private var commentWindowCoordinator: CommentWindowCoordinator?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Bindable var router: PlayerRouter
    var pipManager: PictureInPictureManager

    private var controller: PlayerController { pipManager.playerController }
    @State private var danmakuController = DanmakuController()

    @State private var video: Video?
    @State private var currentCID: Int = 0
    @State private var activePGCSeason: PGCSeason? = nil
    @State private var activePGCEpisode: PGCEpisode? = nil
    @State private var partRequest = UUID()
    @State private var currentPageNumber: Int? = nil
    @State private var memberCard: MemberCard?
    @State private var relation = VideoRelation()
    @State private var staffFollowState: [Int: Bool] = [:]

    @State private var relatedVideos: [Video] = []
    @State private var relatedCursor = 0
    @State private var relatedIsEnd = true
    private static let relatedBatchSize = 12
    @State private var relatedVisibleLimit = Self.relatedBatchSize
    @State private var relatedLoadFailed = false
    @State private var isLoadingRelated = false

    @State private var replies: [Reply] = []
    @State private var replySort: ReplySortMode = .hot
    @State private var replyCursor = 0
    @State private var replyNextOffset: String? = nil
    @State private var replyIsEnd = false
    @State private var replyTotalCount = 0
    @State private var isLoadingReplies = false
    @State private var replyLoadError = false

    @State private var selectedPanel: PlayerPanelTab? = nil
    @State private var outgoingPanel: PlayerPanelTab? = nil
    @State private var slideDirection: CGFloat = 1
    @State private var slideProgress: CGFloat = 1

    @State private var selectedRootReply: Reply? = nil
    @State private var showControls = true
    @State private var loadError = false
    @State private var scrubbingTime: Double? = nil
    @State private var bottomControlsHeight: CGFloat = 0
    @State private var showDanmakuComposerHint = false
    @State private var toastMessage: String? = nil

    // 真实互动弹窗状态
    @State private var showCoinSheet = false
    @State private var showFavoriteSheet = false
    @State private var favoriteTargetVideo: Video? = nil
    @State private var showDownloadSheet = false
    @State private var showLoginSheetInPlayer = false
    @State private var showRootReplySheet = false
    @State private var lightboxPayload: ImageLightboxPayload? = nil
    @State private var presentedMemberSpace: MemberSpaceRoute? = nil
    @State private var activeSettingsTab: PlayerSettingsTab? = nil
    @State private var isLandscapeSnapshot = false
    @State private var showQueueSheet = false
    #if os(iOS)
    @State private var selectableCopyPayload: SelectableCopyPayload? = nil
    @State private var safariURL: URL? = nil
    #endif

    // 竖屏暂停上滑隐藏视频状态 & 左右滑动快进/快退 HUD 状态
    @State private var isPortraitVideoDismissed = false
    @State private var portraitDismissDragOffset: CGFloat = 0
    @State private var swipeSeekPreviewTime: Double? = nil
    @State private var swipeSeekStartTime: Double = 0
    @State private var sleepTimerRemainingSeconds: Int? = nil
    @State private var sleepTimerTask: Task<Void, Never>? = nil
    @State private var activePlaybackTask: Task<Void, Never>? = nil

    private var currentBVID: String { router.current?.bvid ?? "" }

    private var isPad: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

    private var isVerticalVideo: Bool {
        let natural = controller.presentationSize
        if natural.width > 0 && natural.height > 0 {
            return natural.height > natural.width
        }
        if let dim = video?.dimension, dim.width > 0 && dim.height > 0 {
            return dim.height > dim.width
        }
        return false
    }

    private var visibleRelatedVideos: [Video] {
        let blocked = uiState?.blockedMIDs ?? []
        return relatedVideos.filter {
            !blocked.contains($0.owner.mid)
                && services?.settings.blocks($0.owner.name, in: .creators) != true
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let safeArea = proxy.safeAreaInsets
            let fullWidth = proxy.size.width + safeArea.leading + safeArea.trailing
            let fullHeight = proxy.size.height + safeArea.top + safeArea.bottom
            let fullSize = CGSize(width: fullWidth, height: fullHeight)
            let isLandscape = fullSize.width > fullSize.height

            ZStack {
                Color.black.ignoresSafeArea()

                if loadError {
                    errorView(isLandscape: isLandscape, safeArea: safeArea)
                } else {
                    mainLayout(fullSize: fullSize, safeArea: safeArea, isLandscape: isLandscape)
                }

                if let toastMessage {
                    VStack {
                        Text(toastMessage)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: .capsule)
                            .padding(.top, safeArea.top + 52)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
            .frame(width: fullSize.width, height: fullSize.height)
            .ignoresSafeArea()
            .onChange(of: isLandscape) { _, nowLandscape in
                if !nowLandscape {
                    OrientationManager.handleReturnedToPortrait()
                }
                if isPad {
                    if !nowLandscape {
                        dismissFollowCommentWindowIfNeeded()
                    } else if selectedPanel == .comments {
                        selectedPanel = nil
                    }
                    return
                }
                if nowLandscape && selectedPanel == .comments {
                    selectedPanel = .info
                } else if !nowLandscape && selectedPanel == .episodes {
                    selectedPanel = .info
                }
            }
            .onChange(of: hasEpisodesForLandscapeTab) { _, hasEps in
                if !hasEps && selectedPanel == .episodes {
                    selectedPanel = .info
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(selectedPanel == nil)
        .task(id: router.current?.id) {
            await loadCurrentVideo()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                controller.historyRecorder.flush(.background)
                let allowBG = services?.settings.preferences.backgroundPlayback ?? true
                if !allowBG && !pipManager.isPiPActive && !pipManager.isStartingPiP {
                    controller.pause()
                }
            }
        }
        .onChange(of: services?.accountGeneration) { _, _ in
            guard let video, currentCID > 0 else { return }
            controller.historyRecorder.configure(key: PlaybackKey(video: VideoKey(video), cid: currentCID), services: services)
            Task { await refreshVideoRelation() }
        }
        .onAppear {
            controller.onRestorePiP = { [weak router] completion in
                if let router {
                    router.restoreFromPiP(completion: completion)
                } else {
                    completion(false)
                }
            }
            router.completePiPRestoration()
            controller.onPiPStopped = { [weak router] in router?.finishPiP() }
            controller.onPlaybackEnded = { [weak router, weak controller] in
                guard let router, let controller else { return }
                let mode = services?.settings.preferences.playOrder ?? .sequential
                if !router.queue.isEmpty {
                    let result = router.advanceQueueOnCompletion(mode: mode)
                    switch result {
                    case .play(let nextItem):
                        showToast("即将播放：\(nextItem.title)")
                    case .replayCurrent:
                        controller.restartFromBeginning()
                    case .pause, .endOfQueue:
                        break
                    }
                } else if mode == .singleLoop {
                    controller.restartFromBeginning()
                }
            }
        }
        .onDisappear {
            if swipeSeekPreviewTime != nil || scrubbingTime != nil {
                swipeSeekPreviewTime = nil
                scrubbingTime = nil
                controller.cancelScrubbing()
            }
            controller.historyRecorder.flush(.leaving)
            activePlaybackTask?.cancel()
            activePlaybackTask = nil
            sleepTimerTask?.cancel()
            sleepTimerTask = nil
            controller.onPlaybackEnded = nil
            if !pipManager.isPiPActive && !pipManager.isStartingPiP {
                controller.stopAndUnload()
            }
            pipManager.onRequestRestoreInlineVideo = nil
            pipManager.onPiPStartFailed = nil
            if isPad {
                dismissFollowCommentWindowIfNeeded()
                commentWindowCoordinator?.clearActivePlayer()
            }
            OrientationManager.resetToAutomatic()
        }
        .onChange(of: video) { _, _ in
            syncCommentWindowContext()
        }
        .onChange(of: relation) { _, _ in
            syncCommentWindowContext()
        }
        .onChange(of: currentPageNumber) { _, _ in
            syncCommentWindowContext()
        }
        .onChange(of: commentWindowCoordinator?.pendingVideoOpenRequest) { _, request in
            guard isPad, let request else { return }
            router.push(bvid: request.bvid, title: request.title)
        }
        .onChange(of: commentWindowCoordinator?.pendingRelationSync) { _, sync in
            guard isPad, let sync, var currentVideo = video, currentVideo.bvid == sync.bvid else { return }
            relation = sync.relation
            currentVideo.stat = sync.stat
            video = currentVideo
        }
        .sheet(item: $selectedRootReply) { root in
            if let video {
                ReplyDetailSheet(
                    aid: video.aid,
                    rootReply: root,
                    currentVideoContext: (video.bvid, video.title, controller.currentTime),
                    onRequireLogin: { showLoginSheetInPlayer = true },
                    onReplyPublished: { _ in
                        if let idx = replies.firstIndex(where: { $0.rpid == root.rpid }) {
                            replies[idx].subReplyCount += 1
                        }
                    },
                    onOpenVideo: { bvid, title in
                        selectedRootReply = nil
                        router.push(bvid: bvid, title: title)
                    }
                )
            }
        }
        .sheet(isPresented: $showRootReplySheet) {
            if let video, let services {
                RootReplyComposerSheet(
                    aid: video.aid,
                    videoTitle: video.title,
                    currentVideoContext: (video.bvid, video.title, controller.currentTime),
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
        .sheet(isPresented: $showDownloadSheet) {
            if let video, currentCID > 0, let services {
                DownloadQualitySheet(
                    key: PlaybackKey(video: VideoKey(video), cid: currentCID),
                    title: video.title,
                    coverURL: BilibiliConstants.normalizedHTTPSURL(from: video.pic),
                    services: services
                ) { message in
                    showToast(message)
                }
            }
        }
        .sheet(isPresented: $showLoginSheetInPlayer) {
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
                        router.push(bvid: bvid, title: title)
                    }
                )
            }
            .environment(router)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $favoriteTargetVideo) { target in
            QuickFavoritePickerSheet(videoKey: VideoKey(target), title: target.title)
                .presentationDetents([.medium, .large])
        }
        #if os(iOS)
        .sheet(item: $selectableCopyPayload) { payload in
            SelectableTextCopySheet(payload: payload)
        }
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
        #endif
        .sheet(item: $activeSettingsTab) { tab in
            PlayerSettingsContainerSheet(
                initialTab: tab,
                isLandscape: isLandscapeSnapshot,
                video: video,
                currentCID: currentCID,
                playerController: controller,
                danmakuController: danmakuController,
                onReloadVideo: {
                    activePlaybackTask?.cancel()
                    activePlaybackTask = Task { await loadCurrentVideo() }
                },
                onScheduleSleepTimer: { minutes in
                    scheduleSleepTimer(minutes: minutes)
                },
                sleepTimerRemainingSeconds: sleepTimerRemainingSeconds,
                onSaveCover: { pic, title in
                    activeSettingsTab = nil
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        await saveCover(urlString: pic, title: title)
                    }
                },
                onToast: { msg in
                    showToast(msg)
                }
            )
        }
        .sheet(isPresented: $showQueueSheet) {
            PlaybackQueueSheetView(
                queue: router.queue,
                orderMode: Binding(
                    get: { services?.settings.preferences.playOrder ?? .sequential },
                    set: { services?.settings.preferences.playOrder = $0 }
                ),
                onSelectItem: { item in
                    router.playQueueItem(item)
                    showQueueSheet = false
                }
            )
        }
        .onChange(of: services?.settings.preferences) { _, newPrefs in
            guard let newPrefs else { return }
            danmakuController.preferences = newPrefs
            controller.setVolume(Float(newPrefs.playerVolume))
            pipManager.autoPiPOnBackground = newPrefs.autoPiPOnBackground
        }
        .onChange(of: services.map { SponsorPlaybackSettings($0.settings.preferences) }, initial: true) { _, config in
            guard let config else { return }
            controller.configureSponsorPlayback(config)
        }
        .onChange(of: controller.sponsorSkipNotice) { _, notice in
            guard let notice else { return }
            showToast("已跳过 \(notice.title)")
        }
        .onChange(of: controller.isPlaying) { _, playing in
            pipManager.updateAutoStartFromInline()
            if playing && isPortraitVideoDismissed && !pipManager.isPiPActive && !pipManager.isStartingPiP {
                expandPortraitVideoFromPiP(stopPiP: false)
            }
        }
        .onChange(of: pipManager.isPiPActive) { _, active in
            if !active && isPortraitVideoDismissed {
                expandPortraitVideoFromPiP(stopPiP: false)
            }
        }
        .onAppear {
            pipManager.router = router
            pipManager.recordRouteStack(router.stack)
            pipManager.onRequestRestoreInlineVideo = {
                expandPortraitVideoFromPiP(stopPiP: false)
            }
            pipManager.onPiPStartFailed = {
                expandPortraitVideoFromPiP(stopPiP: false)
                showToast("当前无法开启画中画")
            }
            if let settings = services?.settings {
                danmakuController.preferences = settings.preferences
                danmakuController.blockedTextMatcher = { settings.matchesBlockedDanmaku($0) }
                controller.setVolume(Float(settings.preferences.playerVolume))
                pipManager.autoPiPOnBackground = settings.preferences.autoPiPOnBackground
            }
            pipManager.updateAutoStartFromInline()
        }
        .alert("发送弹幕", isPresented: $showDanmakuComposerHint) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("登录后即可发送弹幕，该功能将在后续阶段接入。")
        }
    }

    // MARK: - 加载失败页

    private func errorView(isLandscape: Bool, safeArea: EdgeInsets) -> some View {
        ZStack(alignment: .topLeading) {
            ContentUnavailableView {
                Label("加载视频失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text("请稍后重试，或返回上一页")
            } actions: {
                Button("重试") {
                    activePlaybackTask?.cancel()
                    activePlaybackTask = Task { await loadCurrentVideo() }
                }
                    .buttonStyle(.borderedProminent)
            }
            .environment(\.colorScheme, .dark)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            backPathButton
                .padding(.leading, max(16, safeArea.leading + 8))
                .padding(.top, max(isLandscape ? 12 : 8, safeArea.top + 8))
        }
    }

    // MARK: - 主布局（单一稳定视频树保留竖屏平滑上移动画 + 竖屏 16pt 间距/≤50% 屏高/暂停上滑隐藏 + 横屏无遮罩非线性上移）

    @ViewBuilder
    private func mainLayout(fullSize: CGSize, safeArea: EdgeInsets, isLandscape: Bool) -> some View {
        let panelOpen = selectedPanel != nil
        let topBarPad = max(12, safeArea.top + 6)
        let leadingPad = max(16, safeArea.leading + 8)
        let trailingPad = max(16, safeArea.trailing + 8)
        let bottomPad = isLandscape ? max(14, safeArea.bottom + 4) : max(20, safeArea.bottom + 8)
        let topHeaderBlockHeight: CGFloat = topBarPad + 44

        let portraitVideoHeight: CGFloat = {
            if isVerticalVideo {
                return min(fullSize.height * 0.5, fullSize.width * 1.15)
            }
            return min(fullSize.width * 9.0 / 16.0, fullSize.height * 0.5)
        }()

        let topClearanceHeight: CGFloat = {
            guard !isLandscape && panelOpen else { return 0 }
            if isPortraitVideoDismissed {
                return topBarPad + 44 + 8
            }
            return topHeaderBlockHeight + 16
        }()

        let activeVideoHeight: CGFloat = {
            if isLandscape || !panelOpen {
                return fullSize.height
            }
            if isPortraitVideoDismissed {
                return 0
            }
            return max(0, portraitVideoHeight + min(0, portraitDismissDragOffset))
        }()

        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if topClearanceHeight > 0 {
                    Color.black
                        .frame(height: topClearanceHeight)
                }

                // 唯一稳定的视频容器，确保点击简介/相关视频/评论时平滑缩放上移而不销毁重建
                ZStack {
                    PlayerSurfaceView(
                        controller: controller,
                        pipManager: pipManager,
                        isInlineVisible: !isPortraitVideoDismissed,
                        liveTextInsets: UIEdgeInsets(
                            top: 0, left: leadingPad,
                            bottom: !panelOpen && showControls ? bottomControlsHeight + bottomPad : bottomPad,
                            right: trailingPad
                        ),
                        gestures: surfaceGestures(isLandscape: isLandscape, panelOpen: panelOpen)
                    )
                        .accessibilityIdentifier("player.surface")

                    if !controller.isUnavailable && activeVideoHeight > 40 {
                        DanmakuOverlayView(
                            playerController: controller,
                            danmakuController: danmakuController,
                            topInset: isLandscape ? max(16, safeArea.top + 8) : (panelOpen ? 8 : safeArea.top + 56)
                        )
                    }

                    if let subtitle = controller.currentSubtitleText, !panelOpen {
                        subtitleOverlayView(
                            text: subtitle,
                            preset: services?.settings.preferences.subtitlePreset ?? .default,
                            bottomPadding: (showControls ? 148 : 28) + safeArea.bottom
                        )
                    }

                    // 左上角赞助 / 独家抢先体验水印（锚定实际视频画面左上角，iPad 等比放大 1 倍，不随控制栏隐藏）
                    if !controller.isUnavailable && activeVideoHeight > 80 {
                        let naturalSize: CGSize = {
                            if controller.presentationSize.width > 0 && controller.presentationSize.height > 0 {
                                return controller.presentationSize
                            }
                            if let dim = video?.dimension, dim.width > 0 && dim.height > 0 {
                                return CGSize(width: dim.width, height: dim.height)
                            }
                            return CGSize(width: 16, height: 9)
                        }()
                        let videoRect = aspectFitVideoRect(
                            in: CGSize(width: fullSize.width, height: activeVideoHeight),
                            naturalSize: naturalSize
                        )
                        let watermarkInsetX: CGFloat = isPad ? 28 : 16
                        let watermarkInsetY: CGFloat = isPad ? 24 : 14
                        let minTopSafe: CGFloat = (!isLandscape && panelOpen) ? 10 : max(14, safeArea.top + 10)
                        let leadingOffset = max(videoRect.minX + watermarkInsetX, max(16, safeArea.leading + 12))
                        let topOffset = max(videoRect.minY + watermarkInsetY, minTopSafe)

                        VStack {
                            HStack {
                                SponsorWatermarkOverlayView(
                                    kind: controller.sponsorWatermark,
                                    isPlaying: controller.isPlaying,
                                    sessionKey: "\(currentBVID)#\(currentCID)",
                                    scale: isPad ? 2.0 : 1.0
                                )
                                .padding(.leading, leadingOffset)
                                .padding(.top, topOffset)
                                Spacer(minLength: 0)
                            }
                            Spacer(minLength: 0)
                        }
                        .allowsHitTesting(false)
                    }

                    // 右下角内容跳过按钮（48pt 白色圆角胶囊，平滑渐变进出；控制栏激活时淡出隐藏，消失时重新显示）
                    VStack {
                        Spacer(minLength: 0)
                        HStack {
                            Spacer(minLength: 0)
                            SponsorSkipButtonView(
                                segment: controller.offeredSponsorSegment,
                                isHiddenByControls: showControls || panelOpen || controller.isUnavailable || activeVideoHeight <= 80,
                                videoDuration: controller.duration,
                                isPad: isPad
                            ) { segment in
                                controller.jumpSponsorSegment(segment)
                            }
                            .padding(.trailing, max(20, trailingPad))
                            .padding(.bottom, max(20, bottomPad + 12))
                        }
                    }

                    if controller.isUnavailable && activeVideoHeight > 40 {
                        unavailableOverlay
                    }

                    // 播放/暂停/快进快退控件严格位于视频区域正中
                    if !controller.isUnavailable && !(isLandscape && panelOpen) && (showControls || (!isLandscape && panelOpen)) && activeVideoHeight > 80 {
                        centerPlaybackControls
                    }

                    swipeSeekHUD

                    // 非展开态底部进度条/标题控制栏
                    if !panelOpen && showControls {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            bottomControls(isLandscape: isLandscape)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                    bottomControlsHeight = $0
                                }
                                .padding(.leading, leadingPad)
                                .padding(.trailing, trailingPad)
                                .padding(.bottom, bottomPad)
                        }
                    }

                    // iPadOS 与 iPhone 横屏展开面板统一使用 40% 黑色遮罩
                    if (isLandscape || isPad) && panelOpen {
                        Color.black.opacity(0.40)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }

                    // 横屏展开面板：iPadOS 简介/相关视频锚定屏幕底部（Apple TV 风格），iOS 保持原有布局
                    if isLandscape && panelOpen {
                        let isPadBottomShelf = isPad && (selectedPanel == .info || selectedPanel == .related)
                        VStack(spacing: 0) {
                            if isPadBottomShelf {
                                Spacer(minLength: 0)
                            } else {
                                Spacer()
                                    .frame(height: topHeaderBlockHeight + 28)
                            }

                            panelTabsRow(isLandscape: true)
                                .padding(.leading, leadingPad)
                                .padding(.trailing, trailingPad)
                                .padding(.bottom, 8)
                                .zIndex(20)
                                .transition(.move(edge: .bottom).combined(with: .opacity))

                            if isPadBottomShelf {
                                GeometryReader { geo in
                                    panelSection(isLandscape: true, containerWidth: geo.size.width)
                                }
                                .padding(.leading, safeArea.leading)
                                .padding(.trailing, safeArea.trailing)
                                .frame(
                                    maxWidth: .infinity,
                                    maxHeight: selectedPanel == .related ? 236 : min(fullSize.height * 0.42, 340)
                                )
                                .padding(.bottom, max(12, safeArea.bottom + 6))
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            } else {
                                GeometryReader { geo in
                                    panelSection(isLandscape: true, containerWidth: geo.size.width)
                                }
                                .padding(.leading, safeArea.leading)
                                .padding(.trailing, safeArea.trailing)
                                .padding(.bottom, safeArea.bottom)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                            }
                        }
                        .zIndex(15)
                    }
                }
                .frame(width: fullSize.width, height: activeVideoHeight)
                .clipped()


                if !isLandscape && panelOpen && !isPortraitVideoDismissed {
                    Color.black
                        .frame(height: 16)
                }

                if !isLandscape && panelOpen {
                    panelSection(isLandscape: false, containerWidth: fullSize.width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            // 顶部独立操作栏（竖屏收起/展开共用位置，视频上滑隐藏时切换为简洁恢复条）
            if showControls || panelOpen {
                if !isLandscape && panelOpen && isPortraitVideoDismissed {
                    HStack(spacing: 10) {
                        backPathButton
                        Spacer()
                        Button {
                            expandPortraitVideoFromPiP(stopPiP: true)
                        } label: {
                            Label("展开视频", systemImage: "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, leadingPad)
                    .padding(.trailing, trailingPad)
                    .padding(.top, topBarPad)
                } else {
                    topBar(isLandscape: isLandscape)
                        .padding(.leading, leadingPad)
                        .padding(.trailing, trailingPad)
                        .padding(.top, topBarPad)
                }
            }
        }
        .frame(width: fullSize.width, height: fullSize.height)
        .onChange(of: isLandscape, initial: true) { _, landscape in
            isLandscapeSnapshot = landscape
            danmakuController.isFullscreen = landscape
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: panelOpen)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: isPortraitVideoDismissed)
    }

    /// 全屏/横屏左右滑动快进/快退手势。
    private func surfaceGestures(isLandscape: Bool, panelOpen: Bool) -> PlayerSurfaceGestures {
        PlayerSurfaceGestures(
            onTap: {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) {
                    if panelOpen {
                        selectedPanel = nil
                        if isPortraitVideoDismissed {
                            expandPortraitVideoFromPiP(stopPiP: true)
                        }
                        showControls = true
                    } else {
                        showControls.toggle()
                    }
                }
            },
            canSeek: {
                selectedPanel == nil && (services?.settings.preferences.enableHorizontalSwipeSeek ?? true)
                    && !controller.isUnavailable && controller.duration > 0
            },
            canCollapse: {
                !isLandscape && panelOpen && !isPortraitVideoDismissed
                    && !controller.isPlaying && pipManager.isPiPPossible
            },
            onPan: { horizontal, translation, state in
                if horizontal {
                    handleSurfaceSeek(translation.x, state: state)
                } else {
                    handleSurfaceCollapse(translation.y, state: state)
                }
            }
        )
    }

    private func handleSurfaceSeek(_ offset: CGFloat, state: UIGestureRecognizer.State) {
        switch state {
        case .began, .changed:
            if swipeSeekPreviewTime == nil {
                guard abs(offset) >= 24 else { return }
                swipeSeekStartTime = controller.currentTime
                controller.beginScrubbing()
            }
            let delta = Double(offset) * 0.28
            swipeSeekPreviewTime = max(0, min(controller.duration, swipeSeekStartTime + delta))
        case .ended:
            guard let target = swipeSeekPreviewTime else { return }
            swipeSeekPreviewTime = nil
            controller.endScrubbing(at: target)
        case .cancelled, .failed:
            guard swipeSeekPreviewTime != nil else { return }
            swipeSeekPreviewTime = nil
            controller.cancelScrubbing()
        default:
            break
        }
    }

    private func handleSurfaceCollapse(_ offset: CGFloat, state: UIGestureRecognizer.State) {
        switch state {
        case .began, .changed:
            if offset <= -16 || portraitDismissDragOffset < 0 {
                portraitDismissDragOffset = min(0, offset)
            }
        case .ended where portraitDismissDragOffset < -65 && !controller.isPlaying && pipManager.isPiPPossible:
            collapseVideoIntoPausedPiP()
        case .ended, .cancelled, .failed:
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                portraitDismissDragOffset = 0
            }
        default:
            break
        }
    }

    @ViewBuilder
    private var swipeSeekHUD: some View {
        if let target = swipeSeekPreviewTime {
            let delta = Int((target - swipeSeekStartTime).rounded())
            let sign = delta >= 0 ? "+" : ""
            HStack(spacing: 8) {
                Image(systemName: delta >= 0 ? "goforward" : "gobackward")
                Text("\(sign)\(delta)s · \(Format.duration(target)) / \(Format.duration(controller.duration))")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular, in: .capsule)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func subtitleOverlayView(text: String, preset: SubtitleAppearancePreset, bottomPadding: CGFloat) -> some View {
        VStack {
            Spacer()
            Group {
                switch preset {
                case .default:
                    Text(text)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.65), in: .rect(cornerRadius: 6))
                case .classic:
                    Text(text)
                        .font(.callout.monospaced().weight(.semibold))
                        .foregroundStyle(.yellow)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(.black.opacity(0.82), in: .rect(cornerRadius: 4))
                case .largeText:
                    Text(text)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.72), in: .rect(cornerRadius: 8))
                case .transparent:
                    Text(text)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.95), radius: 2, x: 1, y: 1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.bottom, bottomPadding)
        }
        .allowsHitTesting(false)
    }

    private func scheduleSleepTimer(minutes: Int) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        guard minutes > 0 else {
            sleepTimerRemainingSeconds = nil
            showToast("已取消定时关闭")
            return
        }
        sleepTimerRemainingSeconds = minutes * 60
        showToast("已设置 \(minutes) 分钟后自动暂停")
        sleepTimerTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                if let remaining = sleepTimerRemainingSeconds {
                    if remaining <= 1 {
                        sleepTimerRemainingSeconds = nil
                        controller.pause()
                        showToast("定时关闭已触发，已暂停播放")
                        break
                    } else {
                        sleepTimerRemainingSeconds = remaining - 1
                    }
                } else {
                    break
                }
            }
        }
    }

    // MARK: - 控件叠层

    @ViewBuilder
    private func controlsOverlay(isLandscape: Bool, panelOpen: Bool, safeArea: EdgeInsets) -> some View {
        let leadingPad = max(16, safeArea.leading + 8)
        let trailingPad = max(16, safeArea.trailing + 8)
        let topPad = isLandscape ? max(12, safeArea.top + 6) : max(12, safeArea.top + 6)
        let bottomPad = isLandscape ? max(14, safeArea.bottom + 4) : max(20, safeArea.bottom + 8)

        VStack(spacing: 0) {
            topBar(isLandscape: isLandscape)
                .padding(.leading, leadingPad)
                .padding(.trailing, trailingPad)
                .padding(.top, topPad)

            if isLandscape && panelOpen {
                Spacer()
                    .frame(height: 28)

                panelTabsRow(isLandscape: true)
                    .padding(.leading, leadingPad)
                    .padding(.trailing, trailingPad)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))

                GeometryReader { geo in
                    panelSection(isLandscape: true, containerWidth: geo.size.width)
                }
                .padding(.leading, safeArea.leading)
                .padding(.trailing, safeArea.trailing)
                .padding(.bottom, safeArea.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Spacer(minLength: 8)

                if !controller.isUnavailable {
                    centerPlaybackControls
                }

                Spacer(minLength: 8)

                if !panelOpen {
                    bottomControls(isLandscape: isLandscape)
                        .padding(.leading, leadingPad)
                        .padding(.trailing, trailingPad)
                        .padding(.bottom, bottomPad)
                }
            }
        }
    }

    // MARK: - 顶部栏

    private func topBar(isLandscape: Bool) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                backPathButton

                HStack(spacing: 16) {
                    Button {
                        pipManager.togglePiP()
                    } label: {
                        Image(systemName: pipManager.isPiPActive ? "pip.exit" : "pip.enter")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(.white.opacity(pipManager.isPiPPossible ? 1 : 0.5))
                            .frame(width: 28, height: 28)
                    }
                    .disabled(!pipManager.isPiPPossible && !pipManager.isPiPActive)
                    .accessibilityLabel("画中画")
                    .accessibilityIdentifier("player.pip")

                    AirPlayButton()
                        .frame(width: 28, height: 28)
                        .accessibilityLabel("隔空播放")

                    if let video {
                        shareMenu(for: video) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(.white)
                                .offset(y: -1.5)
                                .frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("分享")
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(.white.opacity(0.4))
                            .offset(y: -1.5)
                            .frame(width: 28, height: 28)
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 44)
                .glassEffect(.regular.interactive(), in: .capsule)

                Spacer()

                if isLandscape || isPad {
                    HStack(spacing: 16) {
                        Button {
                            showDanmakuComposerHint = true
                        } label: {
                            Image(systemName: "text.bubble")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                        }
                        .accessibilityLabel("发送弹幕")
                        .accessibilityIdentifier("player.sendDanmaku")

                        danmakuToggleButton

                        moreMenuButton(asIconOnly: true, isLandscape: isLandscape)
                    }
                    .padding(.horizontal, 16)
                    .frame(height: 44)
                    .glassEffect(.regular.interactive(), in: .capsule)
                } else {
                    danmakuToggleButton
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
            }
        }
    }

    private func shareMenu<LabelView: View>(for video: Video, @ViewBuilder label: () -> LabelView) -> some View {
        let standardURL = VideoShareHelper.videoURL(bvid: video.bvid, page: currentPageNumber)
        let timedURL = VideoShareHelper.videoURL(bvid: video.bvid, page: currentPageNumber, timestamp: controller.currentTime)
        let shareText = VideoShareHelper.shareText(
            title: video.title,
            ownerName: video.owner.name,
            bvid: video.bvid,
            page: currentPageNumber
        )

        return Menu {
            ShareLink(item: standardURL, subject: Text(video.title), message: Text(shareText)) {
                Label("系统分享", systemImage: "square.and.arrow.up")
            }
            Button("复制视频链接", systemImage: "link") {
                copyAndToast(standardURL.absoluteString, message: "已复制视频链接")
            }
            if controller.currentTime >= 1 {
                Button("复制当前时间点（\(Format.duration(controller.currentTime))）", systemImage: "clock.arrow.circlepath") {
                    copyAndToast(timedURL.absoluteString, message: "已复制时间点链接")
                }
            }
        } label: {
            label()
        }
    }

    private var backPathButton: some View {
        Menu {
            if router.previousEntries.isEmpty {
                Button("返回列表", systemImage: "house") {
                    router.dismiss()
                }
            } else {
                ForEach(router.previousEntries.reversed()) { entry in
                    Button(entry.title, systemImage: "play.rectangle") {
                        router.pop(to: entry)
                    }
                }
                Divider()
                Button("关闭播放器", systemImage: "xmark") {
                    router.dismiss()
                }
            }
        } label: {
            Image(systemName: router.previousEntries.isEmpty ? "xmark" : "chevron.backward")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .glassEffect(.regular.interactive(), in: .circle)
        } primaryAction: {
            router.pop()
        }
        .accessibilityLabel(router.previousEntries.isEmpty ? "关闭" : "返回")
        .accessibilityIdentifier("player.back")
    }

    private var danmakuToggleButton: some View {
        Button {
            controller.isDanmakuEnabled.toggle()
        } label: {
            Image(systemName: "quote.bubble")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(controller.isDanmakuEnabled ? Color.white : Color.white.opacity(0.38))
                .frame(width: 28, height: 28)
        }
        .accessibilityLabel(controller.isDanmakuEnabled ? "关闭弹幕" : "打开弹幕")
        .accessibilityIdentifier("player.danmakuToggle")
    }

    // MARK: - 中央播放控制

    private var centerPlaybackControls: some View {
        GlassEffectContainer(spacing: 24) {
            HStack(spacing: 28) {
                Button {
                    controller.skip(by: -10)
                } label: {
                    Image(systemName: "gobackward.10")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("快退 10 秒")

                Button {
                    controller.togglePlayPause()
                } label: {
                    if controller.isSwitchingQuality {
                        ProgressView()
                            .tint(.white)
                            .frame(width: 74, height: 74)
                    } else {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.white)
                            .frame(width: 74, height: 74)
                    }
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(controller.isPlaying ? "暂停" : "播放")
                .accessibilityIdentifier("player.playPause")

                Button {
                    controller.skip(by: 10)
                } label: {
                    Image(systemName: "goforward.10")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(width: 54, height: 54)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("快进 10 秒")
            }
        }
    }

    // MARK: - 底部控制栏（未展开面板时）

    private func bottomControls(isLandscape: Bool) -> some View {
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(video?.owner.name ?? "")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                    MarqueeText(text: video?.title ?? router.current?.title ?? "", font: .title3.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(height: 26)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isLandscape || isPad {
                    expandedBottomTrailingControls(isLandscape: isLandscape)
                } else {
                    moreMenuButton(asIconOnly: false, isLandscape: false)
                }
            }

            scrubberBar

            if router.current?.localFileURL == nil {
                panelTabsRow(isLandscape: isLandscape)
            }
        }
    }

    private func expandedBottomTrailingControls(isLandscape: Bool) -> some View {
        let playOrder = services?.settings.preferences.playOrder ?? .sequential
        let showExitFullscreen = !isVerticalVideo && isLandscape && (!isPad || OrientationState.shared.isForcedLandscapeActive)
        let showEnterFullscreen = !isVerticalVideo && !isLandscape && isPad

        return HStack(spacing: 16) {
            if !router.queue.isEmpty {
                Button {
                    showQueueSheet = true
                } label: {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("播放队列")
                .accessibilityIdentifier("player.queue")

                if router.queue.canStepNext(for: playOrder) {
                    Button {
                        if let next = router.playNextInQueue(mode: playOrder) {
                            showToast("已切换：\(next.title)")
                        }
                    } label: {
                        Image(systemName: "forward.end.fill")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("下一条")
                }
            }

            PlayerQualityMenu(controller: controller, style: .controlBar)
                .accessibilityLabel("清晰度")
                .accessibilityIdentifier("player.quality")

            PlayerSpeedMenu(controller: controller, style: .controlBar)
                .accessibilityLabel("倍速")
                .accessibilityIdentifier("player.speed")

            PlayerSubtitleMenu(controller: controller, style: .controlBar)
                .accessibilityLabel("字幕")
                .accessibilityIdentifier("player.subtitle")

            // iPadOS 竖屏：提供「全屏」按钮，点击强转横屏播放
            if showEnterFullscreen {
                Button {
                    OrientationManager.requestLandscape()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("全屏")
                .accessibilityIdentifier("player.enterFullscreen")
            }

            // 横屏状态下右下角「退出全屏」按钮（iPadOS 默认/锁定横屏时不显示，仅竖屏强转横屏后显示）
            if showExitFullscreen {
                Button {
                    OrientationManager.requestPortrait()
                } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("退出全屏")
                .accessibilityIdentifier("player.exitFullscreen")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    @ViewBuilder
    private func moreMenuButton(asIconOnly: Bool, isLandscape: Bool) -> some View {
        let playOrder = services?.settings.preferences.playOrder ?? .sequential
        Menu {
            PlayerMoreMenuContent(
                router: router,
                controller: controller,
                video: video,
                playOrder: playOrder,
                isLandscape: isLandscape,
                isPad: isPad,
                isVerticalVideo: isVerticalVideo,
                onShowQueue: { showQueueSheet = true },
                onToast: { showToast($0) },
                onRequestLandscape: { OrientationManager.requestLandscape() },
                onDownload: { triggerDownload() },
                onSaveCover: {
                    guard let video else { return }
                    Task { await saveCover(urlString: video.pic, title: video.title) }
                },
                onSelectSettings: { activeSettingsTab = $0 }
            )
        } label: {
            if asIconOnly {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
            } else {
                Image(systemName: "ellipsis")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
        }
        .accessibilityLabel("更多设置")
        .accessibilityIdentifier("player.more")
    }

    // 清晰度 / 倍速 / 字幕三个菜单改为独立的具名视图（PlayerQualityMenu / PlayerSpeedMenu /
    // PlayerSubtitleMenu），不再用泛型视图函数 + 泛型 label 闭包，避免 bottomControls 的
    // 具体类型随嵌套层级膨胀、进而在布局时因类型元数据反解耗尽主线程栈。

    private var scrubberBar: some View {
        PlayerScrubberBarView(controller: controller, scrubbingTime: $scrubbingTime)
    }

    // MARK: - 固定底部页签按钮（透明悬浮，液态玻璃胶囊）

    /// 当前视频是否包含多 P、合集分集或番剧分集（供 iPhone 横屏独立「剧集」页签判定）。
    private var hasEpisodesForLandscapeTab: Bool {
        if let pgcEps = activePGCSeason?.episodes, pgcEps.count > 1 {
            return true
        }
        if let video {
            if video.pages.count > 1 { return true }
            if video.ugcSeasonEpisodes.count > 1 || !video.ugcSeasonSections.isEmpty { return true }
        }
        return false
    }

    /// 按设备与横竖屏返回展示的页签列表：
    /// - iPadOS（横/竖屏）与 iPhone 竖屏严格保持「简介 / 相关视频 / 评论」不变；
    /// - 仅 iPhone 横屏：不显示「评论」，且当视频有分 P 或番剧分集时在「简介」与「相关视频」中间插入「剧集」。
    private func visiblePanelTabs(isLandscape: Bool) -> [PlayerPanelTab] {
        guard !isPad && isLandscape else {
            return [.info, .related, .comments]
        }
        if hasEpisodesForLandscapeTab {
            return [.info, .episodes, .related]
        }
        return [.info, .related]
    }

    private func panelTabsRow(isLandscape: Bool) -> some View {
        PlayerPanelTabsRow(
            tabs: visiblePanelTabs(isLandscape: isLandscape),
            selected: selectedPanel,
            onSelect: selectPanelTab
        )
    }

    private func selectPanelTab(_ tab: PlayerPanelTab) {
        // iPadOS 横屏下点击「评论」唤出独立分屏窗口，不再显示全屏侵入式评论区（iPhone 与 iPadOS 竖屏逻辑不变）
        if tab == .comments && isPad && isLandscapeSnapshot {
            if selectedPanel != nil {
                withAnimation(.snappy(duration: 0.25)) {
                    selectedPanel = nil
                    outgoingPanel = nil
                    slideProgress = 1
                }
            }
            syncCommentWindowContext()
            let bvid = video?.bvid ?? currentBVID
            openWindow(id: VideoCommentsWindow.sceneID, value: VideoCommentsWindow.windowValue(for: bvid))
            return
        }

        if selectedPanel == tab {
            withAnimation(.snappy(duration: 0.28)) {
                selectedPanel = nil
                outgoingPanel = nil
                slideProgress = 1
            }
            return
        }

        if let old = selectedPanel {
            outgoingPanel = old
            slideDirection = tab.orderIndex > old.orderIndex ? 1 : -1
            slideProgress = 0
            selectedPanel = tab
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34)) {
                slideProgress = 1
            }
        } else {
            outgoingPanel = nil
            slideProgress = 1
            withAnimation(.snappy(duration: 0.28)) {
                selectedPanel = tab
            }
        }
    }

    private func syncCommentWindowContext() {
        guard isPad, VideoCommentsWindow.platformBehavior == .followActivePlayer else { return }
        commentWindowCoordinator?.updateActivePlayer(
            video: video,
            currentPage: currentPageNumber,
            relation: relation,
            currentTimeProvider: { [weak controller] in controller?.currentTime ?? 0 }
        )
    }

    private func dismissFollowCommentWindowIfNeeded() {
        guard isPad, VideoCommentsWindow.platformBehavior == .followActivePlayer else { return }
        dismissWindow(id: VideoCommentsWindow.sceneID, value: VideoCommentsWindow.sharedIPadSceneValue)
    }

    // MARK: - 展开面板内容（竖屏时按钮区域保持透明，悬浮在滚动面板内容之上）

    @ViewBuilder
    private func panelSection(isLandscape: Bool, containerWidth: CGFloat) -> some View {
        let portraitFloatingTabsHeight: CGFloat = isLandscape ? 0 : 56

        ZStack(alignment: .top) {
            if let video {
                ZStack {
                    panelPage(tab: .info, width: containerWidth) {
                        PlayerInfoPanel(
                            video: video,
                            memberCard: memberCard,
                            relation: relation,
                            staffFollowState: staffFollowState,
                            currentCID: currentCID,
                            isLandscape: isLandscape,
                            topContentInset: portraitFloatingTabsHeight,
                            pgcEpisodes: activePGCSeason?.episodes ?? [],
                            currentPGCEpisodeID: activePGCEpisode?.id,
                            onOpenProgram: activePGCSeason.map { season in
                                {
                                    let sid = season.summary.id
                                    router.dismiss()
                                    uiState?.presentedProgramSeasonID = sid
                                }
                            },
                            onSelectPGCEpisode: { ep in
                                Task { await switchPGCEpisode(ep) }
                            },
                            onSelectUGCEpisode: { ep in
                                router.push(bvid: ep.bvid, title: ep.title)
                            },
                            onOpenAuthor: { route in
                                presentedMemberSpace = route
                            },
                            onRestart: { controller.restartFromBeginning() },
                            onDownload: { triggerDownload() },
                            onToggleFollow: { Task { await toggleFollow() } },
                            onToggleFollowStaff: { staff in
                                Task { await toggleFollowStaff(staff) }
                            },
                            onSelectPage: { page in
                                Task { await switchPage(page) }
                            },
                            onOpenVideo: { bvid, title in
                                router.push(bvid: bvid, title: title)
                            },
                            onTapURL: { url in
                                #if os(iOS)
                                safariURL = url
                                #endif
                            },
                            onScrollOffsetChanged: { offset in
                                handlePortraitPanelScroll(offset: offset, isLandscape: isLandscape)
                            }
                        )
                    }

                    if !isPad && isLandscape && hasEpisodesForLandscapeTab {
                        panelPage(tab: .episodes, width: containerWidth) {
                            PlayerEpisodesPanel(
                                video: video,
                                currentCID: currentCID,
                                pgcEpisodes: activePGCSeason?.episodes ?? [],
                                currentPGCEpisodeID: activePGCEpisode?.id,
                                onSelectPage: { page in
                                    Task { await switchPage(page) }
                                },
                                onSelectPGCEpisode: { ep in
                                    Task { await switchPGCEpisode(ep) }
                                },
                                onSelectUGCEpisode: { ep in
                                    router.push(bvid: ep.bvid, title: ep.title)
                                }
                            )
                        }
                    }

                    panelPage(tab: .related, width: containerWidth) {
                        PlayerRelatedPanel(
                            videos: Array(visibleRelatedVideos.prefix(relatedVisibleLimit)),
                            isLoadingMore: isLoadingRelated,
                            isEnd: relatedIsEnd && visibleRelatedVideos.count <= relatedVisibleLimit,
                            loadFailed: relatedLoadFailed,
                            isActive: selectedPanel == .related,
                            loadPosition: relatedVisibleLimit + relatedCursor,
                            isLandscape: isLandscape,
                            topContentInset: portraitFloatingTabsHeight,
                            onSelect: { nextVideo in
                                router.push(nextVideo)
                            },
                            onSaveCover: { item in
                                Task { await saveCover(urlString: item.pic, title: item.title) }
                            },
                            onWatchLater: { item in
                                Task { await addWatchLater(item) }
                            },
                            onFavorite: { item in
                                guard requireSignedIn() != nil else { return }
                                favoriteTargetVideo = item
                            },
                            onBlock: { item in
                                Task { await blockUser(mid: item.owner.mid, name: item.owner.name) }
                            },
                            onLoadMore: {
                                Task { await loadMoreRelated() }
                            },
                            onScrollOffsetChanged: { offset in
                                handlePortraitPanelScroll(offset: offset, isLandscape: isLandscape)
                            }
                        )
                    }

                    panelPage(tab: .comments, width: containerWidth) {
                        PlayerCommentsPanel(
                            video: video,
                            currentPage: currentPageNumber,
                            currentTime: controller.currentTime,
                            relation: relation,
                            replies: services?.settings.visibleReplies(replies) ?? replies,
                            blockedMIDs: uiState?.blockedMIDs ?? [],
                            totalCount: replyTotalCount,
                            sortMode: replySort,
                            isLoadingMore: isLoadingReplies,
                            isEnd: replyIsEnd,
                            loadError: replyLoadError,
                            isLandscape: isLandscape,
                            containerWidth: containerWidth,
                            topContentInset: portraitFloatingTabsHeight,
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
                                copyAndToast(text, message: message)
                            },
                            onSelectCopyReply: { reply in
                                #if os(iOS)
                                selectableCopyPayload = SelectableCopyPayload(title: "选择拷贝", text: reply.content.message)
                                #endif
                            },
                            onTapURL: { url in
                                #if os(iOS)
                                safariURL = url
                                #endif
                            },
                            onOpenVideo: { bvid, title in
                                router.push(bvid: bvid, title: title)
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
                            },
                            onScrollOffsetChanged: { offset in
                                handlePortraitPanelScroll(offset: offset, isLandscape: isLandscape)
                            }
                        )
                    }
                }
                .id(video.bvid)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }

            // 竖屏状态下，透明悬浮的液态玻璃三按钮组覆盖在内容顶部（参考图 6）
            if !isLandscape {
                panelTabsRow(isLandscape: false)
                    .padding(.horizontal, 16)
                    .padding(.top, 0)
            }
        }
    }

    @ViewBuilder
    private func panelPage<Content: View>(tab: PlayerPanelTab, width: CGFloat, @ViewBuilder content: () -> Content) -> some View {
        let isIncoming = selectedPanel == tab
        let isOutgoing = outgoingPanel == tab && slideProgress < 0.999 && selectedPanel != tab
        let xOffset: CGFloat = {
            if isIncoming {
                return slideDirection * (1 - slideProgress) * width
            }
            if isOutgoing {
                return -slideDirection * slideProgress * width
            }
            return 0
        }()
        let opacity: Double = {
            if isIncoming { return Double(0.15 + 0.85 * slideProgress) }
            if isOutgoing { return Double(1 - slideProgress) }
            return 0
        }()

        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .offset(x: xOffset)
            .opacity(opacity)
            .allowsHitTesting(isIncoming)
            .accessibilityHidden(!isIncoming)
    }

    private var unavailableOverlay: some View {
        ContentUnavailableView {
            Label("视频暂不可用", systemImage: "exclamationmark.triangle")
        } description: {
            Text(controller.unavailableReason ?? "没有可播放的资源")
        } actions: {
            Button("重试") { controller.retry() }
                .buttonStyle(.borderedProminent)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("player.unavailable")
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

    // MARK: - 真实互动调用（点赞 / 点踩 / 投币 / 收藏 / 关注 / 下载 / 稍后再看 / 拉黑）

    private func requireSignedIn() -> AppServices? {
        guard let services else { return nil }
        guard services.account.state.isAuthenticated else {
            showLoginSheetInPlayer = true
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
            showLoginSheetInPlayer = true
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
            showLoginSheetInPlayer = true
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
            showLoginSheetInPlayer = true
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

    private func toggleFollow() async {
        guard let video, let services = requireSignedIn() else { return }
        let target = !relation.attention
        do {
            try await services.interactions.setFollowing(target, mid: video.owner.mid)
            relation.attention = target
            staffFollowState[video.owner.mid] = target
            showToast(target ? "已关注 \(video.owner.name)" : "已取消关注")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            showLoginSheetInPlayer = true
        } catch {
            showToast(AppUIState.errorMessage(for: error, fallback: "关注操作失败"))
        }
    }

    private func toggleFollowStaff(_ staff: VideoStaff) async {
        guard let services = requireSignedIn() else { return }
        let current = staffFollowState[staff.mid] ?? (staff.mid == video?.owner.mid ? relation.attention : false)
        let target = !current
        do {
            try await services.interactions.setFollowing(target, mid: staff.mid)
            staffFollowState[staff.mid] = target
            if staff.mid == video?.owner.mid {
                relation.attention = target
            }
            showToast(target ? "已关注 \(staff.name)" : "已取消关注 \(staff.name)")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            showLoginSheetInPlayer = true
        } catch {
            showToast(AppUIState.errorMessage(for: error, fallback: "关注操作失败"))
        }
    }

    private func saveCover(urlString: String?, title: String) async {
        guard let url = BilibiliConstants.normalizedHTTPSURL(from: urlString) else {
            showToast("暂无可保存的封面")
            return
        }
        showToast("正在保存封面到相册…")
        let result = await PhotoLibrarySaver.saveImages(from: [url], singleSuccessMessage: "封面已保存到相册")
        showToast(result.message)
    }

    // MARK: - 暂停态滚动收起视频 + 自动展开画中画

    private func handlePortraitPanelScroll(offset: CGFloat, isLandscape: Bool) {
        guard !isLandscape && selectedPanel != nil else { return }
        if !isPortraitVideoDismissed {
            // 仅当暂停播放且系统画中画可用时允许向上收起并自动展开画中画；画中画不可用则不支持收起
            guard !controller.isPlaying, !controller.isUnavailable, pipManager.isPiPPossible else { return }
            if offset > 28 {
                collapseVideoIntoPausedPiP()
            }
        } else if offset < -36 {
            expandPortraitVideoFromPiP(stopPiP: true)
        }
    }

    private func collapseVideoIntoPausedPiP() {
        guard !isPortraitVideoDismissed, !controller.isPlaying, !controller.isUnavailable, pipManager.isPiPPossible else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                portraitDismissDragOffset = 0
            }
            return
        }
        guard pipManager.startPiP() else {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                portraitDismissDragOffset = 0
            }
            return
        }
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            isPortraitVideoDismissed = true
            portraitDismissDragOffset = 0
        }
        #if os(iOS)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            if isPortraitVideoDismissed && (pipManager.isPiPActive || pipManager.isStartingPiP) {
                pipManager.moveLayerToBackgroundHostForCollapsedInline()
            }
        }
        #endif
    }

    private func expandPortraitVideoFromPiP(stopPiP: Bool) {
        guard isPortraitVideoDismissed else {
            if stopPiP && pipManager.isPiPActive {
                pipManager.stopPiP()
            }
            return
        }
        // 先展开内联视频容器使其恢复非零高度，待布局生效后再归位图层并关闭 PiP，避免 0x0 容器导致闪退或无法还原
        withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
            isPortraitVideoDismissed = false
            portraitDismissDragOffset = 0
        }
        #if os(iOS)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(140))
            pipManager.restoreLayerToInlineContainerIfMounted()
            if stopPiP && pipManager.isPiPActive {
                pipManager.stopPiP()
            }
        }
        #else
        if stopPiP && pipManager.isPiPActive {
            pipManager.stopPiP()
        }
        #endif
    }

    private func triggerDownload() {
        guard requireSignedIn() != nil else { return }
        showDownloadSheet = true
    }

    private func addWatchLater(_ item: Video) async {
        guard let services = requireSignedIn() else { return }
        do {
            try await services.later.setIncluded(true, video: VideoKey(item))
            showToast("已加入稍后再看")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            showLoginSheetInPlayer = true
        } catch {
            showToast(AppUIState.errorMessage(for: error, fallback: "添加稍后再看失败"))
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
        }
    }

    private func refreshVideoRelation() async {
        guard let video, let services, services.account.state.isAuthenticated else { return }
        if let rel = try? await services.interactions.relation(for: VideoKey(video)) {
            relation = rel
        }
    }

    private func applyAutoSubtitlePreference(from info: PlayInfo) {
        guard !info.subtitles.isEmpty,
              let pref = services?.settings.preferences.subtitleAutoPreference,
              pref != .off else { return }
        let matched: Subtitle?
        switch pref {
        case .off:
            matched = nil
        case .on:
            matched = info.subtitles.first
        case .withoutAI:
            matched = info.subtitles.first(where: { !$0.lan.lowercased().hasPrefix("ai-") }) ?? info.subtitles.first
        case .auto:
            matched = info.subtitles.first(where: { !$0.lan.lowercased().hasPrefix("ai-") })
                ?? info.subtitles.first(where: { $0.lan.lowercased().contains("zh") })
                ?? info.subtitles.first
        }
        if let target = matched {
            Task { await controller.selectSubtitle(target.id, using: repository) }
        }
    }

    // MARK: - 数据加载

    private func loadCurrentVideo() async {
        guard let route = router.current else { return }
        let targetBVID = route.bvid
        let reusingActivePlayback = controller.isAlreadyLoaded(bvid: targetBVID, cid: route.resume?.cid)
        partRequest = UUID()
        let request = partRequest
        pipManager.recordRouteStack(router.stack)
        defer { controller.endSourceChange(request) }

        if !reusingActivePlayback {
            controller.beginSourceChange(request)
            controller.historyRecorder.flush(.leaving)
            controller.stopAndUnload()
            controller.presentationSize = .zero
        }

        // 本地离线下载文件直播（无需联网）
        if let localURL = route.localFileURL {
            activePGCSeason = nil
            activePGCEpisode = nil
            loadError = false
            selectedPanel = nil
            video = nil
            currentCID = 0
            if !reusingActivePlayback {
                controller.load(
                    bvid: targetBVID,
                    cid: 0,
                    info: PlayInfo(url: localURL, cid: 0, quality: 80, acceptQuality: [], acceptDesc: [], subtitles: [])
                )
            }
            return
        }

        // PGC 番剧/影视播放分支（简介下方显示「前往节目」+ 本季所有集）
        if let pgcContext = route.pgcContext {
            await loadPGCVideo(route: route, context: pgcContext, request: request, reusingActivePlayback: reusingActivePlayback)
            return
        }

        activePGCSeason = nil
        activePGCEpisode = nil
        loadError = false
        staffFollowState = [:]
        relatedVideos = []
        relatedCursor = 0
        relatedVisibleLimit = Self.relatedBatchSize
        relatedIsEnd = true
        relatedLoadFailed = false
        isLoadingRelated = true
        replies = []
        replySort = services?.settings.preferences.defaultReplySort ?? .hot
        controller.isDanmakuEnabled = services?.settings.preferences.danmakuEnabled ?? true
        replyCursor = 0
        replyNextOffset = nil
        replyIsEnd = false
        replyTotalCount = 0
        replyLoadError = false
        isLoadingReplies = true
        selectedRootReply = nil

        do {
            let loadedVideo = try await repository.videoDetail(bvid: targetBVID)
            guard !Task.isCancelled, router.current?.id == route.id else { return }
            video = loadedVideo
            let page = loadedVideo.pages.first { $0.cid == route.resume?.cid }
                ?? (reusingActivePlayback ? loadedVideo.pages.first { $0.cid == controller.activeCID } : nil)
                ?? loadedVideo.pages.first
            let initialCID = page?.cid ?? loadedVideo.cid
            currentCID = initialCID
            currentPageNumber = loadedVideo.pages.count > 1 ? page?.page : nil

            danmakuController.configure(cid: initialCID, repository: repository)

            let shouldLoadStream = !controller.isAlreadyLoaded(bvid: targetBVID, cid: initialCID)

            async let infoResult: Result<PlayInfo, Error>? = {
                guard shouldLoadStream else { return nil }
                let preferredQuality = services?.settings.preferences.defaultQuality ?? 80
                do { return .success(try await repository.playInfo(bvid: targetBVID, cid: initialCID, quality: preferredQuality)) }
                catch { return .failure(error) }
            }()
            async let card = repository.memberCard(mid: loadedVideo.owner.mid)
            async let rel = repository.videoRelation(bvid: targetBVID)
            async let staffRel: [Int: Bool] = {
                guard !loadedVideo.staff.isEmpty,
                      let services,
                      services.account.state.isAuthenticated else { return [:] }
                return (try? await services.interactions.followRelations(mids: loadedVideo.staff.map(\.mid))) ?? [:]
            }()
            async let firstRelated = repository.relatedVideos(bvid: targetBVID, cursor: 0)
            async let firstRepliesResult: Result<Page<Reply>, Error> = {
                do {
                    return .success(try await repository.replies(
                        aid: loadedVideo.aid,
                        bvid: targetBVID,
                        sort: replySort,
                        cursor: 0,
                        nextOffset: nil
                    ))
                } catch {
                    return .failure(error)
                }
            }()

            if let playbackResult = await infoResult {
                guard !Task.isCancelled, router.current?.id == route.id else { return }
                if partRequest == request {
                    controller.historyRecorder.configure(
                        key: PlaybackKey(video: VideoKey(loadedVideo), cid: initialCID), services: services
                    )
                    switch playbackResult {
                    case .success(let playInfo):
                        let prefs = services?.settings.preferences
                        controller.setRate(Float(prefs?.defaultPlaybackSpeed ?? 1.0))
                        let resumeSec = (prefs?.rememberPlaybackPosition ?? true)
                            ? (route.resume?.cid == initialCID ? route.resumeSeconds : nil)
                            : nil
                        controller.load(bvid: targetBVID, cid: initialCID, info: playInfo,
                                        resumeAt: resumeSec,
                                        autoplay: prefs?.autoplay ?? true)
                        applyAutoSubtitlePreference(from: playInfo)
                    case .failure:
                        controller.load(
                            bvid: targetBVID, cid: initialCID,
                            info: PlayInfo(url: nil, cid: initialCID, quality: 80, acceptQuality: [],
                                           acceptDesc: [], subtitles: [])
                        )
                    }
                }
            } else {
                controller.historyRecorder.configure(
                    key: PlaybackKey(video: VideoKey(loadedVideo), cid: initialCID), services: services
                )
            }

            controller.endSourceChange(request)
            let loadedCard = try? await card
            let loadedRelation = try? await rel
            let loadedStaffRel = await staffRel
            guard !Task.isCancelled, router.current?.id == route.id else { return }
            memberCard = loadedCard
            relation = loadedRelation ?? VideoRelation()
            staffFollowState = loadedStaffRel
            if loadedStaffRel[loadedVideo.owner.mid] == nil {
                staffFollowState[loadedVideo.owner.mid] = relation.attention
            }

            let relPage = try? await firstRelated
            guard !Task.isCancelled, router.current?.id == route.id else { return }
            isLoadingRelated = false
            relatedVideos = relPage?.items ?? []
            relatedCursor = relPage?.next ?? 0
            relatedIsEnd = relPage?.isEnd ?? false
            relatedLoadFailed = relPage == nil

            switch await firstRepliesResult {
            case .success(let repPage):
                guard currentBVID == targetBVID else { return }
                replies = repPage.items
                replyCursor = repPage.next
                replyNextOffset = repPage.nextOffset
                replyIsEnd = repPage.isEnd
                replyTotalCount = repPage.allCount ?? repPage.items.count
                replyLoadError = false
            case .failure:
                guard currentBVID == targetBVID else { return }
                replyLoadError = true
            }
            isLoadingReplies = false
        } catch {
            guard !Task.isCancelled, router.current?.id == route.id else { return }
            isLoadingRelated = false
            isLoadingReplies = false
            loadError = true
        }
    }

    private func loadPGCVideo(route: VideoHistoryEntry, context: PGCPlaybackContext, request: UUID, reusingActivePlayback: Bool = false) async {
        guard let pgc = services?.pgc else {
            loadError = true
            return
        }
        loadError = false
        relatedVideos = []
        relatedIsEnd = true
        relatedLoadFailed = false
        isLoadingRelated = false
        replies = []
        replySort = services?.settings.preferences.defaultReplySort ?? .hot
        controller.isDanmakuEnabled = services?.settings.preferences.danmakuEnabled ?? true
        replyCursor = 0
        replyNextOffset = nil
        replyIsEnd = false
        replyTotalCount = 0
        replyLoadError = false
        isLoadingReplies = true
        selectedRootReply = nil

        do {
            let season: PGCSeason
            if let preloaded = context.season {
                season = preloaded
            } else if let sid = context.seasonID, sid > 0 {
                season = try await pgc.season(.season(sid))
            } else {
                season = try await pgc.season(.episode(context.episodeID))
            }
            guard !Task.isCancelled, router.current?.id == route.id else { return }

            let allEps = season.episodes + season.extraEpisodes
            guard let episode = allEps.first(where: { $0.id == context.episodeID }) ?? season.episodes.first else {
                loadError = true
                isLoadingReplies = false
                return
            }

            activePGCSeason = season
            activePGCEpisode = episode
            currentCID = episode.cid
            currentPageNumber = nil

            let displayVideo = Video(
                bvid: episode.bvid ?? "ep:\(episode.id)",
                aid: episode.aid ?? episode.id,
                cid: episode.cid,
                pic: episode.coverURL?.absoluteString ?? season.summary.cover?.absoluteString,
                title: "\(season.summary.title) \(episode.displayTitle)",
                pubdate: Int(episode.publishedAt?.timeIntervalSince1970 ?? 0),
                desc: season.synopsis,
                duration: episode.durationSeconds ?? 0,
                owner: Owner(mid: 0, name: season.summary.title, face: season.summary.cover?.absoluteString),
                stat: VideoStat(view: 0, danmaku: 0, reply: 0, favorite: 0, coin: 0, share: 0, like: 0),
                dimension: Dimension(width: 1920, height: 1080)
            )
            video = displayVideo
            danmakuController.configure(cid: episode.cid, repository: repository)

            if !reusingActivePlayback || !controller.isAlreadyLoaded(bvid: "ep:\(episode.id)", cid: episode.cid) {
                controller.historyRecorder.configure(
                    target: .pgc(
                        episodeID: episode.id,
                        seasonID: season.summary.id,
                        bvid: episode.bvid,
                        cid: episode.cid,
                        subType: season.summary.seasonType
                    ),
                    services: services
                )
                let preferredQuality = services?.settings.preferences.defaultQuality ?? 80
                let info = try? await pgc.playInfo(for: episode, quality: preferredQuality)
                guard !Task.isCancelled, router.current?.id == route.id, partRequest == request else { return }
                if let info {
                    controller.setRate(Float(services?.settings.preferences.defaultPlaybackSpeed ?? 1.0))
                    // 「记忆上次播放进度」开启且确实是历史条目指向的那一集时才续播。
                    let resumeSeconds = (services?.settings.preferences.rememberPlaybackPosition ?? true)
                        && context.episodeID == episode.id ? context.resumeSeconds : nil
                    controller.load(episode: episode, info: info,
                                    autoplay: services?.settings.preferences.autoplay ?? true,
                                    resumeAt: resumeSeconds)
                    applyAutoSubtitlePreference(from: info)
                } else {
                    controller.load(
                        episode: episode,
                        info: PlayInfo(url: nil, cid: episode.cid, quality: 80, acceptQuality: [], acceptDesc: [], subtitles: []),
                        autoplay: false
                    )
                }
            }

            controller.endSourceChange(request)
            if let aid = episode.aid, aid > 0 {
                if let repPage = try? await repository.replies(aid: aid, bvid: displayVideo.bvid, sort: replySort, cursor: 0, nextOffset: nil) {
                    replies = repPage.items
                    replyCursor = repPage.next
                    replyNextOffset = repPage.nextOffset
                    replyIsEnd = repPage.isEnd
                    replyTotalCount = repPage.allCount ?? repPage.items.count
                }
            }
            isLoadingReplies = false
        } catch {
            guard router.current?.id == route.id else { return }
            isLoadingReplies = false
            loadError = true
        }
    }

    private func switchPGCEpisode(_ episode: PGCEpisode) async {
        guard let season = activePGCSeason,
              let route = router.current,
              let pgc = services?.pgc,
              episode.id != activePGCEpisode?.id else { return }
        controller.historyRecorder.flush(.changingPart)
        controller.stopAndUnload()
        partRequest = UUID()
        let request = partRequest
        controller.beginSourceChange(request)
        defer { controller.endSourceChange(request) }
        activePGCEpisode = episode
        currentCID = episode.cid
        danmakuController.configure(cid: episode.cid, repository: repository)

        let displayVideo = Video(
            bvid: episode.bvid ?? "ep:\(episode.id)",
            aid: episode.aid ?? episode.id,
            cid: episode.cid,
            pic: episode.coverURL?.absoluteString ?? season.summary.cover?.absoluteString,
            title: "\(season.summary.title) \(episode.displayTitle)",
            pubdate: Int(episode.publishedAt?.timeIntervalSince1970 ?? 0),
            desc: season.synopsis,
            duration: episode.durationSeconds ?? 0,
            owner: Owner(mid: 0, name: season.summary.title, face: season.summary.cover?.absoluteString),
            stat: VideoStat(view: 0, danmaku: 0, reply: 0, favorite: 0, coin: 0, share: 0, like: 0),
            dimension: Dimension(width: 1920, height: 1080)
        )
        video = displayVideo

        let info = try? await pgc.playInfo(for: episode, quality: controller.selectedQuality)
        guard !Task.isCancelled, router.current?.id == route.id, partRequest == request else { return }
        controller.historyRecorder.configure(
            target: .pgc(
                episodeID: episode.id,
                seasonID: season.summary.id,
                bvid: episode.bvid,
                cid: episode.cid,
                subType: season.summary.seasonType
            ),
            services: services
        )
        controller.load(
            episode: episode,
            info: info ?? PlayInfo(url: nil, cid: episode.cid, quality: controller.selectedQuality, acceptQuality: [], acceptDesc: [], subtitles: []),
            autoplay: services?.settings.preferences.autoplay ?? true
        )
        controller.endSourceChange(request)
        if let aid = episode.aid, aid > 0 {
            await reloadReplies()
        }
    }

    private func switchPage(_ page: VideoPage) async {
        guard let route = router.current, let video, video.bvid == route.bvid, page.cid != currentCID else { return }
        controller.historyRecorder.flush(.changingPart)
        controller.stopAndUnload()
        partRequest = UUID()
        let request = partRequest
        controller.beginSourceChange(request)
        defer { controller.endSourceChange(request) }
        currentCID = page.cid
        currentPageNumber = page.page
        danmakuController.configure(cid: page.cid, repository: repository)
        let info = try? await repository.playInfo(bvid: route.bvid, cid: page.cid, quality: controller.selectedQuality)
        guard !Task.isCancelled, router.current?.id == route.id, partRequest == request else { return }
        controller.historyRecorder.configure(key: PlaybackKey(video: VideoKey(video), cid: page.cid), services: services)
        controller.load(bvid: route.bvid, cid: page.cid, info: info ?? PlayInfo(
            url: nil, cid: page.cid, quality: controller.selectedQuality, acceptQuality: [], acceptDesc: [], subtitles: []
        ), autoplay: services?.settings.preferences.autoplay ?? true)
    }

    private func reloadReplies() async {
        guard let video else { return }
        let targetBVID = currentBVID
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
                bvid: targetBVID,
                sort: replySort,
                cursor: 0,
                nextOffset: nil
            )
            guard currentBVID == targetBVID else { return }
            replies = page.items
            replyCursor = page.next
            replyNextOffset = page.nextOffset
            replyIsEnd = page.isEnd
            if let total = page.allCount { replyTotalCount = total }
        } catch {
            guard currentBVID == targetBVID else { return }
            replyLoadError = true
        }
    }

    private func loadMoreRelated() async {
        guard selectedPanel == .related, !isLoadingRelated, let route = router.current else { return }
        if visibleRelatedVideos.count > relatedVisibleLimit {
            relatedVisibleLimit += Self.relatedBatchSize
            return
        }
        guard !relatedIsEnd else { return }
        isLoadingRelated = true
        relatedLoadFailed = false
        let page = try? await repository.relatedVideos(bvid: route.bvid, cursor: relatedCursor)
        guard router.current?.id == route.id else { return }
        isLoadingRelated = false
        if let page {
            var knownIDs = Set(relatedVideos.map(\.id))
            relatedVideos.append(contentsOf: page.items.filter { knownIDs.insert($0.id).inserted })
            relatedIsEnd = page.isEnd || page.next <= relatedCursor
            relatedCursor = page.next
            relatedVisibleLimit += Self.relatedBatchSize
        } else {
            relatedLoadFailed = true
        }
    }

    private func loadMoreReplies() async {
        guard !isLoadingReplies, !replyIsEnd, let video else { return }
        let targetBVID = currentBVID
        isLoadingReplies = true
        defer { isLoadingReplies = false }
        if let page = try? await repository.replies(
            aid: video.aid,
            bvid: targetBVID,
            sort: replySort,
            cursor: replyCursor,
            nextOffset: replyNextOffset
        ), currentBVID == targetBVID {
            let existingIDs = Set(replies.map(\.id))
            let fresh = page.items.filter { !existingIDs.contains($0.id) }
            replies.append(contentsOf: fresh)
            replyCursor = page.next
            replyNextOffset = page.nextOffset
            replyIsEnd = page.isEnd || fresh.isEmpty
            if let total = page.allCount { replyTotalCount = total }
        }
    }

    private func copyAndToast(_ text: String, message: String) {
        VideoShareHelper.copyToPasteboard(text)
        showToast(message)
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

// MARK: - 投币确认弹窗

struct CoinActionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let video: Video
    let existingCoins: Int
    let onSubmit: (CoinAmount, Bool) async -> Bool

    @State private var selectedAmount: CoinAmount = .one
    @State private var alsoLike = true
    @State private var isSubmitting = false

    private var canGiveTwo: Bool { existingCoins == 0 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                HStack(spacing: 14) {
                    coinChoice(.one, title: "投 1 枚硬币", enabled: true)
                    coinChoice(.two, title: "投 2 枚硬币", enabled: canGiveTwo)
                }
                .padding(.top, 12)

                Toggle("同时点赞该视频", isOn: $alsoLike)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.secondarySystemFill), in: .rect(cornerRadius: 14))

                Spacer(minLength: 0)

                Button {
                    Task {
                        isSubmitting = true
                        let ok = await onSubmit(selectedAmount, alsoLike)
                        isSubmitting = false
                        if ok { dismiss() }
                    }
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            Text("确认投币")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.accentColor).interactive(), in: .capsule)
                .disabled(isSubmitting)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
            .navigationTitle("给 UP 主投币")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func coinChoice(_ amount: CoinAmount, title: String, enabled: Bool) -> some View {
        let isSelected = selectedAmount == amount
        return Button {
            selectedAmount = amount
        } label: {
            VStack(spacing: 8) {
                Image(systemName: amount == .one ? "b.circle" : "b.circle.fill")
                    .font(.system(size: 32))
                Text(title)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .background(
                isSelected ? Color.accentColor.opacity(0.16) : Color(.secondarySystemFill),
                in: .rect(cornerRadius: 16, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// Keep subtitle controls in separate view bodies so SwiftUI on iPadOS 26
/// does not instantiate one deeply nested menu type while presenting the player.
private struct PlayerSubtitleMenuContent: View {
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services: AppServices?
    let controller: PlayerController

    var body: some View {
        let subtitles = controller.playInfo?.subtitles ?? []
        if subtitles.isEmpty {
            Button("暂无可用字幕") {}.disabled(true)
        } else {
            subtitleChoice("关闭", id: nil)
            ForEach(subtitles) { subtitle in
                subtitleChoice(subtitle.lanDoc, id: subtitle.id)
            }
        }
        if let settings = services?.settings {
            Divider()
            PlayerSubtitleAppearanceMenu(settings: settings)
        }
    }

    private func subtitleChoice(_ title: String, id: Int?) -> some View {
        Button {
            Task { await controller.selectSubtitle(id, using: repository) }
        } label: {
            if controller.selectedSubtitleID == id {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

/// 播放器菜单标签的两种形态：控制栏图标态 / 更多菜单行态。
private enum PlayerMenuLabelStyle {
    case controlBar
    case menuRow
}

/// 三个菜单共用的标签视图，替代原先的 `@ViewBuilder label` 泛型闭包参数。
private struct PlayerMenuLabel: View {
    let style: PlayerMenuLabelStyle
    let title: String
    let systemImage: String
    var dimmed = false

    var body: some View {
        switch style {
        case .controlBar:
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(dimmed ? Color.white.opacity(0.5) : Color.white)
                .frame(width: 28, height: 28)
        case .menuRow:
            Label(title, systemImage: systemImage)
        }
    }
}

private struct PlayerQualityMenu: View {
    @Environment(\.videoRepository) private var repository
    let controller: PlayerController
    let style: PlayerMenuLabelStyle

    var body: some View {
        let info = controller.playInfo
        let qualities = info?.acceptQuality ?? []
        Menu {
            if qualities.isEmpty {
                Button("自动清晰度") {}.disabled(true)
            } else {
                ForEach(qualities, id: \.self) { q in
                    Button {
                        Task { await controller.switchQuality(to: q, using: repository) }
                    } label: {
                        HStack {
                            let desc = info?.desc(for: q) ?? ""
                            Text(desc.isEmpty ? "\(q)P" : desc)
                            if controller.selectedQuality == q { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        } label: {
            PlayerMenuLabel(style: style, title: "分辨率", systemImage: "sparkles.tv")
        }
    }
}

private struct PlayerSpeedMenu: View {
    let controller: PlayerController
    let style: PlayerMenuLabelStyle

    var body: some View {
        Menu {
            ForEach(PlayerController.availableRates, id: \.self) { rate in
                Button {
                    controller.setRate(rate)
                } label: {
                    HStack {
                        Text(rate == 1.0 ? "1.0x（正常）" : String(format: "%.2gx", locale: Locale.autoupdatingCurrent, rate))
                        if controller.playbackRate == rate { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            PlayerMenuLabel(style: style, title: "倍速", systemImage: "gauge.with.needle")
        }
    }
}

private struct PlayerSubtitleMenu: View {
    let controller: PlayerController
    let style: PlayerMenuLabelStyle

    var body: some View {
        Menu {
            PlayerSubtitleMenuContent(controller: controller)
        } label: {
            PlayerMenuLabel(
                style: style,
                title: "字幕",
                systemImage: "captions.bubble",
                dimmed: controller.selectedSubtitleID == nil
            )
        }
    }
}

private struct PlayerSubtitleAppearanceMenu: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Menu("字幕外观") {
            Picker("字幕外观", selection: $settings.preferences.subtitlePreset) {
                ForEach(SubtitleAppearancePreset.allCases) { preset in
                    Text(preset.label).tag(preset)
                }
            }
            .pickerStyle(.inline)
        }
    }
}

// MARK: - 离线下载画质选择弹窗

private struct DownloadQualitySheet: View {
    @Environment(\.dismiss) private var dismiss
    let key: PlaybackKey
    let title: String
    var coverURL: URL? = nil
    let services: AppServices
    let onEnqueued: (String) -> Void

    @State private var options: [DownloadOption] = []
    @State private var state: LoadState<[DownloadOption]> = .loading
    @State private var isEnqueuing = false

    var body: some View {
        NavigationStack {
            LoadableContent(state: state, retry: { Task { await loadOptions() } }) { list in
                if list.isEmpty {
                    ContentUnavailableView(
                        "暂无可下载画质",
                        systemImage: "arrow.down.circle.dotted",
                        description: Text("当前视频暂未提供可验证的完整 MP4 下载源")
                    )
                } else {
                    List(list) { option in
                        Button {
                            Task { await enqueue(option) }
                        } label: {
                            HStack {
                                Text(option.title)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if let bytes = option.estimatedBytes, bytes > 0 {
                                    Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Image(systemName: "arrow.down.circle")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .disabled(isEnqueuing)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("离线下载")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .task { await loadOptions() }
    }

    private func loadOptions() async {
        state = .loading
        do {
            options = try await services.downloads.options(for: key)
            state = .loaded(options)
        } catch {
            state = .failed
        }
    }

    private func enqueue(_ option: DownloadOption) async {
        isEnqueuing = true
        defer { isEnqueuing = false }
        do {
            _ = try await services.downloads.enqueue(key, option: option, title: title, coverURL: coverURL)
            onEnqueued("已加入离线下载（\(option.title)）")
            dismiss()
        } catch {
            onEnqueued(AppUIState.errorMessage(for: error, fallback: "创建下载任务失败"))
            dismiss()
        }
    }
}

/// 细长胶囊视频进度条（参考 Apple TV 播放器外观：无凸起滑块头，拖动时加粗，支持点按与拖动跳转）。
private struct VideoScrubberBar: View {
    let value: Double
    let total: Double
    let onScrubbingChanged: (Bool, Double) -> Void
    let onAdjust: (Double) -> Void

    @State private var isDragging = false

    private var progress: CGFloat {
        guard total > 0 else { return 0 }
        return CGFloat(min(max(value / total, 0), 1))
    }

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let barHeight: CGFloat = isDragging ? 10 : 6

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.3))
                    .frame(height: barHeight)

                Capsule()
                    .fill(.white)
                    .frame(width: max(barHeight, width * progress), height: barHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        if !isDragging {
                            withAnimation(.snappy(duration: 0.15)) { isDragging = true }
                        }
                        let ratio = min(max(gesture.location.x / width, 0), 1)
                        onScrubbingChanged(true, Double(ratio) * total)
                    }
                    .onEnded { gesture in
                        let ratio = min(max(gesture.location.x / width, 0), 1)
                        onScrubbingChanged(false, Double(ratio) * total)
                        withAnimation(.snappy(duration: 0.15)) { isDragging = false }
                    }
            )
        }
        .frame(height: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("播放进度")
        .accessibilityValue("\(Format.duration(value)) / \(Format.duration(total))")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onAdjust(10)
            case .decrement: onAdjust(-10)
            @unknown default: break
            }
        }
    }
}

// MARK: - 播放器底部控制组件（具名小类型，避免巨型内联类型在首次布局时耗尽主线程栈）

/// 播放器「更多」菜单内容。独立成具名视图，避免 Menu 的内容闭包（十余个 Button/Label）
/// 被内联进 `bottomControls` 的巨型视图类型：那会在播放器首次呈现时触发深层类型元数据反解，
/// 在 1MB 主线程栈上撞到栈保护页（EXC_BAD_ACCESS / SIGSEGV，2026-11-29 iPad 真机崩溃）。
private struct PlayerMoreMenuContent: View {
    let router: PlayerRouter
    let controller: PlayerController
    let video: Video?
    let playOrder: PlaybackOrderMode
    let isLandscape: Bool
    let isPad: Bool
    let isVerticalVideo: Bool
    let onShowQueue: () -> Void
    let onToast: (String) -> Void
    let onRequestLandscape: () -> Void
    let onDownload: () -> Void
    let onSaveCover: () -> Void
    let onSelectSettings: (PlayerSettingsTab) -> Void

    var body: some View {
        if !router.queue.isEmpty {
            Button {
                onShowQueue()
            } label: {
                Label(
                    "播放队列（\(min(router.queue.currentIndex + 1, router.queue.count).formatted())/\(router.queue.count.formatted())）",
                    systemImage: "list.bullet.rectangle"
                )
            }
            if router.queue.canStepPrevious(for: playOrder) {
                Button {
                    if let prev = router.playPreviousInQueue(mode: playOrder) {
                        onToast("已切换：\(prev.title)")
                    }
                } label: {
                    Label("上一条", systemImage: "backward.end")
                }
            }
            if router.queue.canStepNext(for: playOrder) {
                Button {
                    if let next = router.playNextInQueue(mode: playOrder) {
                        onToast("已切换：\(next.title)")
                    }
                } label: {
                    Label("下一条", systemImage: "forward.end")
                }
            }
            Divider()
        }

        if !isLandscape && !isPad && !isVerticalVideo {
            Button {
                onRequestLandscape()
            } label: {
                Label("全屏", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            Divider()
        }

        PlayerQualityMenu(controller: controller, style: .menuRow)
        PlayerSpeedMenu(controller: controller, style: .menuRow)
        PlayerSubtitleMenu(controller: controller, style: .menuRow)

        if let video, router.current?.localFileURL == nil {
            Divider()
            Button {
                onDownload()
            } label: {
                Label("离线下载", systemImage: "arrow.down.circle")
            }
            if let pic = video.pic, !pic.isEmpty {
                Button {
                    onSaveCover()
                } label: {
                    Label("保存封面", systemImage: "photo.badge.arrow.down")
                }
            }
        }

        Divider()

        Button {
            onSelectSettings(.danmaku)
        } label: {
            Label("弹幕设置", systemImage: "captions.bubble")
        }

        Button {
            onSelectSettings(.playback)
        } label: {
            Label("播放设置", systemImage: "slider.horizontal.3")
        }

        Button {
            onSelectSettings(.sponsorSegment)
        } label: {
            Label("提交片段", systemImage: "scissors")
        }
    }
}

/// 底部「简介 / 相关视频 / 评论」页签行。
private struct PlayerPanelTabsRow: View {
    let tabs: [PlayerPanelTab]
    let selected: PlayerPanelTab?
    let onSelect: (PlayerPanelTab) -> Void

    var body: some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                ForEach(tabs) { tab in
                    let isSelected = selected == tab
                    Button {
                        onSelect(tab)
                    } label: {
                        Text(tab.rawValue)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(isSelected ? .black : .white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 10)
                            .background {
                                if isSelected {
                                    Capsule().fill(.white)
                                } else {
                                    Capsule().fill(.white.opacity(0.001))
                                }
                            }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .contentShape(.capsule)
                    .glassEffect(isSelected ? .identity : .regular.interactive(), in: .capsule)
                    .accessibilityIdentifier("tab.\(tab.rawValue)")
                }
                Spacer(minLength: 0)
            }
        }
        .contentShape(.rect)
    }
}

/// 底部进度条（时间 + 可拖动进度 + 剩余时间）。
private struct PlayerScrubberBarView: View {
    let controller: PlayerController
    @Binding var scrubbingTime: Double?

    var body: some View {
        let total = max(controller.duration, 1)
        let current = min(scrubbingTime ?? controller.currentTime, total)
        let remaining = max(total - current, 0)

        HStack(spacing: 10) {
            Text(Format.duration(current))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
                .frame(minWidth: 40, alignment: .leading)

            VideoScrubberBar(
                value: current,
                total: total,
                onScrubbingChanged: { editing, time in
                    if editing {
                        if scrubbingTime == nil { controller.beginScrubbing() }
                        scrubbingTime = time
                    } else {
                        scrubbingTime = nil
                        controller.endScrubbing(at: time)
                    }
                },
                onAdjust: { delta in
                    controller.skip(by: delta)
                }
            )
            .accessibilityIdentifier("player.slider")

            Text("-\(Format.duration(remaining))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.white.opacity(0.85))
                .frame(minWidth: 46, alignment: .trailing)
        }
    }
}

#Preview {
    let router = PlayerRouter()
    router.open(SampleData.videos[0])
    return VideoPlayerScreen(router: router, pipManager: PictureInPictureManager())
        .environment(AppServices.live(persistent: false))
        .environment(AppUIState())
}
