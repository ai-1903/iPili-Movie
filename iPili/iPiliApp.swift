import SwiftUI

#if os(iOS)
import UIKit
import CoreSpotlight

@MainActor
private final class DownloadAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, willContinueUserActivityWithType userActivityType: String) -> Bool {
        userActivityType == CSQueryContinuationActionType || userActivityType == CSSearchableItemActionType
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        DownloadBackgroundEvents.register(identifier, handler: completionHandler)
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationManager.orientationLock
    }
}
#endif

@main
struct iPiliApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(DownloadAppDelegate.self) private var downloadDelegate
    #endif

    @State private var services: AppServices
    @State private var uiState = AppUIState()
    @State private var commentWindowCoordinator = CommentWindowCoordinator()
    @State private var updateCoordinator = AppUpdateCoordinator()
    #if os(macOS)
    @State private var macSearchHistory = SearchHistoryStore()
    @State private var macCollectionsStore = LibraryCollectionsStore()
    @State private var macPlayerRouter = PlayerRouter()
    #endif
    private let repository: any VideoRepository

    init() {
        let sample = ProcessInfo.processInfo.arguments.contains("-useSampleData")
        let services = AppServices.live(persistent: !sample)
        _services = State(initialValue: services)
        if sample {
            repository = SampleVideoRepository()
        } else {
            let api = (services.account as? AccountService).map { SignedInAPI(account: $0) }
            repository = BilibiliVideoRepository(
                accountAPI: api, library: services.blocking as? LibraryService, settings: services.settings
            )
            // 搜索优先走账号 Cookie（排序与站内一致），未登录时 SearchService 自动回退游客态。
            Task { await SearchService.shared.setAccount(api) }
        }
    }

    var body: some Scene {
        WindowGroup(id: "main-window") {
            #if os(macOS)
            MacRootView()
                .environment(\.videoRepository, repository)
                .environment(services)
                .environment(uiState)
                .environment(commentWindowCoordinator)
                .environment(updateCoordinator)
                .environment(macSearchHistory)
                .environment(macCollectionsStore)
                .environment(macPlayerRouter)
                .task { try? await services.account.restore() }
                .task(id: services.accountGeneration) {
                    await macCollectionsStore.loadIfNeeded(using: services)
                    await services.synchronizeDownloads()
                    await uiState.syncAccountSideEffects(using: services)
                }
            #else
            RootView()
                .environment(\.videoRepository, repository)
                .environment(services)
                .environment(uiState)
                .environment(commentWindowCoordinator)
                .environment(updateCoordinator)
                .task { try? await services.account.restore() }
                .task(id: services.accountGeneration) {
                    await services.synchronizeDownloads()
                    await uiState.syncAccountSideEffects(using: services)
                }
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 740)
        .commands { MacSearchCommands() }
        #endif

        // 独立评论窗口（iPadOS 横屏分屏使用，默认窄宽以便系统优先分配 1/3 侧边比例；同步为 macOS 预留）
        WindowGroup("评论", id: VideoCommentsWindow.sceneID, for: String.self) { $videoID in
            VideoCommentsWindowView(windowValue: videoID)
                .environment(\.videoRepository, repository)
                .environment(services)
                .environment(uiState)
                .environment(commentWindowCoordinator)
        }
        .defaultSize(width: 380, height: 800)
        #if os(macOS)
        .restorationBehavior(.disabled)
        #endif
    }
}
