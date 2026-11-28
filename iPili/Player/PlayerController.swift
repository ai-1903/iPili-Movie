//
//  PlayerController.swift
//  iPili
//
//  封装 AVPlayer 与 AVPictureInPictureController 状态。
//  支持带防盗链请求头的 AVURLAsset 播放、备用流自动容灾、清晰度无缝切换（保进度/倍速）、
//  多倍速播放与按需字幕加载。
//

import AVFoundation
import AVKit
import Combine
import Observation

@Observable
@MainActor
final class PlayerController: NSObject {
    let player = AVPlayer()

    var isPlaying = false
    /// 视频流已就绪且 AVPlayer 真正处于播放状态（非缓冲等待期），供弹幕层避免起播闪烁。
    var isReadyToPlay = false
    var isActuallyPlaying = false
    var currentTime: Double = 0
    var duration: Double = 0
    var isUnavailable = false
    var unavailableReason: String? = nil
    var isSwitchingQuality = false {
        didSet { onLiveTextStateChanged?() }
    }

    var playbackRate: Float = 1.0
    var selectedQuality: Int = 80
    var isDanmakuEnabled = true {
        didSet {
            if oldValue != isDanmakuEnabled { onLiveTextStateChanged?() }
        }
    }
    var selectedSubtitleID: Int? = nil
    var isLoadingSubtitle = false
    var playInfo: PlayInfo?

    /// 每次手动 seek、从头播放或切换视频时自增，用于通知弹幕引擎立即重同步。
    var seekGeneration: Int = 0

    var isPiPPossible = false
    var isPiPActive = false {
        didSet {
            if oldValue != isPiPActive { onLiveTextStateChanged?() }
        }
    }
    var presentationSize: CGSize = .zero

    /// 当前已装载的视频标识，供画中画还原 VideoPlayerScreen 时判断是否复用现有播放进度而免重载。
    private(set) var activeBVID: String?
    private(set) var activeCID: Int = 0

    func isAlreadyLoaded(bvid: String, cid: Int? = nil) -> Bool {
        guard !isUnavailable, let activeBVID, activeBVID == bvid else { return false }
        if let cid, cid > 0 {
            return activeCID == cid
        }
        return true
    }

    let historyRecorder = PlaybackHistoryRecorder()
    @ObservationIgnored private var endCancellable: AnyCancellable?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusCancellable: AnyCancellable?
    @ObservationIgnored private var rateCancellable: AnyCancellable?
    @ObservationIgnored var onManualPiPStarted: (() -> Void)?
    @ObservationIgnored var onPiPStopped: (() -> Void)?
    @ObservationIgnored var onRestorePiP: ((@escaping @Sendable (Bool) -> Void) -> Void)?
    @ObservationIgnored var onPlaybackEnded: (() -> Void)?
    @ObservationIgnored private var manualPiPRequested = false
    @ObservationIgnored private var pipAvailability: NSKeyValueObservation?
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var loadedKey: String?
    @ObservationIgnored private var loadedBVID: String?
    @ObservationIgnored private var loadedCID: Int = 0
    @ObservationIgnored private var isScrubbing = false
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var pendingSourceRequest: UUID?
    @ObservationIgnored var onLiveTextStateChanged: (() -> Void)?

    var canAnalyzePausedFrame: Bool {
        !isDanmakuEnabled && !isPiPActive && !isScrubbing && !isSeeking
            && pendingSourceRequest == nil && !isSwitchingQuality
            && pendingSeekTime == nil && isReadyToPlay && !isUnavailable
            && player.timeControlStatus == .paused
    }
    @ObservationIgnored private var pendingSeekTime: Double?
    @ObservationIgnored private var shouldResumeAfterLoad = true
    @ObservationIgnored private var candidateURLs: [URL] = []
    @ObservationIgnored private var candidateIndex = 0

    static let availableRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]

    override init() {
        super.init()
        configureAudioSession()
        installObservers()
    }

    deinit {
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
        }
    }

    var currentSubtitleText: String? {
        guard let id = selectedSubtitleID,
              let sub = playInfo?.subtitles.first(where: { $0.id == id }),
              !sub.cues.isEmpty else { return nil }
        return Self.findCueText(in: sub.cues, at: currentTime)
    }

    func load(bvid: String, cid: Int, info: PlayInfo, resumeAt seconds: Int? = nil, autoplay: Bool = true, unavailableReason: String? = nil) {
        let key = "\(bvid)#\(cid)"
        guard loadedKey != key || isUnavailable || seconds != nil || !isPlaying else { return }
        loadedKey = key
        loadedBVID = bvid
        loadedCID = cid
        activeBVID = bvid
        activeCID = cid
        playInfo = info
        selectedQuality = info.quality
        selectedSubtitleID = nil
        self.unavailableReason = unavailableReason
        isUnavailable = false
        pendingSeekTime = seconds.flatMap { $0 > 0 ? Double($0) : nil }
        shouldResumeAfterLoad = autoplay
        seekGeneration &+= 1
        startWithCandidates(info.candidateURLs)
    }

    func retry() {
        pendingSeekTime = currentTime > 1 ? currentTime : nil
        startWithCandidates(playInfo?.candidateURLs ?? [])
    }

    /// 切换清晰度并保持当前播放进度、倍速与播放态。
    func switchQuality(to quality: Int, using repository: any VideoRepository) async {
        guard let bvid = loadedBVID, !bvid.hasPrefix("ep:") else { return }
        let cid = loadedCID
        await switchQuality(to: quality) {
            try await repository.playInfo(bvid: bvid, cid: cid, quality: quality)
        }
    }

    func load(episode: PGCEpisode, info: PlayInfo, autoplay: Bool = true, unavailableReason: String? = nil) {
        let targetCID = info.cid > 0 ? info.cid : episode.cid
        historyRecorder.configure(key: nil, services: nil)
        load(bvid: "ep:\(episode.id)", cid: targetCID, info: info, autoplay: autoplay, unavailableReason: unavailableReason)
    }

    func switchQuality(to quality: Int, episode: PGCEpisode, using pgc: any PGCAPI) async {
        guard loadedBVID == "ep:\(episode.id)", loadedCID == episode.cid else { return }
        await switchQuality(to: quality) { try await pgc.playInfo(for: episode, quality: quality) }
    }

    private func switchQuality(to quality: Int, fetch: () async throws -> PlayInfo) async {
        guard quality != selectedQuality,
              let bvid = loadedBVID,
              loadedCID > 0,
              !isSwitchingQuality else { return }

        isSwitchingQuality = true
        defer { isSwitchingQuality = false }

        let cid = loadedCID
        let resumeTime = currentTime
        let resumePlaying = isPlaying
        let previousSubtitles = playInfo?.subtitles ?? []

        do {
            var newInfo = try await fetch()
            guard !Task.isCancelled, loadedBVID == bvid, loadedCID == cid else { return }
            // 保留已缓存的字幕 cues，避免切换画质后重新下载字幕
            if !previousSubtitles.isEmpty {
                newInfo.subtitles = previousSubtitles
            }
            playInfo = newInfo
            selectedQuality = newInfo.quality
            pendingSeekTime = resumeTime > 0.5 ? resumeTime : nil
            shouldResumeAfterLoad = resumePlaying
            startWithCandidates(newInfo.candidateURLs)
        } catch {
            // 切换失败时保持原流继续播放
        }
    }

    /// 选择字幕；若该字幕尚未下载正文内容，按需拉取并缓存。
    func selectSubtitle(_ id: Int?, using repository: any VideoRepository) async {
        selectedSubtitleID = id
        guard let id,
              var info = playInfo,
              let idx = info.subtitles.firstIndex(where: { $0.id == id }),
              info.subtitles[idx].cues.isEmpty,
              let url = info.subtitles[idx].url else { return }

        isLoadingSubtitle = true
        defer { isLoadingSubtitle = false }

        if let cues = try? await repository.subtitleCues(from: url) {
            info.subtitles[idx].cues = cues.sorted { $0.from < $1.from }
            playInfo = info
        }
    }

    private func startWithCandidates(_ urls: [URL]) {
        candidateURLs = urls
        candidateIndex = 0
        guard !urls.isEmpty else {
            markUnavailable()
            return
        }
        startItem(url: urls[0])
    }

    private func startItem(url: URL) {
        statusCancellable?.cancel()
        isUnavailable = false
        isReadyToPlay = false
        isActuallyPlaying = false
        if pendingSeekTime == nil {
            currentTime = 0
        }

        let item: AVPlayerItem
        if url.isFileURL {
            item = AVPlayerItem(url: url)
        } else {
            let asset = AVURLAsset(
                url: url,
                options: ["AVURLAssetHTTPHeaderFieldsKey": BilibiliConstants.mediaHeaders]
            )
            item = AVPlayerItem(asset: asset)
        }
        isSeeking = false
        player.replaceCurrentItem(with: item)
        onLiveTextStateChanged?()
        endCancellable = NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.historyRecorder.flush(.completed)
                self.onPlaybackEnded?()
            }

        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.player.currentItem === item else { return }
                switch status {
                case .readyToPlay:
                    self.isReadyToPlay = true
                    self.isActuallyPlaying = (self.player.timeControlStatus == .playing)
                    let seconds = item.duration.seconds
                    if seconds.isFinite && seconds > 0 {
                        self.duration = seconds
                    }
                    let naturalSize = item.presentationSize
                    if naturalSize.width > 0 && naturalSize.height > 0 {
                        self.presentationSize = naturalSize
                    }
                    if let target = self.pendingSeekTime {
                        self.pendingSeekTime = nil
                        self.performSeek(to: target) { controller in
                            if controller.shouldResumeAfterLoad {
                                controller.resumePlayback()
                            } else {
                                controller.pause()
                            }
                        }
                    } else if self.shouldResumeAfterLoad {
                        self.resumePlayback()
                    }
                    self.onLiveTextStateChanged?()
                case .failed:
                    // 优先尝试备用流地址（backup_url）
                    if self.candidateIndex + 1 < self.candidateURLs.count {
                        self.candidateIndex += 1
                        self.startItem(url: self.candidateURLs[self.candidateIndex])
                    } else {
                        self.markUnavailable()
                    }
                default:
                    break
                }
            }

        if pendingSeekTime == nil && shouldResumeAfterLoad {
            resumePlayback()
        }
    }

    private func markUnavailable() {
        isSeeking = false
        player.replaceCurrentItem(with: nil)
        onLiveTextStateChanged?()
        isPlaying = false
        isReadyToPlay = false
        isActuallyPlaying = false
        currentTime = 0
        duration = 0
        activeBVID = nil
        activeCID = 0
        isUnavailable = true
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            if duration > 0 && currentTime >= duration - 0.2 {
                seek(to: 0)
            }
            resumePlayback()
        }
    }

    func skip(by delta: Double) {
        let upper = duration > 0 ? duration : max(currentTime, 0)
        let target = min(max(currentTime + delta, 0), upper)
        seek(to: target)
    }

    func restartFromBeginning() {
        seek(to: 0)
        resumePlayback()
    }

    func beginSourceChange(_ request: UUID) {
        pendingSourceRequest = request
        onLiveTextStateChanged?()
    }

    func endSourceChange(_ request: UUID) {
        guard pendingSourceRequest == request else { return }
        pendingSourceRequest = nil
        onLiveTextStateChanged?()
    }

    func beginScrubbing() {
        isScrubbing = true
        onLiveTextStateChanged?()
    }

    func cancelScrubbing() {
        isScrubbing = false
        onLiveTextStateChanged?()
    }

    func endScrubbing(at time: Double) {
        isScrubbing = false
        seek(to: time)
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        performSeek(to: seconds)
    }

    private func performSeek(to seconds: Double, onComplete: ((PlayerController) -> Void)? = nil) {
        seekGeneration &+= 1
        guard let item = player.currentItem else { return }
        let generation = seekGeneration
        isSeeking = true
        onLiveTextStateChanged?()
        let cmTime = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self, weak item] finished in
            Task { @MainActor in
                guard let self, let item, self.player.currentItem === item,
                      self.seekGeneration == generation else { return }
                self.isSeeking = false
                if finished { onComplete?(self) }
                self.onLiveTextStateChanged?()
            }
        }
    }

    private func resumePlayback() {
        player.play()
        player.rate = playbackRate
        onLiveTextStateChanged?()
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player.rate = rate
        }
    }

    func setVolume(_ volume: Float) {
        player.volume = max(0, min(1, volume))
    }

    func attachPiP(to layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }
        if pipController?.playerLayer === layer || isPiPActive { return }
        let controller = AVPictureInPictureController(playerLayer: layer)
        controller?.delegate = self
        #if os(iOS)
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        #endif
        pipController = controller
        isPiPPossible = controller?.isPictureInPicturePossible == true
        pipAvailability = controller?.observe(\.isPictureInPicturePossible, options: [.new]) { _, change in
            let possible = change.newValue ?? false
            Task { @MainActor [weak self] in self?.isPiPPossible = possible }
        }
    }

    func togglePiP() {
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else if pipController.isPictureInPicturePossible {
            manualPiPRequested = true
            pipController.startPictureInPicture()
        }
    }

    func isPlayingItem(bvid: String, cid: Int) -> Bool {
        loadedKey == "\(bvid)#\(cid)" && player.currentItem != nil && !isUnavailable
    }

    func pause() {
        player.pause()
        onLiveTextStateChanged?()
    }

    private func configureAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
        #endif
    }

    private func installObservers() {
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                let sec = time.seconds
                if sec.isFinite {
                    self.currentTime = max(0, sec)
                    self.historyRecorder.observe(position: sec, playing: self.player.timeControlStatus == .playing)
                }
                if let itemDur = self.player.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                    self.duration = itemDur
                }
            }
        }

        rateCancellable = player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.isPlaying = (status == .playing || status == .waitingToPlayAtSpecifiedRate)
                if status == .playing {
                    self.isReadyToPlay = true
                }
                self.isActuallyPlaying = (status == .playing) && self.isReadyToPlay
                self.onLiveTextStateChanged?()
            }
    }

    /// 二分查找当前时间点对应的字幕（假设 cues 按 `from` 升序排列）。
    private nonisolated static func findCueText(in cues: [SubtitleCue], at time: Double) -> String? {
        var low = 0
        var high = cues.count - 1
        var candidate = -1
        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].from <= time {
                candidate = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard candidate >= 0 else { return nil }
        let cue = cues[candidate]
        if time >= cue.from && time < cue.to {
            return cue.content
        }
        return nil
    }
}

extension PlayerController: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
            if self.manualPiPRequested { self.onManualPiPStarted?() }
            self.manualPiPRequested = false
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in self.manualPiPRequested = false }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = false
            self.onPiPStopped?()
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping @Sendable (Bool) -> Void
    ) {
        Task { @MainActor in
            if let restore = self.onRestorePiP {
                restore(completionHandler)
            } else {
                completionHandler(false)
            }
        }
    }
}
