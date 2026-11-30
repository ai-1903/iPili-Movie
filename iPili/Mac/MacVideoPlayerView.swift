#if os(macOS)
import AppKit
import AVFoundation
import SwiftUI

/// macOS 同窗原生视频播放器（批次 3 · 原生播放闭环）：
/// - 基于 `NSViewRepresentable` 承载 `AVPlayerLayer`（`PlayerSurfaceView`）
/// - 复用 `PlayerController`、`DanmakuController`、`DanmakuOverlayView`、`PlaybackHistoryRecorder`
/// - 支持普通稿件、番剧/影视（PGC）、本地离线文件、画质无缝切换、倍速、字幕、弹幕、音量、画中画、AirPlay 与窗口全屏。
struct MacVideoPlayerView: View {
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var router

    @State private var controller = PlayerController()
    @State private var danmakuController = DanmakuController()

    @State private var video: Video?
    @State private var activePGCSeason: PGCSeason?
    @State private var activePGCEpisode: PGCEpisode?
    @State private var currentCID: Int = 0
    @State private var isLoadingMetadata = false
    @State private var metadataError = false

    @State private var isHoveringVideo = false
    @State private var controlsVisible = true
    @State private var hideControlsTask: Task<Void, Never>?

    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var volume: Double = 1.0
    @State private var isMuted = false
    @State private var loadGeneration = UUID()

    private var currentRoute: VideoHistoryEntry? { router.current }

    private var displayedTitle: String {
        if let season = activePGCSeason, let ep = activePGCEpisode {
            return "\(season.summary.title) · \(ep.displayTitle)"
        }
        return video?.title ?? currentRoute?.title ?? "视频播放"
    }

    private var displayedTime: Double {
        isScrubbing ? scrubTime : controller.currentTime
    }

    private var shouldShowControls: Bool {
        controlsVisible || !controller.isPlaying || isScrubbing || controller.isUnavailable
    }

    var body: some View {
        VStack(spacing: 0) {
            videoStage
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            metadataBar
        }
        .background(Color.black)
        .focusable()
        .onKeyPress(.space) {
            controller.togglePlayPause()
            revealControlsTemporarily()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            controller.skip(by: -5)
            revealControlsTemporarily()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            controller.skip(by: 5)
            revealControlsTemporarily()
            return .handled
        }
        .onKeyPress(.escape) {
            if let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
                window.toggleFullScreen(nil)
            } else {
                leavePlayer()
            }
            return .handled
        }
        .task(id: currentRoute?.id) {
            await loadCurrentRoute()
        }
        .onChange(of: SponsorPlaybackSettings(services.settings.preferences), initial: true) { _, config in
            controller.configureSponsorPlayback(config)
        }
        .onChange(of: controller.sponsorSkipNotice) { _, notice in
            guard let notice else { return }
            uiState.showToast("已跳过 \(notice.title)")
        }
        .onAppear {
            syncDanmakuPreferences()
            controller.onPlaybackEnded = { [weak router] in
                guard let router else { return }
                let mode = services.settings.preferences.playOrder
                if !router.queue.isEmpty {
                    router.advanceQueueOnCompletion(mode: mode)
                }
            }
        }
        .onDisappear {
            hideControlsTask?.cancel()
            controller.historyRecorder.flush(.leaving)
            controller.pause()
        }
    }

    // MARK: - 视频画面与浮层控制

    private var videoStage: some View {
        ZStack {
            Color.black

            PlayerSurfaceView(controller: controller)
                .contentShape(.rect)
                .onTapGesture {
                    controller.togglePlayPause()
                    revealControlsTemporarily()
                }
                .onTapGesture(count: 2) {
                    toggleWindowFullScreen()
                }

            DanmakuOverlayView(
                playerController: controller,
                danmakuController: danmakuController,
                topInset: 54
            )

            // 字幕浮层
            if let subtitle = controller.currentSubtitleText, !subtitle.isEmpty {
                VStack {
                    Spacer()
                    Text(subtitle)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.68), in: .rect(cornerRadius: 8))
                        .padding(.horizontal, 40)
                        .padding(.bottom, shouldShowControls ? 96 : 28)
                        .animation(.easeInOut(duration: 0.2), value: shouldShowControls)
                }
                .allowsHitTesting(false)
            }

            // 左上角赞助 / 独家抢先体验水印（锚定实际视频画面左上角，不随控制栏隐藏）
            if !controller.isUnavailable {
                GeometryReader { geo in
                    let naturalSize: CGSize = {
                        if controller.presentationSize.width > 0 && controller.presentationSize.height > 0 {
                            return controller.presentationSize
                        }
                        if let dim = video?.dimension, dim.width > 0 && dim.height > 0 {
                            return CGSize(width: dim.width, height: dim.height)
                        }
                        return CGSize(width: 16, height: 9)
                    }()
                    let videoRect = aspectFitVideoRect(in: geo.size, naturalSize: naturalSize)
                    SponsorWatermarkOverlayView(
                        kind: controller.sponsorWatermark,
                        isPlaying: controller.isPlaying,
                        sessionKey: "\(currentRoute?.bvid ?? "")#\(currentCID)",
                        scale: 1.0
                    )
                    .padding(.leading, max(22, videoRect.minX + 22))
                    .padding(.top, max(22, videoRect.minY + 22))
                }
                .allowsHitTesting(false)
            }

            // 右下角内容跳过按钮（控制栏激活时淡出隐藏，消失时重新显示）
            VStack {
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    SponsorSkipButtonView(
                        segment: controller.offeredSponsorSegment,
                        isHiddenByControls: shouldShowControls || controller.isUnavailable,
                        videoDuration: controller.duration
                    ) { segment in
                        controller.jumpSponsorSegment(segment)
                    }
                    .padding(.trailing, 24)
                    .padding(.bottom, 24)
                }
            }

            // 缓冲 / 错误状态
            if isLoadingMetadata || (!controller.isReadyToPlay && !controller.isUnavailable && !metadataError) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
                    .padding(18)
                    .background(.black.opacity(0.55), in: .rect(cornerRadius: 14))
            } else if controller.isUnavailable || metadataError {
                unavailableOverlay
            }

            // 悬停 / 暂停时显示的顶底控制层
            if shouldShowControls {
                controlsOverlay
                    .transition(.opacity.animation(.easeInOut(duration: 0.18)))
            }
        }
        .clipped()
        .onHover { hovering in
            isHoveringVideo = hovering
            if hovering {
                revealControlsTemporarily()
            } else if controller.isPlaying && !isScrubbing {
                scheduleControlsHide()
            }
        }
        .onContinuousHover { phase in
            if case .active = phase {
                revealControlsTemporarily()
            }
        }
    }

    private var unavailableOverlay: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 36))
                .foregroundStyle(.yellow)
            Text(controller.unavailableReason ?? "视频暂时无法播放")
                .font(.headline)
                .foregroundStyle(.white)
            HStack(spacing: 12) {
                Button("重试") {
                    if metadataError {
                        Task { await loadCurrentRoute() }
                    } else {
                        controller.retry()
                    }
                }
                .buttonStyle(.borderedProminent)

                if let route = currentRoute, route.localFileURL == nil {
                    Button("在浏览器中打开") {
                        MacExternalLink.openVideo(bvid: route.bvid, timestamp: Int(controller.currentTime))
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(24)
        .background(.black.opacity(0.75), in: .rect(cornerRadius: 16))
    }

    // MARK: - 控制层（顶部导航 + 底部进度与菜单）

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            // 顶部栏
            HStack(spacing: 12) {
                Button {
                    leavePlayer()
                } label: {
                    Label("返回", systemImage: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.16), in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mac.player.back")

                MarqueeText(text: displayedTitle, font: .headline.weight(.semibold))
                    .foregroundStyle(.white)

                Spacer(minLength: 8)

                if controller.isPiPPossible {
                    Button {
                        controller.togglePiP()
                    } label: {
                        Image(systemName: controller.isPiPActive ? "pip.exit" : "pip.enter")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .help("画中画")
                }

                AirPlayButton()
                    .frame(width: 28, height: 28)
                    .help("隔空播放")

                if let route = currentRoute, route.localFileURL == nil {
                    Menu {
                        Button("在浏览器中打开", systemImage: "safari") {
                            MacExternalLink.openVideo(bvid: route.bvid, timestamp: Int(controller.currentTime))
                        }
                        if !route.bvid.hasPrefix("ep:") {
                            Button("复制视频链接", systemImage: "link") {
                                VideoShareHelper.copyToPasteboard(VideoShareHelper.videoURL(bvid: route.bvid).absoluteString)
                                uiState.showToast("已复制视频链接")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Button {
                    toggleWindowFullScreen()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .help("切换全屏")
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 24)
            .background(
                LinearGradient(
                    colors: [.black.opacity(0.75), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            Spacer()

            // 底部控制栏
            VStack(spacing: 10) {
                // 进度条 + 时间
                HStack(spacing: 10) {
                    Text(Format.duration(displayedTime))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(minWidth: 46, alignment: .trailing)

                    Slider(
                        value: Binding(
                            get: { displayedTime },
                            set: { newVal in
                                scrubTime = newVal
                            }
                        ),
                        in: 0...max(controller.duration, 1),
                        onEditingChanged: { editing in
                            isScrubbing = editing
                            if editing {
                                scrubTime = controller.currentTime
                                controller.beginScrubbing()
                            } else {
                                controller.endScrubbing(at: scrubTime)
                            }
                        }
                    )
                    .tint(.white)

                    Text(Format.duration(controller.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                        .frame(minWidth: 46, alignment: .leading)
                }

                // 按钮行
                HStack(spacing: 14) {
                    Button {
                        controller.togglePlayPause()
                    } label: {
                        Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .help(controller.isPlaying ? "暂停 (空格)" : "播放 (空格)")

                    Button {
                        controller.skip(by: -10)
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                    .help("后退 10 秒")

                    Button {
                        controller.skip(by: 10)
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                    .help("前进 10 秒")

                    // 音量
                    HStack(spacing: 6) {
                        Button {
                            isMuted.toggle()
                            controller.setVolume(isMuted ? 0 : Float(volume))
                        } label: {
                            Image(systemName: isMuted || volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(.white.opacity(0.9))
                                .frame(width: 22)
                        }
                        .buttonStyle(.plain)

                        Slider(value: $volume, in: 0...1)
                            .frame(width: 72)
                            .tint(.white)
                            .onChange(of: volume) { _, newValue in
                                isMuted = (newValue == 0)
                                controller.setVolume(Float(newValue))
                            }
                    }

                    Spacer()

                    // 弹幕开关
                    Button {
                        controller.isDanmakuEnabled.toggle()
                    } label: {
                        Image(systemName: controller.isDanmakuEnabled ? "captions.bubble.fill" : "captions.bubble")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(controller.isDanmakuEnabled ? Color.accentColor : .white.opacity(0.65))
                    }
                    .buttonStyle(.plain)
                    .help(controller.isDanmakuEnabled ? "关闭弹幕" : "开启弹幕")

                    // 字幕菜单
                    if let subtitles = controller.playInfo?.subtitles, !subtitles.isEmpty {
                        Menu {
                            Button {
                                Task { await controller.selectSubtitle(nil, using: repository) }
                            } label: {
                                HStack {
                                    Text("关闭字幕")
                                    if controller.selectedSubtitleID == nil {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                            Divider()
                            ForEach(subtitles) { sub in
                                Button {
                                    Task { await controller.selectSubtitle(sub.id, using: repository) }
                                } label: {
                                    HStack {
                                        Text(sub.lanDoc)
                                        if controller.selectedSubtitleID == sub.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: controller.selectedSubtitleID == nil ? "captions.bubble" : "text.bubble.fill")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(controller.selectedSubtitleID == nil ? .white.opacity(0.85) : Color.accentColor)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("字幕")
                    }

                    // 倍速菜单
                    Menu {
                        ForEach(PlayerController.availableRates, id: \.self) { rate in
                            Button {
                                controller.setRate(rate)
                            } label: {
                                HStack {
                                    Text(formatRate(rate))
                                    if controller.playbackRate == rate {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        Text(controller.playbackRate == 1.0 ? "倍速" : formatRate(controller.playbackRate))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.16), in: .capsule)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    // 画质菜单
                    if let info = controller.playInfo, !info.acceptQuality.isEmpty {
                        Menu {
                            ForEach(Array(info.acceptQuality.enumerated()), id: \.offset) { idx, qn in
                                let label = info.acceptDesc.indices.contains(idx) ? info.acceptDesc[idx] : "\(qn)"
                                Button {
                                    Task { await switchQuality(to: qn) }
                                } label: {
                                    HStack {
                                        Text(label)
                                        if controller.selectedQuality == qn {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if controller.isSwitchingQuality {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(.white)
                                }
                                Text(currentQualityLabel)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.16), in: .capsule)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(controller.isSwitchingQuality)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 16)
            .background(
                LinearGradient(
                    colors: [.clear, .black.opacity(0.82)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    // MARK: - 底部紧凑信息与选集条

    @ViewBuilder
    private var metadataBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                if let video {
                    AvatarView(assetName: video.owner.face, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayedTitle)
                            .font(.headline)
                            .lineLimit(1)
                        HStack(spacing: 10) {
                            Text(video.owner.name)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if video.stat.view > 0 {
                                VideoStatsView(playCount: video.stat.view, danmakuCount: video.stat.danmaku)
                            }
                        }
                    }
                } else {
                    Text(displayedTitle)
                        .font(.headline)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }

            if let date = video?.publishedAt ?? activePGCEpisode?.publishedAt {
                Text(Format.videoDate(date))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // 分 P 选集条
            if let pages = video?.pages, pages.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pages) { page in
                            let isCurrent = (page.cid == currentCID)
                            Button {
                                Task { await switchPage(page) }
                            } label: {
                                Text("P\(page.page) \(page.part)")
                                    .font(.caption.weight(isCurrent ? .semibold : .regular))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isCurrent ? Color.accentColor : Color.platformSecondaryFill,
                                        in: .rect(cornerRadius: 8, style: .continuous)
                                    )
                                    .foregroundStyle(isCurrent ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // PGC 番剧选集条
            if let season = activePGCSeason, season.episodes.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(season.episodes) { ep in
                            let isCurrent = (ep.id == activePGCEpisode?.id)
                            Button {
                                Task { await switchPGCEpisode(ep, in: season) }
                            } label: {
                                Text(ep.displayTitle)
                                    .font(.caption.weight(isCurrent ? .semibold : .regular))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isCurrent ? Color.accentColor : Color.platformSecondaryFill,
                                        in: .rect(cornerRadius: 8, style: .continuous)
                                    )
                                    .foregroundStyle(isCurrent ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color.platformContentBackground)
    }

    // MARK: - 播放加载与控制逻辑

    private var currentQualityLabel: String {
        guard let info = controller.playInfo else { return "清晰度" }
        let desc = info.desc(for: controller.selectedQuality)
        return desc.isEmpty ? "清晰度" : desc
    }

    private func formatRate(_ rate: Float) -> String {
        rate == floor(rate) ? "\(Int(rate)).0x" : "\(rate)x"
    }

    private func syncDanmakuPreferences() {
        danmakuController.preferences = services.settings.preferences
        danmakuController.blockedTextMatcher = { text in
            services.settings.matchesBlockedDanmaku(text)
        }
    }

    private func leavePlayer() {
        controller.historyRecorder.flush(.leaving)
        controller.pause()
        router.pop()
    }

    private func toggleWindowFullScreen() {
        NSApp.keyWindow?.toggleFullScreen(nil)
    }

    private func revealControlsTemporarily() {
        controlsVisible = true
        scheduleControlsHide()
    }

    private func scheduleControlsHide() {
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            try? await Task.sleep(for: .seconds(3.0))
            guard !Task.isCancelled else { return }
            if controller.isPlaying && !isScrubbing && !isHoveringVideo {
                controlsVisible = false
            }
        }
    }

    private func loadCurrentRoute() async {
        guard let route = currentRoute else { return }
        let requestID = UUID()
        loadGeneration = requestID
        isLoadingMetadata = true
        metadataError = false
        video = nil
        activePGCSeason = nil
        activePGCEpisode = nil
        currentCID = 0
        syncDanmakuPreferences()

        // 1. 本地下载文件
        if let localURL = route.localFileURL {
            isLoadingMetadata = false
            controller.historyRecorder.configure(key: nil, services: nil)
            controller.load(
                bvid: route.bvid,
                cid: 0,
                info: PlayInfo(url: localURL, cid: 0, quality: 80, acceptQuality: [], acceptDesc: [], subtitles: []),
                autoplay: services.settings.preferences.autoplay
            )
            return
        }

        // 2. PGC 番剧 / 影视
        if let pgcContext = route.pgcContext {
            await loadPGC(route: route, context: pgcContext, requestID: requestID)
            return
        }

        // 3. 普通 Bilibili 稿件
        do {
            let loadedVideo = try await repository.videoDetail(bvid: route.bvid)
            guard !Task.isCancelled, loadGeneration == requestID else { return }
            video = loadedVideo

            let initialCID = route.resume?.cid ?? loadedVideo.pages.first?.cid ?? loadedVideo.cid
            currentCID = initialCID
            danmakuController.configure(cid: initialCID, repository: repository)

            let playInfo = try await repository.playInfo(bvid: route.bvid, cid: initialCID, quality: nil)
            guard !Task.isCancelled, loadGeneration == requestID else { return }

            isLoadingMetadata = false
            controller.historyRecorder.configure(
                key: PlaybackKey(video: VideoKey(loadedVideo), cid: initialCID),
                services: services
            )
            controller.load(
                bvid: route.bvid,
                cid: initialCID,
                info: playInfo,
                resumeAt: route.resume?.cid == initialCID ? route.resumeSeconds : nil,
                autoplay: services.settings.preferences.autoplay
            )
        } catch {
            guard !Task.isCancelled, loadGeneration == requestID else { return }
            isLoadingMetadata = false
            metadataError = true
        }
    }

    private func loadPGC(route: VideoHistoryEntry, context: PGCPlaybackContext, requestID: UUID) async {
        guard let pgc = services.pgc else {
            isLoadingMetadata = false
            metadataError = true
            return
        }
        do {
            let season: PGCSeason
            if let existing = context.season {
                season = existing
            } else if let seasonID = context.seasonID, seasonID > 0 {
                season = try await pgc.season(.season(seasonID))
            } else {
                season = try await pgc.season(.episode(context.episodeID))
            }
            guard !Task.isCancelled, loadGeneration == requestID else { return }

            let episode = season.episodes.first(where: { $0.id == context.episodeID })
                ?? season.extraEpisodes.first(where: { $0.id == context.episodeID })
                ?? season.episodes.first

            guard let episode else {
                isLoadingMetadata = false
                metadataError = true
                return
            }

            activePGCSeason = season
            activePGCEpisode = episode
            currentCID = episode.cid
            danmakuController.configure(cid: episode.cid, repository: repository)

            let info = try await pgc.playInfo(for: episode, quality: nil)
            guard !Task.isCancelled, loadGeneration == requestID else { return }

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
            let resumeSeconds = services.settings.preferences.rememberPlaybackPosition
                && context.episodeID == episode.id ? context.resumeSeconds : nil
            isLoadingMetadata = false
            controller.load(
                episode: episode,
                info: info,
                autoplay: services.settings.preferences.autoplay,
                resumeAt: resumeSeconds
            )
        } catch {
            guard !Task.isCancelled, loadGeneration == requestID else { return }
            isLoadingMetadata = false
            metadataError = true
        }
    }

    private func switchQuality(to quality: Int) async {
        if let episode = activePGCEpisode, let pgc = services.pgc {
            await controller.switchQuality(to: quality, episode: episode, using: pgc)
        } else {
            await controller.switchQuality(to: quality, using: repository)
        }
    }

    private func switchPage(_ page: VideoPage) async {
        guard let route = currentRoute, let video, page.cid != currentCID else { return }
        controller.historyRecorder.flush(.changingPart)
        controller.pause()
        let requestID = UUID()
        loadGeneration = requestID
        currentCID = page.cid
        danmakuController.configure(cid: page.cid, repository: repository)

        if let info = try? await repository.playInfo(bvid: route.bvid, cid: page.cid, quality: controller.selectedQuality),
           !Task.isCancelled, loadGeneration == requestID {
            controller.historyRecorder.configure(
                key: PlaybackKey(video: VideoKey(video), cid: page.cid),
                services: services
            )
            controller.load(
                bvid: route.bvid,
                cid: page.cid,
                info: info,
                autoplay: services.settings.preferences.autoplay
            )
        }
    }

    private func switchPGCEpisode(_ episode: PGCEpisode, in season: PGCSeason) async {
        guard let pgc = services.pgc, episode.id != activePGCEpisode?.id else { return }
        controller.historyRecorder.flush(.changingPart)
        controller.pause()
        let requestID = UUID()
        loadGeneration = requestID
        activePGCEpisode = episode
        currentCID = episode.cid
        danmakuController.configure(cid: episode.cid, repository: repository)

        if let info = try? await pgc.playInfo(for: episode, quality: controller.selectedQuality),
           !Task.isCancelled, loadGeneration == requestID {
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
                info: info,
                autoplay: services.settings.preferences.autoplay
            )
        }
    }
}
#endif
