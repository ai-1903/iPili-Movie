import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

@MainActor
@Observable
final class OrientationState {
    static let shared = OrientationState()
    /// 当前是否处于由竖屏点击「全屏」强转进入的横屏态。
    var isForcedLandscapeActive = false
}

@MainActor
enum OrientationManager {
    #if os(iOS)
    private static var defaultMask: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    static var orientationLock: UIInterfaceOrientationMask =
        UIDevice.current.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    private static var forcedLandscapeActive: Bool {
        get { OrientationState.shared.isForcedLandscapeActive }
        set { OrientationState.shared.isForcedLandscapeActive = newValue }
    }
    private static var isTransitioningToLandscape = false
    private static var previousInterfaceOrientation: UIInterfaceOrientation = .portrait

    static var isForcedLandscape: Bool {
        forcedLandscapeActive
    }

    static func requestLandscape() {
        let scene = activeWindowScene
        if !forcedLandscapeActive, let current = scene?.interfaceOrientation, current != .unknown {
            previousInterfaceOrientation = current
        }
        forcedLandscapeActive = true
        isTransitioningToLandscape = true
        updateOrientation(.landscapeRight, in: scene) { succeeded in
            isTransitioningToLandscape = false
            if !succeeded && scene?.interfaceOrientation.isLandscape != true {
                forcedLandscapeActive = false
            }
        }
    }

    static func requestPortrait() {
        isTransitioningToLandscape = false
        forcedLandscapeActive = false
        updateOrientation(.portrait, in: activeWindowScene)
    }

    /// 当用户通过物理旋转自行回到竖屏时，清理强转横屏标记。
    static func handleReturnedToPortrait() {
        guard !isTransitioningToLandscape else { return }
        if forcedLandscapeActive {
            forcedLandscapeActive = false
        }
    }

    static func resetToAutomatic() {
        isTransitioningToLandscape = false
        let shouldRestorePrevious = forcedLandscapeActive
        forcedLandscapeActive = false
        let scene = activeWindowScene
        if shouldRestorePrevious {
            let restoreMask: UIInterfaceOrientationMask = previousInterfaceOrientation.isLandscape
                ? .landscape : .portrait
            updateOrientation(restoreMask, in: scene)
            return
        }
        orientationLock = defaultMask
        guard let windowScene = scene else { return }
        windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    private static func updateOrientation(
        _ mask: UIInterfaceOrientationMask,
        in targetScene: UIWindowScene?,
        completion: ((Bool) -> Void)? = nil
    ) {
        orientationLock = mask
        guard let windowScene = targetScene ?? activeWindowScene else {
            completion?(false)
            return
        }
        windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        var didFail = false
        windowScene.requestGeometryUpdate(preferences) { _ in
            didFail = true
        }
        // 旋转生效后放开锁定，允许用户后续自由旋转设备。
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            completion?(!didFail)
            if orientationLock == mask {
                orientationLock = defaultMask
                windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }

    private static var activeWindowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil })
            ?? scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first
    }
    #else
    static var isForcedLandscape: Bool { false }
    static func requestLandscape() {}
    static func requestPortrait() {}
    static func handleReturnedToPortrait() {}
    static func resetToAutomatic() {}
    #endif
}

@MainActor
enum KeyboardHelper {
    static func dismiss() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #endif
    }
}
