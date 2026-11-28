import SwiftUI

/// 私信会话详情页：参照 PiliPlus 渲染文本+表情、图片以及结构化系统通知/视频更新/多卡片推送/分享卡片。
struct ConversationDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.videoRepository) private var repository
    @Environment(\.openURL) private var openURL

    let conversation: Conversation
    let onAcknowledged: (Conversation.ID) -> Void

    private struct FavoriteVideoTarget: Identifiable {
        let key: VideoKey
        let title: String
        var id: String { "\(key.aid)-\(key.bvid)" }
    }

    @State private var messages: [InboxMessage] = []
    @State private var olderCursor: MessageCursor?
    @State private var isLoadingOlder = false
    @State private var state: LoadState<[InboxMessage]> = .loading
    @State private var safariURL: URL?
    @State private var draftMessage = ""
    @State private var isSending = false
    @State private var showEmoteSheet = false
    @State private var selectedEmotePackageID: Int?
    @State private var lightboxPayload: ImageLightboxPayload?
    @State private var selectedMember: MemberSpaceRoute?
    @State private var favoriteTarget: FavoriteVideoTarget?
    @State private var shouldScrollToBottomOnNextUpdate = false
    var body: some View {
        LoadableContent(state: state, retry: { Task { await loadLatest() } }) { _ in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if olderCursor != nil {
                            Button {
                                Task { await loadOlder() }
                            } label: {
                                if isLoadingOlder {
                                    ProgressView()
                                } else {
                                    Text("加载更早消息")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 8)
                        }

                        if messages.isEmpty {
                            ContentUnavailableView("暂无消息记录", systemImage: "bubble.left.and.bubble.right")
                                .padding(.top, 48)
                        } else {
                            ForEach(messages) { message in
                                messageRow(message)
                                    .id(message.id)
                            }
                            Color.clear
                                .frame(height: 1)
                                .id("inbox.bottomSentinel")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: messages.last?.id) { _, lastID in
                    if shouldScrollToBottomOnNextUpdate, lastID != nil {
                        shouldScrollToBottomOnNextUpdate = false
                        withAnimation(.snappy(duration: 0.25)) {
                            proxy.scrollTo("inbox.bottomSentinel", anchor: .bottom)
                        }
                    }
                }
            }
        }
        .navigationTitle(conversation.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
        #endif
        .toolbar {
            if !conversation.isOfficial && conversation.id.mid > 0 {
                ToolbarItem(placement: .adaptiveTrailing) {
                    Button {
                        selectedMember = MemberSpaceRoute(
                            mid: conversation.id.mid,
                            initialName: conversation.title,
                            initialFace: conversation.avatarURL?.absoluteString
                        )
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                    .accessibilityLabel("查看对方主页")
                }
            }
        }
        .navigationDestination(item: $selectedMember) { route in
            MemberSpaceView(
                mid: route.mid,
                initialName: route.initialName,
                initialFace: route.initialFace
            )
        }
        .sheet(item: $favoriteTarget) { target in
            QuickFavoritePickerSheet(videoKey: target.key, title: target.title)
                .presentationDetents([.medium, .large])
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !conversation.isOfficial {
                messageComposerBar
            }
        }
        .sheet(isPresented: $showEmoteSheet) {
            inboxEmoteSheet
                .presentationDetents([.height(340), .medium])
                .presentationDragIndicator(.visible)
        }
        #if os(iOS)
        .fullScreenCover(item: $lightboxPayload) { payload in
            ImageLightboxView(payload: payload)
        }
        #else
        .imageLightbox(item: $lightboxPayload)
        #endif
        .task(id: conversation.id) {
            await loadLatest()
        }
    }

    @ViewBuilder
    private func messageRow(_ message: InboxMessage) -> some View {
        VStack(spacing: 6) {
            if let sentAt = message.sentAt {
                Text(sentAt, format: .dateTime.month().day().hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }

            if message.isFullWidthCard {
                structuredMessageView(message)
            } else {
                bubbleMessageView(message)
            }
        }
    }

    // MARK: - 气泡对话消息（文本/表情/图片/小分享卡）

    private func bubbleMessageView(_ message: InboxMessage) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isIncoming {
                AvatarView(assetName: conversation.avatarURL?.absoluteString, size: 32)
            } else {
                Spacer(minLength: 44)
            }

            VStack(alignment: message.isIncoming ? .leading : .trailing, spacing: 4) {
                switch message.content {
                case .text(let text, let emotes):
                    VStack(alignment: .leading, spacing: 4) {
                        BiliRichTextView(text: text, emotes: emotes, emoteSize: 20)
                            .font(.body)
                            .foregroundStyle(message.isIncoming ? Color.primary : Color.white)
                            .textSelection(.enabled)

                        if message.isWithdrawn {
                            Text("已撤回")
                                .font(.caption2)
                                .foregroundStyle(message.isIncoming ? Color.secondary : Color.white.opacity(0.7))
                        }
                        if message.isAutoReply {
                            Divider()
                            Text("此条消息为自动回复")
                                .font(.caption2)
                                .foregroundStyle(message.isIncoming ? Color.secondary : Color.white.opacity(0.75))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        message.isIncoming ? Color.platformSecondaryFill : Color.accentColor,
                        in: .rect(cornerRadius: 18, style: .continuous)
                    )

                case .image(let url):
                    Button {
                        lightboxPayload = ImageLightboxPayload(urls: [url], initialIndex: 0)
                    } label: {
                        BilibiliImage(source: url.absoluteString) {
                            ProgressView()
                        }
                        .frame(maxWidth: 220, maxHeight: 220)
                        .clipShape(.rect(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                case .shareCard(let card):
                    shareCardView(card, incoming: message.isIncoming)

                case .unsupported(let preview):
                    Text(preview ?? "[暂不支持的消息类型]")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.platformTertiaryFill, in: .rect(cornerRadius: 14))

                default:
                    EmptyView()
                }
            }

            if message.isIncoming {
                Spacer(minLength: 44)
            }
        }
    }

    // MARK: - 结构化通知 / 视频更新 / 多卡片 / 提示条容器

    @ViewBuilder
    private func structuredMessageView(_ message: InboxMessage) -> some View {
        switch message.content {
        case .tip(let text):
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 6)

        case .notifyCard(let card):
            StructuredSystemNoticeCard(
                title: card.title,
                bodyText: card.text,
                modules: card.modules,
                jumps: card.jumps,
                date: nil
            ) { bvid, url in
                openExternalOrVideo(bvid: bvid, url: url)
            }

        case .videoCard(let card):
            Button {
                if let bvid = card.bvid, !bvid.isEmpty {
                    playerRouter.open(bvid: bvid, title: card.title)
                }
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .bottomLeading) {
                        CoverView(assetName: card.coverURL?.absoluteString)
                            .frame(maxWidth: .infinity)
                        if card.durationSeconds > 0 {
                            Text(Format.duration(TimeInterval(card.durationSeconds)))
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.65), in: .rect(cornerRadius: 5))
                                .padding(8)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(card.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)

                        if let attach = card.attachText, !attach.isEmpty {
                            Text(attach)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.platformTertiaryFill, in: .rect(cornerRadius: 8))
                        }
                    }
                    .padding(12)
                }
                .frame(maxWidth: 420)
                .background(Color.platformNoticeBackground, in: .rect(cornerRadius: 16, style: .continuous))
                .clipShape(.rect(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            #if !os(macOS)
            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16, style: .continuous))
            #endif
            .contextMenu {
                videoMessageContextMenu(
                    bvid: card.bvid,
                    aid: card.aid,
                    title: card.title,
                    coverURL: card.coverURL
                )
            }

        case .pictureCard(let imageURL, let jumpURL):
            Button {
                if let jumpURL {
                    openExternalOrVideo(bvid: InboxMessage.extractBVID(from: jumpURL.absoluteString), url: jumpURL)
                }
            } label: {
                BilibiliImage(source: imageURL.absoluteString) {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.platformSecondaryFill)
                        .frame(height: 180)
                        .overlay { ProgressView() }
                }
                .frame(maxWidth: 420)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

        case .multiCard(let mainTitle, let items):
            VStack(alignment: .leading, spacing: 10) {
                Text(mainTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)

                ForEach(items) { item in
                    Divider()
                    Button {
                        openExternalOrVideo(bvid: item.bvid, url: item.jumpURL)
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            CoverView(assetName: item.coverURL?.absoluteString)
                                .frame(width: 118)
                                .clipShape(.rect(cornerRadius: 8, style: .continuous))

                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)

                                if let f2 = item.field2, !f2.isEmpty {
                                    Text(f2)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                if let f3 = item.field3, !f3.isEmpty {
                                    Text(f3)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    #if !os(macOS)
                    .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
                    #endif
                    .contextMenu {
                        if let bvid = item.bvid, !bvid.isEmpty {
                            videoMessageContextMenu(
                                bvid: bvid,
                                aid: nil,
                                title: item.title,
                                coverURL: item.coverURL
                            )
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: 420, alignment: .leading)
            .background(Color.platformNoticeBackground, in: .rect(cornerRadius: 16, style: .continuous))

        default:
            EmptyView()
        }
    }

    private func shareCardView(_ card: InboxShareCard, incoming: Bool) -> some View {
        Button {
            openExternalOrVideo(bvid: card.bvid, url: card.jumpURL)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                if let cover = card.coverURL {
                    CoverView(assetName: cover.absoluteString)
                        .frame(width: 224)
                        .clipShape(.rect(cornerRadius: 10, style: .continuous))
                }
                Text(card.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(incoming ? Color.primary : Color.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let subtitle = card.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(incoming ? Color.secondary : Color.white.opacity(0.8))
                        .lineLimit(2)
                }
                let footer = [card.author, card.kindLabel].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                if !footer.isEmpty {
                    Text(footer)
                        .font(.caption2)
                        .foregroundStyle(incoming ? Color.secondary : Color.white.opacity(0.72))
                }
            }
            .frame(maxWidth: 236, alignment: .leading)
            .padding(10)
            .background(
                incoming ? Color.platformSecondaryFill : Color.accentColor,
                in: .rect(cornerRadius: 16, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        #if !os(macOS)
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 16, style: .continuous))
        #endif
        .contextMenu {
            if (card.bvid?.isEmpty == false) || (card.aid ?? 0) > 0 {
                videoMessageContextMenu(
                    bvid: card.bvid,
                    aid: card.aid,
                    title: card.title,
                    coverURL: card.coverURL
                )
            }
        }
    }

    @ViewBuilder
    private func videoMessageContextMenu(
        bvid: String?,
        aid: Int?,
        title: String,
        coverURL: URL?
    ) -> some View {
        let hasVideoRef = (bvid?.isEmpty == false) || (aid ?? 0) > 0
        if hasVideoRef {
            Button("稍后再看", systemImage: "clock.badge.plus") {
                Task { await addMessageVideoToWatchLater(bvid: bvid, aid: aid) }
            }
            Button("收藏", systemImage: "star") {
                Task { await openMessageVideoFavorite(bvid: bvid, aid: aid, title: title) }
            }
        }
        if let coverURL {
            Button("保存封面", systemImage: "photo.badge.arrow.down") {
                Task {
                    await uiState.saveCoverImage(urlString: coverURL.absoluteString, title: title)
                }
            }
        }
    }

    private func resolveVideoKey(bvid: String?, aid: Int?) async -> VideoKey? {
        let resolvedBVID = bvid?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let aid, aid > 0 {
            let finalBV = resolvedBVID.isEmpty ? (BilibiliIDCodec.av2bv(aid) ?? "") : resolvedBVID
            return VideoKey(aid: aid, bvid: finalBV)
        }
        if !resolvedBVID.isEmpty {
            if let computedAID = BilibiliIDCodec.bv2av(resolvedBVID) {
                return VideoKey(aid: computedAID, bvid: resolvedBVID)
            }
            if let detail = try? await repository.videoDetail(bvid: resolvedBVID), detail.aid > 0 {
                return VideoKey(detail)
            }
        }
        return nil
    }

    private func addMessageVideoToWatchLater(bvid: String?, aid: Int?) async {
        guard let key = await resolveVideoKey(bvid: bvid, aid: aid) else {
            uiState.showToast("无法识别该视频信息")
            return
        }
        do {
            try await services.later.setIncluded(true, video: key)
            uiState.showToast("已加入稍后再看")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "加入稍后再看失败"))
        }
    }

    private func openMessageVideoFavorite(bvid: String?, aid: Int?, title: String) async {
        guard let key = await resolveVideoKey(bvid: bvid, aid: aid) else {
            uiState.showToast("无法识别该视频信息")
            return
        }
        favoriteTarget = FavoriteVideoTarget(key: key, title: title)
    }

    private func openExternalOrVideo(bvid: String?, url: URL?) {
        if let bvid, !bvid.isEmpty {
            playerRouter.open(bvid: bvid, title: conversation.title)
            return
        }
        guard let url else { return }
        #if os(iOS)
        if url.scheme == "http" || url.scheme == "https" {
            safariURL = url
        } else {
            openURL(url)
        }
        #else
        openURL(url)
        #endif
    }

    // MARK: - 底部发消息 Liquid Glass 输入栏（参考评论回复样式，支持键盘回车换行与表情）

    private var messageComposerBar: some View {
        let canSend = !isSending && !draftMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return GlassEffectContainer(spacing: 10) {
            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    showEmoteSheet = true
                    Task { await EmoteStore.shared.loadIfNeeded(using: services) }
                } label: {
                    Image(systemName: "face.smiling")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("插入表情")

                HStack(alignment: .bottom, spacing: 8) {
                    TextField("发消息给 \(conversation.title)...", text: $draftMessage, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .lineLimit(1...5)
                        .padding(.leading, 14)
                        .padding(.vertical, 9)

                    Button {
                        Task { await sendCurrentMessage() }
                    } label: {
                        Group {
                            if isSending {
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
                        .background(canSend ? Color.blue : Color.blue.opacity(0.32), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .padding(.trailing, 5)
                    .padding(.bottom, 5)
                    .accessibilityLabel("发送消息")
                }
                .frame(minHeight: 40)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var inboxEmoteSheet: some View {
        let store = EmoteStore.shared
        let activePackage = store.packages.first(where: { $0.id == selectedEmotePackageID }) ?? store.packages.first
        return NavigationStack {
            VStack(spacing: 8) {
                if let activePackage {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 12) {
                            ForEach(activePackage.emotes) { emote in
                                Button {
                                    draftMessage += emote.text
                                } label: {
                                    BilibiliImage(source: emote.url.absoluteString) {
                                        Text(emote.text).font(.caption2).lineLimit(1)
                                    }
                                    .frame(width: 36, height: 36)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.packages) { pkg in
                                Button(pkg.title) { selectedEmotePackageID = pkg.id }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                    }
                } else {
                    ProgressView("加载表情包...")
                }
            }
            .navigationTitle("表情")
            #if os(iOS)
            .platformInlineNavigationTitle()
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showEmoteSheet = false }
                }
            }
        }
    }

    private func sendCurrentMessage() async {
        let text = draftMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        isSending = true
        defer { isSending = false }
        do {
            try await services.inbox.sendMessage(to: conversation.id.mid, text: text)
            draftMessage = ""
            shouldScrollToBottomOnNextUpdate = true
            await loadLatest()
        } catch {
            // 保留草稿方便重试
        }
    }

    private func loadLatest() async {
        state = .loading
        olderCursor = nil
        do {
            let page = try await services.inbox.messages(in: conversation.id, before: nil)
            messages = page.items
            olderCursor = page.next
            state = .loaded(messages)
            await acknowledgeDisplayedInbound()
        } catch {
            state = .failed
        }
    }

    private func loadOlder() async {
        guard !isLoadingOlder, let cursor = olderCursor else { return }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        if let page = try? await services.inbox.messages(in: conversation.id, before: cursor) {
            let existing = Set(messages.map(\.id))
            let fresh = page.items.filter { !existing.contains($0.id) }
            messages = (fresh + messages).sorted { $0.sequence < $1.sequence }
            olderCursor = page.next
            state = .loaded(messages)
        }
    }

    private func acknowledgeDisplayedInbound() async {
        let targetSequence = messages.last(where: \.isIncoming)?.sequence ?? messages.last?.sequence
        guard let seq = targetSequence, seq > 0 else { return }
        if (try? await services.inbox.acknowledge(conversation.id, through: seq)) != nil {
            onAcknowledged(conversation.id)
        }
    }
}

#if os(iOS)
extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
#endif
