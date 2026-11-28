//
//  PlatformColors.swift
//  iPili
//
//  iOS / macOS 通用语义色。
//  iPadOS 与 iPhone 继续使用 UIKit 语义色（外观完全不变），macOS 回退到等效 AppKit 系统色，
//  让同一批共享视图在两端都能编译且保持系统级明暗适配。
//

import SwiftUI

extension Color {
    /// 分组内容卡片底色（iOS `secondarySystemGroupedBackground`）。
    static var platformGroupedBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(.secondarySystemGroupedBackground)
        #endif
    }

    /// 页面常规内容底色（iOS `systemBackground`）。
    static var platformContentBackground: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(.systemBackground)
        #endif
    }

    /// 描边与分隔线（iOS `separator`）。
    static var platformSeparator: Color {
        #if os(macOS)
        Color(nsColor: .separatorColor)
        #else
        Color(.separator)
        #endif
    }

    /// 淡灰提示卡片底色（iOS `systemGray6`）。
    static var platformNoticeBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(.systemGray6)
        #endif
    }

    /// 分组页面底色（iOS `systemGroupedBackground`）。
    static var platformSystemGroupedBackground: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(.systemGroupedBackground)
        #endif
    }

    /// 次级填充色（iOS `secondarySystemFill`）。
    static var platformSecondaryFill: Color {
        #if os(macOS)
        Color(nsColor: .quaternaryLabelColor).opacity(0.45)
        #else
        Color(.secondarySystemFill)
        #endif
    }

    /// 三级填充色（iOS `tertiarySystemFill`）。
    static var platformTertiaryFill: Color {
        #if os(macOS)
        Color(nsColor: .quaternaryLabelColor).opacity(0.32)
        #else
        Color(.tertiarySystemFill)
        #endif
    }
}
