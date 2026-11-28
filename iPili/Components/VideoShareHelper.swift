//
//  VideoShareHelper.swift
//  iPili
//
//  统一的视频分享链接与文案构造工具（对齐 PiliPlus 分享格式：标准链接 / 分P / 精确时间戳）。
//

import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

nonisolated enum VideoShareHelper {
    /// 构造 B 站视频链接：
    /// - 标准：`https://www.bilibili.com/video/{bvid}/`
    /// - 多 P（page > 1）：`https://www.bilibili.com/video/{bvid}/?p={page}`
    /// - 精确时间戳（seconds > 0）：追加 `?t={seconds}` 或 `&t={seconds}`
    static func videoURL(bvid: String, page: Int? = nil, timestamp: Double? = nil) -> URL {
        var urlString = "\(BilibiliConstants.webBaseURL)/video/\(bvid)/"
        var queryItems: [String] = []
        if let page, page > 1 {
            queryItems.append("p=\(page)")
        }
        if let timestamp {
            let seconds = Int(timestamp.rounded(.down))
            if seconds > 0 {
                queryItems.append("t=\(seconds)")
            }
        }
        if !queryItems.isEmpty {
            urlString += "?" + queryItems.joined(separator: "&")
        }
        return URL(string: urlString) ?? URL(string: BilibiliConstants.webBaseURL)!
    }

    static func shareText(
        title: String,
        ownerName: String,
        bvid: String,
        page: Int? = nil,
        timestamp: Double? = nil
    ) -> String {
        let url = videoURL(bvid: bvid, page: page, timestamp: timestamp).absoluteString
        return "\(title) UP主: \(ownerName) - \(url)"
    }

    @MainActor
    static func copyToPasteboard(_ text: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
    }
}
