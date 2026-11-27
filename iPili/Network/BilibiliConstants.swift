//
//  BilibiliConstants.swift
//  iPili
//
//  B 站接口域名、通用请求头与 URL 规范化工具（对齐 PiliPlus）。
//

import Foundation

nonisolated enum BilibiliConstants {
    static let apiBaseURL = URL(string: "https://api.bilibili.com")!
    static let webBaseURL = "https://www.bilibili.com"
    static let referer = "https://www.bilibili.com/"
    static let githubRepositoryURL = URL(string: "https://github.com/ai-1903/ipili")!
    static let forgotPasswordMobileURL = URL(string: "https://passport.bilibili.com/h5-app/passport/login/findPassword")!
    static let forgotPasswordDesktopURL = URL(string: "https://passport.bilibili.com/pc/passport/findPassword")!

    static let pcUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.2 Safari/605.1.15"
    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static let appKey = "dfca71928277209b"
    static let appSec = "b5475a8825547a4fc26c7d518eaaa02e"
    static let appHDUserAgent =
        "Mozilla/5.0 BiliDroid/2.0.1 (bbcallen@gmail.com) os/android model/android_hd mobi_app/android_hd build/2001100 channel/master innerVer/2001100 osVer/15 network/2"
    static let appHDStatistics =
        #"{"appId":5,"platform":3,"version":"2.0.1","abtest":""}"#

    static var apiHeaders: [String: String] {
        [
            "User-Agent": pcUserAgent,
            "Referer": referer,
            "Origin": webBaseURL,
            "env": "prod",
            "app-key": "android64",
            "x-bili-aurora-zone": "sh001",
        ]
    }

    static var mediaHeaders: [String: String] {
        [
            "User-Agent": pcUserAgent,
            "Referer": referer,
        ]
    }

    /// 将 B 站常见的 `http://` 或 `//` 协议相对链接统一规范为 `https://` URL。
    /// 若不是网络地址（例如本地 Asset 名称 `cover_01`），返回 nil。
    static func normalizedHTTPSURL(from raw: String?) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("https://") {
            return URL(string: trimmed)
        }
        if trimmed.hasPrefix("http://") {
            return URL(string: "https://" + trimmed.dropFirst("http://".count))
        }
        if trimmed.hasPrefix("//") {
            return URL(string: "https:" + trimmed)
        }
        return nil
    }
}
