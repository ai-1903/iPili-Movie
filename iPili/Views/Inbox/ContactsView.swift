import SwiftUI

/// 通讯录页面（关注 / 粉丝列表，支持本人通讯录及任意 UP 主的公开关注/粉丝列表，点击可进入用户主页）。
struct ContactsView: View {
    enum Tab: String, CaseIterable, Hashable, Identifiable {
        case following = "关注"
        case fans = "粉丝"
        var id: String { rawValue }
    }

    @Environment(AppServices.self) private var services

    let targetMID: Int?
    let targetName: String?

    @State private var selectedTab: Tab
    @State private var users: [ContactUser] = []
    @State private var currentPage = 1
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var state: LoadState<[ContactUser]> = .loading
    @State private var searchText = ""
    @State private var selectedMember: MemberSpaceRoute?

    init(initialTab: Tab = .following, targetMID: Int? = nil, targetName: String? = nil) {
        self.targetMID = targetMID
        self.targetName = targetName
        _selectedTab = State(initialValue: initialTab)
    }

    private func tabLabel(for tab: Tab) -> String {
        if targetMID == nil {
            return tab == .following ? "我的关注" : "我的粉丝"
        }
        return tab.rawValue
    }

    private var pageTitle: String {
        if let targetName, !targetName.isEmpty {
            return "\(targetName) 的关系"
        }
        return "通讯录"
    }

    private var filteredUsers: [ContactUser] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return users }
        return users.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
                || $0.sign.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("通讯录分类", selection: $selectedTab) {
                ForEach(Tab.allCases) { tab in
                    Text(tabLabel(for: tab)).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
                if filteredUsers.isEmpty {
                    if searchText.isEmpty {
                        ContentUnavailableView("暂无\(tabLabel(for: selectedTab))", systemImage: "person.2")
                    } else {
                        ContentUnavailableView.search(text: searchText)
                    }
                } else {
                    List {
                        ForEach(filteredUsers) { user in
                            Button {
                                selectedMember = MemberSpaceRoute(
                                    mid: user.mid,
                                    initialName: user.name,
                                    initialFace: user.avatarURL?.absoluteString
                                )
                            } label: {
                                HStack(spacing: 12) {
                                    AvatarView(assetName: user.avatarURL?.absoluteString, size: 44)
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(user.name)
                                                .font(.body.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if user.isSpecialFollow {
                                                Text("特别关注")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(.black)
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2)
                                                    .background(Color.yellow, in: .capsule)
                                            }
                                        }
                                        if !user.sign.isEmpty {
                                            Text(user.sign)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.vertical, 3)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if searchText.isEmpty, user.id == users.last?.id, hasMore {
                                    Task { await loadMore() }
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
                        }
                    }
                    .listStyle(.plain)
                }
            }
        }
        .navigationTitle(pageTitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .searchable(text: $searchText, prompt: "搜索\(tabLabel(for: selectedTab))")
        .scrollDismissesKeyboard(.immediately)
        #endif
        .navigationDestination(item: $selectedMember) { route in
            MemberSpaceView(
                mid: route.mid,
                initialName: route.initialName,
                initialFace: route.initialFace
            )
        }
        .task(id: selectedTab) {
            await loadInitial()
        }
    }

    private func loadInitial() async {
        state = .loading
        currentPage = 1
        hasMore = false
        do {
            let page = selectedTab == .following
                ? try await services.inbox.followings(mid: targetMID, page: 1)
                : try await services.inbox.fans(mid: targetMID, page: 1)
            users = page.items
            hasMore = page.hasMore
            state = .loaded(users)
        } catch {
            state = .failed
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = currentPage + 1
        let page = selectedTab == .following
            ? try? await services.inbox.followings(mid: targetMID, page: next)
            : try? await services.inbox.fans(mid: targetMID, page: next)
        if let page {
            let existing = Set(users.map(\.id))
            users.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            currentPage = next
            hasMore = page.hasMore
            state = .loaded(users)
        }
    }
}
