//
//  ReplyComposerComponents.swift
//  iPili
//
//  评论区无背景 Liquid Glass 底部输入栏与 `+` 扩展功能面板（参考图 3～5 及 PiliPlus reply_new）：
//  - 左侧独立液态玻璃 `+` 按钮，右侧液态玻璃胶囊输入框 + 内部蓝色圆形发布按钮
//  - 输入态点击 `+` 不收回键盘，展开原生菜单（表情、@、插入内容、转发到动态；根回复额外含 photo 子菜单）
//  - 展开表情/@/插入内容/相册/提取文本时，在输入框组件组下方顶出内嵌 Detent 抽屉（无框私密访问相册与 Vision OCR）。
//

import SwiftUI
import UniformTypeIdentifiers
import Vision

#if os(iOS)
import PhotosUI
import UIKit
#endif

struct DraftReplyAttachment: Identifiable {
    let id = UUID()
    let data: Data
    let filename: String
    let mimeType: String
    let width: Int
    let height: Int
    #if os(iOS)
    let thumbnail: UIImage?
    #endif
}

enum ReplyAccessoryTray: Equatable {
    case none
    case emotes
    case mentions
    case insertContent
    case photoDrawer
    case extractText
}

// MARK: - 无背景 Liquid Glass 评论输入栏（含下方内嵌扩展抽屉）

struct ReplyInputAccessoryBar: View {
    @Environment(\.videoRepository) private var repository

    let services: AppServices?
    let placeholder: String
    let isRootReply: Bool
    let currentVideoContext: (bvid: String, title: String, timestamp: Double)?
    let replyTargetLabel: String?
    let onClearReplyTarget: (() -> Void)?
    @Binding var draftText: String
    @Binding var activeTray: ReplyAccessoryTray
    @Binding var syncToDynamic: Bool
    @Binding var attachments: [DraftReplyAttachment]
    @Binding var atNameToMid: [String: Int]
    let isSubmitting: Bool
    let onFocusChanged: ((Bool) -> Void)?
    let onSubmit: () -> Void

    @FocusState private var isFieldFocused: Bool
    @State private var selectedEmotePackageID: Int?
    @State private var mentionSearch = ""
    @State private var mentionContacts: [ContactUser] = []
    @State private var isLoadingMentions = false
    @State private var insertSearch = ""
    @State private var insertResults: [Video] = []
    @State private var isSearchingVideos = false
    @State private var showCameraPicker = false
    @State private var showFileImporter = false
    @State private var isRunningOCR = false
    @State private var ocrStatusMessage: String?

    private var canSend: Bool {
        !isSubmitting && (!draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    var body: some View {
        VStack(spacing: 8) {
            // 回复目标提示 / 转发到动态标记 / 已选图片缩略条
            if replyTargetLabel != nil || syncToDynamic || !attachments.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if replyTargetLabel != nil || syncToDynamic {
                        HStack(spacing: 8) {
                            if let replyTargetLabel {
                                HStack(spacing: 4) {
                                    Text(replyTargetLabel)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.white.opacity(0.9))
                                        .lineLimit(1)
                                    if let onClearReplyTarget {
                                        Button(action: onClearReplyTarget) {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.caption)
                                                .foregroundStyle(.white.opacity(0.65))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .glassEffect(.regular, in: .capsule)
                            }

                            if syncToDynamic {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.2.squarepath")
                                    Text("同时转发到动态")
                                }
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .glassEffect(.regular.tint(.accentColor.opacity(0.5)), in: .capsule)
                                .onTapGesture { syncToDynamic = false }
                            }

                            Spacer(minLength: 0)
                        }
                    }

                    if !attachments.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(attachments) { item in
                                    ZStack(alignment: .topTrailing) {
                                        #if os(iOS)
                                        if let img = item.thumbnail {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 60, height: 60)
                                                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                                        } else {
                                            RoundedRectangle(cornerRadius: 10)
                                                .fill(Color.white.opacity(0.12))
                                                .frame(width: 60, height: 60)
                                                .overlay { Image(systemName: "photo").foregroundStyle(.white.opacity(0.7)) }
                                        }
                                        #else
                                        RoundedRectangle(cornerRadius: 10)
                                            .fill(Color.white.opacity(0.12))
                                            .frame(width: 60, height: 60)
                                        #endif

                                        Button {
                                            attachments.removeAll { $0.id == item.id }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 16))
                                                .foregroundStyle(.white, .black.opacity(0.7))
                                        }
                                        .buttonStyle(.plain)
                                        .offset(x: 4, y: -4)
                                    }
                                    .padding(.top, 4)
                                    .padding(.trailing, 4)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            // 核心无背景 Liquid Glass 输入栏（参考图 3：左侧 + 圆形玻璃按钮，右侧玻璃胶囊含输入框与蓝色发布按钮）
            GlassEffectContainer(spacing: 10) {
                HStack(alignment: .bottom, spacing: 10) {
                    plusMenuButton

                    HStack(alignment: .bottom, spacing: 8) {
                        TextField(placeholder, text: $draftText, axis: .vertical)
                            .textFieldStyle(.plain)
                            .font(.body)
                            .foregroundStyle(.white)
                            .lineLimit(1...4)
                            .focused($isFieldFocused)
                            .padding(.leading, 14)
                            .padding(.vertical, 9)
                            .submitLabel(.send)
                            .onSubmit {
                                if canSend { onSubmit() }
                            }

                        Button {
                            onSubmit()
                        } label: {
                            Group {
                                if isSubmitting {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(width: 30, height: 30)
                            .background(
                                canSend ? Color.blue : Color.blue.opacity(0.32),
                                in: .circle
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .padding(.trailing, 5)
                        .padding(.bottom, 5)
                        .accessibilityLabel("发布评论")
                    }
                    .frame(minHeight: 40)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, activeTray == .none ? 8 : 2)

            // 在输入框下方顶出展开的小型 / Medium 内嵌抽屉（表情 / @ / 插入内容 / 无框相册 / 提取文本）
            if activeTray != .none {
                trayContentView
                    .frame(height: 290)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: activeTray)
        .onChange(of: isFieldFocused) { _, focused in
            if focused && activeTray != .none {
                activeTray = .none
            }
            onFocusChanged?(focused)
        }
        #if os(iOS)
        .sheet(isPresented: $showCameraPicker) {
            CameraImagePickerView { image in
                appendPhoto(image: image, filename: "camera_\(Int(Date().timeIntervalSince1970)).jpg")
            }
            .ignoresSafeArea()
        }
        #endif
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.image, .plainText],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                handleImportedFile(url)
            }
        }
    }

    // MARK: - 左侧 `+` 液态玻璃菜单按钮（保持键盘不收起）

    private var plusMenuButton: some View {
        Menu {
            Button {
                toggleTray(.emotes)
                Task { await EmoteStore.shared.loadIfNeeded(using: services) }
            } label: {
                Label("表情", systemImage: "face.smiling")
            }

            Button {
                toggleTray(.mentions)
                Task { await loadMentionsIfNeeded() }
            } label: {
                Label("@", systemImage: "at")
            }

            Button {
                toggleTray(.insertContent)
            } label: {
                Label("插入内容", systemImage: "link.badge.plus")
            }

            Button {
                syncToDynamic.toggle()
            } label: {
                Label(syncToDynamic ? "已选：转发到动态" : "转发到动态",
                      systemImage: syncToDynamic ? "checkmark.circle.fill" : "arrow.2.squarepath")
            }

            if isRootReply {
                Divider()
                Menu {
                    Button {
                        toggleTray(.photoDrawer)
                    } label: {
                        Label("选择图片", systemImage: "photo.on.rectangle")
                    }

                    #if os(iOS)
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            isFieldFocused = false
                            activeTray = .none
                            showCameraPicker = true
                        } label: {
                            Label("拍照", systemImage: "camera")
                        }
                    }
                    #endif

                    Button {
                        isFieldFocused = false
                        activeTray = .none
                        showFileImporter = true
                    } label: {
                        Label("选择文件", systemImage: "folder")
                    }

                    Button {
                        ocrStatusMessage = nil
                        toggleTray(.extractText)
                    } label: {
                        Label("提取文本", systemImage: "text.viewfinder")
                    }
                } label: {
                    Label("照片与文件", systemImage: "photo")
                }
            }
        } label: {
            Image(systemName: activeTray == .none ? "plus" : "keyboard")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
        }
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel("更多评论功能")
    }

    private func toggleTray(_ target: ReplyAccessoryTray) {
        if activeTray == target {
            activeTray = .none
            isFieldFocused = true
        } else {
            isFieldFocused = false
            KeyboardHelper.dismiss()
            activeTray = target
        }
    }

    // MARK: - 下方顶出的功能抽屉

    @ViewBuilder
    private var trayContentView: some View {
        switch activeTray {
        case .emotes:
            emoteTrayView
        case .mentions:
            mentionTrayView
        case .insertContent:
            insertContentTrayView
        case .photoDrawer:
            photoDrawerTrayView(forOCR: false)
        case .extractText:
            photoDrawerTrayView(forOCR: true)
        case .none:
            EmptyView()
        }
    }

    private var emoteTrayView: some View {
        let store = EmoteStore.shared
        let activePackage = store.packages.first(where: { $0.id == selectedEmotePackageID }) ?? store.packages.first

        return VStack(spacing: 8) {
            HStack {
                Text("BiliBili 表情")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer()
                Button("收起") { activeTray = .none }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if store.isLoading && store.packages.isEmpty {
                Spacer()
                ProgressView("加载表情包...")
                    .tint(.white)
                Spacer()
            } else if let activePackage {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                        ForEach(activePackage.emotes) { emote in
                            Button {
                                draftText += emote.text
                            } label: {
                                BilibiliImage(source: emote.url.absoluteString) {
                                    Text(emote.text)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.7))
                                        .lineLimit(1)
                                }
                                .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                }

                // 底部表情分组切换条
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.packages) { pkg in
                            let selected = pkg.id == activePackage.id
                            Button {
                                selectedEmotePackageID = pkg.id
                            } label: {
                                HStack(spacing: 4) {
                                    if let icon = pkg.iconURL {
                                        BilibiliImage(source: icon.absoluteString) {
                                            Image(systemName: "face.smiling")
                                        }
                                        .frame(width: 20, height: 20)
                                    }
                                    Text(pkg.title)
                                        .font(.caption2.weight(selected ? .semibold : .regular))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(selected ? .black : .white.opacity(0.8))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? Color.white : Color.white.opacity(0.1),
                                    in: .capsule
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
                }
            } else {
                Spacer()
                Button("重新加载表情包") {
                    Task { await store.reload(using: services) }
                }
                .buttonStyle(.bordered)
                Spacer()
            }
        }
        .background(Color(.secondarySystemBackground).opacity(0.96), in: .rect(cornerRadius: 22, style: .continuous))
    }

    private var mentionTrayView: some View {
        let filtered = mentionContacts.filter {
            mentionSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || $0.name.localizedCaseInsensitiveContains(mentionSearch)
        }
        return VStack(spacing: 8) {
            HStack {
                TextField("搜索已关注的 UP 主", text: $mentionSearch)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.1), in: .capsule)

                Button("收起") { activeTray = .none }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if isLoadingMentions && mentionContacts.isEmpty {
                Spacer()
                ProgressView("加载关注列表...")
                    .tint(.white)
                Spacer()
            } else if filtered.isEmpty {
                Spacer()
                Text(services?.account.state.isAuthenticated == true ? "未找到匹配的关注用户" : "登录后可快速 @ 已关注用户")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(filtered) { user in
                            Button {
                                draftText += "@\(user.name) "
                                atNameToMid[user.name] = user.mid
                                activeTray = .none
                                isFieldFocused = true
                            } label: {
                                HStack(spacing: 10) {
                                    AvatarView(assetName: user.avatarURL?.absoluteString, size: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(user.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.white)
                                        if !user.sign.isEmpty {
                                            Text(user.sign)
                                                .font(.caption2)
                                                .foregroundStyle(.white.opacity(0.55))
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .background(Color(.secondarySystemBackground).opacity(0.96), in: .rect(cornerRadius: 22, style: .continuous))
    }

    private var insertContentTrayView: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("搜索视频插入引用", text: $insertSearch)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.1), in: .capsule)
                    .submitLabel(.search)
                    .onSubmit { Task { await searchVideosToInsert() } }

                Button("搜索") {
                    Task { await searchVideosToInsert() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)

                Button("收起") { activeTray = .none }
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if let ctx = currentVideoContext {
                HStack(spacing: 8) {
                    Button {
                        draftText += " \(Format.duration(ctx.timestamp)) "
                        activeTray = .none
                        isFieldFocused = true
                    } label: {
                        Label("插入当前时间点 \(Format.duration(ctx.timestamp))", systemImage: "clock")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12), in: .capsule)
                    }
                    .buttonStyle(.plain)

                    Button {
                        draftText += " \(ctx.bvid) "
                        activeTray = .none
                        isFieldFocused = true
                    } label: {
                        Label("插入本视频 BV", systemImage: "link")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.12), in: .capsule)
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
            }

            if isSearchingVideos {
                Spacer()
                ProgressView("搜索视频中...")
                    .tint(.white)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(insertResults) { item in
                            Button {
                                draftText += " 《\(item.title)》 https://www.bilibili.com/video/\(item.bvid)/ "
                                activeTray = .none
                                isFieldFocused = true
                            } label: {
                                HStack(spacing: 10) {
                                    CoverView(assetName: item.pic)
                                        .frame(width: 72)
                                        .clipShape(.rect(cornerRadius: 6, style: .continuous))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(2)
                                        Text(item.owner.name)
                                            .font(.caption2)
                                            .foregroundStyle(.white.opacity(0.6))
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .background(Color(.secondarySystemBackground).opacity(0.96), in: .rect(cornerRadius: 22, style: .continuous))
    }

    // 参考图 4：Detent 内无框嵌入系统隐私 PHPicker（选择照片或选择图片执行 Vision OCR 提取文本）
    @ViewBuilder
    private func photoDrawerTrayView(forOCR: Bool) -> some View {
        #if os(iOS)
        ZStack(alignment: .top) {
            InlinePHPickerView(selectionLimit: forOCR ? 1 : max(1, 3 - attachments.count)) { images in
                if forOCR {
                    if let first = images.first {
                        Task { await runOCR(on: first) }
                    } else {
                        activeTray = .none
                    }
                } else {
                    for (idx, img) in images.enumerated() {
                        appendPhoto(image: img, filename: "photo_\(Int(Date().timeIntervalSince1970))_\(idx).jpg")
                    }
                    activeTray = .none
                }
            }
            .clipShape(.rect(cornerRadius: 22, style: .continuous))

            if forOCR && (isRunningOCR || ocrStatusMessage != nil) {
                HStack(spacing: 8) {
                    if isRunningOCR {
                        ProgressView().controlSize(.small).tint(.white)
                        Text("正在本地识别图片文字...")
                    } else if let msg = ocrStatusMessage {
                        Text(msg)
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.ultraThinMaterial, in: .capsule)
                .padding(.top, 10)
            }
        }
        #else
        ContentUnavailableView("仅在 iOS 上支持内嵌相册抽屉", systemImage: "photo")
        #endif
    }

    // MARK: - Helpers

    private func loadMentionsIfNeeded() async {
        guard mentionContacts.isEmpty, let services, services.account.state.isAuthenticated else { return }
        isLoadingMentions = true
        defer { isLoadingMentions = false }
        if let page = try? await services.inbox.followings(page: 1) {
            mentionContacts = page.items
        }
    }

    private func searchVideosToInsert() async {
        let q = insertSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        isSearchingVideos = true
        defer { isSearchingVideos = false }
        insertResults = (try? await repository.searchVideos(matching: q)) ?? []
    }

    #if os(iOS)
    private func appendPhoto(image: UIImage, filename: String) {
        guard attachments.count < 3,
              let jpeg = image.jpegData(compressionQuality: 0.82) else { return }
        attachments.append(DraftReplyAttachment(
            data: jpeg,
            filename: filename,
            mimeType: "image/jpeg",
            width: Int(image.size.width * image.scale),
            height: Int(image.size.height * image.scale),
            thumbnail: image
        ))
    }

    private func runOCR(on image: UIImage) async {
        guard let cgImage = image.cgImage else {
            ocrStatusMessage = "无法读取图片"
            return
        }
        isRunningOCR = true
        ocrStatusMessage = nil
        let recognized: String = await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return lines.joined(separator: "\n")
        }.value
        isRunningOCR = false
        if recognized.isEmpty {
            ocrStatusMessage = "未识别到文本"
        } else {
            if !draftText.isEmpty && !draftText.hasSuffix("\n") { draftText += "\n" }
            draftText += recognized
            activeTray = .none
            isFieldFocused = true
        }
    }
    #endif

    private func handleImportedFile(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        #if os(iOS)
        if let image = UIImage(data: data) {
            appendPhoto(image: image, filename: url.lastPathComponent)
            return
        }
        #endif
        if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            draftText += text.prefix(500)
        }
    }
}

// MARK: - 评论区右下角悬浮按钮拉起的根评论撰写 Detent

struct RootReplyComposerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let aid: Int
    let videoTitle: String
    let currentVideoContext: (bvid: String, title: String, timestamp: Double)?
    let services: AppServices
    let onPublished: (Reply) -> Void
    let onError: (String) -> Void

    @State private var detent: PresentationDetent = .medium
    @State private var draftText = ""
    @State private var activeTray: ReplyAccessoryTray = .none
    @State private var syncToDynamic = false
    @State private var attachments: [DraftReplyAttachment] = []
    @State private var atNameToMid: [String: Int] = [:]
    @State private var isSubmitting = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("评论视频：\(videoTitle)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(2)

                        if !draftText.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("实时预览")
                                    .font(.caption2)
                                    .foregroundStyle(.white.opacity(0.45))
                                BiliRichTextView(text: draftText, emoteSize: 20)
                                    .font(.body)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(12)
                            .background(Color.white.opacity(0.06), in: .rect(cornerRadius: 14, style: .continuous))
                        } else {
                            Text("点击下方输入框撰写评论，或点左侧 + 插入表情、@好友、视频引用、图片与文字识别。")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.45))
                                .padding(.top, 8)
                        }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)

                ReplyInputAccessoryBar(
                    services: services,
                    placeholder: "发一条友善的评论...",
                    isRootReply: true,
                    currentVideoContext: currentVideoContext,
                    replyTargetLabel: nil,
                    onClearReplyTarget: nil,
                    draftText: $draftText,
                    activeTray: $activeTray,
                    syncToDynamic: $syncToDynamic,
                    attachments: $attachments,
                    atNameToMid: $atNameToMid,
                    isSubmitting: isSubmitting,
                    onFocusChanged: { focused in
                        if focused { detent = .large }
                    },
                    onSubmit: { Task { await submit() } }
                )
            }
            .background(Color(.systemBackground))
            .navigationTitle("发表评论")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .onChange(of: activeTray) { _, tray in
            if tray != .none { detent = .large }
        }
        .task {
            await EmoteStore.shared.loadIfNeeded(using: services)
        }
    }

    private func submit() async {
        guard !isSubmitting else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            var uploaded: [UploadedReplyPicture] = []
            for item in attachments {
                let pic = try await ReplyPublisher.uploadImage(
                    using: services,
                    data: item.data,
                    filename: item.filename,
                    mimeType: item.mimeType,
                    fallbackWidth: item.width,
                    fallbackHeight: item.height
                )
                uploaded.append(pic)
            }
            let reply = try await ReplyPublisher.postReply(
                using: services,
                oid: aid,
                message: draftText,
                pictures: uploaded,
                syncToDynamic: syncToDynamic,
                atNameToMid: atNameToMid
            )
            onPublished(reply)
            dismiss()
        } catch {
            onError(AppUIState.errorMessage(for: error, fallback: "发表评论失败"))
        }
    }
}

// MARK: - iOS 无框内嵌隐私 PHPicker 与系统相机封装

#if os(iOS)
struct InlinePHPickerView: UIViewControllerRepresentable {
    let selectionLimit: Int
    let onPicked: ([UIImage]) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPicked: onPicked)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = max(1, selectionLimit)
        config.preferredAssetRepresentationMode = .compatible
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPicked: ([UIImage]) -> Void

        init(onPicked: @escaping ([UIImage]) -> Void) {
            self.onPicked = onPicked
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard !results.isEmpty else {
                onPicked([])
                return
            }
            let group = DispatchGroup()
            var loaded: [(Int, UIImage)] = []
            let lock = NSLock()

            for (index, result) in results.enumerated() where result.itemProvider.canLoadObject(ofClass: UIImage.self) {
                group.enter()
                result.itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let img = object as? UIImage {
                        lock.lock()
                        loaded.append((index, img))
                        lock.unlock()
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                let ordered = loaded.sorted { $0.0 < $1.0 }.map(\.1)
                self.onPicked(ordered)
            }
        }
    }
}

struct CameraImagePickerView: UIViewControllerRepresentable {
    let onCaptured: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraImagePickerView

        init(parent: CameraImagePickerView) {
            self.parent = parent
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onCaptured(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif
