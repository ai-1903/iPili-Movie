import SwiftUI
#if os(iOS)
import UIKit
#endif

@MainActor
enum OrientationManager {
    #if os(iOS)
    static var orientationLock: UIInterfaceOrientationMask = .allButUpsideDown
    private static var forcedLandscapeActive = false
    private static var previousInterfaceOrientation: UIInterfaceOrientation = .portrait

    static func requestLandscape() {
        if !forcedLandscapeActive, let current = activeWindowScene?.interfaceOrientation, current != .unknown {
            previousInterfaceOrientation = current
        }
        forcedLandscapeActive = true
        updateOrientation(.landscapeRight)
    }

    static func requestPortrait() {
        forcedLandscapeActive = false
        updateOrientation(.portrait)
    }

    static func resetToAutomatic() {
        let shouldRestorePrevious = forcedLandscapeActive
        forcedLandscapeActive = false
        if shouldRestorePrevious {
            let restoreMask: UIInterfaceOrientationMask = previousInterfaceOrientation.isLandscape
                ? .landscape : .portrait
            updateOrientation(restoreMask)
            return
        }
        orientationLock = .allButUpsideDown
        guard let windowScene = activeWindowScene else { return }
        windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    private static func updateOrientation(_ mask: UIInterfaceOrientationMask) {
        orientationLock = mask
        guard let windowScene = activeWindowScene else { return }
        windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        windowScene.requestGeometryUpdate(preferences) { _ in }
        // 旋转生效后放开锁定，允许用户后续自由旋转设备。
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            if orientationLock == mask {
                orientationLock = .allButUpsideDown
                windowScene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }

    private static var activeWindowScene: UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }
    #else
    static func requestLandscape() {}
    static func requestPortrait() {}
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
