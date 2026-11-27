import SwiftUI

#if os(iOS)
import UIKit

@MainActor
private final class DownloadAppDelegate: NSObject, UIApplicationDelegate {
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
    private let repository: any VideoRepository

    init() {
        let sample = ProcessInfo.processInfo.arguments.contains("-useSampleData")
        let services = AppServices.live(persistent: !sample)
        _services = State(initialValue: services)
        if sample {
            repository = SampleVideoRepository()
        } else {
            let api = (services.account as? AccountService).map { SignedInAPI(account: $0) }
            repository = BilibiliVideoRepository(accountAPI: api, library: services.blocking as? LibraryService)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(\.videoRepository, repository)
                .environment(services)
                .environment(uiState)
                .task { try? await services.account.restore() }
                .task(id: services.accountGeneration) {
                    await services.synchronizeDownloads()
                    await uiState.syncAccountSideEffects(using: services)
                }
        }
    }
}
