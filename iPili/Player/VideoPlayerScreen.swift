//
//  VideoPlayerScreen.swift
//  iPili
//
//  视频详情 / 播放器页面：
//  - 点击视频立即进入播放器；支持竖屏与横屏全屏播放。
//  - 左上角：返回（短按返回上一层级，长按显示路径返回菜单）、画中画、AirPlay、分享（系统分享/复制链接/复制时间点）。
//  - 右上角：竖屏为弹幕开关；横屏展开为发送弹幕、弹幕开关、更多菜单。
//  - 底部：小字 UP 名 + 超长渐隐滚动标题、更多（横屏展开为分辨率/倍速/字幕）、进度条、简介/相关视频/评论三按钮。
//  - 展开面板时视频仅上移/让位，不暂停或重置播放进度，并同步自适应弹幕与字幕叠层。
//

import SwiftUI

struct VideoPlayerScreen: View {
    @Environment(\.videoRepository) private var repository
    @Bindable var router: PlayerRouter

    @State private var controller = PlayerController()
    @State private var danmakuController = DanmakuController()

    @State private var video: Video?
    @State private var currentCID: Int = 0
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

    @State private var selectedPanel: PlayerPanelTab? = nil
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
                    ContentUnavailableView {
                        Label("加载视频失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("请稍后重试")
                    } actions: {
                        Button("重试") { Task { await loadCurrentVideo() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .environment(\.colorScheme, .dark)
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
        .task(id: currentBVID) {
            await loadCurrentVideo()
        }
        .onDisappear {
            controller.pause()
        }
        .alert("发送弹幕", isPresented: $showDanmakuComposerHint) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("登录后即可发送弹幕，该功能将在后续阶段接入。")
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
            // 竖屏展开面板时，视频平滑上移到顶部区域
            return min(size.width * 9.0 / 16.0 + 72, size.height * 0.40)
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

                // 2. 弹幕渲染层（位于画面之上、字幕和控件之下）
                if !controller.isUnavailable {
                    DanmakuOverlayView(
                        playerController: controller,
                        danmakuController: danmakuController,
                        topInset: isLandscape ? 16 : (panelOpen ? 12 : 60)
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
                            .padding(.bottom, showControls ? 140 : 28)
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

            // 7. 竖屏展开面板区域（固定在视频下方）
            if !isLandscape && panelOpen {
                panelSection(isLandscape: false)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.3), value: selectedPanel)
    }

    // MARK: - 控件叠层

    @ViewBuilder
    private func controlsOverlay(isLandscape: Bool, panelOpen: Bool) -> some View {
        VStack(spacing: 0) {
            topBar(isLandscape: isLandscape)
                .padding(.horizontal, 16)
                .padding(.top, isLandscape ? 12 : 8)

            if isLandscape && panelOpen {
                // 横屏展开面板：顶部栏下方直接固定三按钮 + 面板内容
                panelTabsRow
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                panelSection(isLandscape: true)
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

    // MARK: - 顶部栏

    private func topBar(isLandscape: Bool) -> some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                // 左上角：返回（短按返回上一层，长按显示路径返回菜单）
                backPathButton

                // 画中画 + AirPlay + 分享 连体胶囊
                HStack(spacing: 14) {
                    Button {
                        controller.togglePiP()
                    } label: {
                        Image(systemName: controller.isPiPActive ? "pip.exit" : "pip.enter")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.white.opacity(controller.isPiPPossible ? 1 : 0.5))
                    }
                    .accessibilityLabel("画中画")
                    .accessibilityIdentifier("player.pip")

                    AirPlayButton()
                        .frame(width: 24, height: 24)
                        .accessibilityLabel("隔空播放")

                    if let video {
                        shareMenu(for: video) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                        }
                        .accessibilityLabel("分享")
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .glassEffect(.regular.interactive(), in: .capsule)

                Spacer()

                // 右上角：竖屏弹幕开关；横屏展开为 发送弹幕 / 弹幕开关 / 更多菜单
                if isLandscape {
                    HStack(spacing: 14) {
                        Button {
                            showDanmakuComposerHint = true
                        } label: {
                            Image(systemName: "text.bubble")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.white)
                        }
                        .accessibilityLabel("发送弹幕")
                        .accessibilityIdentifier("player.sendDanmaku")

                        danmakuToggleButton

                        moreMenuButton(asIconOnly: true)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .glassEffect(.regular.interactive(), in: .capsule)
                } else {
                    danmakuToggleButton
                        .frame(width: 40, height: 40)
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
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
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
                .font(.body.weight(.medium))
                .foregroundStyle(controller.isDanmakuEnabled ? Color.white : Color.white.opacity(0.38))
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
                        .frame(width: 52, height: 52)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("快退 10 秒")

                Button {
                    controller.togglePlayPause()
                } label: {
                    if controller.isSwitchingQuality {
                        ProgressView()
                            .tint(.white)
                            .frame(width: 72, height: 72)
                    } else {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.white)
                            .frame(width: 72, height: 72)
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
                        .frame(width: 52, height: 52)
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

    /// 横屏右下角：分辨率、倍速、字幕三枚按钮胶囊。
    private var landscapeBottomTrailingControls: some View {
        HStack(spacing: 14) {
            qualityMenu {
                Image(systemName: "sparkles.tv")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
            }
            .accessibilityLabel("清晰度")
            .accessibilityIdentifier("player.quality")

            speedMenu {
                Image(systemName: "gauge.with.needle")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
            }
            .accessibilityLabel("倍速")
            .accessibilityIdentifier("player.speed")

            subtitleMenu {
                Image(systemName: "captions.bubble")
                    .font(.body.weight(.medium))
                    .foregroundStyle(controller.selectedSubtitleID != nil ? Color.white : Color.white.opacity(0.5))
            }
            .accessibilityLabel("字幕")
            .accessibilityIdentifier("player.subtitle")
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    /// 竖屏右下角 / 横屏右上角更多菜单：包含分辨率、倍速、字幕。
    @ViewBuilder
    private func moreMenuButton(asIconOnly: Bool) -> some View {
        Menu {
            qualityMenu { Label("分辨率", systemImage: "sparkles.tv") }
            speedMenu { Label("倍速", systemImage: "gauge.with.needle") }
            subtitleMenu { Label("字幕", systemImage: "captions.bubble") }
        } label: {
            if asIconOnly {
                Image(systemName: "gear")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.white)
            } else {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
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

    // MARK: - 固定三按钮（简介 / 相关视频 / 评论）

    private var panelTabsRow: some View {
        HStack(spacing: 10) {
            ForEach(PlayerPanelTab.allCases) { tab in
                let isSelected = selectedPanel == tab
                Button {
                    withAnimation(.snappy(duration: 0.28)) {
                        selectedPanel = isSelected ? nil : tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isSelected ? .black : .white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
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

    // MARK: - 展开面板内容

    @ViewBuilder
    private func panelSection(isLandscape: Bool) -> some View {
        VStack(spacing: 0) {
            if !isLandscape {
                panelTabsRow
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }

            if let video, let panel = selectedPanel {
                switch panel {
                case .info:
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
                case .related:
                    PlayerRelatedPanel(
                        videos: relatedVideos,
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
                case .comments:
                    PlayerCommentsPanel(
                        video: video,
                        currentPage: currentPageNumber,
                        currentTime: controller.currentTime,
                        relation: $relation,
                        replies: replies,
                        totalCount: replyTotalCount,
                        sortMode: replySort,
                        isLoadingMore: isLoadingReplies,
                        isEnd: replyIsEnd,
                        onChangeSort: { newSort in
                            guard newSort != replySort else { return }
                            replySort = newSort
                            Task { await reloadReplies() }
                        },
                        onCopyLink: { urlString in
                            copyAndToast(urlString, message: "已复制链接")
                        },
                        onLoadMore: {
                            Task { await loadMoreReplies() }
                        }
                    )
                }
            }
        }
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

    // MARK: - 数据加载（切换视频时重置列表游标，展开面板不触发重新加载）

    private func loadCurrentVideo() async {
        guard !currentBVID.isEmpty else { return }
        loadError = false
        relatedVideos = []
        relatedCursor = 0
        relatedIsEnd = false
        replies = []
        replyCursor = 0
        replyNextOffset = nil
        replyIsEnd = false
        replyTotalCount = 0

        do {
            let loadedVideo = try await repository.videoDetail(bvid: currentBVID)
            video = loadedVideo
            let initialCID = loadedVideo.pages.first?.cid ?? loadedVideo.cid
            currentCID = initialCID
            currentPageNumber = loadedVideo.pages.count > 1 ? (loadedVideo.pages.first?.page ?? 1) : nil

            // 启动弹幕分片拉取
            danmakuController.configure(cid: initialCID, repository: repository)

            async let info = repository.playInfo(bvid: currentBVID, cid: initialCID, quality: nil)
            async let card = repository.memberCard(mid: loadedVideo.owner.mid)
            async let rel = repository.videoRelation(bvid: currentBVID)
            async let firstRelated = repository.relatedVideos(bvid: currentBVID, cursor: 0)
            async let firstReplies = repository.replies(
                aid: loadedVideo.aid,
                bvid: currentBVID,
                sort: replySort,
                cursor: 0,
                nextOffset: nil
            )

            let playInfo = try await info
            controller.load(bvid: currentBVID, cid: initialCID, info: playInfo)

            memberCard = try? await card
            relation = (try? await rel) ?? VideoRelation()

            if let relPage = try? await firstRelated {
                relatedVideos = relPage.items
                relatedCursor = relPage.next
                relatedIsEnd = relPage.isEnd
            }
            if let repPage = try? await firstReplies {
                replies = repPage.items
                replyCursor = repPage.next
                replyNextOffset = repPage.nextOffset
                replyIsEnd = repPage.isEnd
                replyTotalCount = repPage.allCount ?? repPage.items.count
            }
        } catch {
            loadError = true
        }
    }

    private func switchPage(_ page: VideoPage) async {
        guard page.cid != currentCID, !currentBVID.isEmpty else { return }
        currentCID = page.cid
        currentPageNumber = page.page
        danmakuController.configure(cid: page.cid, repository: repository)
        if let info = try? await repository.playInfo(bvid: currentBVID, cid: page.cid, quality: controller.selectedQuality) {
            controller.load(bvid: currentBVID, cid: page.cid, info: info)
        }
    }

    private func reloadReplies() async {
        guard let video else { return }
        isLoadingReplies = true
        defer { isLoadingReplies = false }
        replies = []
        replyCursor = 0
        replyNextOffset = nil
        replyIsEnd = false
        if let page = try? await repository.replies(
            aid: video.aid,
            bvid: currentBVID,
            sort: replySort,
            cursor: 0,
            nextOffset: nil
        ) {
            replies = page.items
            replyCursor = page.next
            replyNextOffset = page.nextOffset
            replyIsEnd = page.isEnd
            if let total = page.allCount { replyTotalCount = total }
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
        isLoadingReplies = true
        defer { isLoadingReplies = false }
        if let page = try? await repository.replies(
            aid: video.aid,
            bvid: currentBVID,
            sort: replySort,
            cursor: replyCursor,
            nextOffset: replyNextOffset
        ) {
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
