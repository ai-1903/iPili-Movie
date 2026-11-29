# iPili 技术架构与源码分析报告

- 分析日期：2026-11-29
- 分析对象：`main` @ `9a5ae1f`
- 分析方式：**纯静态只读源码分析**。未修改代码、未编译、未运行、未采样。
- 证据等级标注：
  - **[事实]** 源码/工程文件可直接证实
  - **[推断]** 基于代码结构的合理推断，未经运行时验证
  - **[未知]** 静态分析无法确定，需运行时或平台文档确认

---

## 一、工程架构与原生化程度

### 1.1 代码规模

统计口径：`iPili/` 目录下 96 个 `.swift` 文件，剔除空行与整行注释后的有效行（不剔除行尾注释）。

| 指标 | 数值 |
| --- | --- |
| Swift 文件数 | 96 |
| 有效代码行 | 41,125 |
| 物理行数 | 46,228 |
| 平均文件规模 | 约 428 行 |
| 超过 800 行的文件 | 16 个 |
| 第三方依赖 / 内嵌二进制 | **0** [事实] |

按目录聚合（Top 15）：

| 模块 | 文件 | 有效行 | 占比 |
| --- | --- | --- | --- |
| `Views/Member` | 4 | 4,513 | 11.0% |
| `Views/Library` | 6 | 2,535 | 6.2% |
| `Player/VideoPlayerScreen.swift` | 1 | 2,499 | 6.1% |
| `Views/Inbox` | 5 | 1,884 | 4.6% |
| `Views/Settings` | 2 | 1,834 | 4.5% |
| `Views/Account` | 6 | 1,555 | 3.8% |
| `Services/MemberService.swift` | 1 | 1,513 | 3.7% |
| `Player/PlayerPanels.swift` | 1 | 1,384 | 3.4% |
| `Data/BilibiliVideoRepository.swift` | 1 | 1,246 | 3.0% |
| `Views/Dynamics` | 1 | 1,154 | 2.8% |
| `Player/Danmaku` | 2 | 528 | 1.3% |
| `Network` | 6 | 741 | 1.8% |
| `Mac` | 5 | 1,660 | 4.0% |

规模分布呈现明显的「UI 重、服务中、核心算法轻」形态：`Player/Danmaku` 两个文件合计仅 528 行，却承担了全部弹幕调度与渲染；而单个 `MemberSpaceView.swift` 达 2,846 行。

### 1.2 架构模式

**[事实]** 项目是「SwiftUI 视图层 + `@Observable` 状态对象 + 协议化服务层」的分层结构，没有 UseCase/Repository 的严格三层，也没有 Coordinator 或 TCA 一类的单向数据流框架。

```
┌───────────────────────────────────────────────────────┐
│ iPiliApp (@main)                                      │
│  ├─ AppServices（协议注入容器, Services/AppServices.swift:4） │
│  ├─ AppUIState / PlayerRouter / 各 Store               │
│  └─ .environment(...) 注入 SwiftUI 环境                 │
└───────────────┬───────────────────────────────────────┘
                │ environment
┌───────────────▼───────────────────────────────────────┐
│ RootView（iOS/iPadOS 壳）   MacRootView（macOS 壳）      │
│  └─ 各业务 View ──→ 局部 @Observable ViewModel          │
└───────────────┬───────────────────────────────────────┘
                │ 协议（VideoRepository / AccountAPI / ...）
┌───────────────▼───────────────────────────────────────┐
│ 服务层：BilibiliVideoRepository / LibraryService /      │
│        AccountService / DownloadService / MemberService │
└───────────────┬───────────────────────────────────────┘
                │
┌───────────────▼───────────────────────────────────────┐
│ 传输层：BilibiliAPIClient(actor) / WBISigner(actor) /   │
│        BiliAccountTransport / BilibiliGuestSession      │
└───────────────────────────────────────────────────────┘
```

关键类型：

- `AppServices`（`iPili/Services/AppServices.swift:4`）是唯一的手写依赖容器，把 8 个必需协议 + 3 个可选协议 + `SettingsStore` 注入视图树；`AppServices.live(persistent:)`（`:39`）负责构造真实实现，`-useSampleData` 启动参数则切换到 `SampleVideoRepository`（`iPili/iPiliApp.swift:35`）——这是项目里唯一的「测试注入开关」。
- 视图通过 `@Environment(AppServices.self)` 取服务，不持有全局单例（`BilibiliAPIClient.shared` 是唯一例外，`iPili/Network/BilibiliAPIClient.swift:35`）。

### 1.3 状态管理

| 机制 | 使用量 | 说明 |
| --- | --- | --- |
| `@Observable`（Observation 框架） | 24 个类型 | 全部状态对象迁移到新观察体系 |
| `@StateObject` / `@ObservableObject` | **0** | 已完全淘汰旧 Combine 式 VM |
| `@State` | 544 处 | 视图局部状态，多数为 UI 瞬时态 |
| `actor` | 12 个 | 网络、签名、下载、图片缓存等并发边界 |
| `withTaskGroup` | 2 处 | 用于超时竞速（`BilibiliVideoRepository.swift:311`） |

**[事实]** `@Observable` 的采用是彻底的：没有残留 `ObservableObject`。副作用是观察粒度依赖 SwiftUI 的属性级追踪，`PlayerController.currentTime`（`iPili/Player/PlayerController.swift:24`）每 0.2 秒被 `addPeriodicTimeObserver` 改写一次（`:622-635`），任何读取该属性的视图都会随之重算——这是弹幕层之外少数的高频驱动源。

### 1.4 Apple 框架使用与职责

| 框架 | 使用文件数 | 实际承担职责 |
| --- | --- | --- |
| SwiftUI | 61 | 全部界面、`Canvas` 弹幕绘制、`TimelineView` 帧驱动 |
| Foundation | 36 | 网络/文件/日期/Codable |
| Observation | 19 | 状态观察 |
| UIKit | 18 | `AVPlayerLayer` 宿主、手势、剪贴板、`UIApplicationDelegate` 后台下载回调 |
| AppKit | 9 | macOS 壳、`NSSearchField`、`NSWorkspace` |
| AVFoundation | 8 | `AVPlayer`/`AVPlayerItem`/`AVAssetResourceLoader`/`AVMutableComposition`/`AVAssetExportSession` |
| AVKit | 3 | `AVPictureInPictureController`、`AVRoutePickerView` |
| VideoToolbox（隐含） | — | 由 AVFoundation 内部驱动，代码未直接调用 |
| VisionKit + Vision | 3+1 | 暂停帧文字识别（实况文本） |
| CryptoKit | 2 | WBI 签名 MD5、app 签名 |
| Security | 2 | Keychain 存 Cookie/凭据 |
| WebKit | 1 | 登录、极验验证码 |
| CoreImage | 2 | 封面/图片处理 |
| Photos / PhotosUI | 2 | 保存图片到相册 |
| zlib | 1 | 仅 `crc32`（`Services/VideoNoteAndFilterService.swift:219`） |

### 1.5 第三方依赖与自研底层组件

**[事实]** 无 CocoaPods、无 SPM 依赖、无 `.xcframework`/`.a`/`.dylib`，`iPili/Resources/` 仅有 1 个 380KB 的 `sample_clip.mp4`。工程文件 `iPili.xcodeproj/project.xcproj` 中不存在 package 依赖声明。

自研的「底层组件」（这是本项目原生度的核心体现）：

| 组件 | 位置 | 自研内容 |
| --- | --- | --- |
| Protobuf 线格式解码器 | `Network/DanmakuProtobufDecoder.swift:11` | 手写 varint/长度前缀读取、gRPC 帧封装（`:18`）、`DmSegMobileReply` 字段映射（`:68`） |
| WBI 请求签名 | `Network/WBISigner.swift:11` | 按官方 `mixinKeyEncTab`（`:18`）重排密钥 + MD5（`:61`） |
| DASH→虚拟 HLS 桥接 | `Player/DashToHLSResourceLoader.swift:230` | 生成 m3u8、解析 `sidx` box（`:488`）、字节区间切片（`:536`） |
| 弹幕轨道调度引擎 | `Player/Danmaku/DanmakuController.swift:20` | 时间桶索引、防重叠轨道分配、确定性重建 |
| 动态 JSON 解码 | `Services/BiliAccountTransport.swift:9` | `BiliJSON` 无 schema 解码（B 站接口字段不稳定时的兜底） |
| app 端签名 | `Services/BiliAppAuth.swift` | 复刻 appkey 参数签名与登录态探测 |
| 音视频重封装 | `Services/DownloadService.swift:562` | `AVMutableComposition` + passthrough 导出 MP4 |

### 1.6 多平台复用

**[事实]** 单 target、单 scheme，通过 `SDKROOT = auto` 与 `SUPPORTED_PLATFORMS = iphoneos iphonesimulator macosx xros xrsimulator` 支持多平台；`TARGETED_DEVICE_FAMILY = 1,2,7`。

复用策略分三层：

1. **完全共享（多数）**：`Player/`、`Network/`、`Services/`、`Data/`、`Models/` 无条件编译。
2. **编译期分支**：`#if os(iOS)` 211 处、`#if os(macOS)` 34 处、`canImport(UIKit)` 11 处。典型：`PlayerSurfaceView`（`iPili/Player/PlayerSurfaceView.swift:21`）整段为 iOS 实现，macOS 用 `MacVideoPlayerView` 的 `NSViewRepresentable` 版 `PlayerSurfaceView`（`iPili/Mac/MacVideoPlayerView.swift:7`）。
3. **工程级排除**：`EXCLUDED_SOURCE_FILE_NAMES[sdk=macosx*]` 列出 14 个 iOS 专属文件（`RootView.swift`、`HomeView.swift`、`PictureInPictureManager.swift` 等），macOS 编译时直接剔除。

值得注意的不对称：iOS 专属代码用**工程配置排除**，macOS 专属代码用**`#if os(macOS)` 包裹**（`iPili/Mac/*.swift` 5 个文件全部如此）。两套机制并存意味着新增文件时必须记得选对一侧，否则 macOS 会出现「文件被排除但代码仍被 iOS 编译」的空洞，或反之。**[推断]** 这是当前最容易被新贡献者踩到的平台边界。

设备形态差异由 `DeviceLayoutMode`（19 处引用）在运行时区分，iPad/Mac 走 `NavigationSplitView` / `.sidebarAdaptable`，iPhone 走 5-Tab 底栏（`iPili/Views/RootView.swift:11-16` 注释与实现）。

### 1.7 耦合与债务

[事实] 可量化的问题：

- **单体视图**：`Views/Member/MemberSpaceView.swift`（2,846 行）、`Player/VideoPlayerScreen.swift`（2,701 行）、`Views/Settings/SettingsRootView.swift`（1,327 行）。`VideoPlayerScreen` 单文件内定义 40+ 个 `private func` 构建子视图，全部参与同一 `body` 的类型检查。
- **服务承诺过多**：`LibraryService` 一个类型同时遵循 5 个协议：`HistoryAPI`、`InteractionAPI`、`SubscriptionAPI`、`WatchLaterAPI`、`BlockingAPI`（`iPili/Services/LibraryService.swift:312`），并通过 `AppServices.live` 以 5 个不同协议名注入（`iPili/Services/AppServices.swift:45-47`）。
- **失效配置**：`danmakuMergeDuplicates`（`iPili/Services/SettingsStore.swift:361`）在设置页暴露开关（`SettingsRootView.swift:556`），但**全文没有任何读取点**——`DanmakuController` 未实现该功能。[事实]
- **重复实现**：「稍后看」滑动操作在 `MemberSpaceView.swift:857`、`MemberToolSheets.swift:89`、`:251`、`MemberSubViews.swift:287` 存在几乎相同代码；分页 footer 重复 5 处；`navigationTitle` 包装重复 12 处（前次静态扫描：34,214 个六行窗口中 191 个跨文件重复，占 0.56%）。
- **双时钟**：`PlayerController.currentTime`（0.2s 推送）与 `DanmakuOverlayView` 的插值时钟（`iPili/Player/Danmaku/DanmakuOverlayView.swift:161`）并存，进度条 UI 走前者、弹幕走后者。[事实] 两者不同步属设计选择（弹幕需要逐帧平滑），但带来两套时间源的一致性成本。

---

## 二、视频播放管线

### 2.1 端到端调用链

```
点击卡片(VideoCards.swift)
  └─ PlayerRouter.open(_:) / open(bvid:title:)   Player/PlayerRouter.swift:112/117
      └─ VideoPlayerScreen.task(id: router.current?.id)   VideoPlayerScreen.swift:170
          └─ loadCurrentVideo()                  VideoPlayerScreen.swift:1774
              ├─ danmakuController.configure(cid:)      :1843
              └─ repository.playInfo(bvid:cid:quality:)  :1850
                  ├─ fetchPlayURL()              BilibiliVideoRepository.swift:206
                  │   ├─ Task: /x/player/wbi/playurl  fnval=4048 (DASH)
                  │   └─ Task: /x/player/wbi/playurl  fnval=1    (durl 兜底)
                  ├─ fetchSubtitles()（1.5s 宽限）
                  └─ PlayInfo(url:backupURLs:cid:quality:…:dash:)
                      └─ controller.load(bvid:cid:info:)      VideoPlayerScreen.swift:1889
                          └─ startWithPlayInfo()       PlayerController.swift:231
                              └─ startDashItem(dash)   PlayerController.swift:264
                                  ├─ DashToHLSResourceLoader(source:cdnIndex:)
                                  ├─ loader.makeAsset() → AVURLAsset("ipili-dash://…")
                                  ├─ AVPlayerItem(asset:) + preferredForwardBufferDuration = 10
                                  └─ player.replaceCurrentItem(with:)
                                      └─ AVPlayer → AVPlayerLayer（PlayerSurfaceView.swift:149）
                                          └─ VideoToolbox 解码 → 屏幕
```

### 2.2 元数据与播放地址获取

**[事实]** 全部走 Web 端接口，`/x/player/wbi/playurl` 需 WBI 签名（`iPili/Data/BilibiliVideoRepository.swift:236-305`）。

- `fnval = 4048`（`Player/DashToHLSResourceLoader.swift:107`）：DASH(16) | HDR(64) | 4K(128) | 杜比音频(256) | 杜比视界(512) | 8K(1024) | AV1(2048)。
- **双请求竞速**：DASH 与 durl 两个请求并发发出；DASH 返回后**最多再等 300ms** 取 durl 作为兜底，随后立即取消 durl 任务（`:253-268`、`:289-300`）。这是为了同时拿到「高质量 DASH」与「AirPlay 可直连的 durl」，又不让慢的 durl 拖慢起播。
- 字幕独立并发，`withTimeout(1.5s)` 超时降级为空数组（`iPili/Data/BilibiliVideoRepository.swift:178-181`），避免 `/x/player/wbi/v2` 拖住起播。超时实现用 `withTaskGroup` 双任务竞速（`:311-328`）。
- 质量选择：先精确匹配目标 `qn`，否则取不高于目标的最高档，再否则取最高档（`DashToHLSResourceLoader.swift:172-179`）。

### 2.3 DASH 音视频分离流如何交给 AVPlayer

这是本仓库技术含量最高的适配层：**不下载、不转码、不本地起 HTTP 服务**，而是把 DASH 伪装成 HLS。

机制（`Player/DashToHLSResourceLoader.swift:230`）：

1. 自定义 scheme `ipili-dash://`，`AVURLAsset` 指向 `ipili-dash://<sessionID>/master.m3u8`（`:250`），并注册 `AVAssetResourceLoaderDelegate`（`:286`）。
2. 资源加载器只处理 **3 个 m3u8**：`master.m3u8`、`video.m3u8`、`audio.m3u8`（`:298-317`）。master 用 `#EXT-X-MEDIA` 声明独立的音频组（`:334`），视频/音频各一个 media playlist。
3. media playlist 的构造（`:395-424`）：
   - 先按 `SegmentBase.indexRange` 发 Range 请求拉 `sidx`（`:451`）；
   - 解析 `sidx` 得到每段 `(offset,size,duration)`（`:488-549`，兼容 v0/v1）；
   - 生成 `#EXT-X-MAP`（初始化段）+ 每条 `#EXT-X-BYTERANGE:<size>@<offset>` + `#EXTINF`（`:413-421`）。
4. 播放列表里的媒体 URL 是**真实 CDN 绝对地址**（`activeURL.absoluteString`，`:420`），因此音视频字节由 AVFoundation 自己的 HTTP 加载器直接向 CDN 取 Range，**不经过** `AVAssetResourceLoaderDelegate`。[推断] 这一点决定了防盗链头只能依赖 CDN 链接里的签名参数，而 `AVURLAssetHTTPHeaderFieldsKey`（`:284`）主要作用于资源加载器自身的请求；一旦 CDN 要求 Referer 校验，此处会是薄弱点。
5. 编码兼容过滤：只接受 `avc*` / `hvc*` / `hev*`（`:149-156`），空 codecs 放行，其余（AV1 等）被过滤，避免不支持的机型黑屏（`:169-170`）。

**未采用**的其它方案：无本地 HTTP 服务、无 AVComposition 拼接（仅下载混流时使用）、无自建缓存代理。媒体数据完全由 AVFoundation 负责。

### 2.4 缓冲、缓存与生命周期

| 项 | 实现 |
| --- | --- |
| 前向缓冲 | `AVPlayerItem.preferredForwardBufferDuration = 10`（`PlayerController.swift:274`）——10 秒，由 AVFoundation 管理内存占用 |
| 磁盘缓存 | **无** DASH 片段缓存；点播回看依赖 CDN 与 `URLCache`（仅图片走 URLCache） |
| 会话级状态 | `sessionID`（UUID）区分每次装载，`inFlightTasks` 记录 sidx 探测任务（`:242`），`invalidate()` 统一取消并销毁 `URLSession`（`:264-279`） |
| 装载生命周期 | `deinit` 与 `startItem/startDashItem/stopAndUnload` 都会 `invalidate()` 旧 loader（`:251/267/322/590`），避免幽灵请求 |
| Range 防护 | 若边缘节点忽略 Range 返回 200 且体积超限，立即放弃该候选（`:458-464`），防止把整部视频读进内存 |

### 2.5 音视频同步

**[事实]** 交给系统：master playlist 里视频/音频是两条独立 HLS 轨道，由 AVFoundation 统一调度时钟与音画对齐（`DashToHLSResourceLoader.swift:334-341`）。项目自身不做任何音画同步代码。

弹幕则有**独立时钟**：`DanmakuOverlayView` 以上一次 `currentTime` 为锚点，用墙上时钟插值（`DanmakuOverlayView.swift:161-167`），仅在 `seek/rate/暂停` 时重新锚定（`:107-145`）。

### 2.6 编码选择与硬解

- 选择逻辑（`DashToHLSResourceLoader.swift:198-214`）：用户偏好 HEVC 时找 `hev/hvc`；偏好 AVC 时找 `avc`；默认 **HEVC 优先，其次 AVC，最后按带宽取最大**。
- 音频偏好 AAC（`mp4a` 或 qn 30216/30232/30280，`:216-225`）。
- **硬解由谁负责**：`AVPlayerItem` + `AVPlayerLayer` 会自动走 VideoToolbox 硬解，项目**没有任何显式硬解配置**（无 `AVPlayerItemVideoOutput` 的 pixel buffer attributes 配置、无 VideoToolbox 会话）。下载混流时特意优先 AVC（`DownloadService.swift:395`），原因是 `AVAssetExportPresetPassthrough` 对 AVC 兼容性最好——这是唯一与编码决策相关的自研取舍。

### 2.7 画中画、AirPlay、后台播放、系统媒体控制

| 能力 | 实现 | 归属 |
| --- | --- | --- |
| 画中画 | `AVPictureInPictureController(playerLayer:)`（`PlayerController.swift:538-555`），`canStartPictureInPictureAutomaticallyFromInline = true`（`:547`），宿主容器由 `PictureInPictureManager` 在 `PlayerSurfaceView` 的 UIView 上挂载（`PlayerSurfaceView.swift:32-35`） | 系统控件 + 自研容器管理 |
| AirPlay | 两处：`AVRoutePickerView` 桥接选择器（`PlayerSurfaceView.swift:7`）；检测到外部播放时**改用 durl 直连流**（`PlayerController.swift:236-245`、`switchedToDurlForAirPlay`） | 系统 + 自研降级策略 |
| 后台播放 | `AVAudioSession` 设为 `.playback`/`.moviePlayback`（`:613-619`）+ `AppInfo.plist` 的 `UIBackgroundModes = audio`；`scenePhase == .background` 时按用户设置决定是否暂停（`VideoPlayerScreen.swift:173-181`） | 系统 |
| 锁屏/控制中心媒体控制 | **未实现**：全仓无 `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` / `MediaPlayer` 导入 | — |
| 实况文本（暂停帧取词） | `VisionKit` `ImageAnalysisInteraction` + `AVPlayerItemVideoOutput` 抓帧（`PlayerLiveTextCoordinator.swift:14/63/178`） | 系统 + 自研帧抓取 |

### 2.8 退出与资源释放

`VideoPlayerScreen.onDisappear`（`VideoPlayerScreen.swift:215-234`）依次：清 seek 预览态 → `historyRecorder.flush(.leaving)` → 取消 `activePlaybackTask`/`sleepTimerTask` → 清空回调 → 若不在 PiP 中则 `controller.stopAndUnload()` → 重置屏幕方向。

`stopAndUnload()`（`PlayerController.swift:580-611`）是完整的拆解清单：`playbackToken` 失效、取消看门狗、取消 `statusCancellable`/`endCancellable`、`activeDashLoader?.invalidate()`、清空候选 URL 与 `loadedKey`、`player.replaceCurrentItem(with: nil)`、复位全部状态位。

起播容灾：7 秒看门狗（`:280-294`）若仍未出帧/仍在 `waitingToPlayAtSpecifiedRate` 且进度 < 0.5s，则轮换 CDN（最多 3 次，`:301-305`），仍未成功则回退 durl 候选（`:306-315`）。

---

## 三、弹幕渲染引擎

这是全仓自研程度最高的模块。两个文件、528 行有效代码，承担了数据拉取、协议解析、调度、碰撞检测与逐帧绘制。

### 3.1 数据获取与协议解析

- 分片：6 分钟一片（`DanmakuController.swift:34`），`ensureSegmentLoaded` 在当前分片剩余不足 30 秒时预取下一片（`:371-379`）。
- 请求：手工拼 gRPC 帧（`DanmakuProtobufDecoder.swift:18-25`），`mobileSegmentPayload` 校验 5 字节头与长度（`:27-32`）。**[推断]** 该接口为 `DmSegMobile`，走 gRPC-over-HTTP 的裸帧格式；项目未引入 gRPC 库，而是自己拼装最小消息。
- 解码：手写 `WireReader`（`:130-183`），逐字段匹配 `DanmakuElem`：`id(1)`、`progress(2)`、`mode(3)`、`fontsize(4)`、`color(5)`、`content(7)`、`weight(9)`、`pool(11)`、`colorful(24)`（`:85-108`）。
- 过滤：丢弃 `mode 7/8/9` 与 `pool=2` 的高级弹幕（`:113`）——即不支持高级/特效弹幕。
- 去重：`seenIDs: Set<Int64>`（`DanmakuController.swift:60`），分片重叠与重试都会去重。
- 索引：`buckets: [Int: [DanmakuItem]]`，键为 `progressMs / 100`，即 **100ms 时间桶**（`:404`）。桶内按 `(progressMs, id)` 排序（`:408-413`），保证同刻弹幕顺序稳定。

### 3.2 调度算法

主循环 `update(mediaTime:isEnabled:canvasSize:)`（`DanmakuController.swift:174`）：

```
update(t):
  1. 剔除过期 sprite：t ∉ [spawn, spawn+duration] 且 t < spawn-0.1   (:191-193)
  2. 计算桶号 bucket = ⌊t*10⌋                                        (:196)
  3. 时间跳变检测：bucket 回退或跨度 > 20 桶（2s）→ 重置游标           (:197-199)
  4. 对 (lastEmitted, bucket] 内每个桶的每条弹幕调用 spawn()          (:207-219)
  5. lastEmittedBucket = bucket
```

复杂度：设窗口内新增弹幕数 `k`、在屏数 `n`、轨道数 `T`。
- 剔除：`O(n)` 每帧（`removeAll(where:)` 数组压缩）
- 发射：`O(k · T)`（每条弹幕做一次轨道扫描）
- 绘制：`O(n)`（见 3.4）

### 3.3 轨道分配与碰撞检测

滚动轨道分配 `allocateScrollTrack`（`:327-357`）：

```swift
// 文本速度 = (画布宽 + 文本宽) / 持续时间
newSpeed = (canvasWidth + newWidth) / newDuration

for track in 0..<maxTracks {
    guard let prev = scrollTrackStates[track] else { return track }   // 空轨直接用
    elapsed = now - prev.spawnTime
    if elapsed >= prev.duration { return track }                     // 上一条已离场

    prevSpeed = (canvasWidth + prev.width) / prev.duration
    prevTailX = canvasWidth + prev.width - prevSpeed * elapsed        // 上一条尾部当前位置
    if prevTailX >= canvasWidth - 10 { continue }                    // 尾部尚未完全进屏 → 会重叠

    // 关键：新弹幕头部到达左边界时，上一条是否已经离场
    newHeadAtPrevExit = canvasWidth - newSpeed * (prev.duration - elapsed)
    if newHeadAtPrevExit >= 0 { return track }                        // 追不上 → 允许同轨
}
```

这是标准的「双条件」判定：既要前一条尾部已进屏（不会在右边缘叠字），又要新弹幕不会在离场前追上它。`mode` 不同的弹幕不共享轨道判定（`:342`），反向弹幕因此天然隔离。

**允许重叠**：当所有轨道都不可用且 `danmakuAvoidOverlap == false` 时，走 `overflowTrack` 轮转复用（`:353-356`）——即**默认设置下会重叠**。默认值确认为 `false`（`SettingsStore.swift:360`），所以「密集弹幕叠加」是产品默认行为而非缺陷。

顶部/底部固定弹幕用独立的过期表（`topTrackExpiry` / `bottomTrackExpiry`，`:70-71`），只判「该轨当前是否被占用」（`:359-367`），轨道数上限 `min(5, …)`（`:147/205`）。

轨道数量由显示区域占比决定：
```
maxScrollTracks = max(1, ⌊canvasHeight × showArea / trackHeight⌋)
trackHeight      = max(20, fontSize × lineHeight)        // 默认 20×1.35 = 27pt
```
（`:144-147`、`:50-53`）。因此 `danmakuShowArea`（默认 0.5）、`danmakuFontSize`（16/全屏 20）、`danmakuLineHeight`（1.35）三者共同决定可用轨道数。

### 3.4 渲染实现（关键结论）

**渲染是 SwiftUI `TimelineView` + `Canvas` 的立即模式绘制，不是 UIKit 视图、不是 CALayer 逐条动画。**

```swift
TimelineView(.animation(paused: !shouldAnimate)) { timeline in
    Canvas { context, size in
        for sprite in danmakuController.activeSprites {        // 每帧遍历全部在屏弹幕
            ...
            context.draw(shadowText, at: …, anchor: .center)   // 第 1 次：黑色描边阴影
            context.draw(mainText,   at: …, anchor: .center)   // 第 2 次：正文
        }
    }
}
```
（`DanmakuOverlayView.swift:32-85`）

逐条事实：

| 问题 | 结论 |
| --- | --- |
| 视图/图层复用 | **无**。`Canvas` 是立即模式，每帧重新提交 `Text` 绘制，没有 sprite 级视图池或 layer 池（`:41-84`） |
| 动画由谁执行 | 位置由项目**逐帧用 CPU 计算**（`x = size.width - (size.width + textWidth) * progress + textWidth/2`，`:50`），不是 Core Animation 关键帧 |
| 刷新机制 | `TimelineView(.animation)`——由 SwiftUI 按屏幕刷新率驱动，**未使用 `CADisplayLink` 或 `Timer`**（全仓 `CADisplayLink` 0 处、无自建定时器驱动弹幕） |
| 时间来源 | 墙钟插值：`anchorMediaTime + (now - anchorWallTime) * rate`（`:161-167`），不逐帧查询 AVPlayer |
| 文本尺寸计算 | 仅在 `spawn` 时做一次 `NSString.size(withAttributes:)`（`DanmakuController.swift:431-439`），结果缓存在 `ActiveSprite.textWidth`——**不是每帧测量** |
| 每帧文本布局 | 是的。`Text(sprite.content).font(...)` 每帧重建，字号/颜色在帧内组装（`:63-82`）——这是主要的 CPU 与内存分配来源 |
| 绘制次数 | 每条弹幕 2 次 `context.draw`（阴影 + 正文），VIP 彩色弹幕再叠一层渐变（`:67-78`） |
| 透明度 | `danmakuOpacity` 同时作用于正文与阴影（`:38`、`:64`、`:71`） |
| 字体 | 系统字体 `.semibold`，字号由设置决定（16/20），与测量时一致 |

**潜在瓶颈 [推断]**：`Canvas` 文本绘制在 Core Graphics 层最终仍是字形栅格化。密集弹幕（如 40 条在屏）时每帧约 80 次 `draw` + 40 次 `Text` 构造，CPU 开销与分配量随在屏数线性增长。这与前一版运行时报告中「播放期分配吞吐极高」的现象方向一致，但**源码不能证明二者因果**，需 Instruments 归因确认。

### 3.5 时间同步与确定性重建

- 锚点机制：`currentTime` 变化（0.2s 一次）、暂停、倍速、seek、就绪、开关弹幕、画布尺寸变化，都会重置 `anchorMediaTime/anchorWallTime`（`DanmakuOverlayView.swift:107-156`）。
- **确定性重建** `rebuildScreen(at:canvasSize:)`（`DanmakuController.swift:127-171`）：清屏后，回放 `[mediaTime-15s, mediaTime]` 窗口内的所有弹幕，**用每条弹幕真实的 `progressSeconds` 作为 spawn 时间**重新跑一遍轨道分配，然后把已过期的剔除。这样得到的结果与「从 0 秒连续播放到该时刻」完全一致，最后只保留仍在屏内的。
  这是本模块最巧妙的设计：关闭弹幕再打开、旋转屏幕、切换重叠策略，都不需要保存渲染状态，用纯函数式重放即可复现。
- `pendingRebuildTime`（`:63`、`:136/416-419`）：若所需分片尚未加载完成，先挂起重建请求，分片到达后自动补做。

### 3.6 暂停、倍速、跳转、尺寸变化

| 事件 | 处理 |
| --- | --- |
| 暂停 | `shouldAnimate = false` → `TimelineView(.animation(paused: true))` 停止帧驱动（`DanmakuOverlayView.swift:27-29`）；位置冻结在锚点时间 |
| 倍速 | 插值乘以 `playbackRate`（`:166`）；倍速变化时重新锚定（`:133-136`） |
| seek | `seekGeneration` 自增（`PlayerController.swift:504`）触发 `rebuildScreen`（`DanmakuOverlayView.swift:137-145`） |
| 画布尺寸变化 | `onGeometryChange` → 重建轨道布局（`:96-101`） |
| 关闭/开启弹幕 | 关闭时 `clearScreen`，开启时 `rebuildScreen`（`:146-156`） |
| 起播缓冲期 | `isReadyToPlay && isActuallyPlaying` 才渲染，避免缓冲期弹幕先飘（`:21-29`） |

### 3.7 iOS 与 macOS 差异

**[事实]** 渲染层完全共享：`DanmakuOverlayView` 与 `DanmakuController` 被 mac 播放器直接复用（`MacVideoPlayerView.swift:121`）。差异只有两处：

1. 字体 API：`UIFont` vs `NSFont`（`DanmakuController.swift:432-436`）。
2. 画布顶部内边距：iOS 竖屏为 `safeArea.top + 56`，mac 为较小的固定值（`VideoPlayerScreen.swift:502` 三元表达式与 `MacVideoPlayerView` 各自传入 `topInset`）。

因此 macOS 弹幕的轨道密度、碰撞逻辑、重建语义与 iOS 完全一致，不存在第二套实现。

---

## 四、内存管理与性能设计

> 本节与运行时报告 `docs/performance/2026-11-29-runtime-memory-power/REPORT.md` 对照。凡源码无法确认的运行时结论，均显式标注。

### 4.1 空闲 24–28 MB 的架构来源

**[推断，依据代码结构]** 进程常驻约 25MB 主要来自：

1. **启动即构造全部服务**：`AppServices.live` 一次性创建 9 个服务对象（`AppServices.swift:39-51`），其中 `LibraryService`/`MemberService`/`InboxService` 等含大量 `Codable` 模型与缓存字典。
2. **SwiftUI 视图树**：`RootView` 启动即构建 5 个 Tab 的宿主（`Views/RootView.swift`），每个 Tab 内部又是 `LazyVStack` 容器，首帧会预构建可视区附近的卡片。
3. **调试构建膨胀**：Debug 下 `-Onone` 无内联、无死代码消除，类型元数据与协议见证表显著更大（与包体积分析同源）。
4. **图片缓存未预热**：`NSCache` 上限 96MB 但不预分配（`RemoteImageView.swift:21-26`），空闲期占用低。

### 4.2 列表懒加载

- 分页：`HomeViewModel.state` + `loadInitial/loadMore`（`Views/HomeView.swift:25/33/39/64`），页号递增；`LibraryService` 用游标分页（`CursorPage`，`LibraryService.swift:67/329/824`）。
- 去重：`deduplicated(_:)` 防止分页重叠（`HomeView.swift:82`）。
- 容器：`LazyVStack` 10 处、`List` 35 处、`LazyVGrid` 10 处。**[推断]** `List` 走 UIKit 复用，`LazyVStack` 不走复用（销毁重建），后者在长列表滚动时会产生更多视图创建——与运行时「分配吞吐高」一致，但未做逐页 A/B。

### 4.3 图片下载/解码/缓存

| 环节 | 实现 | 备注 |
| --- | --- | --- |
| 请求 | 自定义头部（Referer/UA）的 `URLSession`（`RemoteImageView.swift:55-59`） | 解决 B 站 CDN 防盗链 403 |
| 去重 | `inFlight: [URL: Task]` 合并同 URL 并发（`:51-53`） | 有效避免重复下载 |
| 解码 | `RemotePlatformImage(data:)` 直接解码（`:63`） | **无下采样/缩略图**，全尺寸解码后再由 SwiftUI 缩放 |
| 内存缓存 | `NSCache`，`countLimit=250`、`totalCostLimit=96MB`，cost = 像素字节数（`:21-26`、`:76-81`） | 成本核算正确 |
| 磁盘缓存 | `URLCache` 32MB 内存 + 128MB 磁盘，`.returnCacheDataElseLoad`（`:28-34`） | 仅图片 |
| 表情图 | 独立 `URLCache` 16MB/64MB（`BiliEmoteText.swift:390`） | 评论区表情 |

**[事实]** 全仓无 `preparingThumbnail`、无 `CGImageSourceCreateThumbnailAtIndex`、无自定义 downsample 逻辑（仅 `BiliEmoteText.swift:122-133` 用 `UIGraphicsImageRenderer` 缩放表情）。因此「全尺寸解码」是确定的实现事实。

### 4.4 View 与 ViewModel 生命周期

- 视图层：`struct View` + `@State`；页面级 VM 以 `@State private var viewModel = XxxViewModel()` 存于视图内（如 `HomeView.swift:20` 附近），随视图存活。
- 跨页状态：`@Observable` 服务注入 environment（`PlayerRouter`、`AppUIState`、`LibraryCollectionsStore`）。
- 播放器：`@State private var controller = PlayerController()`（`VideoPlayerScreen.swift:26` 同层声明），随 `VideoPlayerScreen` 销毁；`onDisappear` 主动 `stopAndUnload()`（`:228`）。

### 4.5 Observation 订阅粒度

24 个 `@Observable` 类型中，`PlayerController` 是最热的：`currentTime` 0.2s 一次写入（`PlayerController.swift:622-635`）。任何在 `body` 中读取 `currentTime` 的视图（进度条、时间标签、弹幕层的 `onChange`）都会被高频触发。

**弹幕已做的优化**：`DanmakuOverlayView` 的 `Canvas` 内部**不读取** `currentTime`，而是用插值时钟，只有 `onChange(of: currentTime)` 这个显式观察点（`DanmakuOverlayView.swift:107`）。这是本项目对高频状态最明确的一处防护。[事实]

### 4.6 网络取消与并发任务

- `.task(id:)` 32 处：视图级任务随 id 变化自动取消，是主要的取消机制。
- `.cancel()` 44 处、`isCancelled` 45 处：搜索建议、弹幕分片、sidx 探测、下载任务都有显式取消。
- `withTaskGroup` 2 处：仅用于超时竞速（`BilibiliVideoRepository.swift:311`）。
- 竞速请求：DASH/durl 双任务 + 300ms 宽限（`BilibiliVideoRepository.swift:253-268`）；弹幕分片失败 2 秒退避重试（`DanmakuController.swift:396`）。

### 4.7 视频退出后的回收

见 2.8。核心是 `stopAndUnload()` 的 15 项清理 + `DashToHLSResourceLoader.invalidate()` 取消 sidx 任务并销毁 `URLSession`（`DashToHLSResourceLoader.swift:264-279`）。

**[事实]** 没有对象池、没有 `CVPixelBufferPool`、没有 `IOSurface` 复用；唯一的 `AVPlayerItemVideoOutput` 出现在暂停帧取词路径（`PlayerLiveTextCoordinator.swift:63`），且 `canAnalyzePausedFrame` 要求弹幕关闭、非 PiP、非 seek（`PlayerController.swift:96-101`）。

### 4.8 运行时三现象 vs 源码

| 现象（运行时） | 源码能否解释 | 结论 |
| --- | --- | --- |
| **固定 16 KiB 分配 × 591** | **不能**。全仓搜索 `16384`/`16*1024`/`reserveCapacity(16384)` 无命中；仅有的固定尺寸预留是 `URLCache(16MB)`、`data.reserveCapacity(65_536)`、`reserveCapacity(32*1024)` | **[未知]** 最可能是系统侧固定大小缓冲（`URLSession` 接收缓冲、ImageIO 解码块、CoreText/Canvas 字形缓存块），但**源码无法证实，不作归因** |
| **IOSurface 累计 4.2 GB** | 部分可解释。项目自身只在实况文本路径创建 `CVPixelBuffer` 读取；正常播放路径未创建任何 `IOSurface`/`CVPixelBuffer`，画面经 `AVPlayerLayer` 由系统渲染 | **[推断]** 4.2GB 是 AVFoundation/VideoToolbox 显示管线的帧缓冲流动性分配，属系统行为；**不能判定为项目缺陷**，但项目确实没有做 pixel buffer 复用 |
| **32B/48B/80B 小对象海量存活** | 有合理候选：① `Canvas` 每帧构造 `Text`/`Font`/`Color`（`DanmakuOverlayView.swift:63-82`）；② protobuf 解码 `WireReader.init` 每次 `Array(data)` 复制整个分片（`DanmakuProtobufDecoder.swift:134-136`）、`readLengthDelimited` 每条弹幕复制一次 `Data`（`:160`）；③ 网络层每次请求复制字典 | **[推断]** 属真实的高频小对象来源，但比例需 Instruments 归因；不宣称都是这三处造成 |

补充一个**可静态确认**的高频分配点：`DanmakuProtobufDecoder.WireReader` 是值类型，`init(data:)` 做 `Array(data)` 全量复制；`decodeElem` 为每条弹幕再建一个 `WireReader`（同样全量复制该条数据）。**分片解码的分配量约为数据量的 2 倍**（顶层 1 次 + 每条 1 次，条目小则放大不明显，长弹幕会放大）。这是明确的优化点，且不涉及行为变更。

---

## 五、网络、并发与数据管理

### 5.1 统一封装

三层：

1. `BilibiliAPIClient`（actor，`Network/BilibiliAPIClient.swift:34`）：持有 `URLSession`（12s/20s 超时、`.reloadIgnoringLocalCacheData`、自动 Cookie）、游客会话、WBI 签名器、`JSONDecoder`。提供 `getData`（解 `{code,message,data}` 信封，`:56`）与 `getRawData`（二进制，弹幕用，`:82`）。
2. `BiliAccountTransport`（`Services/BiliAccountTransport.swift:88`）：带登录态的请求（Cookie/CSRF/app 签名），`BiliJSON` 动态解码器（`:9`）应对字段漂移。
3. 各业务 Service（`LibraryService`/`MemberService`/`PGCService`/`DynamicsService`/`SearchService`/`InboxService`）：拼参数、解 DTO、落地领域模型。

### 5.2 URLSession 配置

| 位置 | 配置要点 |
| --- | --- |
| API | 12s 请求 / 20s 资源、忽略本地缓存、自动 Cookie（`BilibiliAPIClient.swift:42-53`） |
| 视频媒体 | ephemeral、6s/10s、附媒体防盗链头（`DashToHLSResourceLoader.swift:251-255`） |
| 图片 | 32MB/128MB `URLCache`、`returnCacheDataElseLoad`（`RemoteImageView.swift:28-34`） |
| 下载 | 后台 `URLSession` + `URLSessionDownloadDelegate`（`DownloadService.swift:46-107`），`DownloadAppDelegate` 接管后台事件（`iPiliApp.swift:7-16`） |

### 5.3 Swift Concurrency 使用

- `@MainActor` 为默认隔离：`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`（工程设置），因此绝大多数服务实际在主 actor 上；真正后台化的是显式 `actor`（12 个）与 `nonisolated` 工具类型。
- 跨 actor 边界的数据结构普遍标注 `Sendable`（`BiliJSON`、`DanmakuItem`、DTO 等）。
- `MainActor.assumeIsolated` 用于 `addPeriodicTimeObserver` 回调（`PlayerController.swift:624`）。

### 5.4 并发/取消/重试/错误

- 错误类型统一为 `ServiceError`（`BiliAccountTransport.swift:4-6`），含 `rateLimited`、`sessionExpired`、`outcomeUnknown` 等语义化的网络与业务错误。
- 重试：弹幕分片 2s 退避（`DanmakuController.swift:396`）；CDN 起播 3 次轮换 + durl 回退（`PlayerController.swift:296-316`）；WBI 签名失效时 `invalidate()` 并重取（`BilibiliAPIClient.swift:70-72`）。
- 并发下限：`DanmakuProtobufDecoder`、`WBISigner.sign` 等标注 `nonisolated`，可离主线程执行。

### 5.5 登录、鉴权、签名、凭据

- 登录方式：短信/密码/二维码（`Views/Account/*`），极验通过 `WKWebView`（`GeetestWebSheet.swift`）。
- 凭据：Cookie 存 **Keychain**（`AccountService.swift:504-528`，`kSecClassGenericPassword`），`generation` 计数用于会话变更广播（`AppServices.accountGeneration`，`AppServices.swift:53`）。
- app 端签名：`BiliAppAuth.swift:312/350` 构造 `from_url` 等参数，配合 `appkey` 签名（`appSignedPost/appSignedGet`，`BiliAccountTransport.swift:162/208`）。
- WBI：`WBISigner`（actor）按天缓存 `imgKey/subKey`，`signedQuery` 产出 `wts` + `w_rid`（`WBISigner.swift:38-42`、`:61`），并过滤 `'!*()` 字符、按 key 排序、RFC3986 编码。

### 5.6 缓存与持久化

| 数据 | 方案 |
| --- | --- |
| 设置 | `UserDefaults`（`SettingsStore`，206 个存储属性，`SettingsStore.swift:249` 起的 `ContentPreferences` 结构体） |
| 凭据 | Keychain |
| 播放历史/稍后再看/收藏等 | JSON 文件 + 内存缓存（`LibraryService` 的游标分页，服务端为权威源） |
| 离线视频 | 文件系统（后台下载 + `AVMutableComposition` passthrough 封装 MP4，`DownloadService.swift:471/562-597`），记录文件 `Record`（`:119`） |
| 搜索历史 | `UserDefaults`（`SearchHistoryStore`） |
| 无 | SwiftData / CoreData / SQLite |

### 5.7 跨页共享与一致性

`@Observable` 服务 + environment 注入即共享；一致性靠 `accountGeneration` 与各 Service 的 `AsyncStream` 观察（如 `DownloadService.updates()`，`DownloadService.swift:234`）。**[推断]** 由于服务是直接注入的引用，任何视图修改设置都会立即影响所有观察者，不存在缓存副本不一致问题；代价是缺少显式的事务边界。

### 5.8 串行与主线程风险

- 已缓解：详情页的分 P 请求「仅在主接口未返回分 P 时才补发」，注释明确避免串行等待（`BilibiliVideoRepository.swift:102-107`）；字幕 1.5s 宽限；durl 300ms 宽限。
- 仍存在：`LibraryService` 等 `@MainActor` 服务上的 JSON 解码在主 actor 执行（工程默认隔离所致），大响应（动态流、评论）会有主线程占用风险。[推断]
- 重复请求：图片有 `inFlight` 合并；接口层无请求级去重，同一页面多次 `task` 可能重复拉取（未做静态验证到具体调用点）。

---

## 六、macOS 端当前进展

### 6.1 已实现 [事实]

| 能力 | 实现 |
| --- | --- |
| 桌面壳 | `MacRootView`：`NavigationSplitView`（`MacRootView.swift:54`），侧栏分组（搜索/Today/动态/番剧/资料库/最近添加），行标识 `identifier(for:)`（`:372`） |
| 工具栏搜索 | `NSSearchField` 桥接（`MacRootView.swift:480-546`），`viewDidMoveToWindow` 自动聚焦（`:511-516`） |
| 快捷键 | `MacSearchCommands`：⌘F 聚焦搜索、⌘R 刷新（`:548-562`） |
| 热键/菜单 | 仅上述 2 条自定义命令，未做 `MenuBarExtra` |
| 同窗播放器 | `MacVideoPlayerView` 以覆盖层形式在壳内展示（`MacRootView.swift:150-153`），非独立窗口 |
| 播放渲染 | `NSViewRepresentable` 承载 `PlayerSurfaceView`（`MacVideoPlayerView.swift:7`），复用 `PlayerController` |
| 弹幕 | 复用 `DanmakuController` + `DanmakuOverlayView`（`:121`） |
| 鼠标交互 | 悬停显示控件、点击播放暂停、窗口全屏切换（`:614-640`），未实现拖拽 Seek 手势（iOS 的 `PlayerSurfaceGestures` 不跨平台） |
| 本地文件播放 | `route.localFileURL` 分支（`:653`），`PlayerController.startItem` 支持 `isFileURL`（`:325`） |
| 外部打开 | `MacExternalLink`（26 行，`NSWorkspace` 打开链接） |
| 跨 App 拖拽 | 仅图片原图拖拽：`OriginalImageDragItem: Transferable`（`MemberThemePalette.swift:294`，用于 `MemberSpaceView.swift:2671`） |

### 6.2 未实现 / 仅架构可行

| 需求 | 现状 | 可行性评估（基于现有结构） |
| --- | --- | --- |
| 独立播放器窗口 | **无**：没有 `openWindow`，没有 `WindowGroup(id:)`，播放器是壳内 `if showingPlayer` 覆盖层（`MacRootView.swift:150`） | 架构可行。`PlayerController` 已是独立 `@Observable` 类，加入 `WindowGroup(id:)` + `openWindow` 后可复用；需把 `services`/`router` 注入新窗口 scene |
| 本地视频播放 + 外挂字幕 | **部分**：本地文件可播（`:653`、`PlayerController.swift:325`）；外挂字幕**无**（字幕来自服务端 `playInfo.subtitles`，`PlayerController.swift:214-229`） | 可行。字幕模型 `SubtitleCue` 与二分查找已是通用实现，只需引入文件解析（SRT/ASS） |
| 视频导出/重封装/转码 | **部分**：下载路径已有 `AVMutableComposition` + `AVAssetExportPresetPassthrough` MP4 封装（`DownloadService.swift:562-597`），失败回退 MOV（`:597`） | 转码需新增 `AVAssetExportSession` 预设选择；无 UI 入口 |
| Finder 拖放 / 外部应用联动 | **部分**：仅图片 `Transferable` 拖出；无文件拖入（无 `dropDestination`/`onDrop`） | 可行，`Transferable` 机制已就位 |
| App Intents / 快捷指令 | **无**：全仓 0 处 `AppIntent` | 架构允许，但需要新增 Intent target 与 `AppShortcutsProvider`，属新增面而非改造成本 |
| 后台订阅更新/自动缓存/本地通知 | **无**：无 `UserNotifications`；后台仅 `URLSession` 下载与 audio 模式 | 订阅更新需 `BGTaskScheduler` + 通知权限；现有 `DownloadService` 后台会话可复用 |
| 本地 MCP Server | **无**：0 处 MCP 相关代码 | 需引入网络服务层（如 `Network.framework`），与现有架构无冲突但也无现成挂点 |

### 6.3 平台适配方式

- 界面：mac 独占 `MacHomeView`/`MacSearchView`/`MacRootView`（共 734 行），与 iOS 的 `HomeView`/`SearchView`/`RootView` 各自独立，**不共享视图**，只共享服务与播放核心。
- 播放器：核心共享（`PlayerController`/`DanmakuController`/`DanmakuOverlayView`），仅渲染宿主与控件布局独立（704 行）。
- 播放器内的评论/简介面板：iOS 是 `PlayerPanels`（1,384 行）滑动面板；mac 在 `MacVideoPlayerView` 内自建，未复用 `VideoPlayerScreen`。

---

## 七、技术评价

### 7.1 轻量化的技术原因

1. **零第三方依赖**：协议解析（protobuf）、签名（WBI/appkey）、播放适配（虚拟 HLS）全部自研，避免了 gRPC/Protobuf/Alamofire/Kingfisher 等常见栈。
2. **把复杂度交给系统**：解码、音画同步、PiP、AirPlay、缓冲策略均由 AVFoundation 承担，项目只做「DASH → HLS」的格式桥接。
3. **下载混流走 passthrough**：不转码，仅重封装（`DownloadService.swift:586`）。
4. **单一数据模型**：`BiliJSON` 动态解码 + 少量 `Codable` DTO，没有为每个接口生成强类型模型层。

### 7.2 技术含量最高的三个模块

1. **`DashToHLSResourceLoader`（483 行）**：把 DASH fMP4 伪装成 HLS，核心是 `sidx` 字节区间解析（`:488-549`）与 `#EXT-X-BYTERANGE` 列表生成（`:417-421`），加上 CDN 优选（`:14-101`）与 Range 攻击面防护（`:458-464`）。这是少见的、真正解决平台限制的工程实现。
2. **弹幕引擎（`DanmakuController` + `DanmakuOverlayView`，528 行）**：100ms 桶索引 + 双条件轨道碰撞 + 「确定性重建」（`:127-171`）三项组合，在 500 行内实现了商业级弹幕的核心行为。
3. **B 站协议复刻层（`BilibiliAPIClient` + `WBISigner` + `BiliAccountTransport` + `BiliAppAuth`，约 1,000 行）**：WBI 签名、app 签名、动态 JSON、gRPC 裸帧，构成一个可维护的私有 API 客户端。

### 7.3 依赖系统框架 vs 自主实现

| 能力 | 归属 |
| --- | --- |
| 解码 / 音画同步 / 缓冲 / PiP / AirPlay / 后台音频 | 系统（AVFoundation、AVKit、AVAudioSession） |
| DASH→HLS 适配、CDN 选择、起播容灾 | 自研 |
| 弹幕协议解析、调度、绘制 | 自研（绘制原语用 SwiftUI Canvas） |
| 图片加载与缓存 | 自研（基于 URLSession + NSCache） |
| 签名 / 鉴权 / 登录 | 自研（Keychain + WKWebView） |
| 下载与重封装 | 系统 API + 自研编排 |
| 数据持久化 | 系统（UserDefaults/Keychain/文件） |
| 系统媒体控制（锁屏/控制中心） | **未实现** |

### 7.4 值得关注的工程设计

- **确定性弹幕重建**（`DanmakuController.swift:127`）：用纯重放替代状态保存，消除了「开关弹幕/旋转/切策略」的一整类状态不一致 bug。
- **起播看门狗 + 三级容灾**（`PlayerController.swift:280-316`）：7s 未出帧 → 换 CDN（≤3 次）→ 回退 durl，把「必须退出重进」的失败模式消灭。
- **DASH/durl 双请求竞速**（`BilibiliVideoRepository.swift:253-268`）：同时满足画质与 AirPlay 兼容，300ms 宽限是明确的带宽—延迟取舍。
- **Range 越界防护**（`DashToHLSResourceLoader.swift:458-464`）：对「不看 Range 的坏边缘节点」有防御，避免整片进内存。
- **弹幕轨道双条件判定**（`:335-351`）：同时考虑「前一条尾部进屏」与「新弹幕是否追尾」，比单纯按轨道空槽分配正确得多。

### 7.5 原生开发优势的体现

- `TimelineView + Canvas` 让弹幕逐帧绘制无需自建 `CADisplayLink` 管线，且自动随 ProMotion 变频。
- `@Observable` + environment 让 24 个状态对象无需手写订阅/释放，`@StateObject` 归零。
- `AVAssetResourceLoaderDelegate` + `AVURLAssetHTTPHeaderFieldsKey` 让「不改协议、不加本地服务」的自定义流成为可能。
- `AVPictureInPictureController(playerLayer:)` 只需一次挂载即可获得完整 PiP 行为。
- 后台 `URLSession` + `UIApplicationDelegate` 回调省去了自建下载守护。

### 7.6 风险清单

| 风险 | 依据 | 影响 |
| --- | --- | --- |
| 巨型视图文件 | `MemberSpaceView` 2,846 行、`VideoPlayerScreen` 2,701 行 | 编译期类型检查慢、Debug 二进制大、review 成本高 |
| `Canvas` 文本逐帧重绘 | `DanmakuOverlayView.swift:63-82`（每条 2 次 draw，每帧重建 `Text`） | 密集弹幕时 CPU 与分配压力，未做 sprite 缓存 |
| 媒体防盗链头覆盖不全 | 播放列表指向绝对 CDN URL（`DashToHLSResourceLoader.swift:420`），`AVURLAssetHTTPHeaderFieldsKey` 主要作用于自定义 scheme 请求 | 若 CDN 改为强制 Referer 校验，播放可能失效 [推断] |
| 无系统媒体控制 | 全仓无 `MPNowPlayingInfoCenter` | 锁屏/耳机/车载无法显示与控制系统播放 |
| 失效配置 | `danmakuMergeDuplicates` 仅存在于设置与持久化 | 用户开关无效果，属可见缺陷 |
| 服务粒度过粗 | `LibraryService` 实现 5 个协议（`:312`） | 单元测试与改动影响面大 |
| 平台边界双机制 | 34 处 `#if os(macOS)` + `EXCLUDED_SOURCE_FILE_NAMES` 并存 | 新增文件易漏配，导致某平台缺编译或误包含 |
| macOS 单窗口 | 无 `WindowGroup(id:)`/`openWindow` | 多窗口、独立播放器需结构性变更 |
| protobuf 解码分配 | `WireReader.init` 全量 `Array(data)`（`DanmakuProtobufDecoder.swift:134-136`） | 每个分片 2 倍复制，可无风险优化 |
| 主 actor 上的 JSON 解码 | 工程默认 `MainActor` 隔离 + 大量 `@MainActor` 服务 | 大响应场景主线程占用风险 [推断] |

### 7.7 可扩展性判断

**[推断]** 现有架构对「继续加功能」是可扩展的，边界清晰：

- 新增业务页 → 加 `View` + 复用 `AppServices` 协议，成本低；
- 新增接口 → 在对应 Service 内加函数，成本低；
- 新增平台能力（App Intents、通知、多窗口）→ 需要新增 target 或 scene 结构，但**不需要改动播放与弹幕核心**，因为二者已是与 UI 解耦的独立 `@Observable` 类；
- 真正的瓶颈在**两个巨型视图文件**与**弹幕逐帧绘制**，而非整体架构。

---

## 八、附：本报告的事实边界

1. 所有「自研/未使用某框架」的结论均通过全仓检索确认（如 `MediaPlayer`、`AppIntent`、`CVPixelBuffer`、`CADisplayLink` 均为 0 或仅特定路径命中）。
2. 运行时内存归因（16 KiB 桶、4.2 GB IOSurface、小对象分布）**未在源码中找到对应分配点**，故标注为 [未知]/[推断]，不作硬归因。
3. 涉及 AVFoundation 内部行为的陈述（字节区间请求由谁发出、surface 由谁持有）依据公开 API 语义推断，未经包级验证。
4. 性能结论均指向「代码路径存在成本」，不等同于「实测必然瓶颈」；二者需运行时归因结合。
