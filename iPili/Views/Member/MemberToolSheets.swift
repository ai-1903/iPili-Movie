//
//  MemberToolSheets.swift
//  iPili
//
//  用户主页附属功能页与弹窗（参考 PiliPlus）：
//  - MemberSearchView（空间内视频 & 动态双栏搜索）
//  - MemberWebArchiveView（右上角「网页投稿」，WBI 分区筛选 + 排序）
//  - MemberReportSheet（举报 UP 主表单）
//  - MemberFollowGroupSheet（设置关注分组 & 新建分组）
//  - MemberGuardAndChargeSheet（大航海舰队列表 & 充电排行榜）
//  - MemberReserveSheet（预约活动管理）
//  - MemberAudioSheetView（轻量音频播放器）
//

import AVFoundation
import SwiftUI

// MARK: - 空间内搜索（视频 & 动态，参照 PiliPlus `member_search`）

struct MemberSearchView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case video = "视频"
        case dynamic = "动态"
        var id: String { rawValue }
    }

    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    let mid: Int
    let username: String
    var onOpenVideo: ((String, String) -> Void)? = nil

    @State private var query = ""
    @State private var submitted = ""
    @State private var selectedTab: Tab = .video

    @State private var videos: [SpaceArchiveItem] = []
    @State private var videoCount: Int?
    @State private var videoPage = 1
    @State private var videoHasMore = false
    @State private var isLoadingVideos = false

    @State private var dynamics: [DynamicPost] = []
    @State private var dynamicCount: Int?
    @State private var dynamicPage = 1
    @State private var dynamicOffset: String?
    @State private var dynamicHasMore = false
    @State private var isLoadingDynamics = false

    @State private var favoriteTarget: VideoKey?
    @State private var lightboxPayload: ImageLightboxPayload?
    @State private var safariURL: URL?

    var body: some View {
        VStack(spacing: 0) {
            if !submitted.isEmpty {
                Picker("空间搜索分类", selection: $selectedTab) {
                    Text(videoCount.map { "视频 \(Format.count($0))" } ?? "视频").tag(Tab.video)
                    Text(dynamicCount.map { "动态 \(Format.count($0))" } ?? "动态").tag(Tab.dynamic)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }

            if submitted.isEmpty {
                ContentUnavailableView(
                    "搜索「\(username)」",
                    systemImage: "magnifyingglass",
                    description: Text("输入关键词搜索该 UP 主的视频投稿与动态")
                )
            } else if selectedTab == .video {
                videoResultsList
            } else {
                dynamicResultsList
            }
        }
        .navigationTitle("搜索 \(username)")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
        .searchable(text: $query, prompt: "搜索视频或动态")
        .onSubmit(of: .search) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            submitted = trimmed
            Task { await performSearch(keyword: trimmed) }
        }
        .onChange(of: query) { _, newValue in
            if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                submitted = ""
                videos = []
                dynamics = []
                videoCount = nil
                dynamicCount = nil
            }
        }
        .sheet(item: $favoriteTarget) { key in
            FavoriteFoldersSheet(videoKey: key, services: services) { _ in
                uiState.showToast("收藏已更新")
            }
        }
        .imageLightbox(item: $lightboxPayload)
        #if os(iOS)
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url).ignoresSafeArea()
        }
        #endif
    }

    @ViewBuilder
    private var videoResultsList: some View {
        if isLoadingVideos && videos.isEmpty {
            ProgressView("搜索视频中...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if videos.isEmpty {
            ContentUnavailableView.search(text: submitted)
        } else {
            List {
                ForEach(videos) { item in
                    Button {
                        openVideo(bvid: item.bvid, title: item.title)
                    } label: {
                        MemberVideoListRow(item: item)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if let key = item.videoKey {
                            Button {
                                Task { await uiState.addWatchLater(videoKey: key, using: services) }
                            } label: {
                                Label("稍后再看", systemImage: "clock.badge")
                            }
                            .tint(.blue)

                            Button {
                                uiState.requireLogin(services: services) {
                                    favoriteTarget = key
                                }
                            } label: {
                                Label("收藏", systemImage: "star")
                            }
                            .tint(.orange)
                        }
                    }
                    .onAppear {
                        if item.id == videos.last?.id, videoHasMore, !isLoadingVideos {
                            Task { await loadMoreVideos() }
                        }
                    }
                }
                if isLoadingVideos {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    private var dynamicResultsList: some View {
        if isLoadingDynamics && dynamics.isEmpty {
            ProgressView("搜索动态中...")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if dynamics.isEmpty {
            ContentUnavailableView.search(text: submitted)
        } else {
            List {
                ForEach(dynamics) { post in
                    DynamicXPostRow(
                        post: post,
                        onTapVideo: { bvid, title in openVideo(bvid: bvid, title: title) },
                        onTapBangumi: { epID, seasonID, title in
                            if let epID, epID > 0 {
                                playerRouter.openPGC(seasonID: seasonID, episodeID: epID, title: title)
                            }
                        },
                        onTapLink: { url in safariURL = url },
                        onTapImages: { urls, idx in lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: idx) },
                        onTapComment: {},
                        onToggleLike: {}
                    )
                    .listRowInsets(EdgeInsets())
                    .onAppear {
                        if post.id == dynamics.last?.id, dynamicHasMore, !isLoadingDynamics {
                            Task { await loadMoreDynamics() }
                        }
                    }
                }
                if isLoadingDynamics {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
        }
    }

    private func openVideo(bvid: String, title: String) {
        if let onOpenVideo {
            onOpenVideo(bvid, title)
        } else {
            playerRouter.open(bvid: bvid, title: title)
        }
    }

    private func performSearch(keyword: String) async {
        guard let member = services.member else { return }
        isLoadingVideos = true
        isLoadingDynamics = true
        videoPage = 1
        dynamicPage = 1
        dynamicOffset = nil

        async let videoTask = try? await member.fetchWebArchive(
            mid: mid, tid: 0, specialType: nil, keyword: keyword, order: .pubdate, page: 1
        )
        async let dynTask = try? await member.searchMemberDynamics(
            mid: mid, keyword: keyword, page: 1, offset: nil
        )

        if let vRes = await videoTask {
            videos = vRes.items
            videoCount = vRes.totalCount
            videoHasMore = vRes.hasMore
        } else {
            videos = []
            videoCount = 0
            videoHasMore = false
        }
        isLoadingVideos = false

        if let dRes = await dynTask {
            dynamics = dRes.items
            dynamicCount = dRes.total ?? dRes.items.count
            dynamicOffset = dRes.nextOffset
            dynamicHasMore = dRes.hasMore
        } else {
            dynamics = []
            dynamicCount = 0
            dynamicHasMore = false
        }
        isLoadingDynamics = false
    }

    private func loadMoreVideos() async {
        guard let member = services.member, !submitted.isEmpty else { return }
        isLoadingVideos = true
        defer { isLoadingVideos = false }
        let next = videoPage + 1
        if let res = try? await member.fetchWebArchive(
            mid: mid, tid: 0, specialType: nil, keyword: submitted, order: .pubdate, page: next
        ) {
            let existing = Set(videos.map(\.id))
            videos.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            videoPage = next
            videoHasMore = res.hasMore
        }
    }

    private func loadMoreDynamics() async {
        guard let member = services.member, !submitted.isEmpty else { return }
        isLoadingDynamics = true
        defer { isLoadingDynamics = false }
        let next = dynamicPage + 1
        if let res = try? await member.searchMemberDynamics(
            mid: mid, keyword: submitted, page: next, offset: dynamicOffset
        ) {
            let existing = Set(dynamics.map(\.id))
            dynamics.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            dynamicPage = next
            dynamicOffset = res.nextOffset
            dynamicHasMore = res.hasMore
        }
    }
}

// MARK: - 网页投稿页（右上角 Menu「网页投稿」，参照 PiliPlus `member_video_web`）

struct MemberWebArchiveView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    let mid: Int
    let username: String
    var onOpenVideo: ((String, String) -> Void)? = nil

    @State private var selectedTID = 0
    @State private var selectedOrder: WebArchiveOrder = .pubdate
    @State private var tags: [WebArchiveTag] = []
    @State private var items: [SpaceArchiveItem] = []
    @State private var totalCount = 0
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var state: LoadState<[SpaceArchiveItem]> = .loading
    @State private var favoriteTarget: VideoKey?

    private var reloadKey: String { "\(mid)-\(selectedTID)-\(selectedOrder.rawValue)" }

    var body: some View {
        VStack(spacing: 0) {
            if !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(tags) { tag in
                            Button {
                                selectedTID = tag.tid
                            } label: {
                                Text("\(tag.name) \(Format.count(tag.count))")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selectedTID == tag.tid ? .white : .primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        selectedTID == tag.tid ? Color.accentColor : Color.platformSecondaryFill,
                                        in: .capsule
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                Divider()
            }

            LoadableContent(state: state, retry: { Task { await loadInitial() } }) { list in
                if list.isEmpty {
                    ContentUnavailableView("暂无投稿视频", systemImage: "film")
                } else {
                    List {
                        ForEach(list) { item in
                            Button {
                                if let onOpenVideo {
                                    onOpenVideo(item.bvid, item.title)
                                } else {
                                    playerRouter.open(bvid: item.bvid, title: item.title)
                                }
                            } label: {
                                MemberVideoListRow(item: item)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if let key = item.videoKey {
                                    Button {
                                        Task { await uiState.addWatchLater(videoKey: key, using: services) }
                                    } label: {
                                        Label("稍后再看", systemImage: "clock.badge")
                                    }
                                    .tint(.blue)

                                    Button {
                                        uiState.requireLogin(services: services) {
                                            favoriteTarget = key
                                        }
                                    } label: {
                                        Label("收藏", systemImage: "star")
                                    }
                                    .tint(.orange)
                                }
                            }
                            .onAppear {
                                if item.id == list.last?.id, hasMore, !isLoadingMore {
                                    Task { await loadMore() }
                                }
                            }
                        }

                        if isLoadingMore {
                            HStack { Spacer(); ProgressView(); Spacer() }
                                .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .refreshable { await loadInitial(showLoading: false) }
                }
            }
        }
        .navigationTitle("\(username) 的网页投稿")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
        .toolbar {
            ToolbarItem(placement: .adaptiveTrailing) {
                Menu {
                    ForEach(WebArchiveOrder.allCases) { order in
                        Button {
                            selectedOrder = order
                        } label: {
                            if selectedOrder == order {
                                Label(order.label, systemImage: "checkmark")
                            } else {
                                Text(order.label)
                            }
                        }
                    }
                } label: {
                    Label(selectedOrder.label, systemImage: "arrow.up.arrow.down")
                }
            }
        }
        .sheet(item: $favoriteTarget) { key in
            FavoriteFoldersSheet(videoKey: key, services: services) { _ in
                uiState.showToast("收藏已更新")
            }
        }
        .task(id: reloadKey) {
            await loadInitial()
        }
    }

    private func loadInitial(showLoading: Bool = true) async {
        guard let member = services.member else { state = .failed; return }
        if showLoading { state = .loading }
        page = 1
        do {
            let res = try await member.fetchWebArchive(
                mid: mid, tid: selectedTID, specialType: nil, keyword: nil, order: selectedOrder, page: 1
            )
            if tags.isEmpty && !res.tags.isEmpty {
                tags = res.tags
            }
            items = res.items
            totalCount = res.totalCount
            hasMore = res.hasMore
            state = .loaded(items)
        } catch {
            if !isCancellationError(error) { state = .failed }
        }
    }

    private func loadMore() async {
        guard let member = services.member, !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = page + 1
        if let res = try? await member.fetchWebArchive(
            mid: mid, tid: selectedTID, specialType: nil, keyword: nil, order: selectedOrder, page: next
        ) {
            let existing = Set(items.map(\.id))
            items.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            page = next
            hasMore = res.hasMore
            state = .loaded(items)
        }
    }
}

// MARK: - 举报 UP 主弹窗（参照 PiliPlus `report_member.dart`）

struct MemberReportSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(\.dismiss) private var dismiss

    let mid: Int
    let username: String

    @State private var selectedReasons: Set<Int> = []
    @State private var selectedReasonV2: Int? = nil
    @State private var isSubmitting = false
    @State private var showWebReport = false

    private let reasons = [
        (1, "头像违规"),
        (2, "昵称违规"),
        (3, "签名违规"),
    ]

    private let reasonsV2 = [
        (1, "色情低俗"),
        (2, "不实信息"),
        (3, "违禁"),
        (4, "人身攻击"),
        (5, "赌博诈骗"),
        (6, "违规引流外链"),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(username).font(.headline)
                            Text("UID \(String(mid))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            showWebReport = true
                        } label: {
                            Label("网页举报", systemImage: "safari")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Section("举报内容（必选，可多选）") {
                    ForEach(reasons, id: \.0) { id, label in
                        Button {
                            if selectedReasons.contains(id) {
                                selectedReasons.remove(id)
                            } else {
                                selectedReasons.insert(id)
                            }
                        } label: {
                            HStack {
                                Text(label).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selectedReasons.contains(id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedReasons.contains(id) ? Color.accentColor : Color.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section("举报理由（单选，非必选）") {
                    ForEach(reasonsV2, id: \.0) { id, label in
                        Button {
                            selectedReasonV2 = (selectedReasonV2 == id) ? nil : id
                        } label: {
                            HStack {
                                Text(label).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selectedReasonV2 == id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedReasonV2 == id ? Color.accentColor : Color.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("举报 UP 主")
            #if os(iOS)
            .platformInlineNavigationTitle()
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Button("提交") {
                            Task { await submit() }
                        }
                        .fontWeight(.semibold)
                        .disabled(selectedReasons.isEmpty)
                    }
                }
            }
            #if os(iOS)
            .sheet(isPresented: $showWebReport) {
                if let url = URL(string: "https://account.bilibili.com/h5/account-h5/gr/report?navhide=1&targetmid=\(mid)") {
                    SafariSheetView(url: url).ignoresSafeArea()
                }
            }
            #endif
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func submit() async {
        guard let member = services.member, !selectedReasons.isEmpty else { return }
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            let ok = try await member.reportMember(
                mid: mid,
                reasons: Array(selectedReasons),
                reasonV2: selectedReasonV2
            )
            uiState.showToast(ok ? "举报已提交" : "举报失败，请稍后重试")
            if ok { dismiss() }
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "举报失败"))
        }
    }
}

// MARK: - 设置关注分组弹窗（参照 PiliPlus `group_panel` & `request_utils.dart`）

struct MemberFollowGroupSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(\.dismiss) private var dismiss

    let mid: Int
    let onSaved: (Bool) -> Void

    @State private var tags: [FollowGroupTag] = []
    @State private var selectedIDs: Set<Int> = []
    @State private var state: LoadState<[FollowGroupTag]> = .loading
    @State private var isSaving = false
    @State private var showCreateAlert = false
    @State private var newGroupName = ""

    var body: some View {
        NavigationStack {
            LoadableContent(state: state, retry: { Task { await load() } }) { list in
                List {
                    ForEach(list) { tag in
                        Button {
                            if selectedIDs.contains(tag.tagID) {
                                selectedIDs.remove(tag.tagID)
                            } else {
                                selectedIDs.insert(tag.tagID)
                            }
                        } label: {
                            HStack {
                                Text(tag.name).foregroundStyle(.primary)
                                Text("(\(Format.count(tag.count)))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Image(systemName: selectedIDs.contains(tag.tagID) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedIDs.contains(tag.tagID) ? Color.accentColor : Color.secondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }

                    Section {
                        Button {
                            newGroupName = ""
                            showCreateAlert = true
                        } label: {
                            Label("新建分组", systemImage: "plus.circle")
                        }
                    }
                }
                .platformInsetGroupedListStyle()
            }
            .navigationTitle("设置关注分组")
            #if os(iOS)
            .platformInlineNavigationTitle()
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("完成") { Task { await save() } }
                            .fontWeight(.semibold)
                    }
                }
            }
            .alert("新建分组", isPresented: $showCreateAlert) {
                TextField("分组名称（最多 16 字）", text: $newGroupName)
                Button("取消", role: .cancel) {}
                Button("创建") { Task { await createGroup() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await load() }
    }

    private func load() async {
        guard let member = services.member else { state = .failed; return }
        state = .loading
        do {
            async let tagsTask = member.fetchFollowTags()
            async let relTask = try? await member.fetchUserRelation(mid: mid)
            let fetchedTags = try await tagsTask
            let rel = await relTask
            tags = fetchedTags
            selectedIDs = Set(rel?.tagIDs ?? [])
            if rel?.special == true { selectedIDs.insert(-10) }
            state = .loaded(tags)
        } catch {
            state = .failed
        }
    }

    private func createGroup() async {
        let trimmed = String(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(16))
        guard !trimmed.isEmpty, let member = services.member else { return }
        do {
            let tagID = try await member.createFollowTag(name: trimmed)
            tags.append(FollowGroupTag(tagID: tagID, name: trimmed, count: 0))
            selectedIDs.insert(tagID)
            state = .loaded(tags)
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "新建分组失败"))
        }
    }

    private func save() async {
        guard let member = services.member else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await member.setFollowTags(mid: mid, tagIDs: selectedIDs)
            onSaved(selectedIDs.contains(-10))
            uiState.showToast("关注分组已更新")
            dismiss()
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "保存分组失败"))
        }
    }
}

// MARK: - 大航海舰队 & 充电排行榜弹窗（参照 PiliPlus `member_guard` & `member_upower_rank`）

struct MemberGuardListSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    let mid: Int
    let username: String
    let totalCount: Int
    let onSelectUser: (MemberSpaceRoute) -> Void

    @State private var items: [SpaceGuardItem] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoadingMore = false
    @State private var state: LoadState<[SpaceGuardItem]> = .loading

    var body: some View {
        NavigationStack {
            LoadableContent(state: state, retry: { Task { await loadInitial() } }) { list in
                if list.isEmpty {
                    ContentUnavailableView("暂无大航海成员", systemImage: "sailboat")
                } else {
                    List {
                        ForEach(list) { item in
                            Button {
                                dismiss()
                                onSelectUser(MemberSpaceRoute(mid: item.mid, initialName: item.name, initialFace: item.faceURL?.absoluteString))
                            } label: {
                                HStack(spacing: 12) {
                                    Text("#\(item.rank)")
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 30, alignment: .leading)
                                    AvatarView(assetName: item.faceURL?.absoluteString, size: 40)
                                    Text(item.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(item.levelLabel)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor.opacity(0.15), in: .capsule)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if item.id == list.last?.id, hasMore, !isLoadingMore {
                                    Task { await loadMore() }
                                }
                            }
                        }
                        if isLoadingMore {
                            HStack { Spacer(); ProgressView(); Spacer() }
                                .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("大航海舰队（\(Format.count(totalCount))）")
            #if os(iOS)
            .platformInlineNavigationTitle()
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await loadInitial() }
    }

    private func loadInitial() async {
        guard let member = services.member else { state = .failed; return }
        state = .loading
        page = 1
        do {
            let res = try await member.fetchGuardList(ruid: mid, page: 1)
            items = res.items
            hasMore = res.hasMore
            state = .loaded(items)
        } catch {
            state = .failed
        }
    }

    private func loadMore() async {
        guard let member = services.member, !isLoadingMore, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = page + 1
        if let res = try? await member.fetchGuardList(ruid: mid, page: next) {
            let existing = Set(items.map(\.id))
            items.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            page = next
            hasMore = res.hasMore
            state = .loaded(items)
        }
    }
}

struct MemberUpowerRankSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    let mid: Int
    let username: String
    let totalCount: Int
    let onSelectUser: (MemberSpaceRoute) -> Void

    @State private var items: [UpowerRankItem] = []
    @State private var state: LoadState<[UpowerRankItem]> = .loading

    var body: some View {
        NavigationStack {
            LoadableContent(state: state, retry: { Task { await load() } }) { list in
                if list.isEmpty {
                    ContentUnavailableView("暂无充电榜单", systemImage: "bolt.fill")
                } else {
                    List(list) { item in
                        Button {
                            dismiss()
                            onSelectUser(MemberSpaceRoute(mid: item.mid, initialName: item.name, initialFace: item.faceURL?.absoluteString))
                        } label: {
                            HStack(spacing: 12) {
                                Text("#\(item.rank)")
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(item.rank <= 3 ? Color.orange : Color.secondary)
                                    .frame(width: 30, alignment: .leading)
                                AvatarView(assetName: item.faceURL?.absoluteString, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let day = item.dayText {
                                        Text(day)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("充电排行榜（\(Format.count(totalCount))）")
            #if os(iOS)
            .platformInlineNavigationTitle()
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await load() }
    }

    private func load() async {
        guard let member = services.member else { state = .failed; return }
        state = .loading
        do {
            items = try await member.fetchUpowerRank(mid: mid, page: 1)
            state = .loaded(items)
        } catch {
            state = .failed
        }
    }
}

// MARK: - 预约活动列表弹窗（参照 PiliPlus `member/view.dart:_showReserveList`）

struct MemberReserveSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(\.dismiss) private var dismiss

    @Binding var reservations: [SpaceReservationItem]
    @State private var busySIDs: Set<Int> = []
    @State private var safariURL: URL?

    var body: some View {
        NavigationStack {
            List {
                ForEach($reservations) { $item in
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name)
                                .font(.subheadline.weight(.semibold))
                            HStack(spacing: 6) {
                                if let desc = item.descText, !desc.isEmpty {
                                    Text(desc)
                                }
                                Text("\(Format.count(item.total)) 人预约")
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)

                            if let lottery = item.lotteryText, !lottery.isEmpty {
                                Button {
                                    if let url = item.lotteryURL { safariURL = url }
                                } label: {
                                    Label(lottery, systemImage: "gift")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                            }
                        }
                        Spacer(minLength: 8)
                        Button {
                            Task { await toggle(item: $item) }
                        } label: {
                            if busySIDs.contains(item.sid) {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(item.isFollow ? "已预约" : "预约")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(item.isFollow ? Color.platformSecondaryFill : Color.accentColor)
                        .foregroundStyle(item.isFollow ? Color.secondary : Color.white)
                        .disabled(busySIDs.contains(item.sid))
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.plain)
            .navigationTitle("TA 的预约")
            #if os(iOS)
            .platformInlineNavigationTitle()
            .sheet(item: $safariURL) { url in
                SafariSheetView(url: url).ignoresSafeArea()
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func toggle(item: Binding<SpaceReservationItem>) async {
        guard services.account.state.isAuthenticated else {
            uiState.presentAddAccountLoginSheet()
            return
        }
        guard let member = services.member else { return }
        let sid = item.wrappedValue.sid
        let current = item.wrappedValue.isFollow
        busySIDs.insert(sid)
        defer { busySIDs.remove(sid) }
        do {
            try await member.toggleReserve(sid: sid, isCurrentlyFollowed: current)
            item.wrappedValue.isFollow = !current
            item.wrappedValue.total = max(0, item.wrappedValue.total + (current ? -1 : 1))
            uiState.showToast(current ? "已取消预约" : "预约成功")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "预约操作失败"))
        }
    }
}

// MARK: - 轻量音频播放弹窗（支持纯音频 UP 主「最新音频」与音频投稿播放）

struct MemberAudioPlayerSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    let audio: SpaceAudioItem
    let authorName: String

    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var showSafari = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                BilibiliImage(source: audio.coverURL?.absoluteString) {
                    RoundedRectangle(cornerRadius: 18).fill(Color.platformSecondaryFill)
                }
                .frame(width: 200, height: 200)
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 12, y: 6)

                VStack(spacing: 6) {
                    Text(audio.title)
                        .font(.headline)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                    Text(authorName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)

                if isLoading {
                    ProgressView("正在加载音频...")
                } else if loadFailed {
                    Button("在网页中播放") {
                        showSafari = true
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        togglePlay()
                    } label: {
                        Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 56))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("音频播放")
            #if os(iOS)
            .platformInlineNavigationTitle()
            .sheet(isPresented: $showSafari) {
                if let url = URL(string: "https://www.bilibili.com/audio/au\(audio.id)") {
                    SafariSheetView(url: url).ignoresSafeArea()
                }
            }
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .task { await prepareAudio() }
        .onDisappear {
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            player = nil
        }
    }

    private func prepareAudio() async {
        guard let member = services.member else {
            isLoading = false
            loadFailed = true
            return
        }
        isLoading = true
        do {
            let url = try await member.fetchAudioPlayURL(sid: audio.id)
            guard !Task.isCancelled else { return }
            let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": BilibiliConstants.mediaHeaders])
            let item = AVPlayerItem(asset: asset)
            let avPlayer = AVPlayer(playerItem: item)
            player = avPlayer
            NotificationCenter.default.post(name: PlayerController.playbackDidStartNotification, object: UUID())
            avPlayer.play()
            isPlaying = true
            isLoading = false
        } catch {
            guard !Task.isCancelled else { return }
            isLoading = false
            loadFailed = true
        }
    }

    private func togglePlay() {
        guard let player else { return }
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
        isPlaying.toggle()
    }
}
