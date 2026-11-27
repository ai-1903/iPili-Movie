import SwiftUI

/// 私信会话详情页：参照 PiliPlus 渲染文本+表情、图片以及结构化系统通知/视频更新/多卡片推送/分享卡片。
struct ConversationDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.openURL) private var openURL

    let conversation: Conversation
    let onAcknowledged: (Conversation.ID) -> Void

    @State private var messages: [InboxMessage] = []
    @State private var olderCursor: MessageCursor?
    @State private var isLoadingOlder = false
    @State private var state: LoadState<[InboxMessage]> = .loading
    @State private var safariURL: URL?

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
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .onChange(of: messages.last?.id) { _, lastID in
                    if let lastID {
                        proxy.scrollTo(lastID, anchor: .bottom)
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
                        message.isIncoming ? Color(.secondarySystemFill) : Color.accentColor,
                        in: .rect(cornerRadius: 18, style: .continuous)
                    )

                case .image(let url):
                    BilibiliImage(source: url.absoluteString) {
                        ProgressView()
                    }
                    .frame(maxWidth: 220, maxHeight: 220)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))

                case .shareCard(let card):
                    shareCardView(card, incoming: message.isIncoming)

                case .unsupported(let preview):
                    Text(preview ?? "[暂不支持的消息类型]")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14))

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
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.accentColor)
                    Text(card.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                }

                if let text = card.text, !text.isEmpty {
                    Divider()
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.primary.opacity(0.9))
                        .textSelection(.enabled)
                }

                if !card.modules.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(card.modules, id: \.self) { mod in
                            HStack(alignment: .top, spacing: 10) {
                                Text(mod.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 76, alignment: .leading)
                                Text(mod.detail)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }

                ForEach(card.jumps, id: \.self) { jump in
                    Divider()
                    Button {
                        openExternalOrVideo(bvid: InboxMessage.extractBVID(from: jump.rawURI), url: jump.url)
                    } label: {
                        HStack {
                            Text(jump.text)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .frame(maxWidth: 420, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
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
                                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
                        }
                    }
                    .padding(12)
                }
                .frame(maxWidth: 420)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
                .clipShape(.rect(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
                }
            }
            .buttonStyle(.plain)

        case .pictureCard(let imageURL, let jumpURL):
            Button {
                if let jumpURL {
                    openExternalOrVideo(bvid: InboxMessage.extractBVID(from: jumpURL.absoluteString), url: jumpURL)
                }
            } label: {
                BilibiliImage(source: imageURL.absoluteString) {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color(.secondarySystemFill))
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
                }
            }
            .padding(14)
            .frame(maxWidth: 420, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(.separator).opacity(0.35), lineWidth: 0.5)
            }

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
                incoming ? Color(.secondarySystemFill) : Color.accentColor,
                in: .rect(cornerRadius: 16, style: .continuous)
            )
        }
        .buttonStyle(.plain)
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
