//
//  ReplyDetailSheet.swift
//  iPili
//
//  楼中楼嵌套评论 Detent 弹窗（通用于视频评论与动态评论）：
//  - 默认 Medium Detent，可上拉至 Large Detent
//  - 大会员粉色用户名 + 黄/蓝认证徽章 + IP 属地位于用户名下方
//  - 支持「查看对话」（进一步层级可展开 Detent 并自动定位到点击查看的评论）
//  - 底部无背景 Liquid Glass 输入栏，点击图片打开图片灯箱。
//

import SwiftUI

private struct ReplyDialogRequest: Identifiable, Hashable {
    let dialogID: Int
    let focusRPID: Int
    var id: String { "\(dialogID)-\(focusRPID)" }
}

struct ReplyDetailSheet: View {
    @Environment(\.videoRepository) private var repository
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(AppUIState.self) private var uiState: AppUIState?
    @Environment(\.dismiss) private var dismiss

    @Environment(PlayerRouter.self) private var playerRouter: PlayerRouter?

    let aid: Int
    var commentType: Int = 1
    let rootReply: Reply
    var currentVideoContext: (bvid: String, title: String, timestamp: Double)? = nil
    var onRequireLogin: (() -> Void)? = nil
    var onReplyPublished: ((Reply) -> Void)? = nil
    var onOpenVideo: ((String, String) -> Void)? = nil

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
    @State private var dialogRequest: ReplyDialogRequest?
    @State private var lightboxPayload: ImageLightboxPayload?
    #if os(iOS)
    @State private var selectableCopyPayload: SelectableCopyPayload?
    @State private var safariURL: URL?
    #endif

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
                        if services?.settings.blocks(rootReply.member.uname, in: .comments) != true {
                            rootReplyCard
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .background(replyTarget?.rpid == rootReply.rpid ? Color.accentColor.opacity(0.1) : Color.clear)
                                .contentShape(.rect)
                                .onTapGesture {
                                    selectTarget(rootReply)
                                }
                                .contextMenu {
                                    replyContextMenu(for: rootReply, dismissAfterBlock: true)
                                } preview: {
                                    rootReplyCard
                                        .padding(16)
                                        .frame(width: 344, alignment: .leading)
                                        .background(Color(white: 0.14), in: .rect(cornerRadius: 16, style: .continuous))
                                }
                        }

                        Rectangle()
                            .fill(Color.white.opacity(0.08))
                            .frame(height: 6)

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
                                nestedReplyRow(item)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 10)
                                    .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                                    .contentShape(.rect)
                                    .onTapGesture {
                                        selectTarget(item)
                                    }
                                    .contextMenu {
                                        replyContextMenu(for: item, dismissAfterBlock: false)
                                    } preview: {
                                        nestedReplyRow(item)
                                            .padding(16)
                                            .frame(width: 344, alignment: .leading)
                                            .background(Color(white: 0.14), in: .rect(cornerRadius: 16, style: .continuous))
                                    }
                                    .onAppear {
                                        if item.id == visibleSubReplies.last?.id && !isEnd {
                                            Task { await loadMore() }
                                        }
                                    }
                                Divider()
                                    .overlay(Color.white.opacity(0.08))
                                    .padding(.leading, 56)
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
                        #if os(iOS)
                        if focused && UIDevice.current.userInterfaceIdiom != .pad {
                            detent = .large
                        }
                        #endif
                    },
                    onSubmit: { Task { await submitDraft() } }
                )
            }
            .animation(.snappy(duration: 0.25), value: detent)
        }
        .preferredColorScheme(.dark)
        .adaptiveCommentSheetDetents(selection: $detent)
        .sheet(item: $dialogRequest) { req in
            ReplyDialogSheet(
                oid: aid,
                commentType: commentType,
                rootRPID: rootReply.rpid,
                dialogID: req.dialogID,
                focusRPID: req.focusRPID,
                onTapReply: { target in
                    dialogRequest = nil
                    selectTarget(target)
                },
                onOpenVideo: { bvid, title in
                    dialogRequest = nil
                    dismiss()
                    onOpenVideo?(bvid, title)
                }
            )
        }
        #if os(iOS)
        .sheet(item: $selectableCopyPayload) { payload in
            SelectableTextCopySheet(payload: payload)
        }
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
        #endif
        .fullScreenCover(item: $lightboxPayload) { payload in
            ImageLightboxView(payload: payload)
        }        .task(id: rootReply.rpid) {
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
        if let dialogID = reply.dialogID, dialogID > 0, reply.rpid != rootReply.rpid {
            Button("查看对话", systemImage: "bubble.left.and.bubble.right") {
                dialogRequest = ReplyDialogRequest(dialogID: dialogID, focusRPID: reply.rpid)
            }
        }
        Button("拷贝", systemImage: "doc.on.doc") {
            VideoShareHelper.copyToPasteboard(reply.content.message)
            showLocalToast("已拷贝评论")
        }
        #if os(iOS)
        Button("选择拷贝…", systemImage: "character.cursor.ibeam") {
            selectableCopyPayload = SelectableCopyPayload(title: "选择拷贝", text: reply.content.message)
        }
        #endif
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                AvatarView(assetName: rootReply.member.avatar, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 5) {
                        Text(rootReply.member.uname)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(rootReply.member.isVIP ? Color.pink : Color.white)
                            .lineLimit(1)
                        OfficialVerifyBadge(kind: rootReply.member.officialVerify, font: .caption)
                        Spacer(minLength: 8)
                        Text(rootReply.postedAt, format: .relative(presentation: .named))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    if let location = rootReply.location, !location.isEmpty {
                        Text(location)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.48))
                    }
                }
            }

            BiliRichTextView(
                text: rootReply.content.message,
                emotes: rootReply.content.emotes,
                emoteSize: 20,
                detectLinks: true,
                onTapURL: { url in
                    #if os(iOS)
                    safariURL = url
                    #endif
                }
            )
            .font(.body)
            .foregroundStyle(.white.opacity(0.95))
            .multilineTextAlignment(.leading)

            let rootVideoCards = BiliCommentLinkAnalyzer.extractVideoCards(
                in: rootReply.content.message,
                jumpURLs: rootReply.content.jumpURLs
            )
            if !rootVideoCards.isEmpty {
                CommentVideoCardsView(cards: rootVideoCards) { bvid, title in
                    dismiss()
                    onOpenVideo?(bvid, title)
                }
            }

            if !rootReply.content.pictures.isEmpty {
                replyPicturesStrip(rootReply.content.pictures)
            }

            if rootReply.like > 0 {
                HStack(spacing: 5) {
                    Image(systemName: rootReply.isLiked ? "heart.fill" : "heart")
                    Text(Format.count(rootReply.like))
                }
                .font(.footnote)
                .foregroundStyle(rootReply.isLiked ? Color.pink : Color.white.opacity(0.6))
            }
        }
    }

    private func nestedReplyRow(_ item: Reply) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                AvatarView(assetName: item.member.avatar, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 5) {
                        Text(item.member.uname)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(item.member.isVIP ? Color.pink : Color.white.opacity(0.92))
                            .lineLimit(1)
                        OfficialVerifyBadge(kind: item.member.officialVerify, font: .caption2)
                        Spacer(minLength: 8)
                        Text(item.postedAt, format: .relative(presentation: .named))
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    if let location = item.location, !location.isEmpty {
                        Text(location)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }

            BiliRichTextView(
                text: item.content.message,
                emotes: item.content.emotes,
                emoteSize: 18,
                detectLinks: true,
                onTapURL: { url in
                    #if os(iOS)
                    safariURL = url
                    #endif
                }
            )
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.88))
            .multilineTextAlignment(.leading)

            let itemVideoCards = BiliCommentLinkAnalyzer.extractVideoCards(
                in: item.content.message,
                jumpURLs: item.content.jumpURLs
            )
            if !itemVideoCards.isEmpty {
                CommentVideoCardsView(cards: itemVideoCards) { bvid, title in
                    dismiss()
                    onOpenVideo?(bvid, title)
                }
            }
            if !item.content.pictures.isEmpty {
                replyPicturesStrip(item.content.pictures)
            }

            HStack(spacing: 18) {
                Button {
                    Task { await toggleLikeSubReply(item) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: item.isLiked ? "heart.fill" : "heart")
                            .font(.subheadline)
                        Text(item.like > 0 ? Format.count(item.like) : "赞")
                            .font(.footnote.monospacedDigit())
                    }
                    .foregroundStyle(item.isLiked ? Color.pink : Color.white.opacity(0.62))
                }
                .buttonStyle(.plain)

                if let dialogID = item.dialogID, dialogID > 0 {
                    Button {
                        dialogRequest = ReplyDialogRequest(dialogID: dialogID, focusRPID: item.rpid)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "bubble.left.and.bubble.right")
                                .font(.caption)
                            Text("查看回复")
                                .font(.footnote.weight(.medium))
                        }
                        .foregroundStyle(.white.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 2)
        }
    }

    private func openReplyVideo(_ video: Video) {
        dismiss()
        if playerRouter?.isPresented == true {
            playerRouter?.push(video)
        } else {
            playerRouter?.open(video)
        }
    }

    private func replyPicturesStrip(_ urls: [URL]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(urls.enumerated()), id: \.offset) { idx, url in
                    Button {
                        lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: idx)
                    } label: {
                        BilibiliImage(source: url.absoluteString) {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color.white.opacity(0.08))
                        }
                        .frame(width: 88, height: 88)
                        .clipped()
                        .clipShape(.rect(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .imageLightboxSource(url)
                }
            }
        }
        .padding(.top, 4)
    }

    private func toggleLikeSubReply(_ item: Reply) async {
        guard let services, services.account.state.isAuthenticated else {
            dismiss()
            onRequireLogin?()
            return
        }
        guard let idx = subReplies.firstIndex(where: { $0.rpid == item.rpid }) else { return }
        let target = !subReplies[idx].isLiked
        subReplies[idx].isLiked = target
        subReplies[idx].like = max(0, subReplies[idx].like + (target ? 1 : -1))
        do {
            try await ReplyPublisher.setReplyLiked(using: services, oid: aid, type: commentType, rpid: item.rpid, liked: target)
        } catch {
            subReplies[idx].isLiked = !target
            subReplies[idx].like = max(0, subReplies[idx].like + (target ? -1 : 1))
        }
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
                type: commentType,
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
            let page = try await fetchSubRepliesPage(page: 1)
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
        if let page = try? await fetchSubRepliesPage(page: nextPage) {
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

    private func fetchSubRepliesPage(page: Int) async throws -> Page<Reply> {
        if commentType == 1 {
            return try await repository.subReplies(aid: aid, rootRPID: rootReply.rpid, page: page)
        }
        guard let account = services?.account as? AccountService else {
            throw ServiceError.unavailable
        }
        let api = SignedInAPI(account: account)
        let data = try await api.request("/x/v2/reply/reply", query: [
            "oid": String(aid),
            "type": String(commentType),
            "root": String(rootReply.rpid),
            "pn": String(max(1, page)),
            "ps": "20",
            "sort": "1",
        ])
        return BilibiliVideoRepository.parseSignedInReplyPage(data, pageNum: max(1, page))
    }
}

// MARK: - 进一步层级的「查看回复 / 对话链」可展开 Detent（自动定位到点击查看的评论）

private struct ReplyDialogSheet: View {
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(\.dismiss) private var dismiss

    let oid: Int
    let commentType: Int
    let rootRPID: Int
    let dialogID: Int
    let focusRPID: Int
    let onTapReply: (Reply) -> Void
    var onOpenVideo: ((String, String) -> Void)? = nil

    @State private var items: [Reply] = []
    @State private var isLoading = true
    @State private var loadError = false
    #if os(iOS)
    @State private var selectableCopyPayload: SelectableCopyPayload?
    @State private var safariURL: URL?
    #endif

    var body: some View {
        NavigationStack {
            Group {
                if isLoading && items.isEmpty {
                    ProgressView("加载对话中...")
                        .tint(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if loadError && items.isEmpty {
                    ContentUnavailableView("加载对话失败", systemImage: "bubble.left.and.exclamationmark.bubble.right")
                } else if items.isEmpty {
                    ContentUnavailableView("暂无对话记录", systemImage: "bubble.left.and.bubble.right")
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(items) { item in
                                    let isFocused = item.rpid == focusRPID
                                    dialogItemView(item)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)
                                        .background(isFocused ? Color.accentColor.opacity(0.16) : Color.clear)
                                        .contentShape(.rect)
                                        .onTapGesture {
                                            onTapReply(item)
                                        }
                                        .contextMenu {
                                            Button("拷贝", systemImage: "doc.on.doc") {
                                                VideoShareHelper.copyToPasteboard(item.content.message)
                                            }
                                            #if os(iOS)
                                            Button("选择拷贝…", systemImage: "character.cursor.ibeam") {
                                                selectableCopyPayload = SelectableCopyPayload(title: "选择拷贝", text: item.content.message)
                                            }
                                            #endif
                                        } preview: {
                                            dialogItemView(item)
                                                .padding(16)
                                                .frame(width: 344, alignment: .leading)
                                                .background(Color(white: 0.14), in: .rect(cornerRadius: 16, style: .continuous))
                                        }
                                        .id(item.rpid)
                                    Divider().overlay(Color.white.opacity(0.08))
                                }
                            }
                        }
                        .onAppear {
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(80))
                                withAnimation(.snappy) {
                                    proxy.scrollTo(focusRPID, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
            .background(Color(.systemBackground))
            .navigationTitle("查看对话")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .adaptiveCommentSheetDetents()
        #if os(iOS)
        .sheet(item: $selectableCopyPayload) { payload in
            SelectableTextCopySheet(payload: payload)
        }
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
        #endif
        .task {
            await loadDialog()
        }
    }

    private func dialogItemView(_ item: Reply) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                AvatarView(assetName: item.member.avatar, size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(item.member.uname)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(item.member.isVIP ? Color.pink : Color.white)
                        OfficialVerifyBadge(kind: item.member.officialVerify, font: .caption2)
                        Spacer()
                        Text(item.postedAt, format: .relative(presentation: .named))
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    if let loc = item.location, !loc.isEmpty {
                        Text(loc)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
            }
            BiliRichTextView(
                text: item.content.message,
                emotes: item.content.emotes,
                emoteSize: 18,
                detectLinks: true,
                onTapURL: { url in
                    #if os(iOS)
                    safariURL = url
                    #endif
                }
            )
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.92))
            .multilineTextAlignment(.leading)

            let cards = BiliCommentLinkAnalyzer.extractVideoCards(
                in: item.content.message,
                jumpURLs: item.content.jumpURLs
            )
            if !cards.isEmpty {
                CommentVideoCardsView(cards: cards) { bvid, title in
                    dismiss()
                    onOpenVideo?(bvid, title)
                }
            }
        }
    }

    private func loadDialog() async {
        isLoading = true
        loadError = false
        defer { isLoading = false }
        do {
            items = try await ReplyPublisher.fetchDialog(
                using: services,
                oid: oid,
                type: commentType,
                root: rootRPID,
                dialog: dialogID
            )
        } catch {
            loadError = true
        }
    }
}
