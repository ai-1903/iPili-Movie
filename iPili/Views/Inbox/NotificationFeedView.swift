import SwiftUI

/// 回复我的 / @我 / 收到的赞 / 系统通知 子页面（支持分页与层级返回）：
/// - 系统通知（举报进展反馈 / 服务通知 / 登录操作通知等）采用淡灰无边框、符合 iOS 最小字体规范的结构化卡片。
struct NotificationFeedView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState: AppUIState?
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.openURL) private var openURL
    let kind: NotificationKind

    @State private var items: [InboxNotification] = []
    @State private var nextCursor: NotificationCursor?
    @State private var isLoadingMore = false
    @State private var state: LoadState<[InboxNotification]> = .loading
    @State private var safariURL: URL?

    var body: some View {
        LoadableContent(state: state, retry: { Task { await loadInitial() } }) { _ in
            if items.isEmpty {
                ContentUnavailableView("暂无\(kind.title)", systemImage: icon(for: kind))
            } else if kind == .system {
                systemNotificationsList
            } else {
                standardNotificationsList
            }
        }
        .navigationTitle(kind.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url)
                .ignoresSafeArea()
        }
        #endif
        .refreshable { await loadInitial() }
        .task(id: kind) { await loadInitial() }
    }

    private var systemNotificationsList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(items) { item in
                    StructuredSystemNoticeCard(
                        title: item.title,
                        bodyText: item.summary,
                        modules: [],
                        jumps: [],
                        date: item.date
                    ) { bvid, url in
                        openTarget(bvid: bvid, url: url, fallbackTitle: item.title)
                    }
                    .frame(maxWidth: .infinity)
                    .onAppear {
                        if item.id == items.last?.id, nextCursor != nil {
                            Task { await loadMore() }
                        }
                    }
                }

                if isLoadingMore {
                    ProgressView()
                        .padding(.vertical, 12)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var standardNotificationsList: some View {
        List {
            ForEach(items) { item in
                HStack(alignment: .top, spacing: 12) {
                    AvatarView(assetName: item.avatarURL?.absoluteString, size: 40)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.title)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if let date = item.date {
                                Text(date, format: .relative(presentation: .named))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let summary = item.summary, !summary.isEmpty {
                            Text(summary)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                        }
                    }
                }
                .padding(.vertical, 4)
                .onAppear {
                    if item.id == items.last?.id, nextCursor != nil {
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

    private func openTarget(bvid: String?, url: URL?, fallbackTitle: String) {
        if let bvid, !bvid.isEmpty {
            playerRouter.open(bvid: bvid, title: fallbackTitle)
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

    private func icon(for kind: NotificationKind) -> String {
        switch kind {
        case .replies: "bubble.left"
        case .mentions: "at"
        case .likes: "heart"
        case .system: "bell"
        }
    }

    private func loadInitial() async {
        state = .loading
        nextCursor = nil
        do {
            let page = try await services.inbox.notifications(kind, after: nil)
            items = page.items
            nextCursor = page.next
            state = .loaded(items)
            await uiState?.refreshUnread(using: services)
        } catch {
            state = .failed
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let cursor = nextCursor else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        if let page = try? await services.inbox.notifications(kind, after: cursor) {
            let existing = Set(items.map(\.id))
            items.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            nextCursor = page.next
            state = .loaded(items)
        }
    }
}
