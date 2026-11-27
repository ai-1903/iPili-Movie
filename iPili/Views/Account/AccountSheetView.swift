import SwiftUI

/// 已登录状态下的账号中心 Large Detent（参考图 3 Apple 账户页布局）。
struct AccountSheetView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    let profile: AccountProfile

    @State private var showSwitchAccountSheet = false
    @State private var showSignOutConfirm = false
    @State private var showGitHubSafari = false

    private enum Destination: Hashable {
        case settings
        case about
        case contacts(initialTab: ContactsView.Tab)
        case myDynamics
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    profileCard

                    statsBar

                    // Group 1: 切换账号、退出登录
                    groupedCard {
                        Button {
                            showSwitchAccountSheet = true
                        } label: {
                            groupRow(title: "切换账号", systemImage: "person.2.crop.square.stack", tint: .accentColor)
                        }
                        .buttonStyle(.plain)

                        Divider().padding(.leading, 52)

                        Button(role: .destructive) {
                            showSignOutConfirm = true
                        } label: {
                            groupRow(title: "退出登录", systemImage: "rectangle.portrait.and.arrow.right", tint: .red)
                        }
                        .buttonStyle(.plain)
                    }

                    // Group 2: 设置、关于、GitHub 项目
                    groupedCard {
                        NavigationLink(value: Destination.settings) {
                            groupRow(title: "设置", systemImage: "gearshape", tint: .accentColor, showChevron: true)
                        }
                        .buttonStyle(.plain)

                        Divider().padding(.leading, 52)

                        NavigationLink(value: Destination.about) {
                            groupRow(title: "关于", systemImage: "info.circle", tint: .accentColor, showChevron: true)
                        }
                        .buttonStyle(.plain)

                        Divider().padding(.leading, 52)

                        Button {
                            openGitHub()
                        } label: {
                            groupRow(title: "GitHub 项目", systemImage: "chevron.left.forwardslash.chevron.right", tint: .accentColor, showChevron: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.tv.fill")
                            .font(.subheadline)
                            .foregroundStyle(.pink)
                        Text("BiliBili 账户")
                            .font(.headline.weight(.semibold))
                            .fixedSize()
                    }
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .navigationDestination(for: Destination.self) { dest in
                switch dest {
                case .settings:
                    AccountSettingsView()
                case .about:
                    AccountAboutView()
                case .contacts(let initialTab):
                    ContactsView(initialTab: initialTab)
                case .myDynamics:
                    CreatorDynamicsView(mid: profile.mid, title: "我的动态")
                }
            }
            .task {
                _ = try? await services.account.refreshProfile()
            }
            .confirmationDialog("退出登录", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("退出当前账号", role: .destructive) {
                    Task {
                        await services.account.signOut()
                        dismiss()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("退出后将清除本机保存的当前账号登录凭据。")
            }
            .sheet(isPresented: $showSwitchAccountSheet) {
                AccountSwitcherSheetView {
                    showSwitchAccountSheet = false
                    dismiss()
                }
            }
            #if os(iOS)
            .sheet(isPresented: $showGitHubSafari) {
                SafariSheetView(url: BilibiliConstants.githubRepositoryURL)
                    .ignoresSafeArea()
            }
            #endif
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
    }

    // MARK: - 用户信息卡片（头像、用户名颜色、硬币与经验）

    private var profileCard: some View {
        HStack(spacing: 14) {
            AvatarView(assetName: profile.avatarURL?.absoluteString, size: 58)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(profile.name)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(usernameColor)
                        .lineLimit(1)

                    if let level = profile.level {
                        Text("LV\(level)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(.tertiarySystemFill), in: .capsule)
                    }
                }

                HStack(spacing: 14) {
                    Label(formattedCoins, systemImage: "b.circle")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Label(formattedExp, systemImage: "laurel.leading.laurel.trailing")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .labelStyle(.titleAndIcon)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
    }

    private var usernameColor: Color {
        switch profile.nameHighlight() {
        case .pink: .pink
        case .aprilFoolsGreen: .green
        case .normal: .primary
        }
    }

    private var formattedCoins: String {
        guard let coins = profile.coins else { return "--" }
        if coins.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(coins))
        }
        return String(format: "%.1f", coins)
    }

    private var formattedExp: String {
        guard let exp = profile.currentExp else { return "--" }
        return "\(exp)"
    }

    // MARK: - 三列分栏胶囊按钮（参考图 3 充值 / 兑换代码 / 赠送充值卡）

    private var statsBar: some View {
        HStack(spacing: 10) {
            NavigationLink(value: Destination.myDynamics) {
                statPillContent(
                    systemImage: "bubble.left.and.bubble.right",
                    count: profile.dynamicCount,
                    label: "动态"
                )
            }
            .buttonStyle(.plain)

            NavigationLink(value: Destination.contacts(initialTab: .following)) {
                statPillContent(
                    systemImage: "checkmark.seal",
                    count: profile.followingCount,
                    label: "关注"
                )
            }
            .buttonStyle(.plain)

            NavigationLink(value: Destination.contacts(initialTab: .fans)) {
                statPillContent(
                    systemImage: "heart.fill",
                    count: profile.followerCount,
                    label: "粉丝"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func statPill(systemImage: String, count: Int?, label: String) -> some View {
        Button {
            uiState.showToast("动态列表将在后续版本提供")
        } label: {
            statPillContent(systemImage: systemImage, count: count, label: label)
        }
        .buttonStyle(.plain)
    }

    private func statPillContent(systemImage: String, count: Int?, label: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            Text(count.map { Format.count($0) } ?? "--")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(count.map(String.init) ?? "未知")")
    }

    // MARK: - 分组卡片样式

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22, style: .continuous))
    }

    private func groupRow(title: String, systemImage: String, tint: Color, showChevron: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 26)
            Text(title)
                .font(.body)
                .foregroundStyle(tint == .red ? .red : .primary)
            Spacer()
            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(.rect)
    }

    private func openGitHub() {
        #if os(iOS)
        showGitHubSafari = true
        #else
        openURL(BilibiliConstants.githubRepositoryURL)
        #endif
    }
}

/// 切换账号弹窗：列出本地已登录保存的账号，支持一键切换、移除或新增账号登录。
private struct AccountSwitcherSheetView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(\.dismiss) private var dismiss

    let onAccountSwitched: () -> Void

    @State private var isSwitching = false
    @State private var showAddLogin = false

    var body: some View {
        NavigationStack {
            List {
                Section("已保存的账号") {
                    ForEach(services.account.savedAccounts) { item in
                        Button {
                            guard !item.isActive else { return }
                            Task { await switchTo(item.mid) }
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(assetName: item.avatarURL?.absoluteString, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text("UID \(item.mid)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if item.isActive {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .swipeActions(edge: .trailing) {
                            if !item.isActive {
                                Button("移除", role: .destructive) {
                                    Task { await services.account.removeSavedAccount(mid: item.mid) }
                                }
                            }
                        }
                    }
                }

                Section {
                    Button {
                        showAddLogin = true
                    } label: {
                        Label("登录其他账号", systemImage: "plus.circle")
                    }
                }
            }
            .navigationTitle("切换账号")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .disabled(isSwitching)
            .sheet(isPresented: $showAddLogin) {
                LoginSheetView()
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func switchTo(_ mid: Int) async {
        isSwitching = true
        defer { isSwitching = false }
        do {
            try await services.account.switchAccount(to: mid)
            await uiState.syncAccountSideEffects(using: services)
            uiState.showToast("已切换账号")
            onAccountSwitched()
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "切换账号失败"))
        }
    }
}

/// 账号设置页（含黑名单管理）。
struct AccountSettingsView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var blockedUsers: [BlockedUser] = []
    @State private var nextCursor: BlockedCursor?
    @State private var state: LoadState<[BlockedUser]> = .loading

    var body: some View {
        List {
            Section("黑名单管理") {
                switch state {
                case .loading:
                    ProgressView("加载黑名单...")
                case .failed:
                    Button("加载失败，点按重试") {
                        Task { await loadInitial() }
                    }
                case .loaded(let users) where users.isEmpty:
                    Text("暂无拉黑用户")
                        .foregroundStyle(.secondary)
                case .loaded(let users):
                    ForEach(users) { user in
                        HStack(spacing: 12) {
                            AvatarView(assetName: user.avatarURL?.absoluteString, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(user.name)
                                    .font(.body)
                                Text("UID \(user.mid)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("解除拉黑") {
                                Task {
                                    if await uiState.unblockUser(mid: user.mid, using: services) {
                                        blockedUsers.removeAll { $0.mid == user.mid }
                                        state = .loaded(blockedUsers)
                                    }
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .onAppear {
                            if user.id == users.last?.id, nextCursor != nil {
                                Task { await loadMore() }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("设置")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: services.accountGeneration) {
            await loadInitial()
        }
    }

    private func loadInitial() async {
        state = .loading
        nextCursor = nil
        do {
            let page = try await services.blocking.page(after: nil)
            blockedUsers = page.items
            nextCursor = page.next
            state = .loaded(blockedUsers)
        } catch {
            state = .failed
        }
    }

    private func loadMore() async {
        guard let cursor = nextCursor else { return }
        if let page = try? await services.blocking.page(after: cursor) {
            let existing = Set(blockedUsers.map(\.mid))
            blockedUsers.append(contentsOf: page.items.filter { !existing.contains($0.mid) })
            nextCursor = page.next
            state = .loaded(blockedUsers)
        }
    }
}

/// 关于页（GitHub 仓库在 iOS 上使用 Detent 样式的 SFSafariViewController 弹出）。
struct AccountAboutView: View {
    @Environment(\.openURL) private var openURL
    @State private var showGitHubSafari = false

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Image(systemName: "play.tv.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.pink)
                    Text("iPili")
                        .font(.title2.weight(.bold))
                    Text("原生 SwiftUI Bilibili 客户端")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            }

            Section {
                LabeledContent("版本", value: appVersion)
                LabeledContent("开源协议", value: "GPL-3.0")
                Button {
                    #if os(iOS)
                    showGitHubSafari = true
                    #else
                    openURL(BilibiliConstants.githubRepositoryURL)
                    #endif
                } label: {
                    HStack {
                        Text("GitHub 仓库")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "safari")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("关于")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showGitHubSafari) {
            SafariSheetView(url: BilibiliConstants.githubRepositoryURL)
                .ignoresSafeArea()
        }
        #endif
    }
}
