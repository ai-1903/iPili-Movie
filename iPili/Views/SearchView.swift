//
//  SearchView.swift
//  iPili
//
//  未进入搜索结果时展示搜索热词、今日推荐（大家都在搜）与搜索历史（支持实时联想建议）；
//  搜索结果页支持顶部不置顶的左侧筛选 Detent 按钮与右侧连体「搜索类型」「排序」菜单。
//

import SwiftUI

struct SearchView: View {
    /// 当前搜索框中正在输入的文本（用于实时筛选历史记录与联想建议）。
    let draftQuery: String
    /// 已提交的关键词；空串表示尚未进入搜索结果页。
    let submittedQuery: String
    let historyStore: SearchHistoryStore
    let onSelectHistory: (String) -> Void

    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var filter = SearchFilterState()
    @State private var state: LoadState<SearchResultPayload> = .loading
    @State private var searchTask: Task<Void, Never>? = nil
    @State private var searchGeneration: Int = 0
    @State private var showFilterSheet = false
    @State private var safariURL: IdentifiableSearchURL?
    @State private var selectedCreator: SearchUserResult?
    @State private var selectedMemberRoute: MemberSpaceRoute?

    @State private var hotwords: [SearchHotwordItem] = []
    @State private var trendingItems: [SearchHotwordItem] = []
    @State private var suggestions: [String] = []
    @State private var didLoadDiscovery = false

    private var usesPhoneSearchToolbar: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    private var hasActiveFilters: Bool {
        let supportsSort = filter.category == .video || filter.category == .article
        return filter.category != .video || (supportsSort && filter.sort != .totalrank)
            || (filter.category == .video && filter.hasActiveDetailFilters)
    }

    private var searchTaskKey: String {
        "\(submittedQuery)|\(filter.category.rawValue)|\(filter.sort.rawValue)|\(filter.pubTime.rawValue)|\(filter.duration.rawValue)|\(filter.zone.rawValue)|\(Int(filter.customStartDate.timeIntervalSince1970))|\(Int(filter.customEndDate.timeIntervalSince1970))"
    }

    var body: some View {
        Group {
            if submittedQuery.isEmpty {
                discoveryAndHistoryView
            } else {
                searchResultsView
            }
        }
        .onChange(of: submittedQuery) { oldValue, newValue in
            if newValue.isEmpty && !oldValue.isEmpty {
                // 清空/退出搜索结果时重置筛选目标，避免离开再回来仍残留上次的分类或细粒度筛选导致「没有搜索结果」
                filter = SearchFilterState()
                searchTask?.cancel()
                searchTask = nil
                state = .loading
            }
        }
        .onChange(of: filter.category) { _, newCategory in
            if newCategory == .article && (filter.sort == .dm || filter.sort == .stow) {
                filter.sort = .totalrank
            }
        }
        .onChange(of: searchTaskKey, initial: true) { _, _ in
            triggerSearch()
        }
        .onDisappear {
            searchTask?.cancel()
            searchTask = nil
        }
        .task {
            guard !didLoadDiscovery else { return }
            didLoadDiscovery = true
            async let hot = SearchService.shared.fetchHotwords()
            async let trend = SearchService.shared.fetchTrendingRecommendations()
            hotwords = await hot
            trendingItems = await trend
        }
        .task(id: draftQuery) {
            let trimmed = draftQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, submittedQuery.isEmpty else {
                suggestions = []
                return
            }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            suggestions = await SearchService.shared.fetchSuggestions(term: trimmed)
        }
        .sheet(isPresented: $showFilterSheet) {
            if usesPhoneSearchToolbar {
                SearchFilterSheet(filter: $filter)
            } else {
                PadSearchFilterSheet(filter: $filter)
            }
        }
        #if os(iOS)
        .sheet(item: $safariURL) { wrapped in
            SafariSheetView(url: wrapped.url)
                .ignoresSafeArea()
                .presentationDetents([.large])
        }
        #endif
        .navigationDestination(item: $selectedCreator) { creator in
            MemberSpaceView(
                mid: creator.mid,
                initialName: creator.uname,
                initialFace: creator.avatarURL?.absoluteString
            )
        }
        .navigationDestination(item: $selectedMemberRoute) { route in
            MemberSpaceView(
                mid: route.mid,
                initialName: route.initialName,
                initialFace: route.initialFace
            )
        }
        .toolbarVisibility(submittedQuery.isEmpty ? .automatic : .visible, for: .navigationBar)
        .toolbar {
            if !submittedQuery.isEmpty && usesPhoneSearchToolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showFilterSheet = true
                    } label: {
                        Label("筛选", systemImage: filter.hasActiveDetailFilters
                              ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                    }
                    .disabled(filter.category != .video)
                    .accessibilityIdentifier("search.filters")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("排序", selection: $filter.sort) {
                            ForEach(SearchSortOrder.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("排序", systemImage: "arrow.up.arrow.down")
                    }
                    .disabled(filter.category != .video && filter.category != .article)
                    .accessibilityIdentifier("search.sort")
                    Menu {
                        Picker("类型", selection: $filter.category) {
                            ForEach(SearchCategory.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Label("类型", systemImage: "square.grid.2x2")
                    }
                    .accessibilityIdentifier("search.category")
                }
            } else if !submittedQuery.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showFilterSheet = true
                    } label: {
                        Label("筛选", systemImage: hasActiveFilters
                              ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                    }
                    .accessibilityIdentifier("search.filters")
                }
            }
        }
    }

    // MARK: - 搜索前：搜索建议 / 搜索热词 / 今日推荐 / 历史记录（一律单行 + 统一圆角矩形图标）

    @ViewBuilder
    private var discoveryAndHistoryView: some View {
        let filteredHistory = historyStore.filteredItems(matching: draftQuery)
        let trimmedDraft = draftQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        List {
            if !trimmedDraft.isEmpty && !suggestions.isEmpty {
                Section("搜索建议") {
                    ForEach(suggestions, id: \.self) { term in
                        Button {
                            KeyboardHelper.dismiss()
                            onSelectHistory(term)
                        } label: {
                            unifiedSearchRow(title: term) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                }
            }

            if trimmedDraft.isEmpty && services.settings.preferences.showHotwords && !hotwords.isEmpty {
                Section("搜索热词") {
                    ForEach(hotwords.prefix(10)) { item in
                        Button {
                            KeyboardHelper.dismiss()
                            onSelectHistory(item.keyword)
                        } label: {
                            unifiedSearchRow(title: item.showName) {
                                Image(systemName: "flame.fill")
                                    .foregroundStyle(.orange)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                }
            }

            if trimmedDraft.isEmpty && services.settings.preferences.showTrendingSearch && !trendingItems.isEmpty {
                Section("今日推荐") {
                    ForEach(trendingItems.prefix(10)) { item in
                        Button {
                            KeyboardHelper.dismiss()
                            onSelectHistory(item.keyword)
                        } label: {
                            unifiedSearchRow(title: item.showName) {
                                trendingIcon(for: item.badge)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }
                }
            }

            if !filteredHistory.isEmpty {
                Section("搜索历史") {
                    ForEach(filteredHistory) { item in
                        Button {
                            KeyboardHelper.dismiss()
                            onSelectHistory(item.query)
                        } label: {
                            unifiedSearchRow(title: item.query, isPinned: item.isPinned) {
                                Image(systemName: "clock")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                withAnimation { historyStore.delete(item) }
                            } label: {
                                Label("删除", systemImage: "trash")
                            }

                            Button {
                                withAnimation { historyStore.togglePin(item) }
                            } label: {
                                Label(item.isPinned ? "取消置顶" : "置顶",
                                      systemImage: item.isPinned ? "pin.slash" : "pin")
                            }
                            .tint(.orange)
                        }
                    }
                }
            } else if trimmedDraft.isEmpty && hotwords.isEmpty && trendingItems.isEmpty {
                ContentUnavailableView(
                    "搜索视频",
                    systemImage: "magnifyingglass",
                    description: Text("输入关键词，点按键盘上的“搜索”提交")
                )
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.immediately)
    }

    private func unifiedSearchRow<Icon: View>(
        title: String,
        isPinned: Bool = false,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        HStack(spacing: 12) {
            icon()
                .font(.system(size: 16, weight: .medium))
                .frame(width: 34, height: 34)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))

            Text(title)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            if isPinned {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func trendingIcon(for badge: SearchHotwordItem.BadgeKind) -> some View {
        switch badge {
        case .hot:
            Image(systemName: "flame.fill")
                .foregroundStyle(.red)
        case .topic:
            Image(systemName: "bubble.fill")
                .foregroundStyle(.pink)
        case .newRecommend:
            Image(systemName: "plus.circle.dashed")
                .foregroundStyle(.blue)
        case .normal:
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - 搜索结果页（含不置顶筛选栏 + 6 类结果渲染）

    private var searchResultsView: some View {
        LoadableContent(state: state, retry: { Task { await performSearch() } }) { payload in
            List {
                switch payload {
                case .videos(let videos):
                    let visible = videos.filter {
                        !uiState.blockedMIDs.contains($0.owner.mid)
                            && !services.settings.blocks($0.owner.name, in: .creators)
                    }
                    if visible.isEmpty {
                        emptyResultRow
                    } else {
                        ForEach(visible) { video in
                            Button {
                                KeyboardHelper.dismiss()
                                playerRouter.open(video)
                            } label: {
                                VideoRow(video: video)
                                    .padding(8)
                                    .background(Color(.systemBackground), in: .rect(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contextMenu {
                                VideoContextMenu(
                                    video: video,
                                    onWatchLater: {
                                        Task { await uiState.addWatchLater(video: video, using: services) }
                                    },
                                    onOpenProfile: {
                                        KeyboardHelper.dismiss()
                                        selectedMemberRoute = MemberSpaceRoute(
                                            mid: video.owner.mid,
                                            initialName: video.owner.name,
                                            initialFace: video.owner.face
                                        )
                                    },
                                    onBlock: {
                                        Task {
                                            await uiState.blockUser(
                                                mid: video.owner.mid,
                                                name: video.owner.name,
                                                using: services
                                            )
                                        }
                                    }
                                )
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                            .accessibilityIdentifier("search.result.video")
                        }
                    }

                case .pgc(let items):
                    pgcRows(items)
                case .live(let items):
                    liveRows(items)
                case .users(let items):
                    usersRows(items)
                case .articles(let items):
                    articlesRows(items)
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    @ViewBuilder
    private func pgcRows(_ items: [SearchPGCResult]) -> some View {
        if items.isEmpty {
            emptyResultRow
        } else {
            ForEach(items) { item in
                Button {
                    KeyboardHelper.dismiss()
                    uiState.presentedProgramSeasonID = item.seasonID
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        BilibiliImage(source: item.coverURL?.absoluteString) {
                            RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemFill))
                        }
                        .aspectRatio(3.0 / 4.0, contentMode: .fill)
                        .frame(width: 78, height: 104)
                        .clipShape(.rect(cornerRadius: 10, style: .continuous))

                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            HStack(spacing: 6) {
                                Text(item.seasonTypeName)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color(.tertiarySystemFill), in: .capsule)
                                if !item.areas.isEmpty {
                                    Text(item.areas)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                if let score = item.score {
                                    Text(score)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.orange)
                                }
                            }
                            if !item.indexShow.isEmpty {
                                Text(item.indexShow)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.result.pgc")
            }
        }
    }

    @ViewBuilder
    private func liveRows(_ items: [SearchLiveResult]) -> some View {
        if items.isEmpty {
            emptyResultRow
        } else {
            ForEach(items) { room in
                Button {
                    KeyboardHelper.dismiss()
                    if let url = URL(string: "https://live.bilibili.com/\(room.roomID)") {
                        safariURL = IdentifiableSearchURL(url: url)
                    }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        CoverView(assetName: room.coverURL?.absoluteString)
                            .frame(width: 136)
                            .overlay(alignment: .topLeading) {
                                if room.isLive {
                                    Text("直播中")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.pink, in: .capsule)
                                        .padding(6)
                                }
                            }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(room.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Text(room.uname)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("\(room.areaName) · \(Format.count(room.online)) 人气")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.result.live")
            }
        }
    }

    @ViewBuilder
    private func usersRows(_ items: [SearchUserResult]) -> some View {
        if items.isEmpty {
            emptyResultRow
        } else {
            ForEach(items) { user in
                Button {
                    KeyboardHelper.dismiss()
                    selectedCreator = user
                } label: {
                    HStack(spacing: 12) {
                        AvatarView(assetName: user.avatarURL?.absoluteString, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Text(user.uname)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                OfficialVerifyBadge(kind: user.verify)
                            }
                            Text("粉丝 \(Format.count(user.fans)) · 投稿 \(user.videos)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !user.sign.isEmpty {
                                Text(user.sign)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.result.user")
            }
        }
    }

    @ViewBuilder
    private func articlesRows(_ items: [SearchArticleResult]) -> some View {
        if items.isEmpty {
            emptyResultRow
        } else {
            ForEach(items) { article in
                Button {
                    KeyboardHelper.dismiss()
                    if let url = URL(string: "https://www.bilibili.com/read/cv\(article.id)") {
                        safariURL = IdentifiableSearchURL(url: url)
                    }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        if let cover = article.coverURL {
                            CoverView(assetName: cover.absoluteString)
                                .frame(width: 112)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(article.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            if !article.desc.isEmpty {
                                Text(article.desc)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Text("\(article.authorName) · \(Format.count(article.views)) 阅读 · \(Format.count(article.likes)) 赞")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.result.article")
            }
        }
    }

    private var emptyResultRow: some View {
        ContentUnavailableView.search(text: submittedQuery)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    private func triggerSearch() {
        searchTask?.cancel()
        searchTask = nil
        let query = submittedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            state = .loading
            return
        }
        let currentFilter = filter
        searchGeneration &+= 1
        let gen = searchGeneration
        state = .loading
        searchTask = Task {
            do {
                let payload = try await SearchService.shared.search(keyword: query, filter: currentFilter, page: 1)
                guard !Task.isCancelled, gen == searchGeneration else { return }
                state = .loaded(payload)
            } catch {
                guard !Task.isCancelled, !isCancellationError(error), gen == searchGeneration else { return }
                state = .failed
            }
        }
    }

    private func performSearch() async {
        triggerSearch()
    }
}

// MARK: - 搜索筛选 Medium Detent（发布时间含自定义日期波轮、内容时长、内容分区）

private struct SearchFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: SearchFilterState

    @State private var draft: SearchFilterState
    @State private var pubTimeExpanded = true
    @State private var durationExpanded = true
    @State private var zoneExpanded = false
    @State private var activeDatePicker: DatePickerTarget?

    private enum DatePickerTarget: Identifiable {
        case start
        case end
        var id: String { self == .start ? "start" : "end" }
        var title: String { self == .start ? "选择开始日期" : "选择结束日期" }
    }

    init(filter: Binding<SearchFilterState>) {
        _filter = filter
        _draft = State(initialValue: filter.wrappedValue)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DisclosureGroup("发布时间", isExpanded: $pubTimeExpanded) {
                        ForEach(SearchPubTimePreset.allCases) { preset in
                            Button {
                                draft.pubTime = preset
                            } label: {
                                HStack {
                                    Text(preset.label)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if draft.pubTime == preset {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                            .fontWeight(.semibold)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        if draft.pubTime == .custom {
                            Button {
                                activeDatePicker = .start
                            } label: {
                                HStack {
                                    Text("开始日期")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(draft.customStartDate.formatted(date: .numeric, time: .omitted))
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)

                            Button {
                                activeDatePicker = .end
                            } label: {
                                HStack {
                                    Text("结束日期")
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(draft.customEndDate.formatted(date: .numeric, time: .omitted))
                                        .foregroundStyle(.primary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    DisclosureGroup("内容时长", isExpanded: $durationExpanded) {
                        ForEach(SearchDurationFilter.allCases) { item in
                            Button {
                                draft.duration = item
                            } label: {
                                HStack {
                                    Text(item.label)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if draft.duration == item {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                            .fontWeight(.semibold)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section {
                    DisclosureGroup("内容分区", isExpanded: $zoneExpanded) {
                        ForEach(SearchZoneFilter.allCases) { item in
                            Button {
                                draft.zone = item
                            } label: {
                                HStack {
                                    Text(item.label)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if draft.zone == item {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                            .fontWeight(.semibold)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("筛选条件")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("重置") {
                        draft.pubTime = .all
                        draft.duration = .all
                        draft.zone = .all
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        filter = draft
                        dismiss()
                    }
                }
            }
            .sheet(item: $activeDatePicker) { target in
                NavigationStack {
                    DatePicker(
                        target.title,
                        selection: target == .start ? $draft.customStartDate : $draft.customEndDate,
                        in: ...Date(),
                        displayedComponents: .date
                    )
                    #if os(iOS)
                    .datePickerStyle(.wheel)
                    #endif
                    .labelsHidden()
                    .padding()
                    .navigationTitle(target.title)
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") { activeDatePicker = nil }
                        }
                    }
                }
                .presentationDetents([.height(320)])
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct PadSearchFilterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var filter: SearchFilterState
    @State private var draft: SearchFilterState
    @State private var showsDateWheels = false

    init(filter: Binding<SearchFilterState>) {
        _filter = filter
        var initial = filter.wrappedValue
        let start = min(initial.customStartDate, initial.customEndDate, Date())
        initial.customEndDate = min(max(initial.customStartDate, initial.customEndDate), Date())
        initial.customStartDate = start
        _draft = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("搜索类型", selection: $draft.category) {
                        ForEach(SearchCategory.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("搜索排列", selection: $draft.sort) {
                        ForEach(SearchSortOrder.allCases) { Text($0.label).tag($0) }
                    }
                    .disabled(draft.category != .video && draft.category != .article)
                }

                Section("日期") {
                    Picker("发布时间", selection: $draft.pubTime) {
                        ForEach(SearchPubTimePreset.allCases) { Text($0.label).tag($0) }
                    }
                    DisclosureGroup("起止日期", isExpanded: $showsDateWheels) {
                        VStack(alignment: .leading) {
                            Text("开始日期").font(.subheadline)
                            DatePicker("开始日期", selection: $draft.customStartDate,
                                       in: ...draft.customEndDate, displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.wheel)
                                .frame(maxWidth: .infinity)
                            Text("结束日期").font(.subheadline)
                            DatePicker("结束日期", selection: $draft.customEndDate,
                                       in: draft.customStartDate...max(draft.customStartDate, Date()),
                                       displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.wheel)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .disabled(draft.category != .video)

                Section("搜索筛选") {
                    Picker("内容时长", selection: $draft.duration) {
                        ForEach(SearchDurationFilter.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("内容分区", selection: $draft.zone) {
                        ForEach(SearchZoneFilter.allCases) { Text($0.label).tag($0) }
                    }
                }
                .disabled(draft.category != .video)
            }
            .pickerStyle(.navigationLink)
            .navigationTitle("筛选条件")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: showsDateWheels) { _, expanded in
                if expanded { draft.pubTime = .custom }
            }
            .onChange(of: draft.pubTime) { _, preset in
                showsDateWheels = preset == .custom
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("重置") {
                        draft = SearchFilterState()
                        showsDateWheels = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        filter = draft
                        dismiss()
                    }
                }
            }
        }
        .presentationSizing(.form)
        .presentationDetents([.medium, .large])
    }
}

private struct IdentifiableSearchURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
