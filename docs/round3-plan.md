# iPili 第三轮计划（分三批交付）

> 完整版已同步至仓库 `docs/round3-plan.md`。**尚未动工**，待你确认后开始。

## 0. Git 同步（已完成）
- `git fetch`：远端 `implement_ipili_ui_features` 上多了 `dd94b26 Add GNU General Public License v3`（`LICENSE`）。
- 已把它合并进本地并推送：`main` 与 `implement_ipili_ui_features` 均在 `09b3389`，**无冲突**，`LICENSE` 已在 `main`。
- 注意：提交钩子要求 `<type>(<scope>): <描述>` 且标题 ≤ 50 字，合并提交我已按规范写。

## 1. 批次划分

| 批次 | 内容 | 目标 |
|---|---|---|
| **批次一（本轮先做）** | 全部「优化 / 修复」+ 图片灯箱 + 搜索结果筛选 + 搜索推荐 + 保存封面 + 字幕选择 + 分享评估 | 解决现有问题、补齐已有页面体验 |
| **批次二（紧接着）** | 设置系统（对标 PiliPlus）+ 播放页「…」菜单（弹幕设置/播放设置/提交片段）+ 会员弹幕 + 滑动快进 | 一次性做完大块新模块 |

---

## 2. 批次一

### 2.1 根因诊断（已查代码）
| 问题 | 根因 | 修法 |
|---|---|---|
| **所有番剧无可播放资源** | [PGCService.decodePlayInfo](file:///Users/icerya/.gemini/antigravity/worktrees/iPili/implement_ipili_ui_features/iPili/Services/PGCService.swift) 仅接受 `durl.count == 1` 的单段流，且请求固定 `fnval=1`；PGC 正片常返回多段 `durl` 或仅 DASH，直接抛 `unavailable`。同时 `PlayerController.load(episode:)` 在 `info.cid != episode.cid` 时**静默 return**，并且失败时仍以 `url: nil` 加载，易留下坏状态 | ①多段 `durl` 用 `AVMutableComposition` 拼接；②按 `fnval 0/1/16` 与 `/ogv/player/playview`→`/pgc/player/web/v2/playurl`→`/pgc/player/web/playurl` 多级降级；③区分「需大会员/地区限制/无资源」提示；④`load(episode:)` 去掉静默 return、每次加载重置 `isUnavailable/loadedKey/candidateURLs`；⑤加单测：连续「先加载不可播节目→再加载可播节目」必须成功（排除「首个失败污染全部」逻辑） |
| **切 Season / 外部点高季跳回第一季** | [BangumiDetailView](file:///Users/icerya/.gemini/antigravity/worktrees/iPili/implement_ipili_ui_features/iPili/Views/Bangumi/BangumiDetailView.swift) 的跨季扁平时间轴只含「已加载季」，进入第 3 季时前面季未加载，后续预加载会**前插**内容导致偏移，且没有在加载完成后 `scrollTo` 当前集 | 拉取全部季后再构建时间轴；以 `ScrollViewReader.scrollTo(firstEpisodeOfCurrentSeason)` 在加载完成与选季时定位；`scrollPosition` 仅在用户拖动时回写 `currentSeasonID` |
| **资料库下拉刷新「网络错误」** | `.refreshable` 内的请求在下拉手势结束时被取消，`URLError.cancelled` 被当成失败 | 刷新任务用 `Task` 脱离手势生命周期；统一忽略 `CancellationError`/`URLError.cancelled`，保留旧数据 |
| **动态图片超出右侧** | 图片网格用 `scaledToFill` + 固定高度，未约束到容器宽度 | 用 `containerRelativeFrame` / `aspectRatio(.fit)` + `clipShape`，单图按原比例限宽 |
| **动态详情没有更多内容** | 列表仅解析 `opus.summary` 与 `pics`，详情接口的段落（`opus.content.paragraphs`）与多图未解析 | 详情页调 `/x/polymer/web-dynamic/v1/detail` 并解析 `paragraphs`（文字/表情/图片/@）与全部 `pics` |

### 2.2 视频详情页
- **选集 / 合集 / 分 P 统一为「番剧同款」**：抽出公共组件 `EpisodeCarouselSection`（`Season X ⌄` Menu + 横向大卡 + 跨季滑动自动切标题），用于：分 P（单 Season）、UGC 合集（每个 section 作为一季）、番剧；番剧选集与外部详情页保持一致。
- **认证图标**：`checkmark.seal.fill`，黄色闪电=yellow、蓝色闪电=blue（取 `official.role`/`official_verify.type`：0/1/2/7=个人认证黄，3-6/9=机构认证蓝），显示在用户名后；评论区、动态、消息通用。
- **评论区**：点赞/回复按钮放大；「共 X 条回复」不再蓝色；IP 属地移到用户名下一行；大会员用户名 pink（`vip.vipStatus==1`）。
- **评论详情「查看回复」**：参照 PiliPlus `reply_search_item`/「查看对话」，点击后弹出**可展开的次级 Detent**（`.medium`/`.large`）展示 `/x/v2/reply/dialog`（`root`+`dialog`），并 `ScrollViewReader` 定位到被点评论。
- **回复输入**：表情/@/插入内容改用**系统 `sheet`+`presentationDetents([.height/.medium])`**（不再自绘面板）；键盘 Return 改为换行（`.submitLabel(.return)`，移除 `onSubmit` 发送）。
- **提取文本**：新增半屏相机 Sheet，内嵌 `DataScannerViewController(recognizedDataTypes:[.text()])`（VisionKit，`isHighFrameRateTrackingEnabled`、点击高亮文本即插入），`.presentationDetents([.medium,.large])`；不支持设备/无权限时回退到现有 Vision 相册识别。
- **字幕**：参照 PiliPlus，在播放器菜单加入「字幕」二级选择：关闭/自动/各语言（`/x/player/wbi/v2` 的 `subtitle.subtitles`，含 AI 字幕 `ai_*`）；记住偏好语言。

### 2.3 消息
- **发消息**：详情页底部 Liquid Glass 输入栏（复用评论输入样式，Return 换行、右侧发送）。参照 PiliPlus `ImGrpc.sendMsg`，iPili 用 HTTP `POST /web_im/v1/web_im/send_msg`（`msg[sender_uid, receiver_id, receiver_type=1, msg_type=1, dev_id, timestamp, content={"content":…}]` + WBI 签名 + csrf）；发送后追加到列表；仅普通用户会话可发（官号/系统通知隐藏输入栏）。
- **多选左上角**：改为真正把系统「返回」按钮替换成系统 `checkmark`（`.toolbar` + `ToolbarItem(.cancellationAction)` 使用 `Button(role: .confirm)` 系统样式；隐藏 `navigationBarBackButton`），不再手绘圆。

### 2.4 登录 / 动态
- 切换账号：账号名与 UID 取消蓝色（`.foregroundStyle(.primary/.secondary)`，按钮 `.buttonStyle(.plain)`）。
- 动态筛选页用户名取消蓝色；动态作者加认证 `checkmark.seal.fill`；操作栏字号放大到 `.subheadline`；**只保留一个转发按钮**（带计数，点击出菜单：转发到动态 / 系统分享）。
- **动态评论**：复用 `ReplyDetailSheet`/`RootReplyComposerSheet`，把 `oid/type` 参数化（`CommentSubject`），支持嵌套与回复；动态详情页内联展示根评论列表。

### 2.5 资料库
- 浏览记录行：左滑 **稍后再看 / 收藏**（走 `toview/add` 与收藏夹选择 Detent）；**App 内置顶**（`PinnedHistoryStore`，本地持久化，置顶项排在最上并带 pin 标记）。
- 「最近添加」卡片长按菜单：删除；若为收藏夹 → **编辑**（`.medium` Detent：名称/简介/公开，`/x/v3/fav/folder/edit`；删除 `/x/v3/fav/folder/del`；订阅合集为取消订阅）。

### 2.6 搜索
- **结果页筛选**：导航栏右上角连在一起的两枚**不置顶**按钮（`ToolbarItemGroup` + `ToolbarSpacer(.fixed)`）：「搜索类型」Menu（视频/番剧/影视/直播间/用户/专栏）与「排序」Menu（推荐=`totalrank`、播放多=`click`、新发布=`pubdate`、弹幕多=`dm`、收藏多=`stow`）。
- **左侧 filter 按钮**：弹 `.medium/.large` Detent，分三个**可折叠分组**（发布时间、内容时长、内容分区），选项以 row 展示并打勾；发布时间含「选择日期」→ 展开起/止两个输入行，点击弹出 Detent 日期滚轮（`DatePicker(.wheel)`）。选项来源 PiliPlus `video_search_type.dart`（`VideoPubTimeType/VideoDurationType/VideoZoneType`）。
- 搜索接口：`/x/web-interface/wbi/search/type`（`search_type=video|media_bangumi|media_ft|live_room|bili_user|article`，`order/duration/tids/pubtime_begin_s/pubtime_end_s`）；新增 `SearchService` 与对应结果行（番剧/影视走番剧详情，直播间用 Safari Detent，用户/专栏走对应页面或 Safari）。
- **搜索框聚焦推荐**：自上而下：搜索热词（`/main/hotword`，Orange `flame` 图标）→ 今日推荐「大家都在搜」（`/x/v2/search/trending/ranking`：热=Red `flame`、话题=Pink `bubble.fill`、新=Blue `plus.circle.dashed`、其它=`magnifyingglass`）→ 历史记录；输入时叠加 `/x/web-interface/suggest` 联想。

### 2.7 其它
- **保存封面**：Today/推荐/搜索结果视频长按菜单新增「保存封面」；用 `ShareLink`/`fileExporter`（系统「存储到文件」）避免申请相册权限。
- **图片灯箱**：SwiftUI `ImageLightbox`（`fullScreenCover` + `TabView(.page)` + 缩放/双击/拖拽下滑关闭），用于评论、动态、动态评论；长按菜单「保存图片 / 保存全部」→ 系统 `fileExporter` 写入「文件」（不申请相册权限，不使用 `PHPhotoLibrary`）。
- **分享置顶微信/QQ**：系统分享面板的 App 排序由 iOS 按使用频率决定，**第三方无法重排**；`ShareLink` 也不支持。折中：在自家分享菜单里额外提供「微信 / QQ」快捷项（`weixin://`、`mqq://` 打开并附带已复制的链接，需在 `LSApplicationQueriesSchemes` 声明）。如你觉得多余可直接跳过。

---

## 3. 批次二

### 3.1 设置系统（对标 PiliPlus，已读 `pages/setting/models/*.dart` 共约 4300 行）
- **入口**：账户 →「设置」→ 新 `SettingsRootView`，底部 `searchable` 搜索栏，结果按 row 展示（命中隐藏项也显示）。
- **分组（5 组）**：【通用、推荐、播放器、搜索】【弹幕、评论、视频播放、黑名单】【外观、个性化】【同步、消息】【高级选项】；顶部独立 Group「精简设置」：选择若干普通用户用不到的项隐藏，但搜索仍可命中（`hiddenSettingIDs` 持久化）。
- **行样式**：左侧彩色圆角矩形图标（iOS 设置同款）+ 顶部到底 15%→0% 白色渐变高光；深色模式下底色为深灰→暗灰（比 Group 更深），图标保持彩色。
- **交互规则**：带配置项的 Toggle → 子页面（顶部「启用」+ 其下逐项）；所有「设置值」均为子页面选择器，**不弹对话框**；屏蔽词类 → 子页面右上 `+`，左返回、右「完成」，行支持**双指多选（系统返回→系统 checkmark，仅删除）**、左滑删除、点击编辑；Toggle 类规则支持**文件夹**（添加时选文件夹，可整夹启用/禁用）。
- **数据层**：扩展现有 [SettingsStore](file:///Users/icerya/.gemini/antigravity/worktrees/iPili/implement_ipili_ui_features/iPili/Services/SettingsStore.swift)：`SettingDescriptor`（id/title/icon/color/keywords/kind: toggle/stepper/picker/slider/navigation）注册表驱动 UI 与搜索，值存 `UserDefaults`。
- **明确不做**：纯黑主题、应用主题、默认启动页、动画弹簧参数、首页标签页、编辑等 iOS 不需要的项。

### 3.2 播放页
- 右上角设置按钮改为 `ellipsis`；**竖屏**把入口放到「离线下载」下方。菜单：「弹幕设置」「播放设置」「提交片段」。
- 竖屏→推入子页面；横屏→全屏 Detent，**左列表右详情**两栏。
- **弹幕设置**：智能屏蔽（定节点 Slider 选等级 0–10）、屏蔽词管理、按类型屏蔽（滚动/顶部/底部/彩色/逆向…）、其它、显示区域、不透明度、字体大小、全屏字体大小、滚动时长、静态时长、行高；后六项为带数值的连续 Slider + 底部全宽「重置设置」。
- **播放设置**：查看笔记、保存封面、定时关闭（滚轮时间选择器）、重载视频、超分辨率、播放器音量、解码设置、播放顺序、弹幕列表、播放信息、举报（Safari Detent）。
- **字幕外观**：提供 iOS 原生（`MACaptionAppearance`）几种预设：默认 / 经典 / 大号文字 / 透明背景等，并同步到自绘字幕。
- **会员弹幕**：在 [DanmakuProtobufDecoder](file:///Users/icerya/.gemini/antigravity/worktrees/iPili/implement_ipili_ui_features/iPili/Player/Danmaku/DanmakuController.swift) 补解 `colorful`（`DmColorful` 60001）、`pool`、`attr`，渲染渐变色/彩色会员弹幕；加开关「显示会员彩色弹幕」。
- **左右滑动快进/快退**：视频区横向 `DragGesture` 暂停弹幕刷新、显示时间气泡，松手 seek；与竖向手势互斥，可在设置里调时长与开关。

---

## 4. 风险与说明
- **番剧播放**是最大不确定点：部分正片需大会员/区域限制，会明确提示而非「无资源」；若仅提供 DASH，将在批次一尝试 HLS/多段 durl，必要时在批次二评估自建 DASH 合流。
- `DataScannerViewController` 需真机与相机权限（已配 `NSCameraUsageDescription`），模拟器自动回退。
- 以上均不申请相册权限（保存走系统文件导出）。

## 5. 需要你确认的小点
1. **转发按钮**：我计划保留「带计数的一个转发按钮，点击出菜单（转发到动态/系统分享）」，可以吗？
2. **分享顺序**：系统面板无法重排，是否采用上面的「微信/QQ 快捷项」折中？不要的话就跳过。
3. **批次顺序**：先批次一（含番剧播放修复），再批次二（设置+播放页），是否同意？


---

## 6. 用户确认结果（2026-11-28）
- 转发按钮：保留一个带计数的按钮，菜单含「转发到动态 / 系统分享」。
- 分享：**只做 iOS 系统分享**，不做微信/QQ 快捷项。
- 批次顺序确认：批次一 → 批次二 → **批次三（播放器布局重构）**。

## 7. 批次三：播放器布局重构
### 7.1 竖屏（非全屏）
- 状态栏与顶部操作按钮区域留空；从顶部按钮**下方 16pt** 开始为视频区域；播放/暂停、快进/快退组件位于视频正中。
- 视频底边到「简介 / 相关视频 / 评论」按钮固定 **16pt**。
- 竖屏/超高视频「展开详情」后，视频高度**不超过屏幕高度一半**。
- 暂停状态下，整个视频组件可随内容上滑消失，页面顶部仅保留「简介 / 相关视频 / 评论」按钮，置顶于状态栏下方。
### 7.2 横屏
- 点击「简介/相关视频/评论」后**不给视频加遮罩**；三个按钮以非线性（spring/ease）动画上移到中间靠上区域（参考用户图）。
- 随之上移的内容：视频简介、横向滚动的相关视频（封面+标题+UP 主为一组，整体 Liquid Glass）、评论区域、点赞/点踩/投币/收藏/分享按钮。
- 评论区每个根评论组各自独立 Liquid Glass，点击展开 Detent。
### 7.3 评论区标题栏
- 左侧「评论 XXk」改为 Medium 标题；右侧改为正常大小（44pt）Liquid Glass 按钮，点击展开 Menu 选择「最热 / 最新」。
