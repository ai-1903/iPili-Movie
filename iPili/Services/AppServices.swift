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
    let spotlight: LibrarySpotlight?
    let settings: SettingsStore
    let dynamics: (any DynamicsAPI)?
    let pgc: (any PGCAPI)?
    let member: (any MemberAPI)?

    init(account: any AccountAPI, history: any HistoryAPI, inbox: any InboxAPI,
         interactions: any InteractionAPI, subscriptions: any SubscriptionAPI,
         later: any WatchLaterAPI, blocking: any BlockingAPI, downloads: any DownloadsAPI,
         settings: SettingsStore? = nil,
         dynamics: (any DynamicsAPI)? = nil, pgc: (any PGCAPI)? = nil,
         member: (any MemberAPI)? = nil, spotlight: LibrarySpotlight? = nil) {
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
        self.spotlight = spotlight
    }

    static func live(persistent: Bool) -> AppServices {
        let account = AccountService(transport: BiliAccountTransport(), persistent: persistent)
        let api = SignedInAPI(account: account)
        #if os(iOS)
        let spotlight = persistent ? LibrarySpotlight() : nil
        #else
        let spotlight: LibrarySpotlight? = nil
        #endif
        let library = LibraryService(api: api, spotlight: spotlight)
        let downloads = DownloadService(api: api, persistent: persistent)
        Task { await downloads.prepare() }
        return AppServices(account: account, history: library, inbox: InboxService(api: api),
                           interactions: library, subscriptions: library, later: library,
                           blocking: library, downloads: downloads,
                           settings: SettingsStore(defaults: persistent ? .standard : nil),
                           dynamics: DynamicsService(api: api), pgc: PGCService(api: api),
                           member: MemberService(api: api), spotlight: spotlight)
    }

    var accountGeneration: Int { (account as? AccountService)?.generation ?? 0 }

    #if os(iOS)
    var spotlightGeneration: Int? {
        if case .restoring = account.state { return nil }
        return accountGeneration
    }

    func refreshSpotlightLibrary() async {
        guard spotlight != nil, let library = interactions as? LibraryService,
              let generation = spotlightGeneration else { return }
        await library.refreshSpotlightLibrary(generation: generation)
    }

    func observeSpotlightDownloads() async {
        guard let spotlight, let account = account as? AccountService,
              spotlightGeneration != nil else { return }
        spotlight.synchronizeAccount(account)
        guard let session = try? account.snapshot() else { return }
        var previous: [LibrarySpotlight.Entry]?
        for await snapshot in await downloads.updates() {
            guard !Task.isCancelled, accountGeneration == session.generation else { return }
            let entries = snapshot.filter { $0.phase == .completed }.map {
                LibrarySpotlight.Entry(key: $0.id.uuidString, title: $0.title, subtitle: "已下载",
                                       videoID: $0.key.video.bvid)
            }.sorted { $0.key < $1.key }
            guard previous != entries else { continue }
            previous = entries
            spotlight.update(entries, domain: "downloads", owner: session.mid,
                             generation: session.generation, account: account, replacing: true)
        }
    }
    #endif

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
