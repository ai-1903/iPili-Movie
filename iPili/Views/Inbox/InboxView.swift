import SwiftUI

/// 收件箱主页面（参考图 5 iOS 信息样式）：
/// - 单一导航路由回调（杜绝导航栈重入）
/// - 无置顶时消除顶部无意义留白
/// - 「系统消息」模式下将系统通知整合为单个可点击会话条目，分组名称为「系统消息」
/// - 双指下滑多选：左上角临时变为蓝色背景 checkmark（仅完成退出多选），底部左「已读」右「trash」删除。
struct InboxView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let onNavigate: (HomeDestination) -> Void

    @State private var conversations: [Conversation] = []
    @State private var latestSystemNotification: InboxNotification?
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
    @State private var showBatchDeleteConfirm = false
    @State private var showReadAllConfirm = false
    @State private var selectedPadConversation: Conversation? = nil

    private var isPadSplitLayout: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad
        #else
        false
        #endif
    }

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
        inboxRootContent
            .navigationTitle(isFilteringSystem ? "系统消息" : "消息")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbarVisibility(.hidden, for: .tabBar)
        .searchable(text: $searchText, prompt: "搜索消息")
        .scrollDismissesKeyboard(.immediately)
        #endif
        .toolbar {
            #if os(iOS)
            if isSelecting {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .confirm) {
                        exitSelectionMode()
                    }
                    .accessibilityLabel("完成选择")
                }
            }
            #endif

            ToolbarItem(placement: .topBarTrailing) {
                moreMenu
            }

            #if os(iOS)
            if isSelecting {
                // 多选底部栏：左「已读」、右「trash」删除
                ToolbarItem(placement: .bottomBar) {
                    Button("已读") {
                        Task { await markSelectedRead() }
                    }
                    .fontWeight(.semibold)
                    .disabled(selectedIDs.isEmpty)
                }
                ToolbarSpacer(.flexible, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) {
                    Button(role: .destructive) {
                        showBatchDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .tint(.red)
                    .disabled(selectedIDs.isEmpty)
                    .accessibilityLabel("删除所选会话")
                }
            } else {
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
            #endif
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
        .confirmationDialog("删除所选对话", isPresented: $showBatchDeleteConfirm, titleVisibility: .visible) {
            Button("删除选中的 \(Format.count(selectedIDs.count)) 个对话", role: .destructive) {
                Task { await removeSelected() }
            }
            Button("取消", role: .cancel) {}
        }
        .refreshable { await loadInitial() }
        .onChange(of: uiState.acknowledgedConversationIDs) { _, ids in
            guard !ids.isEmpty else { return }
            for idx in conversations.indices where ids.contains(conversations[idx].id) {
                conversations[idx].unread = 0
            }
        }
        .task(id: services.accountGeneration) {
            await loadInitial()
        }
    }

    // MARK: - 整合为单个会话的系统通知入口

    private var systemNotificationConsolidatedRow: some View {
        Button {
            onNavigate(.notifications(.system))
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill((uiState.inboxUnread?.system ?? 0) > 0 ? Color.blue : Color.clear)
                    .frame(width: 9, height: 9)

                ZStack {
                    Circle()
                        .fill(Color.blue.opacity(0.15))
                        .frame(width: 48, height: 48)
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.blue)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("系统通知")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let date = latestSystemNotification?.date {
                            Text(date, format: .relative(presentation: .named))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 6) {
                        let preview: String = {
                            if let latest = latestSystemNotification {
                                let parts = [latest.title, latest.summary].compactMap { $0 }.filter { !$0.isEmpty }
                                return parts.isEmpty ? "查看全部系统通知" : parts.joined(separator: "：")
                            }
                            return "点击查看 BiliBili 系统通知"
                        }()
                        Text(preview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)

                        Spacer(minLength: 4)

                        if let sysUnread = uiState.inboxUnread?.system, sysUnread > 0 {
                            Text(sysUnread > 99 ? "\(99.formatted())+" : sysUnread.formatted())
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.blue, in: .capsule)
                        }
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 单行会话及滑动操作

    private func conversationListItem(_ item: Conversation) -> some View {
        let isPadSelected = isPadSplitLayout && selectedPadConversation?.id == item.id
        let selectedIndex = isPadSplitLayout
            ? regularConversations.firstIndex(where: { $0.id == selectedPadConversation?.id })
            : nil
        let currentIndex = isPadSplitLayout
            ? regularConversations.firstIndex(where: { $0.id == item.id })
            : nil
        let hideTopSeparator = isPadSelected || (selectedIndex != nil && currentIndex == selectedIndex! + 1)
        let hideBottomSeparator = isPadSelected || (selectedIndex != nil && currentIndex == selectedIndex! - 1)

        return conversationRow(item)
            .tag(item.id)
            .listRowBackground(
                Group {
                    if isPadSelected {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.08))
                            .padding(.horizontal, 8)
                    } else {
                        Color.clear
                    }
                }
            )
            .listRowSeparator(hideTopSeparator ? .hidden : .visible, edges: .top)
            .listRowSeparator(hideBottomSeparator ? .hidden : .visible, edges: .bottom)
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

    // MARK: - 根视图（iPadOS 恒定双栏 / iPhone 单栏列表）

    @ViewBuilder
    private var inboxRootContent: some View {
        if isPadSplitLayout {
            padSplitContent
        } else {
            inboxListContent
        }
    }

    private var padSplitContent: some View {
        GeometryReader { geo in
            let leftWidth = min(330, max(260, geo.size.width * 0.35))
            HStack(spacing: 0) {
                inboxListContent
                    .frame(width: leftWidth)

                Divider()

                padDetailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private var padDetailPane: some View {
        if let active = selectedPadConversation {
            ConversationDetailView(conversation: active) { _ in
                if let idx = conversations.firstIndex(where: { $0.id == active.id }) {
                    conversations[idx].unread = 0
                }
            }
            .id(active.id)
        } else {
            ContentUnavailableView(
                "选择一个会话",
                systemImage: "bubble.left.and.bubble.right",
                description: Text("在左侧列表中选择聊天对象即可查看消息")
            )
        }
    }

    // MARK: - 左侧会话列表内容（iPadOS 与 iPhone 共用）

    private var inboxListContent: some View {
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

                if regularConversations.isEmpty && pinnedConversations.isEmpty && !isFilteringSystem {
                    ContentUnavailableView(
                        "暂无私信消息",
                        systemImage: "tray",
                        description: Text("收到私信后会显示在这里")
                    )
                    .listRowSeparator(.hidden)
                    .selectionDisabled(true)
                } else if isFilteringSystem {
                    // 系统消息模式：系统通知整合为一个独立会话入口，官号会话统一归入「系统消息」分组
                    Section("系统消息") {
                        systemNotificationConsolidatedRow
                            .selectionDisabled(true)

                        ForEach(regularConversations) { item in
                            conversationListItem(item)
                        }
                    }
                } else {
                    ForEach(regularConversations) { item in
                        conversationListItem(item)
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
            .contentMargins(.top, 0, for: .scrollContent)
            #if os(iOS)
            .environment(\.editMode, $editMode)
            #endif
        }
    }

    private func openConversation(_ item: Conversation) {
        if isPadSplitLayout {
            selectedPadConversation = item
        } else {
            onNavigate(.conversation(item))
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
                Button {
                    if !isSelecting {
                        openConversation(item)
                    }
                } label: {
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
        Button {
            if !isSelecting {
                openConversation(item)
            }
        } label: {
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
                        }
                    }
                }

                if !isSelecting && !isPadSplitLayout {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 4)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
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
                onNavigate(.contacts)
            } label: {
                Label("通讯录", systemImage: "person.2")
            }

            Button {
                withAnimation(.snappy) {
                    isFilteringSystem.toggle()
                }
                if isFilteringSystem && latestSystemNotification == nil {
                    Task { await loadSystemNotificationSummary() }
                }
            } label: {
                Label(isFilteringSystem ? "查看全部消息" : "系统消息",
                      systemImage: isFilteringSystem ? "tray.full" : "bell.badge")
            }

            Divider()

            Button {
                onNavigate(.notifications(.replies))
            } label: {
                Label(badgeLabel("回复我的", count: uiState.inboxUnread?.replies), systemImage: "bubble.left")
            }

            Button {
                onNavigate(.notifications(.mentions))
            } label: {
                Label(badgeLabel("@我", count: uiState.inboxUnread?.mentions), systemImage: "at")
            }

            Button {
                onNavigate(.notifications(.likes))
            } label: {
                Label(badgeLabel("收到的赞", count: uiState.inboxUnread?.likes), systemImage: "heart")
            }
        } label: {
            let count = uiState.inboxUnread?.interactionBadgeCount ?? 0
            Image(systemName: "ellipsis")
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(Format.count(count))
                            .font(.caption2.bold().monospacedDigit())
                            .padding(.horizontal, 4)
                            .background(.blue, in: .capsule)
                            .foregroundStyle(.white)
                            .fixedSize()
                            .offset(x: 9, y: -8)
                    }
                }
                .accessibilityLabel("更多消息选项")
                .accessibilityValue(count.formatted())
        }
    }

    private func badgeLabel(_ title: String, count: Int?) -> String {
        if let count, count > 0 {
            return "\(title) (\(Format.count(count)))"
        }
        return title
    }

    private func exitSelectionMode() {
        selectedIDs.removeAll()
        #if os(iOS)
        withAnimation(.snappy) {
            editMode = .inactive
        }
        #endif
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
            if isPadSplitLayout && selectedPadConversation == nil {
                selectedPadConversation = conversations.first(where: { !$0.isPinned }) ?? conversations.first
            }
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

    private func loadSystemNotificationSummary() async {
        if let page = try? await services.inbox.notifications(.system, after: nil) {
            latestSystemNotification = page.items.first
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
        exitSelectionMode()
        await uiState.refreshUnread(using: services)
        uiState.showToast("已标为已读")
    }

    private func removeSelected() async {
        let targets = conversations.filter { selectedIDs.contains($0.id) }
        var removedIDs: Set<Conversation.ID> = []
        for item in targets {
            if (try? await services.inbox.removeConversation(item.id)) != nil {
                removedIDs.insert(item.id)
            }
        }
        conversations.removeAll { removedIDs.contains($0.id) }
        state = .loaded(conversations)
        exitSelectionMode()
        if !removedIDs.isEmpty {
            uiState.showToast("已删除 \(Format.count(removedIDs.count)) 个对话")
        } else {
            uiState.showToast("删除对话失败")
        }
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
