//
//  MacExternalLink.swift
//  iPili
//
//  macOS 外部打开中转：
//  - 与批次 1 的 `MacVideoLink` 行为保持一致，视频 / 收藏夹 UP 主 / 本地下载在原生播放器
//    接入前交给系统默认浏览器与访达处理；
//  - 仅承载「打开既有页面」的动作，不新增任何自有 UI；
//  - 批次 3 接入 Mac 视频表面（`AVPlayerLayer`）后，视频与本地文件的打开分支应被移除。
//

#if os(macOS)
import AppKit
import Foundation

@MainActor
enum MacExternalLink {
    /// 打开一个视频页；`bvid` 为 `ep:` 前缀时按番剧播出页处理。
    static func openVideo(bvid: String, timestamp: Int? = nil) {
        if bvid.hasPrefix("ep:"), let episode = Int(bvid.dropFirst(3)) {
            openURL(BilibiliConstants.webBaseURL + "/bangumi/play/ep\(episode)")
            return
        }
        let seconds = (timestamp ?? 0) > 0 ? Double(timestamp ?? 0) : nil
        NSWorkspace.shared.open(VideoShareHelper.videoURL(bvid: bvid, timestamp: seconds))
    }

    /// 打开 UP 主个人空间（Mac 尚未迁移 `MemberSpaceView`）。
    static func openMemberSpace(mid: Int) {
        guard mid > 0 else { return }
        openURL("https://space.bilibili.com/\(mid)")
    }

    /// 用默认应用打开本地下载文件。
    static func openLocalFile(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private static func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        NSWorkspace.shared.open(url)
    }
}
#endif
