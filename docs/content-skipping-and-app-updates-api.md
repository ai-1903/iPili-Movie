# 内容跳过与检查更新 API

本文是 iPili 的界面接入契约。当前 worktree 提供 Swift 服务、设置模型和播放器状态，界面由下一阶段接入。用户可见名称统一用「内容跳过」。源码里的 SponsorBlock 命名对应社区服务协议。

## 内容跳过

### 设置

在主线程通过 `AppServices.settings.preferences` 读写。现有 `SettingsStore` 会持久化修改，旧设置文件缺少新增字段时会使用默认值。

| 字段 | 默认值 | 用途 |
| --- | --- | --- |
| `enableSponsorBlock` | `false` | 是否查询普通稿件的社区片段 |
| `sponsorBlockServer` | `https://www.bsbsb.top` | SponsorBlock 兼容服务根地址，保存时校验为 HTTPS |
| `sponsorSkipModes` | 空字典 | 按 `SponsorCategory.rawValue` 覆盖默认播放行为 |
| `sponsorTrackSkips` | `false` | 跳过成功后是否匿名上报 |
| `pgcSkipType` | `.manual` | 番剧独立选项，支持 `.off`、`.manual`、`.autoSkip` |

`SponsorSkipMode` 提供 `.off`、`.markers`、`.manual`、`.once`、`.always`。默认赞助、片头、片尾自动跳过一次，其他类别手动。用 `SponsorPlaybackSettings.defaultMode(for:)` 取得默认值。精彩时刻和整片标记没有可自动跳过的区间。分类显示名使用 `SponsorCategory.title`。

`SettingsStore.sponsorUserID()` 返回同一设置存储中的匿名标识，仅在提交或投票时调用。社区服务查询和投票使用自己的 HTTP 请求，无需 B 站登录凭证。

### 播放器接入

iOS/iPadOS 的 `VideoPlayerScreen` 和 macOS 的 `MacVideoPlayerView` 都使用 `PlayerController`，需分别接入。视图首次出现和设置变更时，将设置交给控制器。使用现有的播放器加载流程即可，控制器按当前 BVID/CID 查询片段，换源时丢弃旧请求结果。番剧由 `PGCService` 优先读取 OGV 播放响应的 `clip_info_list`，沿用现有播放接口作为回退。播放响应有片段才会提示或跳过。

```swift
.onChange(of: SponsorPlaybackSettings(services.settings.preferences), initial: true) { _, config in
    controller.configureSponsorPlayback(config)
}
```

`VideoPlayerScreen` 的 `services` 为可选值。可用 `services.map { SponsorPlaybackSettings($0.settings.preferences) }` 构造观察值，并在回调中解包。

| 播放器接口 | 界面用途 |
| --- | --- |
| `sponsorSegments: [SponsorSegment]` | 进度条标记及片段菜单。根据 `start / duration`、`end / duration` 定位并裁剪。 |
| `offeredSponsorSegment: SponsorSegment?` | 手动模式下当前可跳过的区间。非空时显示「跳过 ‹分类›」按钮。 |
| `jumpSponsorSegment(_ segment: SponsorSegment)` | 处理跳过按钮或片段菜单。普通区间跳至终点，精彩时刻跳至起点，整片标记不跳转。 |
| `sponsorSkipNotice: SponsorSkipNotice?` | 跳过成功后发出的可观察事件。可用 `onChange` 显示「已跳过 ‹分类›」。每次成功有独立事件 ID。 |
| `refreshSponsorSegments()` | 提交或投票成功后重新查询当前稿件。完成请求时先核对当前 BVID 和 CID，避免刷新已经切走的稿件。 |

`SponsorSegment` 提供 `id`、`category`、`start`、`end`、`action` 和 `isCommunity`。时间单位为秒。普通区间匹配 `start <= time && time < end`。动作 `skip` 为区间、`poi` 为时间点、`full` 为整片标记。番剧自带片段的 `isCommunity` 为 `false`，这些片段只显示和跳过，不提供投票。

### 社区服务

客户端用当前配置的服务地址构造。查询返回 404 时视为当前稿件没有片段，其他非成功状态抛出错误。提交、投票都应在请求成功后才显示成功反馈，按钮提交期间禁用。提交入口适用于有有效 BVID/CID 且已加载的普通稿件。

```swift
let client = SponsorBlockClient(server: settings.preferences.sponsorBlockServer)
let userID = settings.sponsorUserID()

try await client.submit(
    bvid: bvid, cid: cid, duration: duration, category: category,
    start: start, end: end, userID: userID
)

try await client.vote(id: segment.id, userID: userID, type: 1)
```

| Swift 方法 | HTTP 契约 |
| --- | --- |
| `segments(bvid:cid:)` | `GET /api/skipSegments`，查询参数为 `videoID`、`cid`。 |
| `submit(bvid:cid:duration:category:start:end:userID:)` | `POST /api/skipSegments`，JSON 包含 `videoID`、字符串 `cid`、`userID`、`userAgent`、`videoDuration` 和 `segments`。 |
| `vote(id:userID:type:category:)` | `POST /api/voteOnSponsorTime`，查询参数为 `UUID`、`userID`，以及 `type` 或 `category` 之一。 |
| `track(id:)` | `POST /api/viewedVideoSponsorTime`，JSON 包含 `UUID`。由控制器在用户启用上报后调用。 |

区间提交要求 `0 <= start < end <= duration`。精彩时刻传入相同的起止时间，整片标记传入 `[0, 0]`。`category.defaultAction` 提供分类对应的提交动作。投票的 `type: 1` 为赞成，`type: 0` 为反对。更改分类时传 `category`，并省略 `type`。

## 检查更新

`AppUpdateService.availableRelease(currentVersion:)` 是启动检查和手动检查共用的异步入口。

```swift
let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
if let currentVersion,
   let release = try await AppUpdateService.availableRelease(currentVersion: currentVersion) {
    // 交给界面展示 release。
}
```

| 结果 | 含义及交互 |
| --- | --- |
| `AppRelease` | 有更新。展示 `tag` 和可选的 `body`，用 `platformAssets` 提供适用下载，并给出 `htmlURL` 发布页入口。 |
| `nil` | 无可用的更新，包括仓库没有正式发布、标签无法比较、本地版本相同或更高。手动检查可提示「未发现新版本」。 |
| 抛出错误 | 请求、HTTP 或解析失败。手动检查显示失败并允许重试，启动检查可保持静默。 |

服务请求 `GET https://api.github.com/repos/ai-1903/ipili/releases/latest`。比较正式发布标签的数字分段与 Bundle 的短版本号，支持 `v` 前缀，例如 `v1.10.0 > 1.9.9`。iOS 选择普通 IPA，macOS 选择 DMG、PKG 或名称含 `mac` 的 ZIP，visionOS 选择名称含 `vision` 的 IPA。没有匹配资产时仍可打开发布页。链接打开和下载交由系统，应用内安装未纳入此 API。

`autoCheckUpdate` 已存在于设置存储，默认关闭。建议在应用根层每次进程启动最多检查一次，避免多窗口或视图重建重复弹窗。手动入口放在「关于」或「通用」页，开启自动检查时可顺带发起一次手动检查。更新提示可提供「关闭启动时检查更新」操作，直接把该设置写为 `false`。GitHub Actions 的构建产物需要发布为 Release 资产后才会出现在此接口中。

## 实现文件

- [SponsorBlockClient.swift](../iPili/Services/SponsorBlockClient.swift)
- [PlayerController.swift](../iPili/Player/PlayerController.swift)
- [PGCService.swift](../iPili/Services/PGCService.swift)
- [SettingsStore.swift](../iPili/Services/SettingsStore.swift)
- [AppUpdateService.swift](../iPili/Services/AppUpdateService.swift)
- [UpdateAndSponsorTests.swift](../iPiliTests/UpdateAndSponsorTests.swift)
