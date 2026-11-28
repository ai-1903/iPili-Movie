# iPad 真机「打开就闪退」检测报告

- 检测日期：2026-11-28
- 检测方式：Xcode 真机运行 + lldb 断点取证 + 系统崩溃报告 + 模拟器对照
- 代码改动：**无**（本次仅采集证据与出具报告，未修改任何源码/工程配置）

| 项目 | 值 |
| --- | --- |
| 真机 | iPad Pro 11-inch (3rd), `iPad13,4`，UDID `00008103-001218500279001E` |
| 系统 | iPadOS 26.7.1 (23H30) |
| App | `com.icerya.iPili` 1.0 (1)，Debug 构建 |
| 构建产物 | `/Users/icerya/Library/Developer/Xcode/DerivedData/iPili-fydtzfiksqgtohaoksvcyurlyivq/Build/Products/Debug-iphoneos/iPili.app`（16:52 构建） |
| 崩溃二进制 | `iPili.debug.dylib` UUID `B5E001D9-1FD2-3C62-9608-A0B85A41D35F`（与新构建一致，确证崩溃来自当前代码） |
| 部署目标 | iOS 26.2（≤ 26.7.1，非版本不兼容） |

---

## 一、结论（先看这里）

**闪退不是签名、资源、网络或内存问题，而是启动阶段 SwiftUI 侧边栏 TabView 的数据源断言。**

iPad 启动时，SwiftUI 的 `.tabViewStyle(.sidebarAdaptable)` 把侧边栏（UIKit 的 `_UITabOutlineView`）的数据源构建成 `NSDiffableDataSourceSectionSnapshot`；在同一次快照构建中，**同一个自定义标识 `section.recent` 被追加了两次**。UIKit 26 的 diffable 数据源不允许同一 section snapshot 内出现重复标识，于是走 `NSAssertionHandler` 抛异常，异常无人捕获 → `abort()` → `SIGABRT` 闪退。

lldb 实测取到的断言原文（见第四节取证记录）：

```
Identifiers in a section snapshot must be unique. Duplicate item identifiers: {(
    "section.recent"
)}
```

根因代码位置（本次新增的 iPad 侧边栏实现）：

- [`iPili/Views/RootView.swift:189-250`](../../../iPili/Views/RootView.swift)：`TabSection("最近添加") { if 空 { 占位 Tab } else { ForEach 卡片 } }`
- 该分组的稳定标识由 [`RootView.swift:248`](../../../iPili/Views/RootView.swift) 的 `.customizationID("section.recent")` 提供 —— 正是被重复追加的那个标识。
- 这段结构由提交 `02ae28a`（16:43）引入，同一提交才第一次启用 `.sidebarAdaptable` / `.tabViewCustomization` / `TabSection`；旧版本只是一个扁平 `TabView`，因此该崩溃是本次改动之后才出现的。

---

## 二、崩溃事实

### 2.1 崩溃报告（真机，共 5 份，同一签名）

| 时间 | 启动 → 崩溃(存活) | 类型 |
| --- | --- | --- |
| 16:53:07 → 16:54:01 | ≈ 54.4 s | SIGABRT（断言） |
| 16:54:02 → 16:54:03 | ≈ 0.50 s | SIGABRT（断言） |
| 16:54:04 → 16:54:04 | ≈ 0.59 s | SIGABRT（断言） |
| 16:54:06 → 16:54:06 | ≈ 0.66 s | SIGABRT（断言） |
| 16:54:10 → 16:54:11 | ≈ 0.57 s | SIGABRT（断言） |

- 统一签名：`EXC_CRASH / SIGABRT`，`asi: ["abort() called"]`，`byProc: iPili`
- `procRole: Foreground`，`isLocked: 0`，`modelCode: iPad13,4`
- 崩溃报告已归档：见 `crash-reports/iPili-2026-11-28-1654*.ips`

> 时间特征值得注意：第 1 次是在启动约 54 秒后才崩（应是某次交互/重建触发了 tab 组刷新），随后 4 次是**启动后 0.5 秒内即崩**，与「打开就闪退」完全吻合。

### 2.2 崩溃调用链（逐层，全部为系统框架，App 只出现在入口）

```
abort()                                    ← 未捕获异常导致进程自杀
 └ NSAssertionHandler handleFailureInFunction:file:lineNumber:description:
   └ UIKitCore: BUG_IN_CLIENT_OF_DIFFABLE_DATA_SOURCE__DUPLICATE_ITEM_IDENTIFIERS_IN_SECTION_SNAPSHOT
     └ -[NSDiffableDataSourceSectionSnapshot appendItems:intoParentItem:]
       └ -[_UITabOutlineView _updateSnapshot:usingNode:]          ← iPadOS 26 侧边栏（outline）
         └ -[_UITabOutlineView _reloadDataSourceSnapshotAnimated:]
           └ -[_UITabOutlineView _tabModelDidReload:]
             └ -[_UITabModel _sendToObservers:allowUpdatesDuringBroadcast:]
               └ -[_UITabModel elementsDidChangeForGroup:]
                 └ -[_UITabElementGroup _notifyObserversElementsChanged]
                   └ -[_UITabElementGroup _setChildren:]          ← tab 组子节点发生变更
                     └ SwiftUI: UIHostingController.updateChildrenCreatingIfNeeded(...)
                       └ SwiftUI: UIHostingController.updateTabGroupCreatingIfNeeded(...)
                         └ SwiftUI: TabViewCoordinator_Phone.updateTabElementCreatingIfNeeded(...)
                           └ SwiftUI: UIKitAdaptableTabView.updateUIViewController(...)
                             └ AttributeGraph / SwiftUICore: 主线程事务刷新
────────────────────────────────────────────────────────
iPili.debug.dylib: static iPiliApp.$main()   ← 应用入口
```

要点：崩溃发生在 **SwiftUI 把 tab 组子节点（`_setChildren`）同步给 UIKit、侧边栏重建快照**这一步；这是「侧边栏 TabView」独有的路径。

### 2.3 断言原文与重复标识（lldb 实证，本次检测的关键证据）

在 Xcode 调试器下断到 `-[NSAssertionHandler handleFailureInFunction:file:lineNumber:description:]` 与 `objc_exception_throw`，取到：

```
(lldb) po $arg4
NSDiffableDataSourceSectionSnapshot.m
(lldb) po $arg5
(unsigned long) 0x0000000000000018      ← 行号 24
(lldb) po $arg6
Identifiers in a section snapshot must be unique. Duplicate item identifiers: %@

(lldb) breakpoint set -n objc_exception_throw
(lldb) po [(NSException*)$arg1 reason]
Identifiers in a section snapshot must be unique. Duplicate item identifiers: {(
    "section.recent"
)}
```

并在 `appendItems:intoParentItem:` 处逐次观测到侧边栏快照的构建过程（标识即 `.customizationID` 字符串）：

```
$arg3 = ( tab.library.history )
$arg3 = ( tab.library.watchLater )
$arg3 = ( tab.library.favorites )
$arg3 = ( tab.library.subscriptions )
$arg3 = ( tab.library.downloads )
$arg3 = ( tab.recent.placeholder )
$arg3 = ( tab.library.history )        ← 同一批节点被完整重放（重建）
$arg3 = ( tab.library.watchLater )
...
$arg1 = <NSDiffableDataSourceSectionSnapshot: 0x149a11220> count=1 ...   ← 顶层已有 section.library
$arg4 = section.library
⇒ 最终在 section.recent 上重复追加 → 断言 → abort
```

即：启动早期 SwiftUI 会连续多轮重建 tab 组，`最近添加`分组（`section.recent`）在两轮之间被登记了两次，第三轮时命中重复校验。

---

## 三、根因分析

### 3.1 为什么只有 iPad 崩

- iPad 走 [`RootView.swift:132`](../../../iPili/Views/RootView.swift) 的 `adaptableSidebarTabView`：`.tabViewStyle(.sidebarAdaptable)` + `.tabViewCustomization` + `TabSection`，渲染为 iPadOS 26 的侧边栏/浮起 Tab 栏，底层是 `_UITabOutlineView` + diffable section snapshot。**只有这条路径会做「section snapshot 唯一性断言」。**
- iPhone 走 [`RootView.swift:260`](../../../iPili/Views/RootView.swift) 的 `compactPhoneTabView`：扁平 5 个 `Tab`，没有 `TabSection`、没有 customization，不构建 outline 快照，因此不经过该断言。（本次未在 iPhone 真机复验，此为结构层面的判断。）
- iOS 27.2 模拟器（iPad Pro 13-inch M5）对照：同一构建**未**触发该断言，说明该断言行为与 iOS 26.7 的 UIKit 实现相关（26 上更严格/存在重建时序缺陷）。

### 3.2 触发结构（代码层面）

`最近添加` 分组的子树内容是**条件分支**：

```swift
TabSection("最近添加") {
    if collectionsStore.recentCollections.isEmpty {
        Tab(..., value: AppTab.libraryOverview) { LibraryView() }
            .customizationID("tab.recent.placeholder")
    } else {
        ForEach(collectionsStore.recentCollections) { card in
            Tab(..., value: AppTab.recentCollection(card.id)) { ... }
            // 注意：这里没有 customizationID
        }
    }
}
.customizationID("section.recent")
.defaultVisibility(.hidden, for: .tabBar)
```

问题点：

1. `TabSection` 的子树在启动过程中会因 `collectionsStore` 加载/账号代际（`services.accountGeneration`）变化而**改变身份**（占位 Tab ↔ 真实卡片），SwiftUI 会把「新一组子节点」整体推给 UIKit；在 iPadOS 26 上，同一 `section.recent` 因此被两次写入同一 section snapshot。
2. `ForEach` 内的 `Tab` 没有 `customizationID`，其标识由框架临时生成，进一步放大了重建时的身份不稳定。
3. 两个 `TabSection` 的子项全部 `.defaultVisibility(.hidden, for: .tabBar)`，在 tabBar 配置下分组为空，空分组在重建时也更容易被重复插入。

> 结论定性：**应用侧的结构缺陷 + iPadOS 26 UIKit 断言的组合**。应用侧可修复（消除重复登记），不必依赖系统修复，但目前是「一碰就崩」的必现级别。

### 3.3 同一提交引入的其他风险

- [`RootView.swift:135`](../../../iPili/Views/RootView.swift)：`Tab(role: .search, value: AppTab.search)` + `.tabViewSearchActivation(.searchTabSelection)` 同时启用，在 `sidebarAdaptable` 下会让搜索项同时参与「系统搜索项」和「自定义 Tab」两套身份，属于同类隐患（本次不是它触发，但风险相邻）。
- [`RootView.swift:155`](../../../iPili/Views/RootView.swift) / `:185`：对 Tab 与 Section 混用 `.customizationBehavior(.disabled, for: .sidebar, .tabBar)` 且不给 `customizationID`，与 `tabViewCustomization` 的「每个可定制项都要稳定 ID」规则不一致。

---

## 四、复现与验证记录

| # | 方式 | 结果 |
| --- | --- | --- |
| 1 | 真机历史崩溃报告（16:54，5 份） | 复现（断言 SIGABRT） |
| 2 | Xcode `Run`（attach debugger，Debug）到真机 | **3/3 复现**，均在启动后数秒内命中同一栈 |
| 3 | `devicectl process launch --console`（不带调试器） | 未复现（进程存活，UI 正常渲染） |
| 4 | iPad 模拟器（iPad Pro 13"，iOS 27.2）安装启动 | 未复现，界面正常（见 `ipad-simulator-current-ui.png`） |

结论：**在 Xcode 里跑（Debug + 调试器 + Previews/调试 dylib 启动路径）时必现**，这正是日常开发时的闪退场景；这也是为什么用户「打开就闪退」，而重装/冷启动有时看起来是好的。

> ⚠️ 重要说明：本次检测为定位问题，向真机**重新安装过一次同一二进制**（校验 UUID 一致），未清除应用数据（`Library/Preferences/com.icerya.iPili.plist` 内 guest buvid、搜索历史等设置均保留）。重装后从桌面直接启动未闪退属正常现象（见上表 #3），**不代表问题已消失**；只要在 Xcode 里 Run 或用触发 tab 组重建的操作，仍会崩溃。

### 4.1 下次复现/验证的标准做法（无需改代码）

1. Xcode 选择 `iPili` scheme + iPad 真机 → `Run`（调试器必须 attach）。
2. 断点 1：`-[NSAssertionHandler handleFailureInFunction:file:lineNumber:description:]`
   - 命中后 `po $arg6` 看格式串，`frame select 1` 可看 `BUG_IN_CLIENT_OF_DIFFABLE_DATA_SOURCE...`。
3. 断点 2：`objc_exception_throw` → `po [(NSException*)$arg1 reason]`，**直接读出被重复的标识**（本次即 `section.recent`）。
4. 断点 3：`-[NSDiffableDataSourceSectionSnapshot appendItems:intoParentItem:]` → `po $arg3`（追加的标识）、`po $arg4`（父节点）、`po [$arg1 items]`（已有标识），可逐帧看清重复发生在哪一轮重建。

---

## 五、排除项（已用证据排除）

| 疑似原因 | 结论 |
| --- | --- |
| 签名 / 描述文件失效 | 排除。真机安装成功、可启动、崩溃发生在主线程业务渲染阶段 |
| Info.plist / 权限文案 | 排除。崩溃栈与 Info 无关，且 `AppInfo.plist` 仅 `UIBackgroundModes: audio` + 相册提示开关 |
| 资源缺失（图片/字体） | 排除。同构建在模拟器与真机冷启动均可正常渲染首屏 |
| 网络异常 | 排除。真机日志可见 `api.bilibili.com/x/web-interface/nav` 请求超时，但超时前已崩溃，且属客态降级路径 |
| 内存 / Jetsam | 排除。设备有 11-27 的 Jetsam 记录但与本次无关，崩溃类型是断言 abort 而非 OOM kill |
| iOS 版本不兼容 | 排除。部署目标 26.2 < 设备 26.7.1 |
| 设备硬件问题 | 排除。同设备同构建在部分启动路径下可长时间正常运行 |

另附说明：13:08–13:18 的 6 份 `SIGSEGV`（`KERN_PROTECTION_FAILURE`、"Could not determine thread index for stack guard region"）来自**更早的构建**（`iPili.debug.dylib` UUID `76C2E7F0-4B7B-3043-A90A-1F0BE0DD7383`），是另一个已不存在于当前构建的问题，与本次闪退无关，请不要与本次崩溃混为一谈。

---

## 六、修复建议（**未实施**，按优先级）

1. **消除 `section.recent` 的重复登记（首选）**
   把 `最近添加` 分组改成**结构恒定**的写法：分组内永远只有一个（或一组固定数量的）`Tab`，占位与真实内容在 Tab 的**内容层**切换，而不是在 `TabSection` 的子树里做 `if/else` 切换。
2. **给 `ForEach` 里的每个 `Tab` 补稳定 `customizationID`**（例如 `"tab.recent.\(card.id)"`），与 `section.recent` 保持一一对应，避免框架临时 ID 在重建时漂移。
3. **复查跨配置可见性**：`TabSection`/`Tab` 全部 `.defaultVisibility(.hidden, for: .tabBar)` 导致 tabBar 配置下空分组；确认是否必须对整个 Section 隐藏，必要时只对子 Tab 隐藏、Section 保持可见。
4. **复查搜索项身份**：`Tab(role: .search, value:)` + `.tabViewSearchActivation(.searchTabSelection)` 在 `sidebarAdaptable` 下二者取其一。
5. **兜底（可与 1–4 并行验证）**：若定位为 iPadOS 26 的 SwiftUI 缺陷，可对 iOS 26 用 `#available` 降级为非 `sidebarAdaptable`（或在 26 上不启用 `tabViewCustomization`）先止血，同时向 Apple 提交 Feedback（附本报告的崩溃栈与 lldb 取证）。

---

## 七、附带发现（同一次提交的回归）

在 iPad 模拟器（iOS 27.2）上执行 `xcodebuild test`：

- 构建：`BUILD SUCCEEDED`，无编译错误。
- 单元测试（Swift Testing）：**49 个用例 / 5 个 suite 全部通过**。
- UI 测试：3 个执行，**2 个失败**（与本次侧边栏/tab 改造同源，建议后续一并处理）：
  - `iPiliUITests.testSearchAndEdgeCases`：在 TabBar 里找不到 label 为「搜索/Search」的 Button —— iPad 上搜索是 search-role 元素，不再是 TabBar 按钮，测试选择器已失效。
  - `iPiliUITests.testPlayerPortraitAndLandscape`：找不到 `player.back` 按钮（60s 超时）。
- 完整日志：`xcodebuild-test-simulator.log`

---

## 八、证据文件清单

| 文件 | 说明 |
| --- | --- |
| `crash-reports/iPili-2026-11-28-165402.ips` 等 5 份 | 本次闪退的真机崩溃报告（16:54） |
| `crash-reports/iPili-2026-11-28-1308*.ips` 等 6 份 | 更早构建的 SIGSEGV，仅供排除参考 |
| `ipad-simulator-current-ui.png` | 模拟器当前界面（侧边栏 TabView 正常渲染） |
| `xcodebuild-test-simulator.log` | 单元/UI 测试完整日志 |

报告生成：2026-11-28 17:10 (Asia/Shanghai)
