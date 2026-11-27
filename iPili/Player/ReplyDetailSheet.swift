//
//  ReplyDetailSheet.swift
//  iPili
//
//  楼中楼嵌套评论 Detent 弹窗：
//  - 默认 Medium Detent，上拉或输入时展开至 Large Detent
//  - 点击任意根评论或楼中楼回复即可直接回复给该评论/作者
//  - 底部为无背景 Liquid Glass 输入栏（左侧 + 菜单不收键盘展开表情/@/插入内容/转发到动态，右侧蓝色发布按钮）
//  - 完整渲染 B 站评论表情与图片，支持长按复制与拉黑。
//

import SwiftUI

struct ReplyDetailSheet: View {
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(AppUIState.self) private var uiState: AppUIState?
    @Environment(\.dismiss) private var dismiss

    let aid: Int
    let rootReply: Reply
    var currentVideoContext: (bvid: String, title: String, timestamp: Double)? = nil
    var onRequireLogin: (() -> Void)? = nil
    var onReplyPublished: ((Reply) -> Void)? = nil

    @State private var detent: PresentationDetent = .medium
    @State private var subReplies: [Reply] = []
    @State private var nextPage = 1
    @State private var totalCount: Int = 0
    @State private var isLoading = false
    @State private var isEnd = false
    @State private var loadError = false

    @State private var replyTarget: Reply? = nil
    @State private var draftText = ""
    @State private var activeTray: ReplyAccessoryTray = .none
    @State private var syncToDynamic = false
    @State private var attachments: [DraftReplyAttachment] = []
    @State private var atNameToMid: [String: Int] = [:]
    @State private var isSubmitting = false
    @State private var errorToast: String?

    private var blockedMIDs: Set<Int> {
        uiState?.blockedMIDs ?? []
    }

    private var visibleSubReplies: [Reply] {
        let afterSettings = services?.settings.visibleReplies(subReplies) ?? subReplies
        return afterSettings.filter { item in
            guard let mid = Int(item.member.mid) else { return true }
            return !blockedMIDs.contains(mid)
        }
    }

    private var effectiveTarget: Reply {
        replyTarget ?? rootReply
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // 1. 根评论区域（点击即可回复给根评论，长按复制/拉黑）
                        if services?.settings.blocks(rootReply.member.uname, in: .comments) != true {
                            Button {
                                selectTarget(rootReply)
                            } label: {
                                rootReplyCard
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 14)
                                    .background(replyTarget?.rpid == rootReply.rpid ? Color.accentColor.opacity(0.1) : Color.clear)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                replyContextMenu(for: rootReply, dismissAfterBlock: true)
                            }
                        }

                        Rectangle()
                            .fill(Color.white.opacity(0.08))
                            .frame(height: 6)

                        // 2. 子回复标题栏
                        HStack {
                            Text(totalCount > 0 ? "全部回复（\(totalCount)）" : "全部回复")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                            Spacer()
                            Text("点按任意评论即可回复")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.42))
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 10)

                        // 3. 嵌套子回复列表（点击任意一条即可回复给对应作者）
                        if loadError && visibleSubReplies.isEmpty {
                            VStack(spacing: 10) {
                                Text("加载回复失败")
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.7))
                                Button("重试") {
                                    Task { await loadFirstPage() }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                        } else if isLoading && visibleSubReplies.isEmpty {
                            ProgressView("加载回复中...")
                                .tint(.white)
                                .foregroundStyle(.white.opacity(0.7))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                        } else if visibleSubReplies.isEmpty && !isEnd {
                            Button("加载更多回复") { Task { await loadMore() } }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        } else if visibleSubReplies.isEmpty {
                            Text("暂无更多回复")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.5))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 32)
                        } else {
                            ForEach(visibleSubReplies) { item in
                                let isSelected = replyTarget?.rpid == item.rpid
                                Button {
                                    selectTarget(item)
                                } label: {
                                    nestedReplyRow(item)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    replyContextMenu(for: item, dismissAfterBlock: false)
                                }
                                .onAppear {
                                    if item.id == visibleSubReplies.last?.id && !isEnd {
                                        Task { await loadMore() }
                                    }
                                }
                                Divider()
                                    .overlay(Color.white.opacity(0.08))
                                    .padding(.leading, 68)
                            }

                            if isLoading {
                                ProgressView("加载更多...")
                                    .tint(.white)
                                    .foregroundStyle(.white.opacity(0.65))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                            } else if isEnd {
                                Text("已显示全部回复")
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.4))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 14)
                            }
                        }
                    }
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)

                if let errorToast {
                    Text(errorToast)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: .capsule)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .background(Color(.systemBackground))
            .navigationTitle("评论详情")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
            // 无背景 Liquid Glass 底部输入栏（支持在输入态展开 + 菜单与下方抽屉）
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ReplyInputAccessoryBar(
                    services: services,
                    placeholder: "回复 @\(effectiveTarget.member.uname)...",
                    isRootReply: false,
                    currentVideoContext: currentVideoContext,
                    replyTargetLabel: replyTarget.map { "回复 @\($0.member.uname)" },
                    onClearReplyTarget: { replyTarget = nil },
                    draftText: $draftText,
                    activeTray: $activeTray,
                    syncToDynamic: $syncToDynamic,
                    attachments: $attachments,
                    atNameToMid: $atNameToMid,
                    isSubmitting: isSubmitting,
                    onFocusChanged: { focused in
                        if focused { detent = .large }
                    },
                    onSubmit: { Task { await submitDraft() } }
                )
            }
            .animation(.snappy(duration: 0.25), value: detent)
            .onChange(of: activeTray) { _, tray in
                if tray != .none { detent = .large }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .task(id: rootReply.rpid) {
            async let loadTask: Void = loadFirstPage()
            async let emoteTask: Void = EmoteStore.shared.loadIfNeeded(using: services)
            _ = await (loadTask, emoteTask)
        }
    }

    private func selectTarget(_ reply: Reply) {
        withAnimation(.snappy(duration: 0.2)) {
            replyTarget = reply
            detent = .large
        }
    }

    @ViewBuilder
    private func replyContextMenu(for reply: Reply, dismissAfterBlock: Bool) -> some View {
        Button("回复 @\(reply.member.uname)", systemImage: "arrowshape.turn.up.left") {
            selectTarget(reply)
        }
        Button("复制评论", systemImage: "doc.on.doc") {
            VideoShareHelper.copyToPasteboard(reply.content.message)
            showLocalToast("已复制评论")
        }
        if let mid = Int(reply.member.mid), mid > 0, let services, let uiState {
            Divider()
            Button("拉黑 \(reply.member.uname)", systemImage: "nosign", role: .destructive) {
                Task {
                    let blocked = await uiState.blockUser(mid: mid, name: reply.member.uname, using: services)
                    if blocked && dismissAfterBlock {
                        dismiss()
                    }
                }
            }
        }
    }

    private var rootReplyCard: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(assetName: rootReply.member.avatar, size: 40)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(rootReply.member.uname)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(rootReply.postedAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }

                BiliRichTextView(text: rootReply.content.message, emotes: rootReply.content.emotes, emoteSize: 20)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.95))
                    .multilineTextAlignment(.leading)

                if !rootReply.content.pictures.isEmpty {
                    replyPicturesStrip(rootReply.content.pictures)
                }

                HStack(spacing: 12) {
                    if rootReply.like > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "heart")
                            Text(Format.count(rootReply.like))
                        }
                    }
                    if let location = rootReply.location, !location.isEmpty {
                        Text(location)
                    }
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private func nestedReplyRow(_ item: Reply) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.18))
                .frame(width: 2)
                .padding(.leading, 8)
                .padding(.vertical, 2)

            AvatarView(assetName: item.member.avatar, size: 30)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.member.uname)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(item.postedAt, format: .relative(presentation: .named))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                }

                BiliRichTextView(text: item.content.message, emotes: item.content.emotes, emoteSize: 18)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.88))
                    .multilineTextAlignment(.leading)

                if !item.content.pictures.isEmpty {
                    replyPicturesStrip(item.content.pictures)
                }

                HStack(spacing: 12) {
                    if item.like > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "heart")
                            Text(Format.count(item.like))
                        }
                    }
                    if let location = item.location, !location.isEmpty {
                        Text(location)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
                .padding(.top, 2)
            }
        }
    }

    private func replyPicturesStrip(_ urls: [URL]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(urls, id: \.self) { url in
                    BilibiliImage(source: url.absoluteString) {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.08))
                    }
                    .frame(width: 84, height: 84)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .padding(.top, 4)
    }

    private func submitDraft() async {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSubmitting else { return }
        guard let services, services.account.state.isAuthenticated else {
            dismiss()
            onRequireLogin?()
            return
        }

        isSubmitting = true
        defer { isSubmitting = false }

        let target = effectiveTarget
        let isNestedTarget = target.rpid != rootReply.rpid
        let finalMessage = isNestedTarget && !trimmed.hasPrefix("回复 @\(target.member.uname)")
            ? "回复 @\(target.member.uname) :\(trimmed)"
            : trimmed

        do {
            let posted = try await ReplyPublisher.postReply(
                using: services,
                oid: aid,
                message: finalMessage,
                root: rootReply.rpid,
                parent: target.rpid,
                syncToDynamic: syncToDynamic,
                atNameToMid: atNameToMid
            )
            subReplies.append(posted)
            totalCount += 1
            draftText = ""
            replyTarget = nil
            syncToDynamic = false
            atNameToMid = [:]
            activeTray = .none
            KeyboardHelper.dismiss()
            onReplyPublished?(posted)
            showLocalToast("回复已发布")
        } catch ServiceError.loginRequired, ServiceError.sessionExpired {
            dismiss()
            onRequireLogin?()
        } catch {
            showLocalToast(AppUIState.errorMessage(for: error, fallback: "发布回复失败"))
        }
    }

    private func showLocalToast(_ msg: String) {
        withAnimation(.snappy) { errorToast = msg }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.snappy) {
                if errorToast == msg { errorToast = nil }
            }
        }
    }

    private func loadFirstPage() async {
        loadError = false
        subReplies = rootReply.previewReplies
        totalCount = max(rootReply.subReplyCount, rootReply.previewReplies.count)
        nextPage = 1
        isEnd = false
        isLoading = true
        defer { isLoading = false }

        do {
            let page = try await repository.subReplies(aid: aid, rootRPID: rootReply.rpid, page: 1)
            subReplies = page.items
            nextPage = page.next
            isEnd = page.isEnd
            if let count = page.allCount {
                totalCount = count
            }
        } catch {
            if subReplies.isEmpty {
                loadError = true
            }
        }
    }

    private func loadMore() async {
        guard !isLoading, !isEnd else { return }
        isLoading = true
        defer { isLoading = false }
        if let page = try? await repository.subReplies(aid: aid, rootRPID: rootReply.rpid, page: nextPage) {
            let existingIDs = Set(subReplies.map(\.id))
            let fresh = page.items.filter { !existingIDs.contains($0.id) }
            subReplies.append(contentsOf: fresh)
            nextPage = page.next
            isEnd = page.isEnd || fresh.isEmpty
            if let count = page.allCount {
                totalCount = count
            }
        }
    }
}
