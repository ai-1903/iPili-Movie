//
//  AdaptiveNavigationModifiers.swift
//  iPili
//
//  iPadOS / macOS 跨平台导航适配基础工具：
//  - 严格隔离 iPhone 资料库现状（仅 iPadOS / macOS 启用卡片网格与侧边栏专属行为）
//  - 实时追踪 iPadOS 侧边栏展开态：顶栏模式关闭 Large Title，侧边栏模式启用 Large Title
//  - 资料库页内搜索自适应（iPhone 保持底部搜索 + 隐藏 TabBar；iPadOS/macOS 使用顶部搜索且不隐藏 TabBar）
//  - 侧边栏资料库子页共享的 NavigationDestination 注册
//

import Observation
import SwiftUI

#if os(iOS)
import UIKit
#endif

/// 设备产品形态判断：严格区分 iPhone 现状与 iPadOS / macOS 大屏卡片交互。
enum DeviceLayoutMode {
    @MainActor
    static var isPadOrMac: Bool {
        #if os(macOS)
        return true
        #elseif os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad
        #else
        return true
        #endif
    }
}

/// 实时反映 iPadOS / macOS 侧边栏是否处于展开状态（供 Large Title 动态切换使用）。
@MainActor
@Observable
final class SidebarPresentationState {
    var isSidebarVisible: Bool = false
}

#if os(iOS)
/// 零占位 UIKit 观察桥：通过只读 KVO 监听宿主 `UITabBarController.sidebar.isHidden`，
/// 不替换任何系统 delegate，安全精准感知 iPadOS 顶部导航栏与侧边导航栏的实时切换。
struct TabSidebarVisibilityObserver: UIViewControllerRepresentable {
    let state: SidebarPresentationState

    func makeUIViewController(context: Context) -> ObserverViewController {
        let vc = ObserverViewController()
        vc.state = state
        return vc
    }

    func updateUIViewController(_ uiViewController: ObserverViewController, context: Context) {
        uiViewController.state = state
        uiViewController.attachIfNeeded()
    }

    final class ObserverViewController: UIViewController {
        weak var state: SidebarPresentationState?
        private var hiddenObservation: NSKeyValueObservation?
        private weak var observedTabBarController: UITabBarController?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            attachIfNeeded()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attachIfNeeded()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            attachIfNeeded()
            syncCurrentVisibility()
        }

        func attachIfNeeded() {
            guard let tbc = findTabBarController(), tbc !== observedTabBarController else { return }
            observedTabBarController = tbc
            hiddenObservation = tbc.sidebar.observe(\.isHidden, options: [.initial, .new]) { [weak self] sidebar, _ in
                let visible = !sidebar.isHidden
                Task { @MainActor [weak self] in
                    guard let self, let state = self.state else { return }
                    if state.isSidebarVisible != visible {
                        state.isSidebarVisible = visible
                    }
                }
            }
            syncCurrentVisibility()
        }

        private func syncCurrentVisibility() {
            guard let tbc = observedTabBarController ?? findTabBarController(),
                  let state else { return }
            let visible = !tbc.sidebar.isHidden
            if state.isSidebarVisible != visible {
                state.isSidebarVisible = visible
            }
        }

        private func findTabBarController() -> UITabBarController? {
            if let direct = tabBarController { return direct }
            var current = parent
            while let vc = current {
                if let tbc = vc as? UITabBarController { return tbc }
                if let tbc = vc.tabBarController { return tbc }
                current = vc.parent
            }
            return nil
        }

        deinit {
            hiddenObservation?.invalidate()
        }
    }
}
#endif

/// 顶栏模式隐藏 Large Title，侧边栏模式启用 Large Title，底部 TabBar 模式保留 iPhone 原有行为。
private struct AdaptiveRootTitleDisplayModeModifier: ViewModifier {
    #if os(iOS)
    let compactDefault: NavigationBarItem.TitleDisplayMode
    #endif
    @Environment(\.tabBarPlacement) private var tabBarPlacement
    @Environment(SidebarPresentationState.self) private var sidebarState: SidebarPresentationState?

    func body(content: Content) -> some View {
        #if os(iOS)
        let mode: NavigationBarItem.TitleDisplayMode = {
            guard DeviceLayoutMode.isPadOrMac else {
                return compactDefault
            }
            if tabBarPlacement == .sidebar || sidebarState?.isSidebarVisible == true {
                return .large
            }
            return .inline
        }()
        content
            .navigationBarTitleDisplayMode(mode)
            .background {
                if DeviceLayoutMode.isPadOrMac, let sidebarState {
                    TabSidebarVisibilityObserver(state: sidebarState)
                        .frame(width: 0, height: 0)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        #else
        content
        #endif
    }
}

/// 资料库二级页搜索修饰器：
/// - iPhone 端原样保留 `.libraryBottomSearch`（底部展开搜索 + 隐藏 TabBar）；
/// - iPadOS / macOS 端使用原生顶部搜索栏且绝不隐藏 `.tabBar`。
private struct AdaptiveLibrarySearchModifier: ViewModifier {
    @Binding var text: String
    let prompt: String
    @Environment(\.tabBarPlacement) private var tabBarPlacement

    func body(content: Content) -> some View {
        if !DeviceLayoutMode.isPadOrMac || tabBarPlacement == .bottomBar {
            content.libraryBottomSearch(text: $text, prompt: prompt)
        } else {
            content
                .searchable(text: $text, prompt: prompt)
                .scrollDismissesKeyboard(.immediately)
        }
    }
}

/// 侧边栏各资料库子页共享的路由目的地注册，确保独立 NavigationStack 下可正常推入详情页与 UP 主空间。
private struct LibraryNavigationDestinationsModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: LibraryView.Route.self) { route in
                switch route {
                case .history:
                    HistoryListView()
                case .watchLater:
                    WatchLaterListView()
                case .favorites:
                    FavoritesListView()
                case .subscriptions:
                    SubscriptionsListView()
                case .downloads:
                    DownloadsListView()
                case .favoriteFolder(let folder):
                    FavoriteFolderDetailView(folder: folder)
                case .subscriptionDetail(let sub):
                    SubscriptionDetailView(item: sub)
                }
            }
            .navigationDestination(for: MemberSpaceRoute.self) { route in
                MemberSpaceView(
                    mid: route.mid,
                    initialName: route.initialName,
                    initialFace: route.initialFace,
                    fromViewAid: route.fromViewAid
                )
            }
    }
}

/// 顶栏首尾工具位：iOS 使用 `.topBarLeading` / `.topBarTrailing`，macOS 回退到 `.cancellationAction` / `.primaryAction`。
extension ToolbarItemPlacement {
    static var adaptiveTrailing: ToolbarItemPlacement {
        #if os(macOS)
        .primaryAction
        #else
        .topBarTrailing
        #endif
    }

    static var adaptiveLeading: ToolbarItemPlacement {
        #if os(macOS)
        .navigation
        #else
        .topBarLeading
        #endif
    }
}

extension View {
    #if os(iOS)
    func adaptiveRootTitleDisplayMode(
        compactDefault: NavigationBarItem.TitleDisplayMode = .large
    ) -> some View {
        modifier(AdaptiveRootTitleDisplayModeModifier(compactDefault: compactDefault))
    }
    #else
    func adaptiveRootTitleDisplayMode() -> some View {
        modifier(AdaptiveRootTitleDisplayModeModifier())
    }
    #endif

    func adaptiveLibrarySearch(text: Binding<String>, prompt: String) -> some View {
        modifier(AdaptiveLibrarySearchModifier(text: text, prompt: prompt))
    }

    func libraryNavigationDestinations() -> some View {
        modifier(LibraryNavigationDestinationsModifier())
    }

    @ViewBuilder
    func platformInlineNavigationTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder
    func platformInsetGroupedListStyle() -> some View {
        #if os(iOS)
        self.listStyle(.insetGrouped)
        #else
        self.listStyle(.inset)
        #endif
    }

    @ViewBuilder
    func platformHideTabBar() -> some View {
        #if os(iOS)
        self.toolbarVisibility(.hidden, for: .tabBar)
        #else
        self
        #endif
    }

    /// iPadOS 上嵌套评论/发布评论使用标准系统 Sheet；iOS 上保持可展开 `[.medium, .large]` Detent。
    @ViewBuilder
    func adaptiveCommentSheetDetents(selection: Binding<PresentationDetent>) -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            self.presentationSizing(.page)
        } else {
            self
                .presentationDetents([.medium, .large], selection: selection)
                .presentationDragIndicator(.visible)
        }
        #else
        self
        #endif
    }

    /// 无绑定版：iPadOS 上使用标准系统 Sheet，iOS 上保持 `[.medium, .large]` 可展开 Detent。
    @ViewBuilder
    func adaptiveCommentSheetDetents() -> some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            self.presentationSizing(.page)
        } else {
            self
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        #else
        self
        #endif
    }
}
