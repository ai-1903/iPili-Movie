# 追记：iPad「点击视频闪退」崩溃排查（与侧边栏修复无关）

- 追加日期：2026-11-28 17:40
- 触发操作：iPad 上点击视频 → 进入全屏播放器 → 闪退
- 结论：**属于既有的播放器缺陷（Debug 构建下深层泛型视图类型元数据反解导致主线程栈溢出），不是本次 `RootView.swift` 侧边栏修复引入的回归。**

---

## 一、崩溃签名

| 项目 | 值 |
| --- | --- |
| 报告 | `crash-reports/iPili-2026-11-28-173511.ips`（17:34:55 启动，17:35:10 崩溃，存活 14.5 s）；相邻还有 `iPili-2026-11-28-173519.ips`（17:35:11 启动，17:35:18 崩溃，同一签名） |
| 类型 | `EXC_BAD_ACCESS / SIGSEGV / KERN_PROTECTION_FAILURE` |
| 描述 | `Could not determine thread index for stack guard region`（命中**栈保护页**） |
| 二进制 | `iPili.debug.dylib` `8C77061D-AFFB-3B0E-8C10-67D59BF7582A`（本次修复构建） |

### 崩溃栈（关键段，自上而下）

```
libswiftCore  swift::SubstGenericParametersFromMetadata::setup()          ← 类型元数据反解
libswiftCore  ...Demangle...::decodeGenericArgs / decodeMangledType       ← 递归，压爆主线程栈
libswiftCore  swift_getTypeByMangledNameImpl
iPili.debug   __swift_instantiateConcreteTypeFromMangledNameV2
iPili.debug   closure #1 in closure #1 in VideoPlayerScreen.bottomControls(isLandscape:)
SwiftUICore   HStack.init / VStack.init / ZStack.init …                   ← 视图构建嵌套
iPili.debug   VideoPlayerScreen.bottomControls(isLandscape:)
iPili.debug   VideoPlayerScreen.mainLayout(fullSize:safeArea:isLandscape:)
iPili.debug   VideoPlayerScreen.body
SwiftUICore   GeometryReader.Child.updateValue()
AttributeGraph  AG::Graph::UpdateStack::update()
SwiftUICore   ViewGraphRootValueUpdater._preferenceValue
SwiftUI       SheetBridge.present(_:from:animated:existingPresentedVC:isPreempting:)
SwiftUI       _UIHostingView.layoutSubviews()
QuartzCore    CA::Transaction::commit()
```

即：播放器页面在布局 / 偏好求值阶段（preference → 呈现 sheet 的路径）需要实例化
`bottomControls` 里那个**层级极深的泛型视图具体类型**，Swift 运行时用 demangler 现场反解
类型名时递归过深，主线程栈耗尽，踩到栈保护页 → SIGSEGV。

涉事函数（**本次未改动**）：

- `iPili/Player/VideoPlayerScreen.swift:922` `bottomControls(isLandscape:)`
- `iPili/Player/VideoPlayerScreen.swift:1028` `moreMenuButton(asIconOnly:isLandscape:)`
- `iPili/Player/VideoPlayerScreen.swift:1162` `subtitleMenu<LabelView: View>(label:)`
- 以上代码来自更早的提交 `8fda2ed feat(player): refactor video player and panels`（2026-11-27 18:47）

---

## 二、为什么可确认与本次侧边栏修复无关

| # | 证据 | 说明 |
| --- | --- | --- |
| 1 | **同签名崩溃早于本次改动 3.5 小时** | 13:08:59、13:09:02、13:11:18、13:11:29、13:11:45、13:18:36 共 6 份报告，栈顶同样是 `SubstGenericParametersFromMetadata::buildDescriptorPath` 递归 + `VideoPlayerScreen.subtitleMenu / moreMenuButton / bottomControls` |
| 2 | 那 6 份来自**旧二进制** | `iPili.debug.dylib` `76C2E7F0-4B7B-3043-A90A-1F0BE0DD7383`（12.1 MB）；而 iPadOS 侧边栏提交 `02ae28a` 是 16:43，本次修复是 17:28 之后 —— 时间上不可能是我引入 |
| 3 | 我那 6 份报告对应的构建里**还没有 `TabSection`/`sidebarAdaptable` 代码** | `02ae28a` 才引入侧边栏实现 |
| 4 | 崩溃栈中**没有任何一帧属于 `RootView` / 侧边栏** | 156 帧全部落在 `VideoPlayerScreen` + SwiftUI/Swift 运行时 |
| 5 | 本次 diff 只动了 1 个文件 | `git diff --stat`：仅 `iPili/Views/RootView.swift`（侧边栏 Tab 声明 + 1 个 `onChange`）；`Player/` 下一个字节都没动 |

补充：`02ae28a` 同样修改过 `VideoPlayerScreen.swift`（+96 行），可能增加了该视图的嵌套深度，
使原本潜伏的栈溢出更容易被触发；但**缺陷本身早于该提交**（证据 1、2）。

---

## 三、修复（已实施，最小改动）

授权后按「降低泛型嵌套深度」方向落地，**只改 `iPili/Player/VideoPlayerScreen.swift`**，未动其余文件：

| 改前（泛型视图函数 + 泛型 label 闭包） | 改后（具名 struct） |
| --- | --- |
| `qualityMenu<LabelView: View>(label:)` | `PlayerQualityMenu(controller:style:)` |
| `speedMenu<LabelView: View>(label:)` | `PlayerSpeedMenu(controller:style:)` |
| `subtitleMenu<LabelView: View>(label:)` | `PlayerSubtitleMenu(controller:style:)` |
| 两套 label 分别内联在调用点 | 共用 `PlayerMenuLabel` + `PlayerMenuLabelStyle`（`.controlBar` / `.menuRow`） |

效果：`bottomControls` → `landscapeBottomTrailingControls` 的类型不再层层内联三个
`Menu<…>` 泛型函数，改为组合三个浅层具名类型；`bottomControls` 闭包内需要实例化的
具体类型名随之大幅缩短，布局时不再触发深层类型元数据反解。

行为保持不变的核对点：
- 横屏控制栏图标：19pt / medium / 28×28；字幕未选中时仍为 `white.opacity(0.5)`；
- 「更多」菜单里的三行仍为 `分辨率` / `倍速` / `字幕` 的 `Label`；
- `player.quality` / `player.speed` / `player.subtitle` / `player.more` 辅助功能标识保持不变。

> 说明：`moreMenuButton` 本身仍是一个较大的 `@ViewBuilder` 方法，本次未拆（最小改动边界）；
> 若日后再次出现同类栈溢出，优先继续拆这里。

### 验证

| 验证 | 结果 |
| --- | --- |
| 真机 Debug 构建 | `BUILD SUCCEEDED`（仅有既有的 weak-capture 等告警，无新增错误） |
| iPad 模拟器播放器 UI 测试 `testVideoDetailOpensSubtitleAndDanmakuSettings` | **通过**（45.8s：进播放器 → 更多 → 字幕 → 弹幕设置 → 开关切换） |
| iPad 真机（Xcode 调试器 attach）手动点开视频 + 「更多 → 字幕」 | **用户确认正常，不再闪退** |

> 真机 UI 测试无法直接跑：`iPiliUITests-Runner` 用免费证书无法安装到设备
> （`MIFreeProfileValidatedAppTracker` 拒绝），因此真机改为人工点击验证。

---

## 四、当前状态汇总

| 项 | 状态 |
| --- | --- |
| iPad 启动闪退（`DUPLICATE_ITEM_IDENTIFIERS`，`section.recent`） | 已在 `RootView.swift` 修复；真机 Xcode 启动 ×3 + 前后台往返 ×3 未再触发（断言断点命中数 0） |
| iPad 点击视频闪退（播放器栈溢出） | **已修复**（仅 `VideoPlayerScreen.swift`：三个泛型菜单函数 → 具名 struct）；真机点开视频与字幕菜单正常 |
| UI 测试选择器适配（报告第七节 2 项） | 未开始（等待确认范围） |

报告生成：2026-11-28 17:40，修复与验证更新：2026-11-28 17:52 (Asia/Shanghai)
