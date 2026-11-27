import SwiftUI

/// 收件箱主页面（参考图 5 iOS 信息样式）：
/// - 顶部导航：左返回，右三点 Menu（已读全部、通讯录、系统消息筛选、回复我的、@我、收到的赞）
/// - 置顶区：3 列大圆形头像 + 晕影 + 名称 + 右上 45° 带描边蓝色未读气泡
/// - 列表区：统一圆形头像、右滑已读、左滑免打扰/置顶/删除、特别关注黄底黑字胶囊
/// - 支持双指下滑多选并在右下角展示「已读」按钮批量已读；底部收起常规 TabBar。
struct InboxView: View {
    enum Route: Hashable {
        case conversation(Conversation)
        case contacts
        case notifications(NotificationKind)
    }

    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var conversations: [Conversation] = []
    @State private var systemNotifications: [InboxNotification] = []
    @State private var nextCursor: ConversationCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[Conversation]> = .loading

    @State private var isFilteringSystem = false
    @State private var searchText = ""
    @State private var selectedIDs: Set<Conversation.ID> = []
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif
    @State private var pendingDelete: Conversation?
    @State private var showReadAllConfirm = false
    @State private var activeRoute: Route?

    private var filteredConversations: [Conversation] {
        let base = isFilteringSystem ? conversations.filter(\.isOfficial) : conversations
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || ($0.lastMessage?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    private var pinnedConversations: [Conversation] {
        guard !isFilteringSystem, searchText.isEmpty else { return [] }
        return filteredConversations.filter(\.isPinned)
    }

    private var regularConversations: [Conversation] {
        guard !isFilteringSystem, searchText.isEmpty else { return filteredConversations }
        return filteredConversations.filter { !$0.isPinned }
    }

    private var isSelecting: Bool {
        #if os(iOS)
        return editMode == .active || !selectedIDs.isEmpty
        #else
        return !selectedIDs.isEmpty
        #endif
    }

    var body: some View {
        LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
            List(selection: $selectedIDs) {
                if !pinnedConversations.isEmpty {
                    Section {
                        pinnedGrid
                            .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    .selectionDisabled(true)
                }

                if isFilteringSystem && !systemNotifications.isEmpty {
                    Section("系统通知") {
                        ForEach(systemNotifications) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    if let date = item.date {
                                        Text(date, format: .relative(presentation: .named))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if let summary = item.summary, !summary.isEmpty {
                                    Text(summary)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(3)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .selectionDisabled(true)
                }

                if regularConversations.isEmpty && pinnedConversations.isEmpty && (!isFilteringSystem || systemNotifications.isEmpty) {
                    ContentUnavailableView(
                        isFilteringSystem ? "暂无系统消息" : "暂无私信消息",
                        systemImage: isFilteringSystem ? "bell" : "tray",
                        description: Text(isFilteringSystem ? "未找到官号私信或系统通知" : "收到私信后会显示在这里")
                    )
                    .listRowSeparator(.hidden)
                    .selectionDisabled(true)
                } else {
                    Section(isFilteringSystem ? "官号会话" : "") {
                        ForEach(regularConversations) { item in
                            conversationRow(item)
                                .tag(item.id)
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        Task { await markRead(item) }
                                    } label: {
                                        Label("已读", systemImage: "checkmark.message")
                                    }
                                    .tint(.blue)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) {
                                        pendingDelete = item
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }

                                    Button {
                                        Task { await togglePin(item) }
                                    } label: {
                                        Label(item.isPinned ? "取消置顶" : "置顶",
                                              systemImage: item.isPinned ? "pin.slash" : "pin")
                                    }
                                    .tint(.orange)

                                    Button {
                                        Task { await toggleMute(item) }
                                    } label: {
                                        Label(item.isMuted ? "取消免打扰" : "免打扰",
                                              systemImage: item.isMuted ? "bell" : "bell.slash")
                                    }
                                    .tint(.indigo)
                                }
                                .onAppear {
                                    if item.id == conversations.last?.id, nextCursor != nil {
                                        Task { await loadMore() }
                                    }
                                }
                        }
                    }
                }

                if isLoadingMore {
                    HStack {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                    .selectionDisabled(true)
                }
            }
            .listStyle(.plain)
            #if os(iOS)
            .environment(\.editMode, $editMode)
            #endif
        }
        .navigationTitle(isFilteringSystem ? "系统消息" : "消息")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .searchable(text: $searchText, prompt: "搜索消息")
        .scrollDismissesKeyboard(.immediately)
        #endif
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                moreMenu
            }

            #if os(iOS)
            DefaultToolbarItem(kind: .search, placement: .bottomBar)

            if isSelecting {
                ToolbarSpacer(.fixed, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button("已读") {
                        Task { await markSelectedRead() }
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedIDs.isEmpty)
                }
            }
            #endif
        }
        .navigationDestination(for: Route.self) { route in
            switch route {
            case .conversation(let item):
                ConversationDetailView(conversation: item) { acknowledgedID in
                    if let idx = conversations.firstIndex(where: { $0.id == acknowledgedID }) {
                        conversations[idx].unread = 0
                    }
                    Task { await uiState.refreshUnread(using: services) }
                }
            case .contacts:
                ContactsView(initialTab: .following)
            case .notifications(let kind):
                NotificationFeedView(kind: kind)
            }
        }
        .navigationDestination(item: $activeRoute) { route in
            switch route {
            case .conversation(let item):
                ConversationDetailView(conversation: item) { acknowledgedID in
                    if let idx = conversations.firstIndex(where: { $0.id == acknowledgedID }) {
                        conversations[idx].unread = 0
                    }
                    Task { await uiState.refreshUnread(using: services) }
                }
            case .contacts:
                ContactsView(initialTab: .following)
            case .notifications(let kind):
                NotificationFeedView(kind: kind)
            }
        }
        .confirmationDialog("已读全部消息", isPresented: $showReadAllConfirm, titleVisibility: .visible) {
            Button("全部标为已读") {
                Task { await markAllRead() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将当前列表中的所有未读私信标记为已读？")
        }
        .confirmationDialog("删除对话", item: $pendingDelete, titleVisibility: .visible) { item in
            Button("删除与「\(item.title)」的对话", role: .destructive) {
                Task { await remove(item) }
            }
            Button("取消", role: .cancel) {}
        }
        .refreshable { await loadInitial() }
        .task(id: services.accountGeneration) {
            await loadInitial()
        }
    }

    // MARK: - 顶部三列置顶大头像网格（带晕影与右上 45° 带描边蓝点）

    private var pinnedGrid: some View {
        let columns = [
            GridItem(.flexible(), spacing: 14, alignment: .top),
            GridItem(.flexible(), spacing: 14, alignment: .top),
            GridItem(.flexible(), spacing: 14, alignment: .top),
        ]
        return LazyVGrid(columns: columns, spacing: 18) {
            ForEach(pinnedConversations) { item in
                NavigationLink(value: Route.conversation(item)) {
                    PinnedAvatarTile(conversation: item)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("标为已读", systemImage: "checkmark.message") {
                        Task { await markRead(item) }
                    }
                    Button("取消置顶", systemImage: "pin.slash") {
                        Task { await togglePin(item) }
                    }
                    Button(item.isMuted ? "取消免打扰" : "免打扰", systemImage: item.isMuted ? "bell" : "bell.slash") {
                        Task { await toggleMute(item) }
                    }
                    Divider()
                    Button("删除对话", systemImage: "trash", role: .destructive) {
                        pendingDelete = item
                    }
                }
            }
        }
    }

    // MARK: - 消息列表单行（圆形头像 + 左侧未读蓝点 + 特别关注黄色胶囊）

    private func conversationRow(_ item: Conversation) -> some View {
        NavigationLink(value: Route.conversation(item)) {
            HStack(spacing: 12) {
                Circle()
                    .fill(item.unread > 0 && !item.isMuted ? Color.blue : Color.clear)
                    .frame(width: 9, height: 9)

                AvatarView(assetName: item.avatarURL?.absoluteString, size: 48)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if item.isSpecialFollow {
                            Text("特别关注")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.yellow, in: .capsule)
                        } else if let date = item.lastMessageAt {
                            Text(date, format: .relative(presentation: .named))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(item.lastMessage ?? "暂无消息")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)

                        Spacer(minLength: 4)

                        if item.isMuted {
                            Image(systemName: "bell.slash.fill")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        } else if item.unread > 0 {
                            Text(item.unread > 99 ? "99+" : "\(item.unread)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.blue, in: .capsule)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: - 右上角更多菜单

    private var moreMenu: some View {
        Menu {
            Button {
                showReadAllConfirm = true
            } label: {
                Label("已读全部", systemImage: "checkmark.circle")
            }

            Button {
                activeRoute = .contacts
            } label: {
                Label("通讯录", systemImage: "person.2")
            }

            Button {
                withAnimation(.snappy) {
                    isFilteringSystem.toggle()
                }
                if isFilteringSystem && systemNotifications.isEmpty {
                    Task { await loadSystemNotifications() }
                }
            } label: {
                Label(isFilteringSystem ? "查看全部消息" : "系统消息",
                      systemImage: isFilteringSystem ? "tray.full" : "bell.badge")
            }

            Divider()

            Button {
                activeRoute = .notifications(.replies)
            } label: {
                Label(badgeLabel("回复我的", count: uiState.inboxUnread?.replies), systemImage: "bubble.left")
            }

            Button {
                activeRoute = .notifications(.mentions)
            } label: {
                Label(badgeLabel("@我", count: uiState.inboxUnread?.mentions), systemImage: "at")
            }

            Button {
                activeRoute = .notifications(.likes)
            } label: {
                Label(badgeLabel("收到的赞", count: uiState.inboxUnread?.likes), systemImage: "heart")
            }
        } label: {
            Image(systemName: "ellipsis")
                .accessibilityLabel("更多消息选项")
        }
    }

    private func badgeLabel(_ title: String, count: Int?) -> String {
        if let count, count > 0 {
            return "\(title) (\(count))"
        }
        return title
    }

    // MARK: - 数据与操作

    private func loadInitial() async {
        state = .loading
        nextCursor = nil
        do {
            let page = try await services.inbox.conversations(after: nil)
            conversations = page.items
            nextCursor = page.next
            state = .loaded(conversations)
            await uiState.refreshUnread(using: services)
        } catch {
            state = .failed
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await services.inbox.conversations(after: cursor) {
            let existing = Set(conversations.map(\.id))
            conversations.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(conversations)
        }
    }

    private func loadSystemNotifications() async {
        if let page = try? await services.inbox.notifications(.system, after: nil) {
            systemNotifications = page.items
        }
    }

    private func markRead(_ item: Conversation) async {
        let seq = item.maxSeqno
        do {
            if seq > 0 {
                try await services.inbox.acknowledge(item.id, through: seq)
            } else {
                let page = try await services.inbox.messages(in: item.id, before: nil)
                if let latest = page.items.last?.sequence {
                    try await services.inbox.acknowledge(item.id, through: latest)
                }
            }
            if let idx = conversations.firstIndex(where: { $0.id == item.id }) {
                conversations[idx].unread = 0
            }
            await uiState.refreshUnread(using: services)
            uiState.showToast("已标为已读")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "标记已读失败"))
        }
    }

    private func markSelectedRead() async {
        let targets = conversations.filter { selectedIDs.contains($0.id) && $0.unread > 0 }
        for item in targets {
            if item.maxSeqno > 0 {
                try? await services.inbox.acknowledge(item.id, through: item.maxSeqno)
            }
            if let idx = conversations.firstIndex(where: { $0.id == item.id }) {
                conversations[idx].unread = 0
            }
        }
        selectedIDs.removeAll()
        #if os(iOS)
        editMode = .inactive
        #endif
        await uiState.refreshUnread(using: services)
        uiState.showToast("已标为已读")
    }

    private func markAllRead() async {
        let unreadList = conversations.filter { $0.unread > 0 }
        for item in unreadList {
            if item.maxSeqno > 0 {
                try? await services.inbox.acknowledge(item.id, through: item.maxSeqno)
            }
        }
        for idx in conversations.indices {
            conversations[idx].unread = 0
        }
        await uiState.refreshUnread(using: services)
        uiState.showToast("已将全部消息标为已读")
    }

    private func togglePin(_ item: Conversation) async {
        let target = !item.isPinned
        do {
            try await services.inbox.setPinned(target, conversation: item.id)
            if let idx = conversations.firstIndex(where: { $0.id == item.id }) {
                conversations[idx].isPinned = target
            }
            uiState.showToast(target ? "已置顶" : "已取消置顶")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "置顶操作失败"))
        }
    }

    private func toggleMute(_ item: Conversation) async {
        let target = !item.isMuted
        do {
            try await services.inbox.setMuted(target, talkerMID: item.id.mid)
            if let idx = conversations.firstIndex(where: { $0.id == item.id }) {
                conversations[idx].isMuted = target
            }
            uiState.showToast(target ? "已开启免打扰" : "已关闭免打扰")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "免打扰设置失败"))
        }
    }

    private func remove(_ item: Conversation) async {
        do {
            try await services.inbox.removeConversation(item.id)
            conversations.removeAll { $0.id == item.id }
            state = .loaded(conversations)
            uiState.showToast("已删除对话")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "删除失败"))
        }
    }
}

/// 置顶大头像项：大圆形头像 + 柔和晕影 + 名称 + 右上 45° 圆形边缘蓝色未读气泡（带浅/深色背景隔离描边）。
private struct PinnedAvatarTile: View {
    let conversation: Conversation
    private let avatarSize: CGFloat = 84

    var body: some View {
        let radius = avatarSize / 2
        let edgeOffset = radius * 0.7071 // cos(45°) = sin(45°)

        VStack(spacing: 8) {
            ZStack {
                AvatarView(assetName: conversation.avatarURL?.absoluteString, size: avatarSize)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                RadialGradient(
                                    colors: [.clear, .black.opacity(0.18)],
                                    center: .center,
                                    startRadius: radius * 0.65,
                                    endRadius: radius
                                ),
                                lineWidth: 6
                            )
                    }
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)

                if conversation.unread > 0 && !conversation.isMuted {
                    Circle()
                        .fill(Color.blue)
                        .frame(width: 14, height: 14)
                        .overlay {
                            Circle()
                                .stroke(Color(.systemBackground), lineWidth: 3)
                        }
                        .offset(x: edgeOffset, y: -edgeOffset)
                }
            }
            .frame(width: avatarSize, height: avatarSize)

            Text(conversation.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: avatarSize + 12)
        }
        .contentShape(.rect)
    }
}
