//
//  BilibiliIDCodec.swift
//  iPili
//
//  BV / AV 互转算法与评论区链接分类器（参照 PiliPlus lib/utils/id_utils.dart 与 reply_item_grpc.dart）：
//  - 纯 Swift `bv2av` / `av2bv`，支持消息视频长按稍后再看/收藏时零延迟补齐 aid；
//  - 将评论与简介中的链接区分为「BV / B 站站内视频卡片」与「普通可点击外链（Safari Sheet）」。
//

import Foundation

nonisolated enum BilibiliIDCodec {
    private static let xorCode: Int64 = 23_442_827_791_579
    private static let maskCode: Int64 = 2_251_799_813_685_247
    private static let maxAID: Int64 = 1 << 51
    private static let base: Int64 = 58
    private static let alphabet = Array("FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf".utf8)
    private static let invTable: [UInt8: Int64] = {
        var map: [UInt8: Int64] = [:]
        for (idx, byte) in alphabet.enumerated() {
            map[byte] = Int64(idx)
        }
        return map
    }()

    /// BV 号转 AV 号（aid）。无效格式返回 nil。
    static func bv2av(_ bvid: String) -> Int? {
        let trimmed = bvid.trimmingCharacters(in: .whitespacesAndNewlines)
        let bytes = Array(trimmed.utf8)
        guard bytes.count == 12,
              (bytes[0] == UInt8(ascii: "B") || bytes[0] == UInt8(ascii: "b")),
              (bytes[1] == UInt8(ascii: "V") || bytes[1] == UInt8(ascii: "v")),
              bytes[2] == UInt8(ascii: "1") else {
            return nil
        }
        var payload = Array(bytes[3...])
        payload.swapAt(0, 6)
        payload.swapAt(1, 4)

        var acc: Int64 = 0
        for byte in payload {
            guard let digit = invTable[byte] else { return nil }
            acc = acc * base + digit
        }
        let aid = (acc & maskCode) ^ xorCode
        return aid > 0 ? Int(aid) : nil
    }

    /// AV 号转 BV 号。
    static func av2bv(_ aid: Int) -> String? {
        guard aid > 0 else { return nil }
        var bytes: [UInt8] = Array("BV1000000000".utf8)
        var index = bytes.count - 1
        var tmp = (maxAID | Int64(aid)) ^ xorCode
        while tmp > 0 && index >= 3 {
            let rem = Int(tmp % base)
            bytes[index] = alphabet[rem]
            index -= 1
            tmp /= base
        }
        bytes.swapAt(3, 9)
        bytes.swapAt(4, 7)
        return String(decoding: bytes, as: UTF8.self)
    }

    /// 从任意字符串（BV 号、av 号、bilibili.com 链接等）中提取标准 BV 号。
    static func extractBVID(from text: String) -> String? {
        if let range = text.range(of: #"BV1[0-9A-Za-z]{9}"#, options: [.regularExpression, .caseInsensitive]) {
            let raw = String(text[range])
            let normalized = "BV" + raw.dropFirst(2)
            if bv2av(normalized) != nil {
                return normalized
            }
        }
        if let avRange = text.range(of: #"(?:^|[^A-Za-z0-9])av(\d{1,12})(?:$|[^0-9])"#, options: [.regularExpression, .caseInsensitive]) {
            let matched = String(text[avRange])
            let digits = matched.filter(\.isNumber)
            if let aid = Int(digits), let bv = av2bv(aid) {
                return bv
            }
        }
        return nil
    }

    /// 判断 URL 是否为 B 站站内链接。
    static func isBilibiliURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "b23.tv"
            || host == "bilibili.com"
            || host.hasSuffix(".bilibili.com")
            || host == "bilibili.tv"
            || host.hasSuffix(".bilibili.tv")
    }
}

/// 评论区自动识别出的视频卡片引用。
nonisolated struct CommentVideoCardRef: Identifiable, Hashable, Sendable {
    let bvid: String
    let title: String?
    var id: String { bvid }
}

nonisolated enum BiliCommentLinkAnalyzer {
    /// 从评论正文与服务端 `jump_url` 中提取需要渲染为视频卡片的 BV 引用（去重保序）。
    static func extractVideoCards(
        in text: String,
        jumpURLs: [String: ReplyJumpLink] = [:]
    ) -> [CommentVideoCardRef] {
        var result: [CommentVideoCardRef] = []
        var seen = Set<String>()

        func appendIfValid(bvid: String, title: String?) {
            guard seen.insert(bvid).inserted else { return }
            let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(CommentVideoCardRef(
                bvid: bvid,
                title: (cleanTitle?.isEmpty == false && cleanTitle != bvid) ? cleanTitle : nil
            ))
        }

        // 1. 先检查服务端 jump_url 中的视频链接（自带精确标题）
        for (key, item) in jumpURLs {
            if item.isWordSearch { continue }
            if let bv = BilibiliIDCodec.extractBVID(from: key)
                ?? item.url.flatMap({ BilibiliIDCodec.extractBVID(from: $0.absoluteString) }) {
                appendIfValid(bvid: bv, title: item.title)
            }
        }

        // 2. 再扫描正文中的 BV 号与 B 站视频链接
        guard let regex = try? NSRegularExpression(
            pattern: #"https?://[^\s\u3000<>"'\]）)】]+|BV1[0-9A-Za-z]{9}"#,
            options: [.caseInsensitive]
        ) else {
            return result
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        for match in matches {
            let token = nsText.substring(with: match.range)
            if token.lowercased().hasPrefix("http") {
                if let url = URL(string: token),
                   BilibiliIDCodec.isBilibiliURL(url),
                   let bv = BilibiliIDCodec.extractBVID(from: token) {
                    appendIfValid(bvid: bv, title: jumpURLs[token]?.title)
                }
            } else if let bv = BilibiliIDCodec.extractBVID(from: token) {
                appendIfValid(bvid: bv, title: jumpURLs[token]?.title)
            }
        }
        return result
    }

    /// 识别正文中的所有外部可点击链接（排除已自动转为视频卡片的 BV/B 站视频链接）。
    static func detectExternalLinks(in text: String) -> [(range: Range<String.Index>, url: URL)] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var results: [(Range<String.Index>, URL)] = []
        for match in detector.matches(in: text, options: [], range: nsRange) {
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let range = Range(match.range, in: text) else {
                continue
            }
            // 如果是 B 站站内视频链接（会被自动渲染为视频卡片），不再重复当成普通外链渲染
            if BilibiliIDCodec.isBilibiliURL(url),
               BilibiliIDCodec.extractBVID(from: url.absoluteString) != nil {
                continue
            }
            results.append((range, url))
        }
        return results
    }

    /// 识别正文中的全部网址（用于「选择拷贝…」弹窗，允许所有链接点击弹出「拷贝链接 / 在浏览器打开」）。
    static func detectAllLinks(in text: String) -> [(range: NSRange, url: URL)] {
        guard !text.isEmpty,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return []
        }
        let nsRange = NSRange(location: 0, length: (text as NSString).length)
        return detector.matches(in: text, options: [], range: nsRange).compactMap { match in
            guard let url = match.url,
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return nil
            }
            return (match.range, url)
        }
    }
}
