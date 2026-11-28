<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/images/logo/logo-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/images/logo/logo.png" />
    <img width="160" height="160" src="assets/images/logo/logo.png" alt="iPili 视频 Logo" />
  </picture>
  <h1>iPili 视频</h1>
  <p>基于 <strong>Apple Human Interface Guidelines</strong> 设计指南打造的 BiliBili 第三方 Apple 平台原生客户端</p>
  <p>采用 <strong>Swift + SwiftUI + Liquid Glass + SwiftData</strong> 与 Apple 原生渲染管线构建，专注于丝滑交互、完整体验与低能耗长续航表现。</p>

中文 | [English](README.en.md)

![Platform](https://img.shields.io/badge/Platform-iOS%2026.2%2B%20%7C%20iPadOS%2026.2%2B-blue.svg)
![Language](https://img.shields.io/badge/Language-Swift%20%7C%20SwiftUI-orange.svg)
![License](https://img.shields.io/badge/License-GPLv3-green.svg)

</div>

<br/>

<div align="center">
  <img src="assets/images/cover/cover.png" alt="iPili 视频：为 Apple 平台打造的第三方 BiliBili 客户端（iPhone 与 iPad 实机界面）" />
</div>

<br/>

## 项目简介

**iPili 视频** 是开源项目 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 的 **Apple 平台原生重写与深度优化版本**。

针对跨平台框架与 OpenGL 在 iOS / iPadOS 设备上的内存与功耗开销，本项目采用 **SwiftUI**、**UIKit 底层桥接** 以及 Apple 原生框架（`AVFoundation`、`AVKit`、`VisionKit`、`CoreAnimation` 等 SDK）构建，完整适配 iOS 26 及以上的 Liquid Glass 设计语言，同时保留了 B 站丰富的核心视频与弹幕功能。

## 核心特性

- **原生 Liquid Glass 界面与图标**：全面采用系统级 Liquid Glass 组件、原生导航栏按钮组、iPadOS 可自定义侧边栏与多形态 App 图标（完整支持浅色、深色、透明与无障碍色彩滤镜模式），并严格按照 Apple Human Interface Guidelines 及 Apple 平台原生软件逻辑规范进行设计。
- **低能耗硬件解码与原生播放**：基于 `AVPlayer` 与系统硬解管线，支持画中画（PiP）、后台播放、隔空播放（AirPlay）、通用连播队列、左右滑动快进/快退与定时关闭。
- **高性能原生弹幕引擎**：基于 `TimelineView` + `Canvas` 与 Protobuf Wire 解码，支持高密度防重叠轨道调度、会员渐变彩色弹幕、关闭重开即时位置还原及 B 站云端屏蔽词双向同步。

> [!IMPORTANT]
> 此应用由第三方开发者 iCerya（[GitHub: AI 1903](https://github.com/ai-1903)）独立开发，不代表 Apple 官方立场，亦非 Apple 提供的软件。

## 适配平台

目前已适配以下平台及最低兼容系统：

- [x] iPhone（需要 `iOS 26.2` 或更新系统）
- [x] iPhone Duo（需要 `iOS 27.0` 或更新系统）
- [x] iPad（需要 `iPadOS 26.2` 或更新系统）
- [ ] Mac（需要 `macOS 26 Tahoe` 或更新系统）

## 功能实现清单

勾选项均以当前仓库代码中已接通并验证的实际功能为准。

### 浏览与发现

- [x] Today 推荐视频流（Web WBI 推荐，热门视频自动兜底）与冷启动/后台恢复剪贴板视频识别置顶（支持 `b23.tv` / `btv` 短链、`bilibili.com` 链接与 BV 号，附 Primary 蓝色「来自剪贴板」标记及非线性浮现动画）
- [x] iPadOS 原生 `.sidebarAdaptable` 侧边栏与顶部导航栏切换（支持左上角「编辑」自定义、顶/侧栏 Large Title 动态切换、【资料库】与【最近添加】可折叠分组）
- [x] UP 主个人空间（主页/动态/投稿/合集/追番/收藏/点赞投币与动态封面配色）与官方认证徽章（个人黄闪电 / 机构蓝闪电）
- [x] 视频封面长按保存（系统文件导出，无需相册权限）
- [x] 云端黑名单管理与本地关键词/用户名屏蔽（支持规则文件夹分组开关与双指多选删除）
- [ ] 独立热门榜单、热门直播广场与分区导航页

### 视频播放、弹幕与字幕

- [x] 播放/暂停、±10s 快进快退、进度条拖动、左右滑动快进/快退 HUD、倍速与清晰度无缝切换
- [x] 通用连播队列组件（支持收藏夹/合集/稍后再看一键连播、顺序/列表循环/单集循环/播完暂停、队列查看与重排/随机/移除，为后续本地播放列表预留扩展）
- [x] 系统画中画（PiP）、隔空播放（AirPlay）、定时关闭、重载视频、播放器音量与播放信息
- [x] 竖屏详情平滑上移动画（顶部控件下 16pt 起排、竖屏视频高 ≤ 50%、暂停支持上滑隐藏视频）
- [x] 横屏详情无遮罩非线性上移、液态玻璃相关视频卡片、独立根评论液态玻璃卡片与 iPadOS 单栏层级设置 Detent
- [x] 弹幕 Protobuf 解码（WBI 优先）、高密度轨道防重叠、重开即时还原位置、会员彩色弹幕
- [x] 弹幕完整设置（智能屏蔽 0–10、类型屏蔽、区域/不透明度/字号/全屏字号/速度/行高、弹幕列表跳转与一键重置）
- [x] 弹幕屏蔽词管理（关键词 / 正则 / 用户三分栏 + B 站云端「同步屏蔽词」）
- [x] 多语言与 AI 字幕加载选择 + 字幕外观预设（默认 / 经典 / 大号文字 / 透明背景）
- [x] 离线缓存下载与本地视频播放入口
- [ ] 双击左右快进快退与侧边滑动调节亮度/音量实际手势绑定
- [ ] 播放期自动跳过片头片尾 / SponsorBlock 片段云端读写
- [ ] 高能进度条曲线与拖动缩略图预览

### 视频详情、笔记与评论

- [x] 普通多 P、UP 主视频合集与番剧剧集统一横向 Season 选集切换
- [x] 真实点赞、点踩、投币（Medium Detent + 液态玻璃确认）、多收藏夹收藏、关注与 iOS 原生分享
- [x] App 内原生查看视频笔记列表与笔记图文正文阅读器（含图片全屏预览与保存）
- [x] 评论区（最热/最新 44pt 液态玻璃排序菜单、大会员粉色昵称、认证徽章、IP 属地、点赞/回复）
- [x] 评论发布与楼中楼嵌套对话（「查看回复」可展开层级自动定位）
- [x] 评论原生小型 Detent 工具栏（B 站表情渲染与插入、@、插入视频/时间戳、转发到动态、图片/文件/拍照）
- [x] VisionKit `DataScannerViewController` 半屏相机实时提取文本
- [x] 全屏图片预览（双指缩放、下滑关闭、长按保存单张/全部图片）
- [x] 稿件举报（正确参数 `avid` 页面打开）
- [ ] 互动视频分支与 AI 视频内容总结渲染

### 搜索、动态、番剧、资料库与消息

- [x] 搜索热词、今日推荐（区分热门/话题/新推荐图标）、实时联想建议、本地搜索历史（置顶/删除）以及 B 站链接 / BV 号直达播放（不计入搜索历史）
- [x] 综合分类搜索（视频、番剧、影视、直播间、用户、专栏）+ iOS 26 原生导航栏筛选与类型/排序按钮组
- [x] 搜索高级筛选 Detent（可折叠发布时间含自定义日期波轮、内容时长、全部分区）
- [x] 动态页（全部/投稿/番剧/专栏、筛选 UP 主、认证徽章、图文多图详情、转发/系统分享与嵌套评论回复）
- [x] 番剧页（多季切换与位置锁定、剧集/预告花絮 4 级播放兜底、追番管理）
- [x] 资料库（iPhone 列表与左右滑操作；iPadOS 全卡片自适应网格、不透明圆角长按菜单与合集/收藏夹详情 Hero 头部）
- [x] 消息中心（私信对话与表情发送、结构化系统通知/视频更新卡片聚合、双指多选已读/删除）

### 账号与设置

- [x] B 站账号登录、多账号保存与无感切换、个人资料与关注/粉丝/动态入口
- [x] iOS 系统设置风格完整设置体系（精简设置、5 大分组、底部全局搜索含隐藏项、浅/深色渐变图标）
- [x] 对齐 PiliPlus 的通用/推荐/播放器/搜索/弹幕/评论/视频播放/黑名单/外观/个性化/同步/消息/高级选项配置
- [x] WebDAV 配置同步（支持连接测试、云端备份与一键恢复）

## 环境要求与构建

### 开发环境

- **Xcode**: 26.2 或更高版本
- **Swift**: 6.0+
- **部署目标**: iOS 26.2+ / iPadOS 26.2+

### 本地编译步骤

1. 克隆本仓库到本地：

   ```bash
   git clone https://github.com/ai-1903/ipili.git
   cd ipili
   ```

2. 使用 Xcode 打开 `iPili.xcodeproj`。
3. 在 Signing & Capabilities 中选择你的开发团队签名。
4. 连接真机或选择 iOS 26.2+ 模拟器，按下 `Cmd + R` 编译运行。

## 声明

此项目仅用于个人学习、技术研究与性能探索，请于下载后 24 小时内删除。
项目所使用 API 均收集自公开网络资料，不提供任何破解或绕过付费限制的功能。

## 致谢与上游项目

- 上游项目：[bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)
- 原作致敬：[guozhigq/pilipala](https://github.com/guozhigq/pilipala) & [orz12/PiliPalaX](https://github.com/orz12/PiliPalaX)
- 接口文档：[SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)
