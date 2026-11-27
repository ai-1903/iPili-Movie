import SwiftUI

/// 通讯录页面（关注 / 粉丝列表，从收件箱「更多 -> 通讯录」或账号中心统计进入）。
struct ContactsView: View {
    enum Tab: String, CaseIterable, Hashable, Identifiable {
        case following = "我的关注"
        case fans = "我的粉丝"
        var id: String { rawValue }
    }

    @Environment(AppServices.self) private var services

    @State private var selectedTab: Tab
    @State private var users: [ContactUser] = []
    @State private var currentPage = 1
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var state: LoadState<[ContactUser]> = .loading
    @State private var searchText = ""

    init(initialTab: Tab = .following) {
        _selectedTab = State(initialValue: initialTab)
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
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
                if filteredUsers.isEmpty {
                    if searchText.isEmpty {
                        ContentUnavailableView("暂无\(selectedTab.rawValue)", systemImage: "person.2")
                    } else {
                        ContentUnavailableView.search(text: searchText)
                    }
                } else {
                    List {
                        ForEach(filteredUsers) { user in
                            HStack(spacing: 12) {
                                AvatarView(assetName: user.avatarURL?.absoluteString, size: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(user.name)
                                            .font(.body.weight(.semibold))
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
                            }
                            .padding(.vertical, 3)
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
        .navigationTitle("通讯录")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .searchable(text: $searchText, prompt: "搜索\(selectedTab.rawValue)")
        .scrollDismissesKeyboard(.immediately)
        #endif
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
                ? try await services.inbox.followings(page: 1)
                : try await services.inbox.fans(page: 1)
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
            ? try? await services.inbox.followings(page: next)
            : try? await services.inbox.fans(page: next)
        if let page {
            let existing = Set(users.map(\.id))
            users.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            currentPage = next
            hasMore = page.hasMore
            state = .loaded(users)
        }
    }
}
