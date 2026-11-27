<div align="center">
    <img width="160" height="160" src="assets/images/logo/logo.png" alt="Logo">
    <h1>PiliPlus iOS</h1>
    <p>基于 <strong>PiliPlus</strong> 重构的 BiliBili 第三方 iOS 原生客户端</p>
    <p>采用纯正 <strong>Swift + SwiftUI</strong> 与 iOS 原生渲染管线打造，专注于极致性能、丝滑交互与低能耗体验</p>


![Platform](https://img.shields.io/badge/Platform-iOS%20%7C%20iPadOS-blue.svg)
![Language](https://img.shields.io/badge/Language-Swift%20%7C%20SwiftUI-orange.svg)
![License](https://img.shields.io/badge/License-GPLv3-green.svg)

</div>

<br/>

## 项目简介

本项目是开源项目 [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus) 的 **iOS 原生重写与深度优化版本**。

针对原版跨平台框架在 iOS 设备上的性能开销与续航表现，本项目抛弃了跨平台渲染引擎，全面采用 **SwiftUI**、**UIKit 底层桥接** 以及 Apple 原生多媒体与图形框架（如 `AVFoundation` / `Metal` / `CoreAnimation`）进行重构，在保留 PiliPlus 丰富核心功能的同时，带来更贴合 iOS 生态的原生交互与显著降低的设备发热和功耗。

## 核心优化特性

- **原生 UI 与系统级渲染**：全面基于 `SwiftUI` 与原生组件构建，完美适配 iOS 弹性滚动、原生导航转场、触感反馈（Haptics）与深色模式，告别跨平台引擎的掉帧与高内存占用。
- **低能耗硬件解码与播放**：深度接入 Apple 原生硬件编解码管线，支持高帧率流畅播放、画中画（PiP）、后台音频播放及智能功耗控制，大幅延长连续观看续航。
- **iOS 生态深度整合**：
  - 原生系统级手势支持（全屏侧滑返回、双击/长按倍速、滑动调节亮度与音量）。
  - 完美适配 iPhone 灵动岛 / 刘海屏安全区域以及 iPad 多窗口与横屏分栏布局。
  - 原生级高密度弹幕渲染，兼顾高同屏弹幕数下的帧率稳定性与低 CPU 占用。

## 适配平台

- [x] iPhone (iOS 16.0+)
- [x] iPad (iPadOS 16.0+)

## 功能清单

### 浏览与发现

- [x] 推荐视频流（App 端算法）
- [x] 热门视频、热门直播、番剧索引
- [x] 屏蔽黑名单用户内容
- [x] 无痕模式（播放视为未登录） / 游客模式（推荐视为未登录）

### 视频播放与弹幕

- [x] 原生手势控制：双击播放/暂停、双击快进/快退、长按 2 倍速、滑动调节亮度/音量/进度
- [x] 硬件加速解码、多档画质/音质/编码格式切换
- [x] 跳过番剧片头/片尾、SponsorBlock 片段跳过
- [x] 记忆播放、多倍速调节、画面比例自适应/填充
- [x] 原生弹幕渲染：高级弹幕、合并弹幕、会员彩色弹幕、弹幕大小/透明度调节、点击弹幕交互（点赞/复制/举报）
- [x] 外挂/内嵌字幕及字幕样式调节
- [x] 高能进度条与拖动缩略图预览
- [x] 原生画中画（PiP）与后台纯音频播放
- [x] 离线缓存与本地播放

### 视频详情与互动

- [x] 视频选集（分P）与完整合集列表切换
- [x] 点赞、投币、收藏（支持多收藏夹及排序）、一键三连原生动画
- [x] 评论区（按热度/时间排序）、楼中楼对话定位、带图评论、笔记图片查看与保存
- [x] 评论/动态发布（支持富文本、表情、`@用户`）、置顶与删除
- [x] 互动视频与 AI 原声翻译支持

### 动态、搜索与个人中心

- [x] 动态流（全部、投稿、番剧分类）、动态转发、动态话题与图文查看
- [x] 综合搜索：热搜榜、搜索历史、多维度筛选（投稿/番剧/直播/用户及排序筛选）
- [x] 账号与资料管理：多账号切换、Cookie 登录、个人资料编辑、关注分组管理
- [x] 稍后再看、历史记录、我的收藏、站内私信（支持发图/撤回/置顶）
- [x] WebDAV 配置备份与恢复

## 环境要求与构建

### 开发环境

- **Xcode**: 15.0 或更高版本
- **Swift**: 5.9+
- **部署目标**: iOS 16.0+

### 本地编译步骤

1. 克隆本仓库到本地：

   ```bash
   git clone <你的仓库地址>
   cd <你的项目目录>
   ```

2. 使用 Xcode 打开 `.xcodeproj` 或 `.xcworkspace` 文件。

3. 等待 Swift Package Manager (SPM) 自动解析并下载依赖库。

4. 选择你的开发团队签名（Signing & Capabilities），连接真机或模拟器后按下 `Cmd + R` 编译运行。

## 声明

此项目仅用于个人学习、技术研究与性能探索，请于下载后 24 小时内删除。
项目所使用 API 均收集自公开网络资料，不提供任何破解或绕过付费限制的功能。

## 致谢与上游项目

本项目在功能设计与接口逻辑上深受以下优秀开源项目的启发，在此致以诚挚的感谢：

- 上游项目：[bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)
- 原作致敬：[guozhigq/pilipala](https://github.com/guozhigq/pilipala) & [orz12/PiliPalaX](https://github.com/orz12/PiliPalaX)
- 接口文档：[SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)