//
//  SelectableTextComponents.swift
//  iPili
//
//  支持 iOS 原生自由拖拽划词复制与链接识别拦截的组件：
//  1. `AutoSizingSelectableText`: 用于视频简介页标题/详情，自适应高度且不阻断外层 ScrollView 滚动；
//  2. `SelectableTextCopySheet`: 评论/嵌套评论长按「选择拷贝…」弹出的可展开 Medium Detent，
//     支持自由拖拽复制、自动识别链接，点击链接弹出 Pop（拷贝链接 / 在浏览器打开 Safari Sheet）。
//

import SwiftUI

#if os(iOS)
import UIKit

/// 评论/嵌套评论「选择拷贝…」请求载荷。
struct SelectableCopyPayload: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let text: String
}

/// 评论「选择拷贝…」可展开 Medium Detent 弹窗。
struct SelectableTextCopySheet: View {
    @Environment(\.dismiss) private var dismiss

    let payload: SelectableCopyPayload

    @State private var detent: PresentationDetent = .medium
    @State private var poppedLink: PoppedLinkAnchor? = nil
    @State private var safariURL: URL? = nil
    @State private var localToast: String? = nil

    private struct PoppedLinkAnchor: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let rect: CGRect
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .topLeading) {
                SelectableCopyUITextView(
                    text: payload.text,
                    onTapLink: { url, rect in
                        poppedLink = PoppedLinkAnchor(url: url, rect: rect)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    if let anchor = poppedLink {
                        Color.clear
                            .frame(width: max(1, anchor.rect.width), height: max(1, anchor.rect.height))
                            .offset(x: anchor.rect.minX, y: anchor.rect.minY)
                            .popover(
                                isPresented: Binding(
                                    get: { poppedLink != nil },
                                    set: { if !$0 { poppedLink = nil } }
                                ),
                                attachmentAnchor: .rect(.bounds),
                                arrowEdge: .top
                            ) {
                                linkActionPopover(url: anchor.url)
                                    .presentationCompactAdaptation(.popover)
                            }
                    }
                }

                if let localToast {
                    HStack {
                        Spacer()
                        Text(localToast)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial, in: .capsule)
                        Spacer()
                    }
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
                }
            }
            .background(Color.platformContentBackground)
            .navigationTitle(payload.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("拷贝全部") {
                        VideoShareHelper.copyToPasteboard(payload.text)
                        showToast("已拷贝全部")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
    }

    private func linkActionPopover(url: URL) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(url.absoluteString)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)

            Divider()

            Button {
                poppedLink = nil
                VideoShareHelper.copyToPasteboard(url.absoluteString)
                showToast("已拷贝链接")
            } label: {
                Label("拷贝链接", systemImage: "doc.on.doc")
                    .font(.body)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Divider()

            Button {
                poppedLink = nil
                safariURL = url
            } label: {
                Label("在浏览器打开", systemImage: "safari")
                    .font(.body)
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .frame(width: 240)
    }

    private func showToast(_ msg: String) {
        withAnimation(.snappy) { localToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.snappy) {
                if localToast == msg { localToast = nil }
            }
        }
    }
}

private struct SelectableCopyUITextView: UIViewRepresentable {
    let text: String
    let onTapLink: (URL, CGRect) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapLink: onTapLink)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = true
        tv.backgroundColor = .clear
        tv.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        tv.textContainer.lineFragmentPadding = 0
        tv.alwaysBounceVertical = true
        tv.adjustsFontForContentSizeCategory = true
        tv.linkTextAttributes = [
            .foregroundColor: UIColor.tintColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        tv.delegate = context.coordinator
        tv.attributedText = Self.buildAttributedText(text)
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.onTapLink = onTapLink
        if uiView.text != text {
            uiView.attributedText = Self.buildAttributedText(text)
        }
    }

    private static func buildAttributedText(_ raw: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        let baseFont = UIFont.preferredFont(forTextStyle: .body)
        let attr = NSMutableAttributedString(
            string: raw,
            attributes: [
                .font: baseFont,
                .foregroundColor: UIColor.label,
                .paragraphStyle: paragraph,
            ]
        )
        for item in BiliCommentLinkAnalyzer.detectAllLinks(in: raw) {
            attr.addAttribute(.link, value: item.url, range: item.range)
        }
        return attr
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var onTapLink: (URL, CGRect) -> Void

        init(onTapLink: @escaping (URL, CGRect) -> Void) {
            self.onTapLink = onTapLink
        }

        func textView(
            _ textView: UITextView,
            primaryActionFor textItem: UITextItem,
            defaultAction: UIAction
        ) -> UIAction? {
            if case .link(let url) = textItem.content {
                let rect = Self.boundingRect(for: textItem.range, in: textView)
                return UIAction { [weak self] _ in
                    self?.onTapLink(url, rect)
                }
            }
            return defaultAction
        }

        func textView(
            _ textView: UITextView,
            menuConfigurationFor textItem: UITextItem,
            defaultMenu: UIMenu
        ) -> UITextItem.MenuConfiguration? {
            if case .link(let url) = textItem.content {
                let rect = Self.boundingRect(for: textItem.range, in: textView)
                let copyAction = UIAction(title: "拷贝链接", image: UIImage(systemName: "doc.on.doc")) { _ in
                    UIPasteboard.general.string = url.absoluteString
                }
                let openAction = UIAction(title: "在浏览器打开", image: UIImage(systemName: "safari")) { [weak self] _ in
                    self?.onTapLink(url, rect)
                }
                let menu = UIMenu(title: url.absoluteString, children: [copyAction, openAction])
                return UITextItem.MenuConfiguration(menu: menu)
            }
            return UITextItem.MenuConfiguration(menu: defaultMenu)
        }

        private static func boundingRect(for range: NSRange, in textView: UITextView) -> CGRect {
            guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
                  let end = textView.position(from: start, offset: range.length),
                  let textRange = textView.textRange(from: start, to: end) else {
                return CGRect(x: textView.bounds.midX, y: 40, width: 2, height: 20)
            }
            var rect = textView.firstRect(for: textRange)
            rect.origin.x -= textView.contentOffset.x
            rect.origin.y -= textView.contentOffset.y
            // 约束在可视范围内，确保 popover 箭头位置准确
            let clampedX = min(max(rect.minX, 16), max(16, textView.bounds.width - 16))
            let clampedY = min(max(rect.minY, 16), max(16, textView.bounds.height - 40))
            return CGRect(x: clampedX, y: clampedY, width: max(12, rect.width), height: max(18, rect.height))
        }
    }
}

/// 自适应高度的只读自由选择文本组件（用于视频简介页标题、详情信息、BV/AV 号等，支持直接自由拖拽拷贝）。
struct AutoSizingSelectableText: UIViewRepresentable {
    let text: String
    var font: UIFont = .preferredFont(forTextStyle: .subheadline)
    var textColor: UIColor = UIColor.white.withAlphaComponent(0.85)
    var lineSpacing: CGFloat = 4
    var detectLinks: Bool = true
    var onTapURL: ((URL) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapURL: onTapURL)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = false
        tv.backgroundColor = .clear
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.adjustsFontForContentSizeCategory = true
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.required, for: .vertical)
        tv.linkTextAttributes = [
            .foregroundColor: UIColor.systemBlue,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        tv.delegate = context.coordinator
        tv.attributedText = buildAttributed()
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.onTapURL = onTapURL
        let built = buildAttributed()
        if uiView.attributedText != built {
            uiView.attributedText = built
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let targetWidth = proposal.width ?? uiView.bounds.width
        guard targetWidth > 0 else { return nil }
        let fitting = uiView.sizeThatFits(CGSize(width: targetWidth, height: .greatestFiniteMagnitude))
        return CGSize(width: targetWidth, height: ceil(fitting.height))
    }

    private func buildAttributed() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let attr = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: textColor,
                .paragraphStyle: paragraph,
            ]
        )
        if detectLinks {
            for item in BiliCommentLinkAnalyzer.detectAllLinks(in: text) {
                attr.addAttribute(.link, value: item.url, range: item.range)
            }
        }
        return attr
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var onTapURL: ((URL) -> Void)?

        init(onTapURL: ((URL) -> Void)?) {
            self.onTapURL = onTapURL
        }

        func textView(
            _ textView: UITextView,
            primaryActionFor textItem: UITextItem,
            defaultAction: UIAction
        ) -> UIAction? {
            if case .link(let url) = textItem.content, let onTapURL {
                return UIAction { _ in onTapURL(url) }
            }
            return defaultAction
        }
    }
}
#endif
