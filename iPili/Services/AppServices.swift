import Foundation
import Observation

@MainActor @Observable
final class AppServices {
    let account: any AccountAPI
    let history: any HistoryAPI
    let inbox: any InboxAPI
    let interactions: any InteractionAPI
    let subscriptions: any SubscriptionAPI
    let later: any WatchLaterAPI
    let blocking: any BlockingAPI
    let downloads: any DownloadsAPI

    init(account: any AccountAPI, history: any HistoryAPI, inbox: any InboxAPI,
         interactions: any InteractionAPI, subscriptions: any SubscriptionAPI,
         later: any WatchLaterAPI, blocking: any BlockingAPI, downloads: any DownloadsAPI) {
        self.account = account
        self.history = history
        self.inbox = inbox
        self.interactions = interactions
        self.subscriptions = subscriptions
        self.later = later
        self.blocking = blocking
        self.downloads = downloads
    }

    static func live(persistent: Bool) -> AppServices {
        let account = AccountService(transport: BiliAccountTransport(), persistent: persistent)
        let api = SignedInAPI(account: account)
        let library = LibraryService(api: api)
        let downloads = DownloadService(api: api, persistent: persistent)
        Task { await downloads.prepare() }
        return AppServices(account: account, history: library, inbox: InboxService(api: api),
                           interactions: library, subscriptions: library, later: library,
                           blocking: library, downloads: downloads)
    }

    var accountGeneration: Int { (account as? AccountService)?.generation ?? 0 }

    func synchronizeDownloads() async {
        guard let account = account as? AccountService, let downloads = downloads as? DownloadService else { return }
        let mid = try? account.snapshot().mid
        await downloads.activate(mid: mid, generation: account.generation)
    }
}
