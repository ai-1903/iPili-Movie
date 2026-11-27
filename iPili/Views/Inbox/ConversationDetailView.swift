import SwiftUI

/// 私信会话详情页：按时间从旧到新展示、向上加载更早消息、进入展示后提交最新入站 sequence 确认已读。
struct ConversationDetailView: View {
    @Environment(AppServices.self) private var services

    let conversation: Conversation
    let onAcknowledged: (Conversation.ID) -> Void

    @State private var messages: [InboxMessage] = []
    @State private var olderCursor: MessageCursor?
    @State private var isLoadingOlder = false
    @State private var state: LoadState<[InboxMessage]> = .loading

    var body: some View {
        LoadableContent(state: state, retry: { Task { await loadLatest() } }) { _ in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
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
                                messageBubble(message)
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
        #endif
        .task(id: conversation.id) {
            await loadLatest()
        }
    }

    private func messageBubble(_ message: InboxMessage) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.isIncoming {
                AvatarView(assetName: conversation.avatarURL?.absoluteString, size: 32)
            } else {
                Spacer(minLength: 48)
            }

            VStack(alignment: message.isIncoming ? .leading : .trailing, spacing: 4) {
                Group {
                    switch message.content {
                    case .text(let text):
                        Text(text)
                            .font(.body)
                            .foregroundStyle(message.isIncoming ? Color.primary : Color.white)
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
                    case .unsupported:
                        Text("[暂不支持的消息类型]")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 14))
                    }
                }

                if let sentAt = message.sentAt {
                    Text(sentAt, format: .dateTime.month().day().hour().minute())
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }

            if message.isIncoming {
                Spacer(minLength: 48)
            }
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
