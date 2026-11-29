//
//  BilibiliIDCodec.swift
//  iPili
//
//  BV / AV 互转算法与评论区链接分类器（参照 PiliPlus lib/utils/id_utils.dart 与 reply_item_grpc.dart）：
//  - 纯 Swift `bv2av` / `av2bv`，支持消息视频长按稍后再看/收藏时零延迟补齐 aid；
//  - 将评论与简介中的链接区分为「BV / B 站站内视频卡片」与「普通可点击外链（Safari Sheet）」。
//

import Foundation

// MARK: - HTML 字符实体解码（修复评论区、动态、嵌套评论、简介中的 `&quot;`、`&#39;`、`&amp;` 等标点符号）

nonisolated enum HTMLEntityDecoder {
    private static let namedEntities: [String: String] = [
        "quot": "\"",
        "apos": "'",
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "nbsp": " ",
        "ldquo": "“",
        "rdquo": "”",
        "lsquo": "‘",
        "rsquo": "’",
        "mdash": "—",
        "ndash": "–",
        "hellip": "…",
        "middot": "·",
        "bull": "•",
        "copy": "©",
        "reg": "®",
        "trade": "™",
        "times": "×",
        "divide": "÷",
        "laquo": "«",
        "raquo": "»",
        "yen": "¥",
        "euro": "€",
        "pound": "£",
    ]

    /// 将常见 HTML 命名实体（如 `&quot;`、`&amp;`）及十进制/十六进制数字实体（如 `&#34;`、`&#x27;`）还原为原始字符。
    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }

        var output = ""
        output.reserveCapacity(text.count)
        var cursor = text.startIndex

        while cursor < text.endIndex {
            if text[cursor] == "&",
               let semi = text[cursor...].firstIndex(of: ";"),
               text.distance(from: cursor, to: semi) <= 12 {
                let bodyStart = text.index(after: cursor)
                let body = String(text[bodyStart..<semi])
                if let decoded = decodeEntityBody(body) {
                    output.append(decoded)
                    cursor = text.index(after: semi)
                    continue
                }
            }
            output.append(text[cursor])
            cursor = text.index(after: cursor)
        }
        return output
    }

    private static func decodeEntityBody(_ body: String) -> String? {
        guard !body.isEmpty else { return nil }
        if body.hasPrefix("#") {
            let numPart = body.dropFirst()
            let codePoint: UInt32?
            if numPart.hasPrefix("x") || numPart.hasPrefix("X") {
                codePoint = UInt32(numPart.dropFirst(), radix: 16)
            } else {
                codePoint = UInt32(numPart, radix: 10)
            }
            guard let cp = codePoint, let scalar = UnicodeScalar(cp) else { return nil }
            return String(scalar)
        }
        return namedEntities[body.lowercased()]
    }
}

/// 富文本中解析出的卡片条目（支持 BV/B 站视频直链、`b23.tv` 短链与普通网页 SEO 链接卡片）。
nonisolated enum RichLinkCardItem: Identifiable, Hashable, Sendable {
    case bilibiliVideo(bvid: String, title: String?)
    case bilibiliShortLink(url: URL)
    case webLink(url: URL)

    var id: String {
        switch self {
        case .bilibiliVideo(let bvid, _): return "bv:\(bvid)"
        case .bilibiliShortLink(let url): return "b23:\(url.absoluteString)"
        case .webLink(let url): return "web:\(url.absoluteString)"
        }
    }
}

nonisolated struct RichTextExtraction: Equatable, Sendable {
    let cleanedText: String
    let cards: [RichLinkCardItem]
}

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

    private static let trailingTrimSet = CharacterSet(charactersIn: ".,;!?)]}》】」』\"'，。；！？、")

    /// 从任意正文（评论、动态、私信、简介）中解码 HTML 实体，并提取：
    /// 1) B 站视频引用（独立 BV 号、`bilibili.com/BV...`、`bilibili.com/video/...`、`b23.tv/...`）；
    /// 2) 其余普通网页链接（用于渲染 SEO 站点图标/标题/摘要卡片）。
    /// 命中为卡片的链接本体会从正文中移除（独立链接直接隐藏本体，行内链接拆分为下方独立卡片行）。
    static func extractRichContent(
        in rawText: String,
        jumpURLs: [String: ReplyJumpLink] = [:],
        stripLinksFromText: Bool = true
    ) -> RichTextExtraction {
        let decoded = HTMLEntityDecoder.decode(rawText)
        var cards: [RichLinkCardItem] = []
        var seenIDs = Set<String>()

        func appendCard(_ card: RichLinkCardItem) {
            if seenIDs.insert(card.id).inserted {
                cards.append(card)
            }
        }

        // 1. 先检查服务端 jump_url 中的视频链接（自带精确标题）
        for (key, item) in jumpURLs {
            if item.isWordSearch { continue }
            if let bv = BilibiliIDCodec.extractBVID(from: key)
                ?? item.url.flatMap({ BilibiliIDCodec.extractBVID(from: $0.absoluteString) }) {
                let cleanTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = (!cleanTitle.isEmpty && cleanTitle != bv) ? HTMLEntityDecoder.decode(cleanTitle) : nil
                appendCard(.bilibiliVideo(bvid: bv, title: title))
            }
        }

        // 2. 扫描正文中的完整链接、无协议 B 站链接（b23.tv / bilibili.com/BV / bilibili.com/video）及独立 BV 号
        let pattern = #"(?:https?://[^\s\u3000<>"'\]）)】]+)|(?<![A-Za-z0-9_/.])(?:www\.|m\.)?bilibili\.com/(?:video/|BV[0-9A-Za-z]{10})[^\s\u3000<>"'\]）)】]*|(?<![A-Za-z0-9_/.])b23\.tv/[A-Za-z0-9_\-/?=&.%]+|(?<![A-Za-z0-9_/])BV1[0-9A-Za-z]{9}(?![0-9A-Za-z])"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return RichTextExtraction(cleanedText: decoded, cards: cards)
        }

        let nsText = decoded as NSString
        let matches = regex.matches(in: decoded, range: NSRange(location: 0, length: nsText.length))
        var rangesToStrip: [NSRange] = []

        for match in matches {
            let rawToken = nsText.substring(with: match.range)
            let trimmedToken = rawToken.trimmingCharacters(in: trailingTrimSet)
            guard !trimmedToken.isEmpty else { continue }

            // 计算裁掉末尾标点后的精确移除范围（避免误删用户句末标点）
            let trimDiff = (rawToken as NSString).length - (trimmedToken as NSString).length
            let stripRange = NSRange(location: match.range.location, length: max(0, match.range.length - trimDiff))

            let lower = trimmedToken.lowercased()
            if lower.hasPrefix("bv1"), trimmedToken.count == 12, let bv = BilibiliIDCodec.extractBVID(from: trimmedToken) {
                let title = jumpURLs[trimmedToken]?.title
                appendCard(.bilibiliVideo(bvid: bv, title: title.map(HTMLEntityDecoder.decode)))
                rangesToStrip.append(stripRange)
                continue
            }

            let urlString = (lower.hasPrefix("http://") || lower.hasPrefix("https://"))
                ? trimmedToken
                : "https://\(trimmedToken)"
            guard let url = URL(string: urlString), let host = url.host?.lowercased() else {
                continue
            }

            if host == "b23.tv" || host.hasSuffix(".b23.tv") {
                appendCard(.bilibiliShortLink(url: url))
                rangesToStrip.append(stripRange)
            } else if isBilibiliVideoURL(url) {
                if let bv = BilibiliIDCodec.extractBVID(from: url.absoluteString) {
                    let title = jumpURLs[trimmedToken]?.title
                    appendCard(.bilibiliVideo(bvid: bv, title: title.map(HTMLEntityDecoder.decode)))
                } else {
                    appendCard(.webLink(url: url))
                }
                rangesToStrip.append(stripRange)
            } else if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
                appendCard(.webLink(url: url))
                rangesToStrip.append(stripRange)
            }
        }

        guard stripLinksFromText, !rangesToStrip.isEmpty else {
            return RichTextExtraction(cleanedText: decoded, cards: cards)
        }

        let mutable = NSMutableString(string: decoded)
        for range in rangesToStrip.reversed() where range.length > 0 && range.location + range.length <= mutable.length {
            mutable.replaceCharacters(in: range, with: "")
        }

        // 清理因移除链接而产生的多余连续空行与首尾空白
        let cleanedLines = (mutable as String)
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let cleaned = cleanedLines.joined(separator: "\n")
        return RichTextExtraction(cleanedText: cleaned, cards: cards)
    }

    private static func isBilibiliVideoURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(),
              host == "bilibili.com" || host.hasSuffix(".bilibili.com") else {
            return false
        }
        let path = url.path
        let lowerPath = path.lowercased()
        return lowerPath.hasPrefix("/video/") || lowerPath.hasPrefix("/bv") || lowerPath.hasPrefix("/s/video/")
    }
}
