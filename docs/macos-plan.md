# iPili macOS 侧边栏与播放器实施方案

## 当前基线

- 当前工作树已从 `12aaebe` 快进到本地 `main` 的 `a77cf79`，与本地记录的 `origin/main` 一致。原有 Mac Today 首页和 iPad 登录修复已恢复。此次合入带来用户主页、播放路由和弹幕更新。
- Mac 已接入第一批桌面外壳。原生侧栏连接 Today、视频搜索和底部用户入口，搜索可用 ⌘F 聚焦，游客账号可打开扫码登录。Today 保留联网推荐、刷新和分页。视频卡片目前打开浏览器，资料库与「最近添加」待第二批接入。
- 已定位 iPadOS 侧边栏原型。它在 `ipados_menubar_sidebar_optimization` 工作树的未提交变更中。原型的 `RootView.swift` 使用 `TabView(.sidebarAdaptable)`、`TabSection` 和稳定的导航 ID，`LibraryCollectionsStore.swift` 统一加载最近收藏夹和订阅。其 `PlaybackQueue.swift` 是同一工作树里的队列原型。正式复用前应先将所需变更整理成可独立审查的提交。
- 两张截图提供应用窗口的布局参考。采用左侧分组导航、右侧内容标题、固定底部用户入口和搜索工具栏的关系，沿用 iPili 的图标、配色、视频卡片和播放器设计。

## 窗口与侧边栏

用 `MacRootView` 承载原生 `NavigationSplitView`。左栏建议默认约 220 pt，可调整宽度与收起。右侧以选中项决定内容、页面标题和工具栏。各页面内部使用自己的导航路径，保持 Today 滚动位置、搜索关键词和资料库详情返回路径。搜索页点击侧栏或按 ⌘F 聚焦搜索框，复用 `SearchService` 与 `SearchHistoryStore`。

| 区域 | 布局与行为 |
| --- | --- |
| 顶部入口 | 搜索、Today、动态、番剧。默认 Today，正文显示页面标题和推荐网格。 |
| 资料库 | 浏览记录、稍后再看、收藏、订阅列表、已下载。页面迁移完成后逐项接入。 |
| 最近添加 | 显示收藏夹和订阅合集，沿用资料库现有排序语义，最多 20 项。点击进入对应详情，标题使用收藏夹或合集名称。 |
| 固定底部 | 列表独立滚动，底部以 `safeAreaInset` 放置「用户」按钮。未登录时打开二维码登录，已登录时展示头像和昵称，进入账户菜单与个人主页。 |

iPad 和 Mac 共享导航标识、分组顺序与数据源。iPad 继续使用原型的系统标签栏与侧边栏切换，Mac 用 `List(selection:)` 承载分组并支持固定底栏。Mac 外壳负责页面标题和工具栏，复用页面时把页面内容从移动端自带的导航容器提取出来。

### 最近添加的数据与交互

复用 `SubscriptionAPI.recentCollections(limit:)`、`RecentCollectionCard` 和既有收藏夹与订阅详情。基于原型整理共享 `LibraryCollectionsStore`，供侧栏和资料库总览同时观察。用类型和业务 ID 区分收藏夹及订阅项，排序变化时保留选中项。

- 首次登录、切换账号和收藏夹或订阅变更后刷新。同一账号的并发刷新合并，发布响应前再次校验 `accountGeneration`。退出或切换账号时即时清空上一账号的项目。
- 分别呈现未登录、加载中、空结果和失败可重试。当前接口会把单个来源的失败折叠成空列表，共享 Store 落地时应能区分双源失败和真正无内容，部分成功时保留可用条目。
- 重命名即时更新选中项和内容标题。删除当前收藏夹回到「收藏」，取消当前合集订阅回到「订阅列表」，切换账号后回到可访问的页面。

## 播放器还原

Mac 首选**同窗进入播放器详情**。主内容区域切换为移动播放器的桌面呈现，侧栏仍可导航和收起。窗口展示支持返回到原页面和原滚动位置，原生全屏聚焦播放。截图底部的音乐控制条仅作为布局参考，视频控制放在画面内，避免与进度条形成两套控件。

| 保留的移动端体验 | Mac 实现 |
| --- | --- |
| 自绘控制层、进度拖动、弹幕与字幕 | 用 `NSViewRepresentable` 承载 `AVPlayerLayer`，SwiftUI 覆盖原有控制组件。共用进度、弹幕时间轴和字幕渲染，弹幕测量迁移到 Core Text 或 AppKit。 |
| 画质、倍速、续播、备用流 | 复用 `PlayerController`、`VideoRepository` 和 `PlaybackHistoryRecorder`。把 `AVAudioSession`、画中画和路由选择收进平台桥接，能力可用时再显示入口。 |
| 简介、评论、相关推荐、选集 | 拆出 `VideoPlayerScreen` 的控制与面板内容。宽窗口把面板放在画面右侧，窄窗口放在下方。保留面板选择、选集状态和相关视频的多层返回。 |
| 手势、显示隐藏控件 | 鼠标悬停唤出控制，拖动进度条。空格播放或暂停，左右方向键快退或快进，Esc 先退出面板或全屏。输入评论和搜索时，播放快捷键让位给文本编辑。 |

`PlayerRouter` 继续处理视频、番剧、本地下载和详情返回。每个 Mac 窗口持有自己的播放路由与会话，侧栏收起、窗口缩放和进出全屏均保留正在播放的 `AVPlayer`。离开播放详情时先保存进度再结束会话。播放队列以确认进入正式基线的版本为准，纳入后续互动完整度阶段。

## 执行顺序与验收

| 批次 | 具体变更 | 验收 |
| --- | --- | --- |
| 1 · 桌面外壳 | 新增 Mac 根导航，把现有 `MacHomeView` 嵌入详情区，先接 Today、搜索和底部账户。确定 iPad 原型可提取的导航定义。 | 窗口缩放与收起侧栏、标题随选中项更新、搜索快捷键、底部用户入口在滚动中可见。 |
| 2 · 资料库与最近添加 | 接入扫码及账户恢复，引入共享 Store，分批迁移浏览记录、收藏夹、订阅详情和其余资料库页面。 | 覆盖游客、空账号、已有数据、编辑删除、切换账号和请求晚返回。iPad 总览与侧栏同步，iPhone 紧凑导航回归通过。 |
| 3 · 原生播放闭环 | 接入 Mac 视频表面并移除卡片的浏览器跳转，恢复播放、暂停、跳转、画质切换、弹幕、字幕和进度记录。 | 用真实 Bilibili 视频验证首帧、跳转、切画质、续播和网络错误重试。缩放窗口和切换全屏时播放及弹幕连续。 |
| 4 · 播放体验对齐 | 迁移简介、评论、相关视频和选集，补齐鼠标键盘操作。逐项评估画中画、播放队列、AirPlay、离线播放与评论附件。 | 对照同一视频在 iPad 与 Mac 上的控件和面板，验证相关视频多层返回、番剧换集和键盘焦点冲突。 |

每批移除已迁移模块对应的 Mac 编译排除项。Mac 原生构建与 iPad 登录、播放器用例作为回归门槛。网络与图片加载使用真实推荐核验，账号切换和错误状态用可控数据覆盖。

## 实施进展（批次 2 · 资料库与最近添加）

> 2026-11-28 · 分支 `macos/library-and-recent`（基于 `9b71a39`），已合并进 `main`

### 已完成

| 变更 | 说明 |
| --- | --- |
| 共享导航标识 | `AppTab` 从 `RootView.swift` 抽到 `iPili/Models/AppTab.swift`，iPhone / iPadOS / macOS 共用同一组标识与分组顺序，iOS 行为不变。 |
| Mac 侧栏分组 | `MacRootView` 改为 `NavigationSplitView` + `List(selection:)`：浏览（搜索、Today）、资料库（浏览记录、稍后再看、收藏、订阅列表、已下载）、最近添加（总览 + 收藏夹/订阅合集卡片）。标题随选中项更新；最近添加卡片右键菜单与 iPadOS 一致（编辑/删除收藏夹、取消订阅），删除当前项后回到对应入口页。 |
| 页面复用 | 资料库页面直接复用 `LibraryView`、`HistoryListView`、`WatchLaterListView`、`FavoritesListView`、`SubscriptionsListView`、`DownloadsListView` 与 `FavoriteFolderEditorSheet`，详情路由复用 `libraryNavigationDestinations()`；未新增自制界面。 |
| 共享 Store | macOS 分支注入 `LibraryCollectionsStore` 与 `PlayerRouter`，按 `accountGeneration` 执行 `loadIfNeeded`、`synchronizeDownloads`、`syncAccountSideEffects`，与 iOS 一致。 |
| 账户弹窗 | 改由 `AppUIState.isAccountSheetPresented` 驱动，资料库各页面的「登录」按钮可直接唤起扫码登录；底部固定账户入口保留。 |
| Mac 编译修复 | 批次 1 合入后 macOS target 一度无法编译：`PictureInPictureManager` 引用被排除的播放器类型、`PlaybackQueue` 使用 macOS 不存在的 `.topBarTrailing`、`AdaptiveContentCard`/`CollectionDetailHeaderView` 使用 iOS 语义色与 `.contextMenuPreview`。本批全部补齐；`PlayerRouter` 的 PiP 分支以 `#if !os(macOS)` 隔离后进入 macOS 编译，供批次 3 直接复用。 |
| 平台配色 | 新增 `iPili/Components/PlatformColors.swift`：iOS 取值与改前完全一致，macOS 回退到 AppKit 系统色（`controlBackgroundColor` / `windowBackgroundColor` / `separatorColor`）。 |

### 临时取舍（由批次 3/4 替换）

- **播放**：资料库 / 动态 / 番剧行触发的播放请求由 `MacRootView` 转交 `MacExternalLink`，用系统浏览器或访达打开，与批次 1 的 `MacVideoLink` 行为一致；批次 3 接入 `AVPlayerLayer` 后移除该中转。
- **动态评论回复弹窗**：`ReplyDetailSheet` 与 `RootReplyComposerSheet` 归属批次 4 评论组件迁移，macOS 动态详情先展示主楼评论列表。

### 批次 2 收尾与桌面 UI 修复（2026-11-28）

| 变更 | 说明 |
| --- | --- |
| 批次 2 剩余页面迁移 | 将 `DynamicsView`、`BangumiView`、`BangumiDetailView`、`MemberSpaceView`（含 `MemberSubViews` / `MemberToolSheets`）、`AccountSheetView`（含 `LoginSheetView` / `GeetestWebSheet` / `ContactsView` / `ConversationDetailView` / `SettingsRootView` / `SettingsComponents`）、`FavoriteFoldersSheet`、`ImageLightboxView`、`VideoCards`、`EpisodeCarouselSection` 移出 macOS 编译排除列表，补齐跨平台语义色与工具栏定位。 |
| 侧边栏补齐与精简 | 侧栏「浏览」补齐「动态」「番剧」入口；移除「最近添加」分组下多余的「最近添加」占位条目，直接展示收藏夹/订阅合集卡片（未登录/加载中/空态仅显示不可选提示）。UP 主空间点击改为推入原生 `MemberSpaceView`，不再跳转浏览器。 |
| 账户入口与登录弹窗 HIG 重构 | 修复已登录状态下侧栏底部 `Menu` 在 `safeAreaInset` 中异常撑高导致侧栏与右侧内容错位的问题：改为固定 36pt 高度的紧凑 `Button` + `.fixedSize(horizontal: false, vertical: true)`，点击已登录状态打开 `AccountSheetView`、未登录打开扫码弹窗，右键保留快捷退出登录菜单。重写 macOS `QRLoginSheetView`，采用 `.title2.weight(.bold)` 左上角标题与底部标准取消/刷新操作栏，消除右上角 `.glassEffect` 与默认 bordered 按钮重叠问题。 |
| Today 刷新与超大屏适配 | 移除 Today 右上角刷新按钮，改为 `⌘R`（`FocusedValues.macRefreshAction`）触发刷新；Today / 搜索网格采用 `.adaptive(minimum: 250, maximum: 340)` 与 `1920pt` 居中阅读上限，动态顶部分段与信息流统一 `740pt` 居中列宽，番剧与详情页同步限制超大屏内容宽度。 |

### 验收记录

- macOS（`platform=macOS`）与 iOS Simulator（`generic/platform=iOS Simulator`）双端 `xcodebuild` 编译均通过（`BUILD SUCCEEDED`）；非 macOS 平台改动收敛在条件编译与跨平台辅助扩展内，未触碰 iPad `RootView` 侧边栏闪退修复。

### 实施进展（批次 3 · 原生播放闭环，2026-11-28）

| 变更 | 说明 |
| --- | --- |
| Mac 视频表面与底层复用 | 将 `PlayerController`、`PlaybackHistoryRecorder`、`DanmakuController`、`DanmakuOverlayView`、`PlayerSurfaceView` 移出 macOS 编译排除列表。`PlayerSurfaceView` 在 macOS 上用 `NSViewRepresentable` 承载 `AVPlayerLayer`（`PlayerLayerNSView`）并接入 `AVRoutePickerView`（AirPlay）与画中画；`DanmakuController` 文本宽度测量在 macOS 使用 `NSFont`；`AVAudioSession` 与 iOS 专属 PiP 选项收敛进 `#if os(iOS)`。 |
| 同窗原生播放器 | 新增 `iPili/Mac/MacVideoPlayerView.swift`，在 `MacRootView` 右栏同窗呈现视频画面、弹幕层、字幕浮层与悬停/暂停控制层，支持播放/暂停、进度条拖动、快退/快进（`←`/`→` 与 `Space`）、画质无缝切换、倍速、字幕选择、弹幕开关、音量/静音、画中画、AirPlay、窗口全屏（双击/按钮/`Esc`）、分 P 与番剧选集切换、失败重试及离开时自动保存播放进度。 |
| 移除卡片与列表浏览器中转 | `MacHomeView` / `MacSearchView` 的 `MacVideoLink` 改为调用 `playerRouter.open(video)`（右键菜单保留「在浏览器中打开」兜底）；`MacRootView` 移除原先将 `playerRouter.stack` 重定向到浏览器的临时逻辑，返回播放器后自动恢复原页面与滚动位置，切换侧栏条目时自动收起播放器。 |

### 下一步

1. 批次 4：迁移简介、评论（含 `ReplyDetailSheet` / `RootReplyComposerSheet`）、相关视频与互动三联，补齐桌面侧栏面板布局与键盘焦点管理。

## 参考

- [Apple · NavigationSplitView](https://developer.apple.com/documentation/swiftui/navigationsplitview)
- [Apple · AVPlayerLayer](https://developer.apple.com/documentation/avfoundation/avplayerlayer)
