<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/images/logo/logo-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/images/logo/logo.png" />
    <img width="160" height="160" src="assets/images/logo/logo.png" alt="iPili Video Logo" />
  </picture>
  <h1>iPili 视频 (iPili Video)</h1>
  <p>A native third-party Bilibili client for Apple platforms crafted around the <strong>Apple Human Interface Guidelines</strong></p>
  <p>Built with <strong>Swift + SwiftUI + Liquid Glass + SwiftData</strong> and Apple native rendering pipelines for fluid interactions, a complete viewing experience, and low-power battery efficiency.</p>

[中文](README.md) | English

![Platform](https://img.shields.io/badge/Platform-iOS%2026.2%2B%20%7C%20iPadOS%2026.2%2B-blue.svg)
![Language](https://img.shields.io/badge/Language-Swift%20%7C%20SwiftUI-orange.svg)
![License](https://img.shields.io/badge/License-GPLv3-green.svg)

</div>

<br/>

<div align="center">
  <img src="assets/images/cover/cover.png" alt="iPili Video: a third-party Bilibili client designed for Apple platforms (iPhone and iPad screens)" />
</div>

<br/>

## Overview

**iPili 视频** is a **native Apple-platform rewrite and deep optimization** inspired by the open-source project [PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus).

To eliminate the memory and power overhead of cross-platform frameworks and OpenGL on iOS/iPadOS devices, this project is built with **SwiftUI**, **UIKit interop**, and Apple's native SDKs (`AVFoundation`, `AVKit`, `VisionKit`, `CoreAnimation`, and more). It embraces the Liquid Glass design language on iOS 26 and newer while preserving Bilibili's rich core video and danmaku capabilities.

## Highlights

- **Native Liquid Glass UI & Adaptive App Icons**: System-level Liquid Glass components, native navigation toolbar button groups, customizable iPadOS sidebar, and multi-appearance App Icons (Light, Dark, Clear/Tinted, and Accessibility Color Filters), strictly designed in line with the Apple Human Interface Guidelines and native Apple-platform conventions.
- **Hardware-Accelerated Native Playback**: Powered by `AVPlayer` and system hardware decoding with Picture-in-Picture (PiP), background playback, AirPlay, a reusable continuous playback queue, horizontal swipe scrubbing, and a sleep timer.
- **High-Performance Native Danmaku Engine**: Powered by `TimelineView` + `Canvas` and zero-dependency Protobuf wire decoding, supporting collision-free high-density tracks, VIP colorful gradient danmaku, deterministic instant screen rebuild on toggle, and Bilibili cloud blocklist sync.

> [!IMPORTANT]
> This application is independently developed by third-party developer iCerya ([GitHub: AI 1903](https://github.com/ai-1903)). It does not represent Apple Inc. and is not software provided by Apple.

## Supported Platforms

Currently supported platforms and minimum OS requirements:

- [x] iPhone (requires `iOS 26.2` or later)
- [x] iPhone Duo (requires `iOS 27.0` or later)
- [x] iPad (requires `iPadOS 26.2` or later)
- [ ] Mac (requires `macOS 26 Tahoe` or later)

## Feature Checklist

Checked items reflect features currently wired and verified in this repository.

### Discovery & Browsing

- [x] Today recommended feed (Web WBI recommendation with popular feed fallback) & clipboard video recognition on cold launch or return from background (`b23.tv` / `btv` short links, `bilibili.com` URLs, and BV IDs, pinned at the top with a primary blue "From Clipboard" badge and non-linear blur-scale-fade emergence animation)
- [x] Native iPadOS `.sidebarAdaptable` sidebar & top tab bar switching (top-left Edit customization, dynamic Large Title switching between top bar and sidebar, collapsible Library and Recently Added groups)
- [x] Creator Space pages (Home, Dynamics, Videos, Collections/Series, Bangumi, Favorites, Recent Coins/Likes with dynamic cover tinting) & official verification badges (personal yellow / organization blue)
- [x] Cover saving via system file exporter (no Photo Library permission required)
- [x] Cloud blocklist management & local keyword/creator filter rules (with folder grouping & two-finger multi-select delete)
- [ ] Standalone Hot Rankings, Live Hub, and Partition directory tabs

### Video Player, Danmaku & Subtitles

- [x] Play/pause, ±10s skip, scrubber bar, horizontal swipe seek HUD, playback speed & seamless quality switching
- [x] Reusable continuous Playback Queue component (one-tap play-all for folders, collections, and Watch Later; Sequential / List Loop / Single Loop / Pause After modes; queue sheet with jump, reorder, shuffle, and remove — ready for future local playlists)
- [x] Picture-in-Picture (PiP), AirPlay, sleep timer, reload stream, player volume & playback info
- [x] Smooth portrait panel slide-up animation (16pt gaps, ≤50% height cap for vertical videos, swipe-up-to-hide video when paused)
- [x] Landscape detail view without dimming overlay, non-linear upward transition, Liquid Glass related video cards, individual root comment glass cards & non-split hierarchical settings Detents on iPadOS
- [x] Protobuf danmaku decoding (WBI preferred), high-density collision-free tracks, instant toggle rebuild & VIP colorful gradient danmaku
- [x] Full danmaku settings (smart filter 0–10, type filters, area/opacity/font/fullscreen font/duration/line height, searchable danmaku list & one-tap reset)
- [x] Danmaku blocklist manager (Keyword / Regex / User segmented tabs + Bilibili cloud sync)
- [x] Multi-language & AI subtitle selection + appearance presets (Default / Classic / Large Text / Transparent)
- [x] Offline video caching & local playback
- [ ] Double-tap left/right seek & vertical edge brightness/volume gesture bindings
- [ ] Live SponsorBlock segment cloud read/write & auto-skip playback hooks
- [ ] High-energy danmaku density curve & scrubber thumbnail preview

### Video Details, Notes & Comments

- [x] Unified horizontal Season episode carousel for Multi-P videos, UGC collections, and Bangumi/PGC series
- [x] Like, dislike, coin (Medium Detent + Liquid Glass confirm), multi-folder favorites, follow & native iOS ShareLink
- [x] In-app native Video Notes list & rich text/image note reader (with full-screen image lightbox)
- [x] Comments panel (44pt Liquid Glass sort menu, VIP pink usernames, verify badges, IP location, like/reply)
- [x] Root & nested reply publishing + expandable conversation threads ("View Replies" with auto-scroll focus)
- [x] Native small-detent composer tools (Bilibili emotes, @mentions, insert video/timestamp, repost to dynamics, photo/file/camera)
- [x] Half-screen VisionKit `DataScannerViewController` live camera text extraction
- [x] Full-screen image lightbox (pinch/double-tap zoom, drag-down dismiss, long-press save single/all via system exporter)
- [x] Video reporting (fixed `avid` parameter)
- [ ] Interactive video branching & AI video summary rendering

### Search, Dynamics, Bangumi, Library & Inbox

- [x] Search hotwords, Today's Trending recommendations (typed icons), live suggestions, local search history (pin/delete) & direct Bilibili URL / BV ID video launch (excluded from search history)
- [x] Multi-category search (Video, Bangumi, Media/FT, Live, User, Article) with native iOS 26 toolbar Filter & Category/Sort button groups
- [x] Expandable Search Filter Detent (collapsible Publish Time with custom wheel DatePickers, Duration & Zones)
- [x] Dynamics feed (All / Video / Bangumi / Article, creator filter, verify badges, full multi-image details, repost/share menu & nested comments/replies)
- [x] Bangumi/PGC hub (multi-season switching with scroll anchor, 4-tier playback fallback for episodes/trailers, follow tracking)
- [x] Library (iPhone lists with swipe actions; iPadOS adaptive card grids, opaque rounded-rectangle context menus & Hero headers on folder/collection detail pages)
- [x] Inbox (Direct messages with sending & emotes, structured system/update notification cards, two-finger multi-select read/delete)

### Account & Settings

- [x] Bilibili sign-in, multi-account storage & instant switching, profile stats & shortcuts
- [x] iOS Settings-style configuration architecture (Simplified Settings toggle, 5 sections, bottom search including hidden items, adaptive light/dark gradient icons)
- [x] Full PiliPlus-aligned iOS settings across General, Recommend, Player, Search, Danmaku, Comments, Video Playback, Blocklist, Appearance, Personalization, Sync, Messages & Advanced
- [x] WebDAV settings synchronization (connection test, backup & one-tap restore)

## Requirements & Build

### Development Environment

- **Xcode**: 26.2 or later
- **Swift**: 6.0+
- **Deployment Target**: iOS 26.2+ / iPadOS 26.2+

### Building Locally

1. Clone the repository:

   ```bash
   git clone https://github.com/ai-1903/ipili.git
   cd ipili
   ```

2. Open `iPili.xcodeproj` in Xcode.
3. Configure your development team under **Signing & Capabilities**.
4. Select a physical device or iOS 26.2+ Simulator and press `Cmd + R`.

## Disclaimer

This project is intended solely for personal learning, technical research, and performance exploration. Please delete it within 24 hours of downloading. All APIs used are collected from public resources; no paywall bypass or cracking functionality is provided.

## Acknowledgements

- Upstream project: [bggRGjQaUbCoE/PiliPlus](https://github.com/bggRGjQaUbCoE/PiliPlus)
- Original inspiration: [guozhigq/pilipala](https://github.com/guozhigq/pilipala) & [orz12/PiliPalaX](https://github.com/orz12/PiliPalaX)
- API documentation: [SocialSisterYi/bilibili-API-collect](https://github.com/SocialSisterYi/bilibili-API-collect)
