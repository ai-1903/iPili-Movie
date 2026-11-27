//
//  PlayerController.swift
//  iPili
//
//  封装 AVPlayer 与 AVPictureInPictureController 状态。
//  与视图布局解耦，展开简介 / 相关视频 / 评论面板时不会暂停或重置播放进度。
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
    var currentTime: Double = 0
    var duration: Double = 0
    var isUnavailable = false

    var playbackRate: Float = 1.0
    var selectedQuality: Int = 80
    var isDanmakuEnabled = true
    var selectedSubtitleID: Int? = nil
    var playInfo: PlayInfo?

    var isPiPPossible = false
    var isPiPActive = false

    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var statusCancellable: AnyCancellable?
    @ObservationIgnored private var rateCancellable: AnyCancellable?
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var loadedBVID: String?
    @ObservationIgnored private var isScrubbing = false

    static let availableRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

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
              let sub = playInfo?.subtitles.first(where: { $0.id == id }) else { return nil }
        return sub.cues.first(where: { currentTime >= $0.from && currentTime < $0.to })?.content
    }

    func load(bvid: String, info: PlayInfo) {
        guard loadedBVID != bvid || isUnavailable else { return }
        loadedBVID = bvid
        playInfo = info
        selectedQuality = info.quality
        startItem(url: info.url)
    }

    func retry() {
        startItem(url: playInfo?.url)
    }

    private func startItem(url: URL?) {
        statusCancellable?.cancel()
        guard let url else {
            player.replaceCurrentItem(with: nil)
            isPlaying = false
            currentTime = 0
            duration = 0
            isUnavailable = true
            return
        }

        isUnavailable = false
        currentTime = 0
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)

        statusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                switch status {
                case .readyToPlay:
                    let seconds = item.duration.seconds
                    if seconds.isFinite && seconds > 0 {
                        self.duration = seconds
                    }
                case .failed:
                    self.isUnavailable = true
                    self.isPlaying = false
                default:
                    break
                }
            }

        player.play()
        player.rate = playbackRate
    }

    func togglePlayPause() {
        if isPlaying {
            player.pause()
        } else {
            if duration > 0 && currentTime >= duration - 0.2 {
                seek(to: 0)
            }
            player.play()
            player.rate = playbackRate
        }
    }

    func skip(by delta: Double) {
        let upper = duration > 0 ? duration : max(currentTime, 0)
        let target = min(max(currentTime + delta, 0), upper)
        seek(to: target)
    }

    func restartFromBeginning() {
        seek(to: 0)
        player.play()
        player.rate = playbackRate
    }

    func beginScrubbing() {
        isScrubbing = true
    }

    func endScrubbing(at time: Double) {
        isScrubbing = false
        seek(to: time)
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        let cmTime = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player.rate = rate
        }
    }

    func setQuality(_ quality: Int) {
        selectedQuality = quality
        // 真实接口接入后在此切换清晰度流并保持当前进度。
    }

    func attachPiP(to layer: AVPlayerLayer) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }
        if pipController?.playerLayer === layer { return }
        let controller = AVPictureInPictureController(playerLayer: layer)
        controller?.delegate = self
        pipController = controller
        isPiPPossible = controller != nil
    }

    func togglePiP() {
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            pipController.stopPictureInPicture()
        } else if pipController.isPictureInPicturePossible {
            pipController.startPictureInPicture()
        }
    }

    func pause() {
        player.pause()
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    private func installObservers() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isScrubbing else { return }
                let sec = time.seconds
                if sec.isFinite { self.currentTime = max(0, sec) }
                if let itemDur = self.player.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                    self.duration = itemDur
                }
            }
        }

        rateCancellable = player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.isPlaying = (status == .playing || status == .waitingToPlayAtSpecifiedRate)
            }
    }
}

extension PlayerController: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isPiPActive = true }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in self.isPiPActive = false }
    }
}
