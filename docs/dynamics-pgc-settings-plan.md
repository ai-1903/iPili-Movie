# 动态、番剧与设置实施计划

参考本地 PiliPlus 提交 `217fb54f5`。首批服务与本机设置已进入实现，现有 Swift 签名和接入范围以 [iPili UI 与 API 接入契约](ui-api-integration.md#动态番剧与设置) 为准。下文保留整体计划，供页面接入和后续批次排期使用。

## 1. 共享基础

iPili 的 `RootView` 中动态、番剧和资料库是占位页。Today 工具栏的更多、头像和消息按钮尚无动作。应用已注入 `AppServices` 与 `VideoRepository`，服务层已有扫码、账号恢复、黑名单、互动、历史和下载等能力。播放器当前按普通投稿的 `bvid/cid` 载入视频，评论接口也使用投稿标识。

新增服务沿用 `AppServices` 注入、`CursorPage`、`ServiceError`、会话代次和现有认证传输。先接通现有扫码服务的 UI 入口，让依赖登录的动态和追番流程可用。游客可浏览公开番剧，关注动态与写操作按各接口要求使用登录态。切换账号或筛选条件时取消旧任务并丢弃晚到响应。

## 2. 动态

| 批次 | 实现 | PiliPlus 参考 |
| --- | --- | --- |
| 读取 | 全部、投稿、番剧、专栏及指定 UP 的时间线，详情、图文、转发原帖、话题与普通投稿跳转 | `lib/http/dynamics.dart` 的 `followDynamic`、`dynamicDetail`、`opusDetail`、`topicFeed` |
| 互动 | 点赞、动态评论读取和回复，按资源类型和 ID 区分动态与视频评论 | `thumbDynamic`、`lib/http/reply.dart` |
| 写入 | 发布与转发、配图上传、表情和 @ 用户、本人删除与置顶 | `createDynamic`、`dynMention`、上传和删除接口定义、`setTop/rmTop` |

动态 ID 保留字符串，分页使用服务端 offset 和末页标志。按 ID 去重，保留服务端顺序。过滤后整页为空时仍保留下一页入口，并处理服务端重复游标。未知卡片保留可展示摘要。投票、预约和动态编辑留作后续批次。写入超时先回读结果再决定是否重试。

## 3. 番剧

1. 接入索引筛选条件、结果列表和时间表。参考 `lib/http/pgc.dart` 的 `pgcIndexCondition`、`pgcIndexResult`、`pgcTimeline`，对应 `/pgc/season/index/condition`、`/pgc/season/index/result`、`/pgc/web/timeline`。
2. 接入季度资料、选集和剧集播放。参考 `Api.pgcInfo` 对应的 `/pgc/view/web/season`，以及 `Api.pgcUrl` 对应的 `/pgc/player/web/v2/playurl`。为 `PlayerRouter` 添加以 `seasonID/episodeID` 为标识的路由，保留服务端返回的 `cid`。复用播放器控制和可用的媒体能力，保留普通投稿入口。会员、地区或无可用媒体时提供明确状态。
3. 接入追番列表、新增、取消及状态更新，参考 `Api.pgcAdd/pgcDel/pgcUpdate` 和 `seasonStatus`。写入成功后刷新服务端状态。番剧长短评作为后续批次。

## 4. 设置与用户名屏蔽

以 PiliPlus 的 `lib/pages/setting/models/` 为功能盘点依据，逐项记录 iOS 消费方、默认值、存储范围和生效时机。首批接入已有消费方的播放、弹幕、动态和评论设置，以及账号和屏蔽管理。偏好由可观察的 `SettingsStore` 统一发布，普通偏好保存在本机，账号凭据继续由现有 Keychain 流程管理。PiliPlus 的备份、扩展工具和其余平台特定设置逐项评估后排期。

用户名屏蔽拟采用本机规则，支持 UP 主、评论用户或两者。按去除首尾空白并统一大小写后的完整显示名匹配。空名称拒绝保存，重名按同一规则处理，改名后按新名称重新匹配。UP 主规则应用到推荐、搜索、相关推荐和动态作者，评论规则应用到主评论、预览回复及楼中楼。已有 MID 黑名单继续使用账号级服务，两种规则任一命中即隐藏。编辑规则后当前页面立即重新计算可见列表，避免因隐藏条目导致提前结束翻页。设置界面提供查看、新增、修改适用范围和删除规则的入口。

检查更新暂缓。PiliPlus 的 `lib/utils/update.dart` 通过 GitHub REST API 获取对应仓库的 Releases 列表，读取首项 `created_at` 与应用内置 `BuildConfig.buildTime` 比较。启动时受 `autoUpdate` 控制，设置和关于页可手动触发，Debug 构建跳过。

## 5. 前端交付与验收

以下是拟定调用关系。最终签名随服务实现核对后写入现有接入契约。

| 界面 | 计划接入点 | 验收重点 |
| --- | --- | --- |
| 动态分类与详情 | `services.dynamics` 的列表、详情与互动操作，投稿通过 `PlayerRouter` 打开 | 分类切换、连续翻页、空页、重试、退出及切号 |
| 番剧索引、详情及追番 | `services.pgc` 的索引、时间表、详情与追番操作，剧集通过 `PlayerRouter` 打开 | 切换筛选、深链定位剧集、选集后继续播放、受限片源、追番状态回读 |
| 设置与屏蔽 | 可观察的 `SettingsStore` 及现有 `services.blocking` | 重启恢复、重名、不同屏蔽范围、评论及楼中楼、账号隔离 |

接入契约应包含注入方式、完整 Swift 签名与数据类型、账号要求、游标与刷新规则、错误及重试策略、按钮和列表的状态流转、调用示例与上游接口映射。UI Agent 通过内存实现验证加载、空、错误和写入状态。逻辑验收覆盖旧请求晚到、过滤后空页、持久化、账号变更与普通投稿播放回归，再用真实账号联调有权限要求的流程。
