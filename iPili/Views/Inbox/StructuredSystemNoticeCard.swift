//
//  StructuredSystemNoticeCard.swift
//  iPili
//
//  结构化系统通知卡片（用于「举报进展反馈」「服务通知」「登录操作通知」及全部官方通知）：
//  - 淡灰色自适应背景（Color(.systemGray6)），无外边框分割线；
//  - 严格遵循 iOS 最小字体规范（Dynamic Type ≥ 11pt：标题 .headline 17pt、正文 .subheadline 15pt、
//    结构化字段 .footnote 13pt、操作入口 .subheadline 15pt、时间戳 .caption 12pt）；
//  - 参照 PiliPlus sys_msg/view.dart 与 chat_item.dart，解析 `#{文字}{链接}`、`【BV号】` 与网页链接及键值对行。
//

import SwiftUI

nonisolated enum SystemNoticeCategory: Equatable, Sendable {
    case reportFeedback   // 举报进展反馈
    case loginNotice      // 登录操作通知
    case serviceNotice    // 服务通知 / 其它系统通知

    static func classify(title: String) -> SystemNoticeCategory {
        if title.contains("举报") || title.contains("反馈") || title.contains("申诉") {
            return .reportFeedback
        }
        if title.contains("登录") || title.contains("安全") || title.contains("账号保护") {
            return .loginNotice
        }
        return .serviceNotice
    }

    var systemImage: String {
        switch self {
        case .reportFeedback: "checkmark.shield.fill"
        case .loginNotice: "lock.shield.fill"
        case .serviceNotice: "bell.badge.fill"
        }
    }

    var badgeTint: Color {
        switch self {
        case .reportFeedback: .green
        case .loginNotice: .orange
        case .serviceNotice: .blue
        }
    }

    var categoryTag: String {
        switch self {
        case .reportFeedback: "举报进展"
        case .loginNotice: "账号安全"
        case .serviceNotice: "服务通知"
        }
    }
}

/// 纯函数：将系统通知文本解析为「正文段落 + 结构化键值字段 + 链接片段」（便于单元测试）。
nonisolated enum SystemNoticeParser {
    struct InlineLink: Equatable, Hashable, Sendable {
        let label: String
        let rawTarget: String
    }

    struct ParsedNotice: Equatable, Sendable {
        let bodyText: String?
        let extractedFields: [InboxNotifyModule]
        let inlineLinks: [InlineLink]
    }

    /// 解析 B 站系统通知内容（支持 `#{文本}{链接}`、以及 `字段名：内容` 格式的多行结构化文本）。
    static func parse(rawText: String?, existingModules: [InboxNotifyModule] = []) -> ParsedNotice {
        guard let rawText, !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ParsedNotice(bodyText: nil, extractedFields: existingModules, inlineLinks: [])
        }

        // 1. 提取 #{显示文案}{链接} 标记并替换为可读文案
        var cleaned = rawText
        var extractedLinks: [InlineLink] = []
        if let hashRegex = try? NSRegularExpression(pattern: #"#\{([^}]*)\}\{([^}]*)\}"#) {
            let ns = cleaned as NSString
            let matches = hashRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let label = ns.substring(with: match.range(at: 1))
                let target = ns.substring(with: match.range(at: 2)).replacingOccurrences(of: "\"", with: "")
                if !label.isEmpty && !target.isEmpty {
                    extractedLinks.insert(InlineLink(label: label, rawTarget: target), at: 0)
                }
                if let swiftRange = Range(match.range, in: cleaned) {
                    cleaned.replaceSubrange(swiftRange, with: label)
                }
            }
        }

        // 2. 若接口已给出 modules，保留原文作为正文
        if !existingModules.isEmpty {
            let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
            return ParsedNotice(
                bodyText: trimmed.isEmpty ? nil : trimmed,
                extractedFields: existingModules,
                inlineLinks: extractedLinks
            )
        }

        // 3. 自动拆分 `字段名：内容` 结构化行（如「登录时间：...」「登录地点：...」「举报内容：...」「处理结果：...」）
        let lines = cleaned
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var bodyLines: [String] = []
        var fields: [InboxNotifyModule] = []

        for line in lines {
            if let field = parseKeyValueLine(line) {
                fields.append(field)
            } else {
                bodyLines.append(line)
            }
        }

        let joinedBody = bodyLines.joined(separator: "\n")
        return ParsedNotice(
            bodyText: joinedBody.isEmpty ? nil : joinedBody,
            extractedFields: fields,
            inlineLinks: extractedLinks
        )
    }

    private static func parseKeyValueLine(_ line: String) -> InboxNotifyModule? {
        // 避免误把 https:// 拆成键值
        if line.lowercased().hasPrefix("http://") || line.lowercased().hasPrefix("https://") {
            return nil
        }
        let separators: [Character] = ["：", ":"]
        for sep in separators {
            guard let idx = line.firstIndex(of: sep) else { continue }
            let key = String(line[..<idx]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            // 仅将 2~8 个字符的短字段头视为结构化标签，避免把普通长句里的冒号拆散
            if key.count >= 2 && key.count <= 8 && !value.isEmpty && !key.contains(" ") {
                return InboxNotifyModule(title: key, detail: value)
            }
        }
        return nil
    }

    /// 构建支持 `【BV...】` 与外部 URL 可点击高亮的 `AttributedString`。
    static func attributedText(for text: String) -> AttributedString {
        var attributed = AttributedString(text)
        let links = BiliCommentLinkAnalyzer.detectAllLinks(in: text)
        for item in links {
            if let swiftRange = Range(item.range, in: text),
               let attrRange = Range(swiftRange, in: attributed) {
                attributed[attrRange].link = item.url
                attributed[attrRange].foregroundColor = .accentColor
            }
        }
        if let bvRegex = try? NSRegularExpression(pattern: #"BV1[0-9A-Za-z]{9}"#, options: [.caseInsensitive]) {
            let ns = text as NSString
            for match in bvRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                if let swiftRange = Range(match.range, in: text),
                   let attrRange = Range(swiftRange, in: attributed),
                   attributed[attrRange].link == nil {
                    let bv = "BV" + ns.substring(with: match.range).dropFirst(2)
                    if let url = URL(string: "https://www.bilibili.com/video/\(bv)/") {
                        attributed[attrRange].link = url
                        attributed[attrRange].foregroundColor = .accentColor
                    }
                }
            }
        }
        return attributed
    }
}

/// 淡灰无外边框、符合 iOS 最小字体规范的结构化系统通知卡片。
struct StructuredSystemNoticeCard: View {
    let title: String
    let bodyText: String?
    let modules: [InboxNotifyModule]
    let jumps: [InboxNotifyJump]
    var date: Date? = nil
    let onOpenTarget: (String?, URL?) -> Void

    var body: some View {
        let category = SystemNoticeCategory.classify(title: title)
        let parsed = SystemNoticeParser.parse(rawText: bodyText, existingModules: modules)

        let combinedJumps: [InboxNotifyJump] = {
            var list = jumps
            var seen = Set(jumps.map(\.rawURI))
            for link in parsed.inlineLinks where seen.insert(link.rawTarget).inserted {
                let url = BilibiliConstants.normalizedHTTPSURL(from: link.rawTarget) ?? URL(string: link.rawTarget)
                list.append(InboxNotifyJump(text: link.label, url: url, rawURI: link.rawTarget))
            }
            return list
        }()

        VStack(alignment: .leading, spacing: 12) {
            // 顶部：语义图标 + 标题 + 时间（均为系统语义字体，不低于 12pt）
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: category.systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(category.badgeTint)
                    .frame(width: 30, height: 30)
                    .background(category.badgeTint.opacity(0.14), in: .circle)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title.isEmpty ? category.categoryTag : title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let date {
                        Text(date, format: .dateTime.year().month().day().hour().minute())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
            }

            // 正文区（.subheadline = 15pt，支持链接识别与复制）
            if let text = parsed.bodyText, !text.isEmpty {
                Text(SystemNoticeParser.attributedText(for: text))
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.92))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .environment(\.openURL, OpenURLAction { url in
                        let bvid = BilibiliIDCodec.extractBVID(from: url.absoluteString)
                        onOpenTarget(bvid, url)
                        return .handled
                    })
            }

            // 结构化键值详情块（.footnote = 13pt，清晰易读且严格高于 iOS 11pt 最小规范）
            if !parsed.extractedFields.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(parsed.extractedFields, id: \.self) { mod in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(mod.title)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.secondary)
                                .frame(minWidth: 72, alignment: .leading)

                            Text(SystemNoticeParser.attributedText(for: mod.detail))
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .environment(\.openURL, OpenURLAction { url in
                                    let bvid = BilibiliIDCodec.extractBVID(from: url.absoluteString)
                                    onOpenTarget(bvid, url)
                                    return .handled
                                })
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemFill).opacity(0.55), in: .rect(cornerRadius: 12, style: .continuous))
            }

            // 底部跳转操作区（无重边框，轻分隔 + 标准 15pt 交互行）
            if !combinedJumps.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(combinedJumps.enumerated()), id: \.offset) { idx, jump in
                        if idx > 0 {
                            Divider()
                                .opacity(0.4)
                        }
                        Button {
                            let bvid = BilibiliIDCodec.extractBVID(from: jump.rawURI)
                                ?? InboxMessage.extractBVID(from: jump.rawURI)
                            onOpenTarget(bvid, jump.url)
                        } label: {
                            HStack {
                                Text(jump.text)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Color.accentColor)
                            .padding(.vertical, 10)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .frame(maxWidth: 440, alignment: .leading)
        .background(Color.platformNoticeBackground, in: .rect(cornerRadius: 16, style: .continuous))
    }
}
