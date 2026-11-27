//
//  VideoPlayerScreen.swift
//  iPili
//
//  视频详情 / 播放器页面：
//  - 更大标准规格按钮（顶部 44pt 胶囊/圆形、面板 Tab 标准大胶囊）、分享图标视觉居中。
//  - 展开面板时按钮紧贴视频底端（间距减半、无行背景色）；三面板保活以保留各自滚动位置，
//    切换时按左右顺序做非线性滑动过渡（不渲染中间页）。
//  - 加载失败页面保留左上角返回按钮，且播放流失败不阻断详情与评论区。
//  - 点击评论弹出 Medium -> Large Detent 嵌套评论 Sheet。
//

import SwiftUI

struct VideoPlayerScreen: View {
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var router: PlayerRouter

    @State private var controller = PlayerController()
    @State private var danmakuController = DanmakuController()

    @State private var video: Video?
    @State private var currentCID: Int = 0
    @State private var partRequest = UUID()
    @State private var currentPageNumber: Int? = nil
    @State private var memberCard: MemberCard?
    @State private var relation = VideoRelation()

    @State private var relatedVideos: [Video] = []
    @State private var relatedCursor = 0
    @State private var relatedIsEnd = false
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
    @State private var showDanmakuComposerHint = false
    @State private var toastMessage: String? = nil

    private var currentBVID: String { router.current?.bvid ?? "" }

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height

            ZStack {
                Color.black.ignoresSafeArea()

                if loadError {
                    errorView(isLandscape: isLandscape)
                } else {
                    mainLayout(size: proxy.size, safeArea: proxy.safeAreaInsets, isLandscape: isLandscape)
                }

                if let toastMessage {
                    VStack {
                        Text(toastMessage)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(.ultraThinMaterial, in: .capsule)
                            .padding(.top, 64)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(selectedPanel == nil)
        .task(id: router.current?.id) {
            await loadCurrentVideo()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { controller.historyRecorder.flush(.background) }
        }
        .onChange(of: services?.accountGeneration) { _, _ in
            guard let video, currentCID > 0 else { return }
            controller.historyRecorder.configure(key: PlaybackKey(video: VideoKey(video), cid: currentCID), services: services)
        }
        .onDisappear {
            controller.historyRecorder.flush(.leaving)
            if !controller.isPiPActive { controller.pause() }
        }
        .sheet(item: $selectedRootReply) { root in
            if let video {
                ReplyDetailSheet(aid: video.aid, rootReply: root)
            }
        }
        .alert("发送弹幕", isPresented: $showDanmakuComposerHint) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("登录后即可发送弹幕，该功能将在后续阶段接入。")
        }
    }

    // MARK: - 加载失败页（保留左上角返回按钮）

    private func errorView(isLandscape: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            ContentUnavailableView {
                Label("加载视频失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text("请稍后重试，或返回上一页")
            } actions: {
                Button("重试") { Task { await loadCurrentVideo() } }
                    .buttonStyle(.borderedProminent)
            }
            .environment(\.colorScheme, .dark)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            backPathButton
                .padding(.horizontal, 16)
                .padding(.top, isLandscape ? 12 : 8)
        }
    }

    // MARK: - 主布局（保证 PlayerSurfaceView 稳定在树中，切换面板不重建、不暂停）

    @ViewBuilder
    private func mainLayout(size: CGSize, safeArea: EdgeInsets, isLandscape: Bool) -> some View {
        let panelOpen = selectedPanel != nil
        let videoHeight: CGFloat = {
            if isLandscape || !panelOpen {
                return size.height
            }
            // 竖屏展开面板时，视频上移并收紧底端间距（使三按钮距视频底端距离减半）
            return min(size.width * 9.0 / 16.0 + 28, size.height * 0.34)
        }()

        VStack(spacing: 0) {
            ZStack {
                // 1. 稳定存在的视频渲染层
                PlayerSurfaceView(controller: controller)
                    .contentShape(.rect)
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            if panelOpen {
                                selectedPanel = nil
                                showControls = true
                            } else {
                                showControls.toggle()
                            }
                        }
                    }
                    .accessibilityIdentifier("player.surface")

                // 2. 弹幕渲染层
                if !controller.isUnavailable {
                    DanmakuOverlayView(
                        playerController: controller,
                        danmakuController: danmakuController,
                        topInset: isLandscape ? 16 : (panelOpen ? 10 : 64)
                    )
                }

                // 3. 字幕叠层
                if let subtitle = controller.currentSubtitleText, !panelOpen {
                    VStack {
                        Spacer()
                        Text(subtitle)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.65), in: .rect(cornerRadius: 6))
                            .padding(.horizontal, 24)
                            .padding(.bottom, showControls ? 148 : 28)
                    }
                    .allowsHitTesting(false)
                }

                // 4. 播放不可用状态
                if controller.isUnavailable {
                    unavailableOverlay
                }

                // 5. 面板打开时的背景暗化（横屏下覆盖全屏视频）
                if isLandscape && panelOpen {
                    Color.black.opacity(0.72)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }

                // 6. 控件叠层
                if showControls || panelOpen {
                    controlsOverlay(isLandscape: isLandscape, panelOpen: panelOpen)
                }
            }
            .frame(width: size.width, height: videoHeight)
            .clipped()

            // 7. 竖屏展开面板区域（无额外行背景色，按钮紧贴视频底端）
            if !isLandscape && panelOpen {
                panelSection(isLandscape: false, containerWidth: size.width)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.3), value: panelOpen)
    }

    // MARK: - 控件叠层

    @ViewBuilder
    private func controlsOverlay(isLandscape: Bool, panelOpen: Bool) -> some View {
        VStack(spacing: 0) {
            topBar(isLandscape: isLandscape)
                .padding(.horizontal, 16)
                .padding(.top, isLandscape ? 12 : 8)

            if isLandscape && panelOpen {
                panelTabsRow
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                GeometryReader { geo in
                    panelSection(isLandscape: true, containerWidth: geo.size.width)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Spacer(minLength: 8)

                if !controller.isUnavailable {
                    centerPlaybackControls
                }

                Spacer(minLength: 8)

                if !panelOpen {
                    bottomControls(isLandscape: isLandscape)
                        .padding(.horizontal, isLandscape ? 20 : 16)
                        .padding(.bottom, isLandscape ? 16 : 20)
                }
            }
        }
    }

    // MARK: - 顶部栏（标准 44pt 规格，分享图标视觉居中）

    private func topBar(isLandscape: Bool) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                backPathButton

                // 画中画 + AirPlay + 分享 连体胶囊（44pt 标准高度）
                HStack(spacing: 16) {
                    Button {
                        controller.togglePiP()
                    } label: {
                        Image(systemName: controller.isPiPActive ? "pip.exit" : "pip.enter")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(.white.opacity(controller.isPiPPossible ? 1 : 0.5))
                            .frame(width: 28, height: 28)
                    }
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

                if isLandscape {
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

                        moreMenuButton(asIconOnly: true)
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
        VStack(alignment: .leading, spacing: 12) {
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

                if isLandscape {
                    landscapeBottomTrailingControls
                } else {
                    moreMenuButton(asIconOnly: false)
                }
            }

            scrubberBar

            panelTabsRow
        }
    }

    private var landscapeBottomTrailingControls: some View {
        HStack(spacing: 16) {
            qualityMenu {
                Image(systemName: "sparkles.tv")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("清晰度")
            .accessibilityIdentifier("player.quality")

            speedMenu {
                Image(systemName: "gauge.with.needle")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("倍速")
            .accessibilityIdentifier("player.speed")

            subtitleMenu {
                Image(systemName: "captions.bubble")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(controller.selectedSubtitleID != nil ? Color.white : Color.white.opacity(0.5))
                    .frame(width: 28, height: 28)
            }
            .accessibilityLabel("字幕")
            .accessibilityIdentifier("player.subtitle")
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    @ViewBuilder
    private func moreMenuButton(asIconOnly: Bool) -> some View {
        Menu {
            qualityMenu { Label("分辨率", systemImage: "sparkles.tv") }
            speedMenu { Label("倍速", systemImage: "gauge.with.needle") }
            subtitleMenu { Label("字幕", systemImage: "captions.bubble") }
        } label: {
            if asIconOnly {
                Image(systemName: "gear")
                    .font(.system(size: 19, weight: .medium))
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

    private func qualityMenu<LabelView: View>(@ViewBuilder label: () -> LabelView) -> some View {
        let info = controller.playInfo
        let qualities = info?.acceptQuality ?? []
        return Menu {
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
            label()
        }
    }

    private func speedMenu<LabelView: View>(@ViewBuilder label: () -> LabelView) -> some View {
        Menu {
            ForEach(PlayerController.availableRates, id: \.self) { rate in
                Button {
                    controller.setRate(rate)
                } label: {
                    HStack {
                        Text(rate == 1.0 ? "1.0x（正常）" : String(format: "%.2gx", rate))
                        if controller.playbackRate == rate { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            label()
        }
    }

    private func subtitleMenu<LabelView: View>(@ViewBuilder label: () -> LabelView) -> some View {
        let subs = controller.playInfo?.subtitles ?? []
        return Menu {
            if subs.isEmpty {
                Button("暂无可用字幕") {}.disabled(true)
            } else {
                Button {
                    Task { await controller.selectSubtitle(nil, using: repository) }
                } label: {
                    HStack {
                        Text("关闭")
                        if controller.selectedSubtitleID == nil { Image(systemName: "checkmark") }
                    }
                }
                ForEach(subs) { sub in
                    Button {
                        Task { await controller.selectSubtitle(sub.id, using: repository) }
                    } label: {
                        HStack {
                            Text(sub.lanDoc)
                            if controller.selectedSubtitleID == sub.id { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        } label: {
            label()
        }
    }

    private var scrubberBar: some View {
        let total = max(controller.duration, 1)
        let current = min(scrubbingTime ?? controller.currentTime, total)
        let remaining = max(total - current, 0)

        return HStack(spacing: 10) {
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

    // MARK: - 固定三按钮（更大标准规格、无行背景色、支持左右非线性滑动切换）

    private var panelTabsRow: some View {
        HStack(spacing: 12) {
            ForEach(PlayerPanelTab.allCases) { tab in
                let isSelected = selectedPanel == tab
                Button {
                    selectPanelTab(tab)
                } label: {
                    Text(tab.rawValue)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isSelected ? .black : .white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background {
                            if isSelected {
                                Capsule().fill(.white)
                            }
                        }
                        .glassEffect(isSelected ? .identity : .regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab.\(tab.rawValue)")
            }
            Spacer(minLength: 0)
        }
    }

    private func selectPanelTab(_ tab: PlayerPanelTab) {
        if selectedPanel == tab {
            withAnimation(.snappy(duration: 0.28)) {
                selectedPanel = nil
                outgoingPanel = nil
                slideProgress = 1
            }
            return
        }

        if let old = selectedPanel {
            // 仅判定左右关系（不渲染中间页）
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

    // MARK: - 展开面板内容（三面板同时挂载以保留各自滚动位置，切换时仅左右滑动当前与离场面板）

    @ViewBuilder
    private func panelSection(isLandscape: Bool, containerWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            if !isLandscape {
                panelTabsRow
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 8)
            }

            if let video {
                ZStack {
                    panelPage(tab: .info, width: containerWidth) {
                        PlayerInfoPanel(
                            video: video,
                            memberCard: memberCard,
                            relation: $relation,
                            currentCID: currentCID,
                            isLandscape: isLandscape,
                            onRestart: { controller.restartFromBeginning() },
                            onSelectPage: { page in
                                Task { await switchPage(page) }
                            }
                        )
                    }

                    panelPage(tab: .related, width: containerWidth) {
                        PlayerRelatedPanel(
                            videos: relatedVideos.filter { services?.settings.blocks($0.owner.name, in: .creators) != true },
                            isLoadingMore: isLoadingRelated,
                            isEnd: relatedIsEnd,
                            isLandscape: isLandscape,
                            onSelect: { nextVideo in
                                router.push(nextVideo)
                            },
                            onLoadMore: {
                                Task { await loadMoreRelated() }
                            }
                        )
                    }

                    panelPage(tab: .comments, width: containerWidth) {
                        PlayerCommentsPanel(
                            video: video,
                            currentPage: currentPageNumber,
                            currentTime: controller.currentTime,
                            relation: $relation,
                            replies: services?.settings.visibleReplies(replies) ?? replies,
                            totalCount: replyTotalCount,
                            sortMode: replySort,
                            isLoadingMore: isLoadingReplies,
                            isEnd: replyIsEnd,
                            loadError: replyLoadError,
                            onChangeSort: { newSort in
                                guard newSort != replySort else { return }
                                replySort = newSort
                                Task { await reloadReplies() }
                            },
                            onCopyLink: { urlString in
                                copyAndToast(urlString, message: "已复制链接")
                            },
                            onRetry: {
                                Task { await reloadReplies() }
                            },
                            onSelectReply: { reply in
                                selectedRootReply = reply
                            },
                            onLoadMore: {
                                Task { await loadMoreReplies() }
                            }
                        )
                    }
                }
                .id(video.bvid)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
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
            Text("没有可播放的资源")
        } actions: {
            Button("重试") { controller.retry() }
                .buttonStyle(.borderedProminent)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityIdentifier("player.unavailable")
    }

    // MARK: - 数据加载（切换视频时重置列表游标，播放流与评论错误彼此隔离）

    private func loadCurrentVideo() async {
        guard let route = router.current else { return }
        let targetBVID = route.bvid
        partRequest = UUID()
        let request = partRequest
        controller.historyRecorder.flush(.leaving)
        controller.pause()

        loadError = false
        relatedVideos = []
        relatedCursor = 0
        relatedIsEnd = false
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
            let page = loadedVideo.pages.first { $0.cid == route.resume?.cid } ?? loadedVideo.pages.first
            let initialCID = page?.cid ?? loadedVideo.cid
            currentCID = initialCID
            currentPageNumber = loadedVideo.pages.count > 1 ? page?.page : nil

            danmakuController.configure(cid: initialCID, repository: repository)

            async let infoResult: Result<PlayInfo, Error> = {
                do { return .success(try await repository.playInfo(bvid: targetBVID, cid: initialCID, quality: nil)) }
                catch { return .failure(error) }
            }()
            async let card = repository.memberCard(mid: loadedVideo.owner.mid)
            async let rel = repository.videoRelation(bvid: targetBVID)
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

            let playbackResult = await infoResult
            guard !Task.isCancelled, router.current?.id == route.id else { return }
            if partRequest == request {
                controller.historyRecorder.configure(
                    key: PlaybackKey(video: VideoKey(loadedVideo), cid: initialCID), services: services
                )
                switch playbackResult {
                case .success(let playInfo):
                    controller.load(bvid: targetBVID, cid: initialCID, info: playInfo,
                                    resumeAt: route.resume?.cid == initialCID ? route.resumeSeconds : nil,
                                    autoplay: services?.settings.preferences.autoplay ?? true)
                case .failure:
                    // 播放流获取失败时仍展示详情与评论。
                    controller.load(
                        bvid: targetBVID, cid: initialCID,
                        info: PlayInfo(url: nil, cid: initialCID, quality: 80, acceptQuality: [],
                                       acceptDesc: [], subtitles: [])
                    )
                }
            }

            let loadedCard = try? await card
            let loadedRelation = try? await rel
            guard !Task.isCancelled, router.current?.id == route.id else { return }
            memberCard = loadedCard
            relation = loadedRelation ?? VideoRelation()

            if let relPage = try? await firstRelated, currentBVID == targetBVID {
                relatedVideos = relPage.items
                relatedCursor = relPage.next
                relatedIsEnd = relPage.isEnd
            }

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
            guard currentBVID == targetBVID else { return }
            isLoadingReplies = false
            loadError = true
        }
    }

    private func switchPage(_ page: VideoPage) async {
        guard let route = router.current, let video, video.bvid == route.bvid, page.cid != currentCID else { return }
        controller.historyRecorder.flush(.changingPart)
        controller.pause()
        partRequest = UUID()
        let request = partRequest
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
        guard !isLoadingRelated, !relatedIsEnd, !currentBVID.isEmpty else { return }
        isLoadingRelated = true
        defer { isLoadingRelated = false }
        if let page = try? await repository.relatedVideos(bvid: currentBVID, cursor: relatedCursor) {
            relatedVideos.append(contentsOf: page.items)
            relatedCursor = page.next
            relatedIsEnd = page.isEnd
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

#Preview {
    let router = PlayerRouter()
    router.open(SampleData.videos[0])
    return VideoPlayerScreen(router: router)
}
