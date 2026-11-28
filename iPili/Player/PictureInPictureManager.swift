//
//  PictureInPictureManager.swift
//  iPili
//
//  通用原生画中画（AVPictureInPictureController）协调器与共享宿主组件：
//  - 统一持有全局活跃的 PlayerController 与单一 AVPlayerLayer 视图，跨视频详情页销毁/重建无损接管播放与画中画；
//  - 支持离开视频详情页后点击画中画「返回播放页面」按钮精准还原 VideoPlayerScreen；
//  - 支持退出 App 自动展开画中画（canStartPictureInPictureAutomaticallyFromInline），以及手动点按 App 图标回前台时自动回归 App；
//  - 维护更大尺寸的独立画中画源视图容器（避免因收起/小窗导致的极小画中画尺寸）。
//

import AVFoundation
import AVKit
import Combine
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#endif

@Observable
@MainActor
final class PictureInPictureManager: NSObject {
    let playerController = PlayerController()

    /// 画中画是否当前可用（实时响应 AVPictureInPictureController.isPictureInPicturePossible）。
    private(set) var isPiPPossible = false
    /// 画中画是否处于活跃状态。
    private(set) var isPiPActive = false
    /// 是否正在启动画中画（防止重复触发）。
    private(set) var isStartingPiP = false

    /// 偏好设置同步：退回后台时是否自动开启画中画。
    var autoPiPOnBackground: Bool = true {
        didSet { updateAutoStartFromInline() }
    }

    /// 当用户离开播放详情页但保持画中画播放时，记录用于「返回播放页面」的路由栈。
    private(set) var savedRouteStack: [VideoHistoryEntry] = []

    /// 绑定全局路由，用于点击画中画恢复按钮时重新打开 VideoPlayerScreen。
    @ObservationIgnored weak var router: PlayerRouter?

    /// 当 VideoPlayerScreen 已在屏幕上（例如暂停滚动收起视频进入画中画）时，恢复内联视频的回调。
    @ObservationIgnored var onRequestRestoreInlineVideo: (() -> Void)?

    /// 当 PiP 启动失败时的回调（用于回滚收起动画）。
    @ObservationIgnored var onPiPStartFailed: (() -> Void)?

    #if os(iOS)
    /// 全局唯一的 AVPlayerLayer 视图，在内联播放器与 RootView 持久后台宿主间无缝迁移，绝不因页面销毁中断 PiP。
    @ObservationIgnored let sharedPlayerView: PlayerLayerUIView = {
        let view = PlayerLayerUIView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }()

    @ObservationIgnored private weak var backgroundHostView: UIView?
    @ObservationIgnored private weak var inlineContainerView: UIView?
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var possibleObservation: NSKeyValueObservation?
    @ObservationIgnored private var activeObservation: NSKeyValueObservation?
    @ObservationIgnored private var readyForDisplayObservation: NSKeyValueObservation?
    @ObservationIgnored private var sceneObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var enteredBackground = false
    @ObservationIgnored private var isRestoringFromPiP = false
    @ObservationIgnored private var pendingRestoreCompletion: ((Bool) -> Void)?
    @ObservationIgnored private var pendingRestoreTimeoutTask: Task<Void, Never>?
    #endif

    override init() {
        super.init()
        #if os(iOS)
        sharedPlayerView.playerLayer.player = playerController.player
        setupPiPController()
        installSceneObservers()
        #endif
    }

    deinit {
        #if os(iOS)
        for observer in sceneObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        #endif
    }

    /// 每次播放页面切换/更新视频栈时同步保存一份用于 PiP 还原的路由快照。
    func recordRouteStack(_ stack: [VideoHistoryEntry]) {
        guard !stack.isEmpty else { return }
        savedRouteStack = stack
    }

    /// 当播放器处于当前展示态且正在播放时允许系统退后台自动进入画中画。
    func updateAutoStartFromInline() {
        #if os(iOS)
        let shouldAuto = autoPiPOnBackground
            && (router?.isPresented == true)
            && !playerController.isUnavailable
            && playerController.isPlaying
        pipController?.canStartPictureInPictureAutomaticallyFromInline = shouldAuto
        #endif
    }

    /// 供界面触发切换画中画。
    func togglePiP() {
        #if os(iOS)
        guard let pipController else { return }
        if pipController.isPictureInPictureActive {
            stopPiP()
        } else {
            _ = startPiP()
        }
        #endif
    }

    /// 尝试启动系统原生画中画（支持暂停态在当前进度展开）；若当前不可用则返回 false。
    @discardableResult
    func startPiP() -> Bool {
        #if os(iOS)
        guard let pipController,
              AVPictureInPictureController.isPictureInPictureSupported(),
              pipController.isPictureInPicturePossible,
              !pipController.isPictureInPictureActive else {
            return false
        }
        if let stack = router?.stack, !stack.isEmpty {
            savedRouteStack = stack
        }
        ensureOptimalPiPSourceFrameIfNeeded()
        isStartingPiP = true
        pipController.startPictureInPicture()
        return true
        #else
        return false
        #endif
    }

    func stopPiP() {
        #if os(iOS)
        guard let pipController, pipController.isPictureInPictureActive else { return }
        pipController.stopPictureInPicture()
        #endif
    }

    /// 主动停止并清理 PiP（例如退出登录或播放不可用时）。
    func stopIfActive() {
        stopPiP()
    }

    #if os(iOS)
    /// 绑定 RootView 底部常驻隐藏宿主，确保退出 VideoPlayerScreen 后 AVPlayerLayer 仍在活跃窗口树内且维持足够大的基准尺寸。
    func registerBackgroundHost(_ host: UIView) {
        backgroundHostView = host
        if inlineContainerView == nil {
            mountSharedPlayerView(into: host)
        }
    }

    /// 将共享 AVPlayerLayer 视图平滑迁移到 VideoPlayerScreen 内的可见容器。
    func attachToInlineContainer(_ container: UIView) {
        inlineContainerView = container
        mountSharedPlayerView(into: container)
        updateAutoStartFromInline()
        flushPendingRestoreIfNeeded()
    }

    /// VideoPlayerScreen 销毁或收起内联播放器时，将共享 AVPlayerLayer 迁回常驻宿主，防止 PiP 中断或退化为 0 尺寸。
    func detachFromInlineContainer(_ container: UIView) {
        guard inlineContainerView === container else { return }
        inlineContainerView = nil
        (container as? PlayerSurfaceHostContainer)?.setPlayerLayer(nil)
        if let backgroundHostView {
            mountSharedPlayerView(into: backgroundHostView)
        }
        updateAutoStartFromInline()
    }

    /// 当内联播放器准备收起至 0 高度时，把图层安全迁回大尺寸常驻宿主，避免 0x0 bounds 导致画中画尺寸缩水或被系统关闭。
    func moveLayerToBackgroundHostForCollapsedInline() {
        guard let backgroundHostView else { return }
        mountSharedPlayerView(into: backgroundHostView)
    }

    /// 当内联播放器重新展开时，把图层迁回内联容器。
    func restoreLayerToInlineContainerIfMounted() {
        guard let inlineContainerView else { return }
        mountSharedPlayerView(into: inlineContainerView)
    }

    /// 计算画中画通用宿主的最佳大尺寸基准（优先按屏幕宽度的较大 16:9 / 视频比例展示，避免默认画中画过小）。
    func preferredPiPHostSize(for screenSize: CGSize) -> CGSize {
        let baseWidth = max(min(screenSize.width, screenSize.height), 390) * 1.35
        let natural = playerController.presentationSize
        let aspect: CGFloat = {
            if natural.width > 0, natural.height > 0 {
                // 限制极端竖屏比例，保证系统分配较大的画中画窗口面积
                return min(max(natural.width / natural.height, 0.75), 2.2)
            }
            return 16.0 / 9.0
        }()
        return CGSize(width: baseWidth, height: baseWidth / aspect)
    }

    private func ensureOptimalPiPSourceFrameIfNeeded() {
        // 如果当前内联容器高度过小（例如正在收起或高度不足 180pt），切到大尺寸宿主以获得更大更清晰的 PiP 启动源区域
        if let container = inlineContainerView, container.bounds.height < 180, let host = backgroundHostView {
            mountSharedPlayerView(into: host)
        }
        sharedPlayerView.layoutIfNeeded()
    }

    private func mountSharedPlayerView(into container: UIView) {
        if sharedPlayerView.superview !== container {
            (sharedPlayerView.superview as? PlayerSurfaceHostContainer)?.setPlayerLayer(nil)
            sharedPlayerView.removeFromSuperview()
            sharedPlayerView.translatesAutoresizingMaskIntoConstraints = true
            sharedPlayerView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            sharedPlayerView.frame = container.bounds
            container.insertSubview(sharedPlayerView, at: 0)
        } else if sharedPlayerView.frame != container.bounds {
            sharedPlayerView.frame = container.bounds
        }
        sharedPlayerView.playerLayer.player = playerController.player
        sharedPlayerView.playerLayer.videoGravity = .resizeAspect
        (container as? PlayerSurfaceHostContainer)?.setPlayerLayer(sharedPlayerView.playerLayer)
        if pipController == nil {
            setupPiPController()
        }
    }

    private func setupPiPController() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            playerController.isPiPPossible = false
            return
        }
        let contentSource = AVPictureInPictureController.ContentSource(playerLayer: sharedPlayerView.playerLayer)
        let controller = AVPictureInPictureController(contentSource: contentSource)
        controller.delegate = self
        controller.requiresLinearPlayback = false
        pipController = controller
        updateAutoStartFromInline()

        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] pip, _ in
            let possible = pip.isPictureInPicturePossible
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPiPPossible = possible
                self.playerController.isPiPPossible = possible
            }
        }

        activeObservation = controller.observe(\.isPictureInPictureActive, options: [.initial, .new]) { [weak self] pip, _ in
            let active = pip.isPictureInPictureActive
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPiPActive = active
                self.playerController.isPiPActive = active
            }
        }

        readyForDisplayObservation = sharedPlayerView.playerLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, let pip = self.pipController else { return }
                self.isPiPPossible = pip.isPictureInPicturePossible
                self.playerController.isPiPPossible = pip.isPictureInPicturePossible
                self.updateAutoStartFromInline()
            }
        }
    }

    private func installSceneObservers() {
        let didEnterBG = NotificationCenter.default.addObserver(
            forName: UIScene.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if UIApplication.shared.applicationState == .background {
                    self.enteredBackground = true
                    if let stack = self.router?.stack, !stack.isEmpty {
                        self.savedRouteStack = stack
                    }
                }
            }
        }

        let didActivate = NotificationCenter.default.addObserver(
            forName: UIScene.didActivateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.enteredBackground else { return }
                self.enteredBackground = false
                self.returnPiPToForegroundAppIfNeeded()
            }
        }

        sceneObservers = [didEnterBG, didActivate]
    }

    /// 从后台切回 App（点击 App 图标）时，若画中画仍处于活跃态，则自动回归 App 播放页面并关闭浮窗。
    private func returnPiPToForegroundAppIfNeeded() {
        guard let pipController, pipController.isPictureInPictureActive else { return }
        if router?.isPresented != true, !savedRouteStack.isEmpty {
            router?.restore(stack: savedRouteStack)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                guard let self, let pip = self.pipController, pip.isPictureInPictureActive else { return }
                self.restoreLayerToInlineContainerIfMounted()
                pip.stopPictureInPicture()
            }
        } else {
            onRequestRestoreInlineVideo?()
            restoreLayerToInlineContainerIfMounted()
            pipController.stopPictureInPicture()
        }
    }

    private func flushPendingRestoreIfNeeded() {
        guard let completion = pendingRestoreCompletion else { return }
        pendingRestoreCompletion = nil
        pendingRestoreTimeoutTask?.cancel()
        pendingRestoreTimeoutTask = nil
        Task { @MainActor in
            // 等待一帧确保内联 AVPlayerLayer 布局完成后再告知系统完成还原动画
            try? await Task.sleep(for: .milliseconds(80))
            self.isRestoringFromPiP = false
            completion(true)
        }
    }
    #endif
}

#if os(iOS)
extension PictureInPictureManager: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isStartingPiP = true
            self.isPiPActive = true
            self.playerController.isPiPActive = true
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isStartingPiP = false
            self.isPiPActive = true
            self.playerController.isPiPActive = true
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor in
            self.isStartingPiP = false
            self.isPiPActive = false
            self.playerController.isPiPActive = false
            self.restoreLayerToInlineContainerIfMounted()
            self.onPiPStartFailed?()
        }
    }

    nonisolated func pictureInPictureControllerWillStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.restoreLayerToInlineContainerIfMounted()
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(
        _ pictureInPictureController: AVPictureInPictureController
    ) {
        Task { @MainActor in
            self.isStartingPiP = false
            self.isPiPActive = false
            self.playerController.isPiPActive = false
            self.restoreLayerToInlineContainerIfMounted()
            // 若用户已离开播放页面且手动关闭了画中画（非点击返回还原），彻底释放播放项避免幽灵音频残留
            if self.router?.isPresented != true && !self.isRestoringFromPiP {
                self.playerController.stopAndUnload()
            }
            self.isRestoringFromPiP = false
            self.updateAutoStartFromInline()
        }
    }

    nonisolated func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        Task { @MainActor in
            self.isRestoringFromPiP = true
            if self.router?.isPresented == true {
                self.onRequestRestoreInlineVideo?()
                self.restoreLayerToInlineContainerIfMounted()
                try? await Task.sleep(for: .milliseconds(100))
                self.isRestoringFromPiP = false
                completionHandler(true)
                return
            }

            guard !self.savedRouteStack.isEmpty, let router = self.router else {
                self.isRestoringFromPiP = false
                completionHandler(false)
                return
            }

            // 暂存恢复回调，待 VideoPlayerScreen 重新挂载 PlayerSurfaceView 后精准完成系统还原动画
            self.pendingRestoreCompletion = completionHandler
            self.pendingRestoreTimeoutTask?.cancel()
            self.pendingRestoreTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                guard let self, let fallback = self.pendingRestoreCompletion else { return }
                self.pendingRestoreCompletion = nil
                self.isRestoringFromPiP = false
                fallback(true)
            }
            router.restore(stack: self.savedRouteStack)
        }
    }
}

/// 挂载于 RootView 底层的通用画中画持久宿主视图（保障跨页面存活及大尺寸画中画源区域）。
struct PiPBackgroundHostView: UIViewRepresentable {
    let manager: PictureInPictureManager

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        manager.registerBackgroundHost(view)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        manager.registerBackgroundHost(uiView)
    }
}
#endif
