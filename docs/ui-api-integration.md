# iPili UI 与 API 接入契约

版本 1。本文定义 Swift 服务接口与验收行为，数据层位于 `iPili/Services/`。上游映射来自本地 PiliPlus `217fb54f5`，认证、权限、错误码和媒体可用性需要真实账号联调。首版采用单账号扫码、普通投稿视频、私信与通知读取、按分 P 离线下载。搜索词历史沿用现有 `SearchHistoryStore`，本文的浏览记录指观看历史。

## 依赖与状态

应用在根视图创建一个 `@MainActor @Observable` 的 `AppServices`，通过 `.environment(services)` 注入。预览和 UI 测试注入内存实现。服务协议以 `async throws` 暴露操作，数据层负责 HTTP、DTO、凭据、签名和账号隔离。播放器与普通列表复用现有 `Video`、`VideoPage`、`VideoRelation`，摘要不足以构造完整 `Video` 时按 `bvid` 获取详情。

```swift
// 接口节选。各服务协议的成员见后续章节。
@MainActor @Observable
final class AppServices {
    let account: any AccountAPI
    let history: any HistoryAPI
    let inbox: any InboxAPI
    let interactions: any InteractionAPI
    let later: any WatchLaterAPI
    let blocking: any BlockingAPI
    let downloads: any DownloadsAPI

    // 由应用入口注入服务；实现与初始化器由数据层提供。
}

struct VideoKey: Hashable, Sendable {
    let aid: Int
    let bvid: String
}
struct PlaybackKey: Hashable, Sendable {
    let video: VideoKey
    let cid: Int
}
struct CursorPage<Item: Sendable, Cursor: Sendable>: Sendable {
    let items: [Item]
    let next: Cursor?
}
enum ServiceError: Error, Sendable {
    case loginRequired, sessionExpired, invalidInput, forbidden, unavailable
    case rateLimited(retryAfterSeconds: Int?)
    case transport, invalidResponse, outcomeUnknown, insufficientStorage
    case rejected(code: Int, message: String)
}
```

- `aid` 是投稿稿件 ID，`bvid` 用于视频跳转，`cid` 标识分 P，`mid` 标识账号。列表的服务端顺序保持原样，按各资源 ID 去重。各功能的游标定义为独立的不透明值类型，首屏传 `nil`，`next == nil` 表示已到末页；筛选条件或账号变化时丢弃旧游标。
- UI 状态至少区分首次加载、成功为空、已加载、继续加载、加载失败。翻页失败保留当前内容及游标。刷新替换列表和游标，旧任务即使晚到也无法覆盖新结果。账号失效显示登录入口，网络失败显示重试入口，取消请求静默处理。写操作按资源和动作限制并发。
- 登录态读取不会静默降级为游客。超时等无法判断是否已提交的写操作返回 `.outcomeUnknown`，先重新读取服务端状态。投币绝不自动重发。切换账号或退出时清空账号数据和待执行操作，使用会话代次丢弃旧响应。
- 时间点统一为 `Date`，播放进度和时长为整数秒，消息序列号保留整数精度。UI 文案按错误分类展示，日志和状态快照省略 Cookie、CSRF、访问令牌、私信正文与媒体签名 URL。

## 登录与大会员

```swift
@MainActor
protocol AccountAPI: AnyObject {
    var state: SessionState { get }  // 实现通过 Observation 发布
    func restore() async throws
    func beginQRLogin() async throws -> QRChallenge
    func pollQRLogin(_ challenge: QRChallenge) async throws -> QRPoll
    func cancelQRLogin()
    func cancelQRLogin(_ challenge: QRChallenge)
    func refreshProfile() async throws -> AccountProfile
    func signOut() async
}
```

`SessionState` 包含 `.restoring`、`.guest`、`.authenticated(AccountProfile)`、`.expired`。登录成功前校验凭据及自身资料；恢复遇到暂时网络故障时保留凭据供重试，确认失效后清理。退出总能清除本机凭据并切回游客。凭据写入 Keychain。

`QRChallenge` 提供 `url: URL`、`expiresAt: Date?`、`pollInterval: Duration`，服务内部保存关联令牌。轮询结果为 `.waiting`、`.scanned`、`.expired`、`.signedIn(AccountProfile)`；离开页面取消轮询，新二维码使旧 challenge 失效。二维码画面使用返回 URL 生成。

`AccountProfile` 提供 `mid: Int`、`name: String`、`avatarURL: URL?`、`vip: VIPStatus`。`VIPStatus` 提供 `isActive: Bool?`、`type: Int?`、`expiresAt: Date?`；服务端确认激活后显示会员标识，字段缺失显示未知或省略会员徽标。画质和下载权限由实际播放源响应决定。

```swift
// 登录页放在 .task(id: loginAttempt) 中。showQR、showScanStatus 由页面实现。
let challenge = try await services.account.beginQRLogin()
showQR(challenge.url)
defer { services.account.cancelQRLogin(challenge) }
while !Task.isCancelled {
    try await Task.sleep(for: challenge.pollInterval)
    switch try await services.account.pollQRLogin(challenge) {
    case .waiting: continue
    case .scanned: showScanStatus()
    case .expired: return showExpired()
    case .signedIn(let profile): return finishLogin(profile)
    }
}
```

## 浏览记录

```swift
protocol HistoryAPI: Sendable {
    func page(after: HistoryCursor?) async throws -> CursorPage<HistoryEntry, HistoryCursor>
    func remove(_ id: HistoryEntry.ID) async throws
    func report(_ event: PlaybackHistoryEvent) async throws
}
```

`HistoryEntry` 提供服务端删除键 `id`、标题、封面、观看时间、`PlaybackKey?` 和 `resumeSeconds: Int?`；不可用或非首版支持类型可展示但不可播放。完播状态单独表达，禁止把负数哨兵直接交给播放器。`PlaybackHistoryEvent` 提供 `key: PlaybackKey`、`positionSeconds: Int`、`reason`（开始、定时、离开、切 P、进后台、完播）。播放器桥接层在确认实际播放后开始上报，合并连续进度，离开时捕获旧分 P 的快照。画中画继续播放时沿用同一个上报会话。游客播放不发账号历史写请求。

```swift
let page = try await services.history.page(after: nil)
// 页面通过 @Environment(PlayerRouter.self) 读取 router。
if entry.playbackKey != nil {
    router.open(entry)
}
```

## 收件箱

```swift
protocol InboxAPI: Sendable {
    func unread() async throws -> InboxUnread
    func conversations(after: ConversationCursor?) async throws
        -> CursorPage<Conversation, ConversationCursor>
    func messages(in id: Conversation.ID, before: MessageCursor?) async throws
        -> CursorPage<InboxMessage, MessageCursor>
    func acknowledge(_ id: Conversation.ID, through sequence: Int64) async throws
    func notifications(_ kind: NotificationKind, after: NotificationCursor?) async throws
        -> CursorPage<InboxNotification, NotificationCursor>
}
```

`InboxUnread` 含私信、回复、@、收到的赞和系统通知各自的计数，可用性未知时保留未知值。会话 ID 包含对端 `mid` 和会话类型；`Conversation` 提供标题、头像、最后消息摘要、未读数；`InboxMessage` 含 `sequence: Int64`、发送者、时间和内容分类，未知类型给出占位。详情首屏取最新窗口，页面按时间从旧到新渲染，向上加载更早窗口。已读确认提交实际展示过的最新入站消息序列号，成功后刷新未读汇总。通知按 `.replies`、`.mentions`、`.likes`、`.system` 隔离游标；首版通知列表提供读取，私信显式确认已读。

```swift
let page = try await services.inbox.messages(in: conversation.id, before: nil)
renderMessages(page.items)
if let shownInboundSequence = latestDisplayedInboundSequence() {
    try await services.inbox.acknowledge(conversation.id, through: shownInboundSequence)
    renderUnread(try await services.inbox.unread())
}
```

## 点赞、投币、收藏

```swift
protocol InteractionAPI: Sendable {
    func relation(for video: VideoKey) async throws -> VideoRelation
    func setLiked(_ liked: Bool, for video: VideoKey) async throws -> VideoRelation
    func addCoins(_ amount: CoinAmount, alsoLike: Bool, to video: VideoKey) async throws
        -> VideoRelation
    func folders(for video: VideoKey) async throws -> [FavoriteFolder]
    func favoriteFolders() async throws -> [FavoriteFolder]
    func favorites(in folderID: Int, after: FavoritesCursor?) async throws
        -> CursorPage<FavoriteVideo, FavoritesCursor>
    func updateFavorites(for video: VideoKey, add: Set<Int>, remove: Set<Int>) async throws
        -> VideoRelation
}
```

`CoinAmount` 取 `.one` 或 `.two`，界面确认数量和是否同时点赞后提交，实际额度受服务端约束。`FavoriteFolder` 提供 `id: Int`、`title: String`、`containsVideo: Bool`。资料库调用 `favoriteFolders()`，进入文件夹后调用 `favorites(in:after:)`。条目的 `video` 为空时展示标题和封面，禁用播放。收藏编辑界面先读取文件夹归属，按编辑前后的选择差集提交，两个集合不得重叠，空变更直接结束。点赞、投币、收藏成功后以返回的关系替换 UI 状态，视频统计以刷新后的统计为准。游客直接进入登录流程。

```swift
relation = try await services.interactions.setLiked(!relation.like, for: key)
// 在投币确认按钮中调用。
relation = try await services.interactions.addCoins(.one, alsoLike: false, to: key)

let folders = try await services.interactions.folders(for: key)
let original = Set(folders.filter { $0.containsVideo }.map { $0.id })
// selectedIDs 为编辑完成的 Set<Int>。
relation = try await services.interactions.updateFavorites(
    for: key,
    add: selectedIDs.subtracting(original),
    remove: original.subtracting(selectedIDs)
)
```

## 稍后观看与拉黑

```swift
protocol WatchLaterAPI: Sendable {
    func page(after: WatchLaterCursor?) async throws
        -> CursorPage<WatchLaterEntry, WatchLaterCursor>
    func setIncluded(_ included: Bool, video: VideoKey) async throws
}
protocol BlockingAPI: Sendable {
    func page(after: BlockedCursor?) async throws -> CursorPage<BlockedUser, BlockedCursor>
    func setBlocked(_ blocked: Bool, mid: Int) async throws
    func blockedIDs() async throws -> Set<Int>
}
```

`WatchLaterEntry` 提供稿件 ID、标题、封面、观看进度（可空）与可播放标记；添加和移除成功后更新共享列表或标记重新拉取。当前视频的稍后看状态未加载时应显示添加动作或未知状态，避免推断它已被移除。`BlockedUser` 提供 `mid`、昵称、头像；`blockedIDs()` 返回当前账号的完整黑名单快照，分页尚未拉完时保留上一次有效快照。推荐、搜索和相关推荐按 `owner.mid` 过滤，拉黑成功后立即更新。解除拉黑后刷新列表以恢复可见内容。

```swift
try await services.later.setIncluded(true, video: key)
try await services.blocking.setBlocked(true, mid: video.owner.mid)
let blocked = try await services.blocking.blockedIDs()
// refreshFeed 使用过滤后的数据刷新页面。
refreshFeed(excluding: blocked)
```

## 离线下载

```swift
protocol DownloadsAPI: Sendable {
    func updates() async -> AsyncStream<[DownloadItem]>
    func options(for key: PlaybackKey) async throws -> [DownloadOption]
    func enqueue(_ key: PlaybackKey, option: DownloadOption) async throws -> DownloadItem.ID
    func pause(_ id: DownloadItem.ID) async throws
    func resume(_ id: DownloadItem.ID) async throws
    func remove(_ id: DownloadItem.ID) async throws
    func localPlaybackURL(_ id: DownloadItem.ID) async throws -> URL
}
```

`DownloadOption` 提供画质代码、展示名与可选大小估计。`DownloadItem` 提供稳定 ID、分 P、标题、实际画质、进度（0…1，可空）和阶段 `.queued`、`.downloading`、`.paused`、`.failed`、`.completed`。按账号、稿件、分 P、画质去重；重复入队返回原任务 ID。订阅立即收到当前快照，取消 UI 任务关闭该订阅。暂停会取消当前传输，继续或失败重试会重新获取源并传输整个文件。任务持久化、恢复、下载源续签及临时文件清理由服务完成；重启时对齐后台会话与本地任务清单。退出后隔离该账号下载；已恢复的有效账号可在断网时播放已完成文件。播放 URL 为经验证存在的本地文件，仅在完成态可取；首次只开放可验证的完整 MP4，分段或 DASH 源未支持时给出明确不可用状态。

```swift
let options = try await services.downloads.options(for: playbackKey)
showDownloadOptions(options)
// 用户选择后提交。
let id = try await services.downloads.enqueue(playbackKey, option: selectedOption)
// 下载页在账号变化时重新订阅。
.task(id: services.accountGeneration) {
    await services.synchronizeDownloads()
    for await snapshot in await services.downloads.updates() {
        items = snapshot
    }
}
// 用户选择已完成任务时调用。
playLocalFile(try await services.downloads.localPlaybackURL(id))
```

## 上游映射与联调检查

下表路径是参考实现或待验证的候选。调用示例里的渲染、路由与提示函数是 UI 自身的接入点。

| 能力 | 上游映射 | 认证、参数与联调重点 |
|---|---|---|
| 扫码 | PiliPlus TV 扫码为 POST `passport.bilibili.com/x/passport-tv-login/qrcode/{auth_code,poll}`；Web 扫码候选为 GET `/x/passport-login/web/qrcode/{generate,poll}` | 验证 Web 流的二维码状态、凭据交接与后续接口兼容性；若选 TV 流，先验证其认证与存储边界 |
| 自身资料 | GET `/x/web-interface/nav` | 绑定已登录会话，解析登录状态、`mid` 与会员字段 |
| 观看历史 | GET `/x/web-interface/history/cursor`；POST `/x/v2/history/{report,delete}` 与 `/x/click-interface/web/heartbeat` | 列表保持 `max`、`view_at` 游标；写操作附 CSRF；心跳验证稿件、`cid`、`played_time` 和完播语义 |
| 私信和通知 | GET `api.vc.bilibili.com/session_svr/v1/session_svr/{single_unread,get_sessions}`、`api.vc.bilibili.com/svr_sync/v1/svr_sync/fetch_session_msgs`、`/x/msgfeed/{unread,reply,at,like}`、`message.bilibili.com/x/sys-msg/query_notify_list`；GET `api.vc.bilibili.com/session_svr/v1/session_svr/update_ack`（参考实现的签名写操作） | Cookie 按受信主机限制；验证签名、分类游标、`talker_id`、`session_type`、`ack_seqno` 与 CSRF |
| 视频关系、点赞、投币 | GET `/x/web-interface/archive/relation`；PiliPlus POST `app.bilibili.com/x/v2/view/{like,coin/add}`，Web 写接口候选为 `/x/web-interface/archive/like` 与 `/x/web-interface/coin/add` | 按选定端点验证认证、点赞开关编码与 `multiply`、`select_like`；App 与 Web 参数分别映射 |
| 收藏 | GET `/x/v3/fav/folder/created/list-all`、`/x/v3/fav/resource/list`；POST `/x/v3/fav/resource/batch-deal` | 查询按用户和视频过滤；提交资源、增减文件夹列表及 CSRF |
| 稍后观看 | GET `/x/v2/history/toview/web`；POST `/x/v2/history/toview/{add,v2/dels}` | 列表按参考实现 WBI 签名分页；验证 `aid`／`bvid`、移除 `resources` 与 CSRF |
| 拉黑 | GET `/x/relation/blacks`；POST `/x/relation/modify` | 验证 `fid`、`act` 拉黑与解除语义、来源参数和 CSRF |
| 下载 | 复用稿件播放源解析（现有 `/x/player/wbi/playurl`），经 CDN 下载 | 校验实际画质、媒体格式、文件完整性与账号权限；CDN 请求只带所需媒体头 |

未列主机的 API 路径使用 `api.bilibili.com`。参考源按本地树相对路径定位为 `lib/http/{api,login,user,msg,video,fav,black,download}.dart`、`lib/models/user/info.dart`、`lib/services/download/`。标准 JSON 响应先检查 HTTP 和业务 `code`，二维码还需解析内部状态；允许无 `data` 的成功写操作。正式接入时按各端点记录参数表、真实业务错误码及对应错误分类。

验收包括二维码过期与旧轮询、会员未知与失效、游客正常浏览、退出与迟到响应、历史切 P 和续播、消息翻页与已读、写操作乱序及投币结果未知、收藏差集、拉黑过滤、下载恢复与断网播放。先用固定响应验证边界，再用真实账户确认适用的读写协议。

## UI 接入交接

- `iPiliApp` 已注入 `AppServices` 并启动会话恢复。使用 `@Environment(AppServices.self) private var services` 读取，页面的账号列表任务使用 `.task(id: services.accountGeneration)`。根视图预览可通过 `AppServices.init(account:history:inbox:interactions:later:blocking:downloads:)` 注入替身。
- 首页和资料库从 `services.account.state` 读取头像、昵称和大会员状态。已有播放器的点赞、投币、收藏按钮需要由 UI 接入上面的服务调用；绑定服务端返回的 `VideoRelation`，去除本地模拟切换及重复加计数。首次打开播放器的关系读取已走视频仓库。
- 视频仓库已按拉黑名单过滤新加载的推荐、搜索和相关推荐。拉黑操作成功后立即从 UI 已加载的列表移除该 UP 主的视频，解除拉黑后刷新相应列表。
- 历史页面通过 `PlayerRouter.open(_ entry: HistoryEntry)` 跳转。播放器已处理分 P、续播和历史进度上报。下载页使用 `localPlaybackURL` 驱动本地 AVPlayer，可在断网时独立打开文件。
- 当前认证实现使用 Web 二维码和 Web 点赞／投币路径，收件箱的私信已读采用参考代码里的签名 GET。请用联调账号确认登录凭据、写入后的可见状态、消息分页和会员画质；本地模拟测试覆盖解析与状态边界。

## 动态、番剧与设置

应用的 `AppServices.live(persistent:)` 注入动态与番剧服务和可观察的本机设置。SwiftUI 页面使用 `@Environment(AppServices.self) private var services`，再通过 `services.dynamics`、`services.pgc` 与 `services.settings` 取用。手工初始化的预览与测试可以注入替身。两项网络服务在手工初始化时为可选值，页面可将缺失映射到不可用状态。

### 动态

```swift
protocol DynamicsAPI: Sendable {
    func page(_ feed: DynamicsFeed, after cursor: DynamicsCursor?) async throws
        -> CursorPage<DynamicPost, DynamicsCursor>
    func detail(id: String) async throws -> DynamicPost
    func setLiked(_ liked: Bool, id: String) async throws
    func replies(for post: DynamicPost, sort: ReplySortMode, page: Int) async throws
        -> CursorPage<Reply, Int>
    func subReplies(for post: DynamicPost, root: Int, page: Int) async throws
        -> CursorPage<Reply, Int>
    func addReply(to post: DynamicPost, text: String, root: Int?, parent: Int?) async throws
    func mentions(matching keyword: String) async throws -> [DynamicMention]
    func publish(_ draft: DynamicDraft) async throws
    func remove(id: String) async throws
    func setPinned(_ pinned: Bool, id: String) async throws
}
```

- 所有操作使用当前登录态。分类为 `.all`、`.video`、`.pgc`、`.article`、`.creator(mid)`、`.topic(id:sort:)`。时间线游标以 `nil` 开始，保留响应的 `next` 并按字符串 ID 追加去重。清空或切换分类、话题排序或账号时重置游标。若可见页为空但仍有 `next`，保留加载更多入口。
- `DynamicPost` 含 `id`、`kind`、作者、时间、正文、图片、`videoID`、`episodeID`、`originalID`、话题、赞状态及评论资源标识。图片与缺失字段按实际返回展示。正文当前是纯文本，图片大图使用 `images`。点击转发原帖调用 `detail(id:)`，普通投稿通过现有视频详情及路由打开，番剧先调用 `pgc.season(.episode(id))`。
- UI 缓存原始条目并渲染 `services.settings.visibleDynamics(posts, blockedIDs: blockedIDs)`，其中 `blockedIDs` 从 `services.blocking.blockedIDs()` 获取并按账号代次更新。评论渲染调用 `visibleReplies`。评论页号从 1 开始，主评论提交时 `root/parent` 均传 `nil`，楼中楼传根评论 ID，回复其中某条时另传目标评论 ID。
- 纯文本可调用协议扩展 `publish(text:reposting:)`，仅发布时省略 `reposting`。复合草稿使用 `DynamicDraft(content:images:repostID:)`。正文段落支持 `.text`、`.emoji`（传平台表情令牌）和 `.mention(name:mid:)`。上传由服务执行，图文草稿最多九张，传实际 JPEG、PNG、GIF 或 WebP 数据。转发可携带正文。当前表情面板的数据源由 UI Agent 另接。
- 同一资源的写入按钮在请求期间禁用。成功后回读详情、评论或首屏。遇到 `.outcomeUnknown` 保留草稿并刷新确认发布结果。投票、预约、编辑、专栏完整内容和话题折叠卡暂未接入。

```swift
let page = try await dynamics.page(.video, after: nil)
let visible = services.settings.visibleDynamics(page.items, blockedIDs: blockedIDs)
try await dynamics.publish(DynamicDraft(content: [
    .text("推荐给 "),
    .mention(name: selectedMention.name, mid: selectedMention.id),
    .text(" 看")
]))
```

上游映射见 PiliPlus `lib/http/dynamics.dart` 的 `followDynamic`、`dynamicDetail`、`topicFeed`、`thumbDynamic`、`createDynamic`、`dynMention`、`setTop/rmTop`，以及 `lib/http/msg.dart` 的 `uploadBfs/removeDynamic` 和 `lib/http/reply.dart` 的评论读取、`lib/http/video.dart` 的评论发布。

### 番剧

```swift
protocol PGCAPI: Sendable {
    func filters(for query: PGCIndexQuery) async throws -> [PGCFilter]
    func index(_ query: PGCIndexQuery, page: Int) async throws -> CursorPage<PGCSeasonSummary, Int>
    func timeline(type: Int, before: Int, after: Int) async throws -> [PGCTimelineDay]
    func season(_ selection: PGCSelection) async throws -> PGCSeason
    func playInfo(for episode: PGCEpisode, quality: Int?) async throws -> PlayInfo
    func following(type: Int, status: PGCFollowStatus?, page: Int) async throws
        -> CursorPage<PGCSeasonSummary, Int>
    func followState(seasonID: Int) async throws -> Bool
    func setFollowing(_ following: Bool, seasonID: Int) async throws -> Bool
    func setFollowStatus(_ status: PGCFollowStatus, seasonID: Int) async throws
}
```

- 索引、时间表、季度详情和播放地址支持游客请求，已登录时携带凭据。索引 `PGCIndexQuery` 默认 `seasonType = 1, type = 0`，指定 `indexType` 时由该分类决定索引范围。先读取筛选项，把各组第一项的 ID 写入 `filters` 作为初始条件，再请求索引。索引与追番页号从 1 开始。时间表 `before/after` 为请求的前后天数，`type` 按上游分类传入。
- `PGCSelection` 为 `.season(Int)` 或 `.episode(Int)`。详情提供 `summary`、`synopsis` 与 `episodes`。剧集点击和深链保留剧集 ID，播放取该项自己的 `cid`。播放地址先尝试 `/ogv/player/playview`，再尝试 `/pgc/player/web/v2/playurl` 的单文件流。当前 AVPlayer 接入支持单段 URL 及备份源。DASH、分段流和受限媒体可能返回 `.unavailable` 或上游错误。界面保留剧集详情，并显示播放失败及适当的重试或登录入口。
- 番剧页面使用独立的剧集选择或播放路由。现有 `PlayerRouter` 用于普通投稿，番剧 UI Agent 可复用 `PlayerController` 的剧集加载及画质方法。切集先取消上一请求，并在结果应用前检查当前选择。番剧暂时不写入普通投稿历史。
- 追番接口需要登录，`type` 取 1（番剧）或 2（影视），`status` 为 `.planned`、`.watching`、`.completed`。新增或取消以 `setFollowing` 回读的布尔值刷新按钮。状态修改后刷新追番列表。遇到 `.outcomeUnknown` 时先回读。

```swift
let season = try await pgc.season(.episode(episodeID))
if let episode = season.episodes.first(where: { $0.id == episodeID }) {
    let info = try await pgc.playInfo(for: episode, quality: nil)
    try Task.checkCancellation() // 放在以当前 episodeID 为键的任务中
    controller.load(episode: episode, info: info,
                    autoplay: services.settings.preferences.autoplay)
    // 画质菜单使用 controller.switchQuality(to:episode:using:)。
}
```

上游映射见 PiliPlus `lib/http/pgc.dart` 的索引、时间表和 `seasonStatus`，`lib/http/search.dart` 的 `pgcInfo`，`lib/http/video.dart` 的播放及追番写入，以及 `lib/http/fav.dart` 的 `favPgc`。

### 设置与用户名屏蔽

```swift
// @MainActor。以下为 SettingsStore 的界面调用成员。
var preferences: ContentPreferences { get }
var blockedNames: [BlockedNameRule] { get }
func setPreferences(_ value: ContentPreferences)
func addBlockedName(_ name: String, scope: BlockedNameScope) throws
func setBlockedName(id: UUID?, name: String, scope: BlockedNameScope) throws
func removeBlockedName(_ id: UUID)
func blocks(_ name: String, in scope: BlockedNameScope) -> Bool
func visibleDynamics(_ posts: [DynamicPost], blockedIDs: Set<Int> = []) -> [DynamicPost]
func visibleReplies(_ replies: [Reply]) -> [Reply]
```

- `ContentPreferences` 提供 `autoplay`（默认开启）、`danmakuEnabled`（默认开启）与 `defaultReplySort`（默认最热）。普通视频界面在打开稿件时读取它们。番剧页面在剧集播放器加载时读取自动播放设置。修改选项时复制当前值、更新字段，再调用 `setPreferences`。现有播放器内的弹幕开关作用于本次观看。
- `BlockedNameRule` 提供 `id`、`name`、`scope`，范围为 `.creators`、`.comments`、`.both`。前后空白忽略，按大小写无关的完整显示名匹配。重复添加同一规范化名称会更新原规则；修改规则为另一条已存在名称会抛出 `.invalidInput`。偏好与名单保存在设备上，切换账号后仍可使用。
- 推荐、视频搜索、相关推荐、主评论及楼中楼已消费本机规则。动态界面从原始数组派生可见数组，沿用服务端游标和总量。MID 黑名单继续由 `services.blocking` 管理。设置 UI 需提供新增、编辑范围、删除及输入校验。检查更新暂无入口。

以上服务的真实账号写入、线上番剧片源和 iOS 26.2 运行情况仍需联调。
