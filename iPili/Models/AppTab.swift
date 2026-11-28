//
//  AppTab.swift
//  iPili
//
//  跨平台统一的主导航标识：
//  - iPhone 使用 5-Tab 底部导航栏；
//  - iPadOS 使用 `.tabViewStyle(.sidebarAdaptable)` 侧边栏/顶栏分组；
//  - macOS 使用 `NavigationSplitView` + `List(selection:)` 承载同一分组。
//  三者共享同一组标识，保证分组顺序、选中项与数据源一致。
//

import Foundation

/// 跨平台统一的主导航 Tab 标识（iPhone / iPadOS / macOS 共享）。
enum AppTab: Hashable {
    case search
    case today
    case dynamics
    case bangumi
    case libraryOverview
    case history
    case watchLater
    case favorites
    case subscriptions
    case downloads
    case recentCollection(String)
}
