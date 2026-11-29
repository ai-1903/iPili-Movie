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
    let settings: SettingsStore
    let dynamics: (any DynamicsAPI)?
    let pgc: (any PGCAPI)?
    let member: (any MemberAPI)?

    init(account: any AccountAPI, history: any HistoryAPI, inbox: any InboxAPI,
         interactions: any InteractionAPI, subscriptions: any SubscriptionAPI,
         later: any WatchLaterAPI, blocking: any BlockingAPI, downloads: any DownloadsAPI,
         settings: SettingsStore? = nil,
         dynamics: (any DynamicsAPI)? = nil, pgc: (any PGCAPI)? = nil,
         member: (any MemberAPI)? = nil) {
        self.account = account
        self.history = history
        self.inbox = inbox
        self.interactions = interactions
        self.subscriptions = subscriptions
        self.later = later
        self.blocking = blocking
        self.downloads = downloads
        self.settings = settings ?? SettingsStore()
        self.dynamics = dynamics
        self.pgc = pgc
        self.member = member
    }

    static func live(persistent: Bool) -> AppServices {
        let account = AccountService(transport: BiliAccountTransport(), persistent: persistent)
        let api = SignedInAPI(account: account)
        let library = LibraryService(api: api)
        let downloads = DownloadService(api: api, persistent: persistent)
        Task { await downloads.prepare() }
        return AppServices(account: account, history: library, inbox: InboxService(api: api),
                           interactions: library, subscriptions: library, later: library,
                           blocking: library, downloads: downloads,
                           settings: SettingsStore(defaults: persistent ? .standard : nil),
                           dynamics: DynamicsService(api: api), pgc: PGCService(api: api),
                           member: MemberService(api: api))
    }

    var accountGeneration: Int { (account as? AccountService)?.generation ?? 0 }

    struct HomeRecommendationContext: Hashable {
        let accountGeneration: Int
        let source: RcmdSourceOption
    }

    var homeRecommendationContext: HomeRecommendationContext {
        HomeRecommendationContext(accountGeneration: accountGeneration, source: settings.preferences.rcmdSource)
    }

    func synchronizeDownloads() async {
        guard let account = account as? AccountService, let downloads = downloads as? DownloadService else { return }
        let mid = try? account.snapshot().mid
        await downloads.activate(mid: mid, generation: account.generation)
    }
}
