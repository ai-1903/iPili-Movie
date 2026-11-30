//
//  MemberSpaceView.swift
//  iPili
//
//  用户主页（Member Space），严格对齐 Sketch `UserPage` / `UserPage-2`、图 1-4 与 PiliPlus 功能：
//  - Apple Music 风格基于封面明暗与主色相的动态低饱和度染色（浅色封面 -> 浅色染色，深色封面 -> 深色染色）
//  - 封面与头像均支持点击打开原图灯箱 & 长按跨 App 拖拽原图（.draggable）
//  - 向上滚动时顶部用户信息与最新视频按钮组整体平滑渐隐（图 4 / UserPage-2）
//  - 无任何可播放投稿（视频/音乐等）时，+ 关注按钮展开为主胶囊按钮，不显示「最新视频」
//  - 「UP 信息」默认折叠 UID / IP 属地 / 大航海 / 充电 / 认证详情，点击展开
//  - 右上角液态玻璃工具栏（搜索、私信、图 3 完整 Menu：黑名单/移除粉丝/分享/添加至桌面/网页投稿/关注时间/预约/举报）
//  - 单栏投稿视频原生左滑添加收藏、稍后再看；主页多栏视频长按操作。
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct MemberSpaceView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    let mid: Int
    var initialName: String? = nil
    var initialFace: String? = nil
    var fromViewAid: String? = nil
    var showCloseButton: Bool = false
    /// 当在播放器 Sheet 内打开用户主页时，通过此回调直接 push 新视频到播放器栈并关闭 Sheet，不打断当前播放体验。
    var onOpenVideoFromSheet: ((String, String) -> Void)? = nil

    // 空间主数据与主题色板
    @State private var loadState: LoadState<MemberSpaceData> = .loading
    @State private var spaceData: MemberSpaceData?
    @State private var palette: MemberThemePalette?
    #if canImport(UIKit)
    @State private var heroCoverImage: UIImage?
    #endif
    @State private var hasCompletedInitialLoad = false
    @State private var contentVisible = false
    @State private var bannerIndex = 0
    @State private var scrollOffset: CGFloat = 0

    // 头部交互状态
    @State private var relationState: MemberRelationState = .none
    @State private var isFollowedByTarget = false
    @State private var isTogglingFollow = false
    @State private var isExtraInfoExpanded = false
    @State private var isSignExpanded = false
    @State private var reservations: [SpaceReservationItem] = []

    // 分区与列表状态
    @State private var selectedTabParam: String = "contribute"
    @State private var selectedSubContributeID: String = "video"

    // 投稿流（单栏视频 / 充电 / 合集 / 系列 / 漫画）
    @State private var archiveOrder: AppArchiveOrder = .pubdate
    @State private var archiveSortAsc = false
    @State private var archiveItems: [SpaceArchiveItem] = []
    @State private var archiveCount: Int?
    @State private var archiveNext: Int?
    @State private var archiveHasMore = false
    @State private var isLocatingLastWatched = false
    @State private var archiveState: LoadState<[SpaceArchiveItem]> = .loading
    @State private var isLoadingMoreArchive = false

    // 音频 / 图文 / 专栏 / 合集列表 / 动态 / 收藏 / 追番 / 课堂
    @State private var audioItems: [SpaceAudioItem] = []
    @State private var audioPage = 1
    @State private var audioHasMore = false
    @State private var audioState: LoadState<[SpaceAudioItem]> = .loading

    @State private var opusItems: [SpaceOpusItem] = []
    @State private var opusPage = 1
    @State private var opusOffset = ""
    @State private var opusHasMore = false
    @State private var opusState: LoadState<[SpaceOpusItem]> = .loading

    @State private var articleItems: [SpaceArticleItem] = []
    @State private var articlePage = 1
    @State private var articleHasMore = false
    @State private var articleState: LoadState<[SpaceArticleItem]> = .loading

    @State private var seasonSeriesItems: [SpaceSeasonSeriesItem] = []
    @State private var seasonSeriesPage = 1
    @State private var seasonSeriesHasMore = false
    @State private var seasonSeriesState: LoadState<[SpaceSeasonSeriesItem]> = .loading

    @State private var dynamicItems: [DynamicPost] = []
    @State private var dynamicNextOffset: String?
    @State private var dynamicHasMore = false
    @State private var dynamicState: LoadState<[DynamicPost]> = .loading
    @State private var isLoadingMoreDynamic = false

    @State private var favSection: SpaceFavSection?
    @State private var favState: LoadState<SpaceFavSection> = .loading

    @State private var bangumiItems: [SpaceBangumiItem] = []
    @State private var bangumiPage = 1
    @State private var bangumiHasMore = false
    @State private var bangumiState: LoadState<[SpaceBangumiItem]> = .loading

    @State private var cheeseItems: [SpaceCheeseItem] = []
    @State private var cheesePage = 1
    @State private var cheeseHasMore = false
    @State private var cheeseState: LoadState<[SpaceCheeseItem]> = .loading

    // 附属页面与弹窗状态
    @State private var lightboxPayload: ImageLightboxPayload?
    @State private var favoriteTarget: VideoKey?
    @State private var selectedAudio: SpaceAudioItem?
    @State private var selectedDynamicDetail: DynamicPost?
    @State private var safariURL: URL?
    @State private var showReportSheet = false
    @State private var showFollowGroupSheet = false
    @State private var showGuardSheet = false
    @State private var showChargeSheet = false
    @State private var showReserveSheet = false
    @State private var showBlockConfirm = false
    @State private var showRemoveFanConfirm = false
    @State private var followTimeText: String?
    @State private var showFollowTimeAlert = false

    // Push 路由目的地
    private enum Destination: Hashable {
        case search(mid: Int, username: String)
        case webArchive(mid: Int, username: String)
        case conversation(Conversation)
        case seasonSeriesDetail(SpaceSeasonSeriesItem)
        case favoriteFolder(FavoriteFolder)
        case subscriptionDetail(SubscriptionItem)
        case bangumiDetail(Int)
        case coinLikeList(MemberCoinLikeArchiveListView.Mode)
        case contacts(ContactsView.Tab)
        case member(MemberSpaceRoute)
    }

    @State private var activeDestination: Destination?

    // MARK: - 计算属性

    private var effectivePalette: MemberThemePalette {
        palette ?? MemberThemePalette.fallback(for: systemColorScheme)
    }

    private var isOwner: Bool {
        services.account.state.profile?.mid == mid
    }

    private var displayName: String {
        spaceData?.name ?? initialName ?? "UID \(mid)"
    }

    private var activeTab: SpaceTabItem? {
        spaceData?.tabs.first(where: { $0.param == selectedTabParam }) ?? spaceData?.tabs.first
    }

    private var contributeSubItems: [SpaceTabSubItem] {
        spaceData?.tabs.first(where: { $0.param == "contribute" })?.subItems ?? []
    }

    private var activeContributeSubItem: SpaceTabSubItem? {
        contributeSubItems.first(where: { $0.id == selectedSubContributeID }) ?? contributeSubItems.first
    }

    /// 向上滚动渐隐进度（0 = 顶部完整显示，1 = 滚入顶栏完全渐隐，对齐图 4 / `UserPage-2`）
    private var headerFadeProgress: CGFloat {
        min(max((scrollOffset - 20) / 175.0, 0), 1)
    }

    private var headerOpacity: Double {
        Double(1.0 - headerFadeProgress)
    }

    private var navTitleOpacity: Double {
        let raw = (headerFadeProgress - 0.65) / 0.35
        return Double(min(max(raw, 0), 1))
    }

    private var activeBannerURLs: [URL] {
        guard let data = spaceData else { return [] }
        return data.bannerURLs(isDark: systemColorScheme == .dark)
    }

    private var activeFullCoverURLs: [URL] {
        guard let data = spaceData else { return [] }
        return data.fullCoverURLs(isDark: systemColorScheme == .dark)
    }

    private var primaryCoverURL: URL? {
        if activeBannerURLs.indices.contains(bannerIndex) {
            return activeBannerURLs[bannerIndex]
        }
        return activeBannerURLs.first
    }

    private var isSpaceLoaded: Bool {
        if case .loaded = loadState { return true }
        return false
    }

    // MARK: - Body

    var body: some View {
        let activeTheme: MemberThemePalette? = isSpaceLoaded ? effectivePalette : nil

        Group {
            switch loadState {
            case .loading:
                VStack(spacing: 12) {
                    ProgressView()
                        .controlSize(.regular)
                    Text("正在载入")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.platformContentBackground.ignoresSafeArea())
                .transition(.opacity)

            case .failed:
                ContentUnavailableView {
                    Label("加载失败", systemImage: "wifi.exclamationmark")
                } description: {
                    Text("请检查网络后重试")
                } actions: {
                    Button("重试") { Task { await loadSpace() } }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.platformContentBackground.ignoresSafeArea())
                .transition(.opacity)

            case .loaded(let data):
                let theme = effectivePalette
                mainList(data: data, theme: theme)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        ZStack(alignment: .top) {
                            theme.backgroundColor
                                .animation(.easeInOut(duration: 0.28), value: palette)

                            heroBackgroundLayer(data: data, theme: theme)
                        }
                        .ignoresSafeArea()
                    }
                    .opacity(contentVisible ? 1 : 0)
                    .background(Color.platformContentBackground.ignoresSafeArea())
                    .onAppear {
                        if !contentVisible {
                            if reduceMotion {
                                contentVisible = true
                            } else {
                                withAnimation(.easeOut(duration: 0.22)) {
                                    contentVisible = true
                                }
                            }
                        }
                    }
            }
        }
        .environment(\.colorScheme, activeTheme?.colorScheme ?? systemColorScheme)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(activeTheme?.colorScheme ?? systemColorScheme, for: .navigationBar)
        .toolbarBackgroundVisibility(isSpaceLoaded ? .hidden : .automatic, for: .navigationBar)
        #endif
        .toolbar {
            if showCloseButton {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }

            if let theme = activeTheme {
                ToolbarItem(placement: .principal) {
                    Text(displayName)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .opacity(navTitleOpacity)
                }

                // 右上角液态玻璃连体胶囊（搜索 / 私信 / 更多菜单）
                ToolbarItemGroup(placement: .adaptiveTrailing) {
                    Button {
                        activeDestination = .search(mid: mid, username: displayName)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索 TA 的投稿与动态")

                    if !isOwner {
                        Button {
                            openDirectMessage()
                        } label: {
                            Image(systemName: "envelope")
                        }
                        .accessibilityLabel("发私信")
                    }

                    moreToolbarMenu
                }
            }
        }
        .navigationDestination(item: $activeDestination) { dest in
            destinationView(dest)
        }
        .sheet(item: $favoriteTarget) { key in
            FavoriteFoldersSheet(videoKey: key, services: services) { _ in
                uiState.showToast("收藏已更新")
            }
        }
        .sheet(item: $selectedAudio) { audio in
            MemberAudioPlayerSheet(audio: audio, authorName: displayName)
        }
        .sheet(item: $selectedDynamicDetail) { post in
            MemberDynamicDetailSheet(post: post, onOpenVideo: openVideo(bvid:title:))
        }
        .sheet(isPresented: $showReportSheet) {
            MemberReportSheet(mid: mid, username: displayName)
        }
        .sheet(isPresented: $showFollowGroupSheet) {
            MemberFollowGroupSheet(mid: mid) { isSpecial in
                relationState = isSpecial ? .special : (relationState == .mutual ? .mutual : .following)
            }
        }
        .sheet(isPresented: $showGuardSheet) {
            MemberGuardListSheet(
                mid: mid,
                username: displayName,
                totalCount: spaceData?.guardCount ?? 0
            ) { route in
                activeDestination = .member(route)
            }
        }
        .sheet(isPresented: $showChargeSheet) {
            MemberUpowerRankSheet(
                mid: mid,
                username: displayName,
                totalCount: spaceData?.chargeCount ?? 0
            ) { route in
                activeDestination = .member(route)
            }
        }
        .sheet(isPresented: $showReserveSheet) {
            MemberReserveSheet(reservations: $reservations)
        }
        .imageLightbox(item: $lightboxPayload)
        #if os(iOS)
        .sheet(item: $safariURL) { url in
            SafariSheetView(url: url).ignoresSafeArea()
        }
        #endif
        .confirmationDialog(
            relationState.isBlocked ? "从黑名单移除" : "加入黑名单",
            isPresented: $showBlockConfirm,
            titleVisibility: .visible
        ) {
            if relationState.isBlocked {
                Button("移除黑名单") { Task { await toggleBlock() } }
            } else {
                Button("加入账号黑名单", role: .destructive) { Task { await toggleBlock() } }
                Button("仅本地屏蔽该 UP 主") {
                    try? services.settings.addBlockedName(displayName, scope: .creators)
                    uiState.showToast("已本地屏蔽 \(displayName)")
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(relationState.isBlocked ? "解除后将恢复查看该 UP 主的内容。" : "拉黑后将不再在推荐与动态中看到该 UP 主的内容。")
        }
        .confirmationDialog("移除粉丝", isPresented: $showRemoveFanConfirm, titleVisibility: .visible) {
            Button("确认移除", role: .destructive) { Task { await performRemoveFan() } }
            Button("取消", role: .cancel) {}
        } message: {
            Text("确定将「\(displayName)」从你的粉丝列表中移除？")
        }
        .alert(displayName, isPresented: $showFollowTimeAlert) {
            Button("关闭", role: .cancel) {}
        } message: {
            Text(followTimeText ?? "暂无关注时间记录")
        }
        .task(id: "\(mid)-\(services.accountGeneration)") {
            await loadSpace()
        }
        .onChange(of: bannerIndex) { _, _ in
            guard hasCompletedInitialLoad else { return }
            Task { await updatePaletteFromCover() }
        }
        .onChange(of: "\(selectedTabParam)|\(selectedSubContributeID)|\(archiveOrder.rawValue)|\(archiveSortAsc)") { _, _ in
            guard hasCompletedInitialLoad else { return }
            Task { await loadActiveSectionIfNeeded() }
        }
    }

    // MARK: - 顶部 Hero 封面底层（视差 + 下拉拉伸 + 渐变融底）

    @ViewBuilder
    private func heroBackgroundLayer(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        let baseHeight: CGFloat = 430
        let stretch = max(0, -scrollOffset)
        let parallaxOffset = reduceMotion ? 0 : -max(0, scrollOffset) * 0.52
        let coverOpacity = max(0.0, 1.0 - max(0, scrollOffset) / 310.0)
        let usesBlurredAvatar = (primaryCoverURL == nil && data.faceURL != nil)

        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: baseHeight + stretch)
            .overlay {
                #if canImport(UIKit)
                if let heroCoverImage {
                    Image(uiImage: heroCoverImage)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: usesBlurredAvatar ? 44 : 0)
                        .opacity(usesBlurredAvatar ? 0.45 : 1.0)
                } else if let cover = primaryCoverURL {
                    BilibiliImage(source: cover.absoluteString) {
                        theme.backgroundColor
                    }
                } else if let face = data.faceURL {
                    BilibiliImage(source: face.absoluteString) {
                        theme.backgroundColor
                    }
                    .blur(radius: 44)
                    .opacity(0.45)
                } else {
                    theme.backgroundColor
                }
                #else
                if let cover = primaryCoverURL {
                    BilibiliImage(source: cover.absoluteString) {
                        theme.backgroundColor
                    }
                } else if let face = data.faceURL {
                    BilibiliImage(source: face.absoluteString) {
                        theme.backgroundColor
                    }
                    .blur(radius: 44)
                    .opacity(0.45)
                } else {
                    theme.backgroundColor
                }
                #endif
            }
            .overlay(alignment: .bottom) {
                // 底部平滑融色渐变（复现 Sketch Oklch 0% -> 100% 过渡）
                theme.coverFadeGradient
                    .frame(height: 230)
            }
            .clipped()
            .compositingGroup()
            .offset(y: parallaxOffset)
            .opacity(coverOpacity)
            .allowsHitTesting(false)
    }

    // MARK: - 主体 List

    private func mainList(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        List {
            // 0. 封面交互窗：点击看原图灯箱，长按跨 App 拖拽原图（Sketch 标注）
            coverInteractiveSpacer(data: data)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            // 1. 顶部用户信息 & 按钮组（向上滚动整体渐隐，对齐图 4 / UserPage-2）
            heroHeaderSection(data: data, theme: theme)
                .opacity(headerOpacity)
                .allowsHitTesting(headerFadeProgress < 0.85)
                .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            // 2. 分区切换器（Sketch `Stack 3`: `投稿 ⌄`）
            sectionSwitcherBar(data: data, theme: theme)
                .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 8, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

            // 3. 当前分区内容行（直接平铺为 List Row，使单栏投稿支持原生左滑）
            activeSectionRows(data: data, theme: theme)

            // 底部安全留白
            Color.clear
                .frame(height: 36)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 1)
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.contentOffset.y + geo.contentInsets.top
        } action: { _, newOffset in
            scrollOffset = newOffset
        }
        .refreshable {
            await loadSpace(showLoading: false)
            await reloadCurrentSection()
        }
    }

    // MARK: - 0. 封面交互区（点击灯箱 + 跨 App 原图拖拽 + 多图指示）

    @ViewBuilder
    private func coverInteractiveSpacer(data: MemberSpaceData) -> some View {
        let coverURL = activeFullCoverURLs.indices.contains(bannerIndex)
            ? activeFullCoverURLs[bannerIndex]
            : activeFullCoverURLs.first

        ZStack(alignment: .bottomTrailing) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 158)
                .contentShape(.rect)
                .onTapGesture {
                    let urls = activeFullCoverURLs
                    guard !urls.isEmpty else { return }
                    lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: min(bannerIndex, urls.count - 1))
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24)
                        .onEnded { value in
                            let count = activeBannerURLs.count
                            guard count > 1 else { return }
                            let dx = value.translation.width
                            let dy = value.translation.height
                            guard abs(dx) > abs(dy), abs(dx) > 36 else { return }
                            withAnimation(.snappy) {
                                if dx < 0 {
                                    bannerIndex = (bannerIndex + 1) % count
                                } else {
                                    bannerIndex = (bannerIndex - 1 + count) % count
                                }
                            }
                        }
                )

            if activeBannerURLs.count > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<activeBannerURLs.count, id: \.self) { idx in
                        Button {
                            withAnimation(.snappy) { bannerIndex = idx }
                        } label: {
                            Capsule()
                                .fill(idx == bannerIndex ? Color.white : Color.white.opacity(0.45))
                                .frame(width: idx == bannerIndex ? 16 : 6, height: 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.black.opacity(0.32), in: .capsule)
                .padding(.trailing, 16)
                .padding(.bottom, 10)
            }
        }
        .modifier(OptionalDraggableImageModifier(url: coverURL, filename: "iPili_cover_\(mid).jpg"))
    }

    // MARK: - 1. 头部用户信息 & 按钮组（头像、用户名、按钮组、签名、默认折叠 UP 信息）

    private func heroHeaderSection(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        VStack(spacing: 14) {
            // 圆形大头像（128×128pt，支持点击灯箱 + 长按跨 App 拖拽原图）
            avatarView(data: data, theme: theme)

            // 用户名 + 官方认证徽章（长按/点击复制用户名）
            HStack(spacing: 6) {
                Text(data.name)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(usernameColor(for: data, theme: theme))
                    .lineLimit(1)
                OfficialVerifyBadge(kind: data.officialVerify, font: .subheadline)
            }
            .contentShape(.rect)
            .onTapGesture {
                VideoShareHelper.copyToPasteboard(data.name)
                uiState.showToast("已复制用户名")
            }

            if data.silence {
                Label("该账号封禁中", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.red.opacity(0.85), in: .capsule)
            }

            // 核心按钮组（有可播放内容时：[▶ 最新视频] + [+]；无可播放内容时：+ 关注展开为主胶囊按钮）
            primaryActionBar(data: data, theme: theme)
                .padding(.top, 2)

            // 签名 + UP 信息（默认折叠扩展信息，点击「UP 信息」展开）
            VStack(alignment: .leading, spacing: 8) {
                if !data.sign.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let cleanSign = data.sign
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression)
                    Text(cleanSign)
                        .font(.subheadline)
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(isSignExpanded ? nil : 2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onTapGesture {
                            withAnimation(.snappy(duration: 0.25)) { isSignExpanded.toggle() }
                        }
                        .contextMenu {
                            Button("复制签名", systemImage: "doc.on.doc") {
                                VideoShareHelper.copyToPasteboard(cleanSign)
                                uiState.showToast("已复制签名")
                            }
                        }
                }

                // UP 信息主行：粉丝 · 关注 · 获赞（点击展开下方扩展信息）
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        isExtraInfoExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.caption)
                            Text(Format.count(data.fansCount))
                        }
                        Text("·")
                        HStack(spacing: 4) {
                            Image(systemName: "person.fill")
                                .font(.caption)
                            Text(Format.count(data.attentionCount))
                        }
                        Text("·")
                        HStack(spacing: 4) {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                            Text(Format.count(data.likeCount))
                        }
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(isExtraInfoExpanded ? 180 : 0))
                            .padding(.leading, 2)
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Text("粉丝 \(data.fansCount.formatted()) · 关注 \(data.attentionCount.formatted()) · 获赞 \(data.likeCount.formatted())")
                    Button("查看 TA 的关注列表", systemImage: "person.2") {
                        activeDestination = .contacts(.following)
                    }
                    Button("查看 TA 的粉丝列表", systemImage: "person.3") {
                        activeDestination = .contacts(.fans)
                    }
                }

                // 默认折叠的扩展信息行（Sketch 标注：`UID · IP 属地 · 大航海 · 充电` + 认证/等级/共同关注）
                if isExtraInfoExpanded {
                    expandedExtraInfo(data: data, theme: theme)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func avatarView(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        let isLive = data.live?.isLive == true
        ZStack(alignment: .bottom) {
            AvatarView(assetName: data.faceURL?.absoluteString ?? initialFace, size: 128)
                .overlay {
                    Circle()
                        .strokeBorder(
                            isLive ? Color.pink : theme.backgroundColor.opacity(0.6),
                            lineWidth: isLive ? 3 : 2
                        )
                }
                .shadow(color: .black.opacity(theme.isLight ? 0.12 : 0.35), radius: 14, y: 6)
                .contentShape(Circle())
                .onTapGesture {
                    if let url = data.faceURL {
                        lightboxPayload = ImageLightboxPayload(urls: [url], initialIndex: 0)
                    }
                }
                .modifier(OptionalDraggableImageModifier(url: data.faceURL, filename: "iPili_avatar_\(mid).jpg"))

            if isLive, let roomID = data.live?.roomID {
                Button {
                    if let url = data.live?.url ?? URL(string: "https://live.bilibili.com/\(roomID)") {
                        safariURL = url
                    }
                } label: {
                    Text("直播中")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Color.pink, in: .capsule)
                        .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                }
                .buttonStyle(.plain)
                .offset(y: 8)
            }
        }
        .padding(.bottom, isLive ? 6 : 0)
    }

    // MARK: - 主按钮组（智能切换：有可播放内容 vs 无可播放内容）

    @ViewBuilder
    private func primaryActionBar(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        let hasPlayable = data.hasPlayableContent || !archiveItems.isEmpty || !audioItems.isEmpty

        if hasPlayable {
            // 有投稿视频/音频时：[ ▶ 最新视频 ] + 右侧 44×44 关注圆钮
            HStack(spacing: 10) {
                Button {
                    playLatestContent(data: data)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.subheadline.weight(.semibold))
                        Text(latestPlayButtonTitle(for: data))
                            .font(.body.weight(.semibold))
                    }
                    .foregroundStyle(theme.primaryButtonForeground)
                    .padding(.horizontal, 24)
                    .frame(height: 44)
                    .background(theme.primaryButtonBackground, in: .capsule)
                }
                .buttonStyle(.plain)

                if !isOwner {
                    compactFollowButton(theme: theme)
                }
            }
        } else if !isOwner {
            // 无投稿的视频、音乐或任何可播放的东西时：不显示「最新视频」，+ 关注按钮展开为主要胶囊按钮
            expandedPrimaryFollowButton(theme: theme)
        }
    }

    private func latestPlayButtonTitle(for data: MemberSpaceData) -> String {
        if data.archiveCount > 0 || !data.homeArchives.isEmpty || !archiveItems.isEmpty {
            return "最新视频"
        }
        return "最新音频"
    }

    @ViewBuilder
    private func compactFollowButton(theme: MemberThemePalette) -> some View {
        if relationState.isFollowing {
            Menu {
                followManagementMenuItems
            } label: {
                ZStack {
                    if isTogglingFollow {
                        ProgressView().tint(theme.secondaryButtonForeground)
                    } else {
                        Image(systemName: relationState.shortSymbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(theme.secondaryButtonForeground)
                    }
                }
                .frame(width: 44, height: 44)
                .background(theme.secondaryButtonBackground, in: .circle)
            }
            .accessibilityLabel(relationState.primaryLabel)
        } else {
            Button {
                Task { await handlePrimaryFollowTap() }
            } label: {
                ZStack {
                    if isTogglingFollow {
                        ProgressView().tint(theme.secondaryButtonForeground)
                    } else {
                        Image(systemName: relationState.shortSymbol)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(theme.secondaryButtonForeground)
                    }
                }
                .frame(width: 44, height: 44)
                .background(theme.secondaryButtonBackground, in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(isTogglingFollow || relationState == .blockedByTarget)
            .accessibilityLabel(relationState.primaryLabel)
        }
    }

    @ViewBuilder
    private func expandedPrimaryFollowButton(theme: MemberThemePalette) -> some View {
        let isUnfollowed = !relationState.isFollowing && !relationState.isBlocked
        let bg = isUnfollowed ? theme.primaryButtonBackground : theme.secondaryButtonBackground
        let fg = isUnfollowed ? theme.primaryButtonForeground : theme.secondaryButtonForeground

        if relationState.isFollowing {
            Menu {
                followManagementMenuItems
            } label: {
                HStack(spacing: 6) {
                    if isTogglingFollow {
                        ProgressView().tint(fg)
                    } else {
                        Image(systemName: relationState.shortSymbol)
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(relationState.primaryLabel)
                        .font(.body.weight(.semibold))
                }
                .foregroundStyle(fg)
                .padding(.horizontal, 28)
                .frame(height: 44)
                .background(bg, in: .capsule)
            }
        } else {
            Button {
                Task { await handlePrimaryFollowTap() }
            } label: {
                HStack(spacing: 6) {
                    if isTogglingFollow {
                        ProgressView().tint(fg)
                    } else {
                        Image(systemName: relationState.shortSymbol)
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(relationState.primaryLabel)
                        .font(.body.weight(.semibold))
                }
                .foregroundStyle(fg)
                .padding(.horizontal, 28)
                .frame(height: 44)
                .background(bg, in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(isTogglingFollow || relationState == .blockedByTarget)
        }
    }

    @ViewBuilder
    private var followManagementMenuItems: some View {
        Button {
            Task { await toggleSpecialFollow() }
        } label: {
            Label(
                relationState == .special ? "移除特别关注" : "加入特别关注",
                systemImage: relationState == .special ? "star.slash" : "star"
            )
        }
        Button {
            showFollowGroupSheet = true
        } label: {
            Label("设置关注分组", systemImage: "folder")
        }
        Divider()
        Button(role: .destructive) {
            Task { await performUnfollow() }
        } label: {
            Label("取消关注", systemImage: "person.badge.minus")
        }
    }

    // MARK: - 默认折叠的扩展 UP 信息（UID / IP 属地 / 大航海 / 充电 / 认证 / 等级 / 共同关注）

    private func expandedExtraInfo(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // 第一行对齐 Sketch：`UID 40149857 · IP 属地：上海 · ⛵ 5 ⚡ 5`
            HStack(spacing: 6) {
                Button {
                    VideoShareHelper.copyToPasteboard(String(data.mid))
                    uiState.showToast("已复制 UID \(data.mid)")
                } label: {
                    Text("UID \(String(data.mid))")
                }
                .buttonStyle(.plain)

                if let loc = data.ipLocationText {
                    Text("·")
                    Text(loc)
                }

                if data.guardCount > 0 {
                    Text("·")
                    Button {
                        showGuardSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "sailboat")
                            Text(Format.count(data.guardCount))
                        }
                    }
                    .buttonStyle(.plain)
                }

                if data.chargeCount > 0 {
                    Button {
                        showChargeSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "bolt.fill")
                            Text(Format.count(data.chargeCount))
                        }
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.medium).monospacedDigit())
            .foregroundStyle(theme.secondaryText)

            // 认证说明 + 等级 + 大会员标签
            HStack(spacing: 6) {
                Text("LV\(data.level)\(data.isSeniorMember ? "⚡" : "")")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(theme.primaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(theme.chipBackground, in: .capsule)

                if data.isVIP {
                    Text(data.vipLabel ?? "大会员")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.pink, in: .capsule)
                }

                ForEach(data.spaceTags.filter { $0.type != "location" }) { tag in
                    Text(tag.title)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(theme.chipBackground, in: .capsule)
                }
            }

            if let desc = data.officialDesc, !desc.isEmpty {
                HStack(spacing: 5) {
                    OfficialVerifyBadge(kind: data.officialVerify, font: .caption)
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
            }

            if !data.followedByFollowingNames.isEmpty {
                let preview = data.followedByFollowingNames.prefix(3).joined(separator: "、")
                let suffix = data.followedByFollowingCount > 3 ? " 等 \(Format.count(data.followedByFollowingCount)) 人也关注了 TA" : " 也关注了 TA"
                Text(preview + suffix)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }

            // 快捷入口：TA 的关注 / 粉丝列表、未开播直播间
            HStack(spacing: 8) {
                Button {
                    activeDestination = .contacts(.following)
                } label: {
                    Label("关注 \(Format.count(data.attentionCount))", systemImage: "person.2")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(theme.chipBackground, in: .capsule)
                }
                .buttonStyle(.plain)

                Button {
                    activeDestination = .contacts(.fans)
                } label: {
                    Label("粉丝 \(Format.count(data.fansCount))", systemImage: "person.3")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(theme.chipBackground, in: .capsule)
                }
                .buttonStyle(.plain)

                if let live = data.live, live.hasRoom {
                    Button {
                        if let url = live.url ?? URL(string: "https://live.bilibili.com/\(live.roomID)") {
                            safariURL = url
                        }
                    } label: {
                        Label(live.isLive ? "正在直播" : "直播间", systemImage: "dot.radiowaves.left.and.right")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(live.isLive ? .white : theme.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(live.isLive ? Color.pink : theme.chipBackground, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 2. 分区切换栏（Sketch `Stack 3`: `投稿 ⌄` + 排序 / 定位上次观看）

    private func sectionSwitcherBar(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Menu {
                    ForEach(data.tabs) { tab in
                        Button {
                            selectedTabParam = tab.param
                        } label: {
                            if tab.param == selectedTabParam {
                                Label(tab.title, systemImage: "checkmark")
                            } else {
                                Text(tab.title)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(activeTab?.title ?? "投稿")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(theme.primaryText)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .buttonStyle(.plain)

                if selectedTabParam == "contribute", let count = archiveCount, count > 0, isArchiveVideoSubTab {
                    Text("共 \(Format.count(count)) 视频")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(theme.tertiaryText)
                }

                Spacer()

                // 投稿右侧：标准 44pt 圆形省略号 Menu 按钮（收纳排序与定位上次观看）
                if selectedTabParam == "contribute" && isArchiveVideoSubTab {
                    Menu {
                        if activeContributeSubItem?.param == "video" {
                            Picker("排序方式", selection: $archiveOrder) {
                                Text("最新发布").tag(AppArchiveOrder.pubdate)
                                Text("最多播放").tag(AppArchiveOrder.click)
                            }
                        } else {
                            Button {
                                archiveSortAsc = false
                            } label: {
                                if !archiveSortAsc {
                                    Label("倒序排列", systemImage: "checkmark")
                                } else {
                                    Text("倒序排列")
                                }
                            }
                            Button {
                                archiveSortAsc = true
                            } label: {
                                if archiveSortAsc {
                                    Label("正序排列", systemImage: "checkmark")
                                } else {
                                    Text("正序排列")
                                }
                            }
                        }

                        if let fromAid = fromViewAid, !fromAid.isEmpty, activeContributeSubItem?.param == "video", !isLocatingLastWatched {
                            Divider()
                            Button {
                                Task { await locateFromViewAid(fromAid) }
                            } label: {
                                Label("定位上次观看", systemImage: "scope")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                            .frame(width: 44, height: 44)
                            .background(theme.secondaryButtonBackground, in: .circle)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("更多排序与操作")
                }
            }

            // 投稿子分类胶囊栏（标准 36pt 高度组件）
            if selectedTabParam == "contribute" && contributeSubItems.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(contributeSubItems) { sub in
                            let isSelected = sub.id == (activeContributeSubItem?.id ?? "")
                            Button {
                                selectedSubContributeID = sub.id
                            } label: {
                                Text(sub.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(isSelected ? theme.activeChipForeground : theme.secondaryText)
                                    .padding(.horizontal, 16)
                                    .frame(height: 36)
                                    .background(isSelected ? theme.activeChipBackground : theme.chipBackground, in: .capsule)
                                    .contentShape(.capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var isArchiveVideoSubTab: Bool {
        let param = activeContributeSubItem?.param ?? "video"
        return ["video", "charging_video", "season_video", "series", "comic"].contains(param)
    }

    // MARK: - 3. 各分区 List 行渲染

    @ViewBuilder
    private func activeSectionRows(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        switch selectedTabParam {
        case "contribute":
            contributeRows(data: data, theme: theme)
        case "home":
            homeRows(data: data, theme: theme)
        case "dynamic":
            dynamicRows(theme: theme)
        case "season_series":
            seasonSeriesRows(theme: theme)
        case "favorite":
            favoriteRows(theme: theme)
        case "bangumi":
            bangumiRows(theme: theme)
        case "cheese":
            cheeseRows(theme: theme)
        default:
            contributeRows(data: data, theme: theme)
        }
    }

    // MARK: - 投稿分区（单栏视频左滑添加收藏 & 稍后再看）

    @ViewBuilder
    private func contributeRows(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        let subParam = activeContributeSubItem?.param ?? "video"
        switch subParam {
        case "audio":
            audioRows(theme: theme)
        case "opus":
            opusRows(theme: theme)
        case "article":
            articleRows(theme: theme)
        case "ugcSeason":
            seasonSeriesRows(theme: theme)
        default:
            archiveVideoRows(data: data, theme: theme)
        }
    }

    @ViewBuilder
    private func archiveVideoRows(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        switch archiveState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadArchiveInitial() } }
        case .loaded(let items):
            if items.isEmpty {
                emptyListRow("暂无投稿视频", systemImage: "film", theme: theme)
            } else {
                ForEach(items) { item in
                    Button {
                        openVideo(bvid: item.bvid, title: item.title)
                    } label: {
                        MemberVideoListRow(
                            item: item,
                            palette: theme,
                            isLastWatched: fromViewAid != nil && item.param == fromViewAid
                        )
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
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
                        if item.id == items.last?.id, archiveHasMore, !isLoadingMoreArchive {
                            Task { await loadArchiveMore() }
                        }
                    }
                }

                if isLoadingMoreArchive {
                    loadingListRow(theme: theme)
                }
            }
        }
    }

    @ViewBuilder
    private func audioRows(theme: MemberThemePalette) -> some View {
        switch audioState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadAudioInitial() } }
        case .loaded(let items):
            if items.isEmpty {
                emptyListRow("暂无音频投稿", systemImage: "music.note", theme: theme)
            } else {
                ForEach(items) { item in
                    Button {
                        if let bvid = item.bvid, !bvid.isEmpty {
                            openVideo(bvid: bvid, title: item.title)
                        } else {
                            selectedAudio = item
                        }
                    } label: {
                        MemberAudioRow(item: item, palette: theme)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
                    .onAppear {
                        if item.id == items.last?.id, audioHasMore {
                            Task { await loadAudioMore() }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func opusRows(theme: MemberThemePalette) -> some View {
        switch opusState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadOpusInitial() } }
        case .loaded(let items):
            if items.isEmpty {
                emptyListRow("暂无图文投稿", systemImage: "photo.on.rectangle", theme: theme)
            } else {
                let pairs = chunked(items, size: 2)
                ForEach(Array(pairs.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(row) { item in
                            Button {
                                if let url = item.jumpURL { safariURL = url }
                            } label: {
                                MemberOpusGridCard(item: item, palette: theme)
                            }
                            .buttonStyle(.plain)
                        }
                        if row.count == 1 {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .onAppear {
                        if row.last?.id == items.last?.id, opusHasMore {
                            Task { await loadOpusMore() }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func articleRows(theme: MemberThemePalette) -> some View {
        switch articleState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadArticleInitial() } }
        case .loaded(let items):
            if items.isEmpty {
                emptyListRow("暂无专栏投稿", systemImage: "doc.text", theme: theme)
            } else {
                ForEach(items) { item in
                    Button {
                        if let url = item.jumpURL { safariURL = url }
                    } label: {
                        MemberArticleRow(item: item, palette: theme)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
                    .onAppear {
                        if item.id == items.last?.id, articleHasMore {
                            Task { await loadArticleMore() }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 主页分区（多栏视频网格 + 长按操作，参照 PiliPlus `member_home`）

    @ViewBuilder
    private func homeRows(data: MemberSpaceData, theme: MemberThemePalette) -> some View {
        let hasAnyHomeContent = !data.homeArchives.isEmpty || !data.homeFavourites.isEmpty
            || !data.homeCoinArchives.isEmpty || !data.homeLikeArchives.isEmpty
            || !data.homeArticles.isEmpty || !data.homeAudios.isEmpty || !data.homeBangumis.isEmpty

        if !hasAnyHomeContent {
            emptyListRow("TA 的主页暂未公开内容", systemImage: "sparkles", theme: theme)
        } else {
            // 1. 视频 2 列网格（长按操作）
            if !data.homeArchives.isEmpty {
                homeSectionHeader(title: "视频", count: data.archiveCount, theme: theme) {
                    selectedTabParam = "contribute"
                    if let videoSub = contributeSubItems.first(where: { $0.param == "video" }) {
                        selectedSubContributeID = videoSub.id
                    }
                }
                multiColumnVideoRows(Array(data.homeArchives.prefix(4)), owner: data.ownerModel, theme: theme)
            }

            // 2. 公开收藏夹
            if !data.homeFavourites.isEmpty {
                homeSectionHeader(title: "收藏", count: data.favouriteCount, theme: theme) {
                    selectedTabParam = "favorite"
                }
                ForEach(data.homeFavourites.prefix(3)) { folder in
                    Button {
                        activeDestination = .favoriteFolder(folder)
                    } label: {
                        HStack(spacing: 12) {
                            CoverView(assetName: folder.coverURL?.absoluteString)
                                .frame(width: 96)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(folder.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                                Text("\(Format.count(folder.mediaCount)) 个内容")
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryText)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(theme.tertiaryText)
                        }
                        .padding(10)
                        .background(theme.cardSurface, in: .rect(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }

            // 3. 最近投币的视频（2 列网格，长按操作）
            if !data.homeCoinArchives.isEmpty {
                homeSectionHeader(title: "最近投币的视频", count: data.coinArchiveCount, theme: theme) {
                    activeDestination = .coinLikeList(.coin)
                }
                multiColumnVideoRows(Array(data.homeCoinArchives.prefix(4)), owner: data.ownerModel, theme: theme)
            }

            // 4. 最近点赞的视频（2 列网格，长按操作）
            if !data.homeLikeArchives.isEmpty {
                homeSectionHeader(title: "最近点赞的视频", count: data.likeArchiveCount, theme: theme) {
                    activeDestination = .coinLikeList(.like)
                }
                multiColumnVideoRows(Array(data.homeLikeArchives.prefix(4)), owner: data.ownerModel, theme: theme)
            }

            // 5. 音频
            if !data.homeAudios.isEmpty {
                homeSectionHeader(title: "音频", count: data.audioCount, theme: theme) {
                    selectedTabParam = "contribute"
                    if let sub = contributeSubItems.first(where: { $0.param == "audio" }) {
                        selectedSubContributeID = sub.id
                    }
                }
                ForEach(data.homeAudios.prefix(3)) { audio in
                    Button {
                        if let bvid = audio.bvid, !bvid.isEmpty {
                            openVideo(bvid: bvid, title: audio.title)
                        } else {
                            selectedAudio = audio
                        }
                    } label: {
                        MemberAudioRow(item: audio, palette: theme)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
                }
            }

            // 6. 专栏 / 图文
            if !data.homeArticles.isEmpty {
                homeSectionHeader(title: "专栏 / 图文", count: data.articleCount, theme: theme) {
                    selectedTabParam = "contribute"
                    if let sub = contributeSubItems.first(where: { $0.param == "opus" || $0.param == "article" }) {
                        selectedSubContributeID = sub.id
                    }
                }
                ForEach(data.homeArticles.prefix(3)) { article in
                    Button {
                        if let url = article.jumpURL { safariURL = url }
                    } label: {
                        MemberArticleRow(item: article, palette: theme)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
                }
            }

            // 7. 追番（3 列网格）
            if !data.homeBangumis.isEmpty {
                homeSectionHeader(title: "追番", count: data.bangumiCount, theme: theme) {
                    selectedTabParam = "bangumi"
                }
                bangumiGridRows(Array(data.homeBangumis.prefix(6)), theme: theme)
            }

            // 8. 未开播直播间引导（参照 PiliPlus `member_home:_buildLiveItem`）
            if let live = data.live, live.hasRoom && !live.isLive {
                Button {
                    if let url = live.url ?? URL(string: "https://live.bilibili.com/\(live.roomID)") {
                        safariURL = url
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chart.bar.fill")
                        Text("TA 现在并没有直播，去 TA 直播间")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(theme.cardSurface, in: .rect(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 12, leading: 20, bottom: 8, trailing: 20))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
    }

    private func homeSectionHeader(title: String, count: Int, theme: MemberThemePalette, onMore: @escaping () -> Void) -> some View {
        HStack {
            HStack(spacing: 5) {
                Text(title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(theme.primaryText)
                if count > 0 {
                    Text("\(Format.count(count))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                }
            }
            Spacer()
            Button(action: onMore) {
                HStack(spacing: 2) {
                    Text("更多")
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(theme.secondaryText)
            }
            .buttonStyle(.plain)
        }
        .listRowInsets(EdgeInsets(top: 14, leading: 20, bottom: 6, trailing: 20))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func multiColumnVideoRows(_ items: [SpaceArchiveItem], owner: Owner, theme: MemberThemePalette) -> some View {
        let pairs = chunked(items, size: 2)
        ForEach(Array(pairs.enumerated()), id: \.offset) { _, row in
            HStack(alignment: .top, spacing: 12) {
                ForEach(row) { item in
                    MemberVideoGridCard(
                        item: item,
                        fallbackOwner: owner,
                        palette: theme,
                        onTap: { openVideo(bvid: item.bvid, title: item.title) },
                        onFavorite: {
                            guard let key = item.videoKey else { return }
                            uiState.requireLogin(services: services) {
                                favoriteTarget = key
                            }
                        },
                        onWatchLater: {
                            guard let key = item.videoKey else { return }
                            Task { await uiState.addWatchLater(videoKey: key, using: services) }
                        }
                    )
                }
                if row.count == 1 {
                    Color.clear.frame(maxWidth: .infinity)
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: - 动态 / 合集列表 / 收藏 / 追番 / 课堂分区

    @ViewBuilder
    private func dynamicRows(theme: MemberThemePalette) -> some View {
        switch dynamicState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadDynamicsInitial() } }
        case .loaded(let posts):
            if posts.isEmpty {
                emptyListRow("暂无动态", systemImage: "bubble.left.and.bubble.right", theme: theme)
            } else {
                ForEach(posts) { post in
                    DynamicXPostRow(
                        post: post,
                        onTapVideo: { bvid, title in openVideo(bvid: bvid, title: title) },
                        onTapBangumi: { epID, seasonID, title in
                            if let epID, epID > 0 {
                                playerRouter.openPGC(seasonID: seasonID, episodeID: epID, title: title)
                            } else if let url = post.mediaJumpURL {
                                safariURL = url
                            }
                        },
                        onTapLink: { url in safariURL = url },
                        onTapImages: { urls, idx in
                            lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: idx)
                        },
                        onTapComment: {
                            selectedDynamicDetail = post
                        },
                        onRepost: {
                            Task { await repostDynamic(post) }
                        },
                        onToggleLike: {
                            Task { await toggleDynamicLike(post) }
                        }
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
                    .onAppear {
                        if post.id == posts.last?.id, dynamicHasMore, !isLoadingMoreDynamic {
                            Task { await loadDynamicsMore() }
                        }
                    }
                }
                if isLoadingMoreDynamic {
                    loadingListRow(theme: theme)
                }
            }
        }
    }

    @ViewBuilder
    private func seasonSeriesRows(theme: MemberThemePalette) -> some View {
        switch seasonSeriesState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadSeasonSeriesInitial() } }
        case .loaded(let items):
            if items.isEmpty {
                emptyListRow("暂无合集或系列", systemImage: "rectangle.stack", theme: theme)
            } else {
                ForEach(items) { item in
                    Button {
                        activeDestination = .seasonSeriesDetail(item)
                    } label: {
                        MemberSeasonSeriesRow(item: item, palette: theme)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
                    .onAppear {
                        if item.id == items.last?.id, seasonSeriesHasMore {
                            Task { await loadSeasonSeriesMore() }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func favoriteRows(theme: MemberThemePalette) -> some View {
        switch favState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadFavorites() } }
        case .loaded(let sec):
            if sec.createdFolders.isEmpty && sec.collectedItems.isEmpty {
                emptyListRow("TA 暂未公开收藏夹", systemImage: "star", theme: theme)
            } else {
                if !sec.createdFolders.isEmpty {
                    Text("创建的收藏夹（\(Format.count(sec.createdCount))）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.secondaryText)
                        .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 4, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                    ForEach(sec.createdFolders) { folder in
                        Button {
                            activeDestination = .favoriteFolder(folder)
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(assetName: folder.coverURL?.absoluteString)
                                    .frame(width: 96)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(folder.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.primaryText)
                                        .lineLimit(1)
                                    Text("\(Format.count(folder.mediaCount)) 个内容\(folder.isPrivate ? " · 私密" : "")")
                                        .font(.caption)
                                        .foregroundStyle(theme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.tertiaryText)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(theme.dividerColor)
                    }
                }

                if !sec.collectedItems.isEmpty {
                    Text("订阅与收藏（\(Format.count(sec.collectedCount))）")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(theme.secondaryText)
                        .listRowInsets(EdgeInsets(top: 14, leading: 20, bottom: 4, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)

                    ForEach(sec.collectedItems) { item in
                        Button {
                            activeDestination = .subscriptionDetail(item)
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(assetName: item.coverURL?.absoluteString)
                                    .frame(width: 96)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(theme.primaryText)
                                        .lineLimit(2)
                                    Text("\(item.kind.label) · \(Format.count(item.mediaCount)) 个内容")
                                        .font(.caption)
                                        .foregroundStyle(theme.secondaryText)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(theme.tertiaryText)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(theme.dividerColor)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bangumiRows(theme: MemberThemePalette) -> some View {
        switch bangumiState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadBangumiInitial() } }
        case .loaded(let items):
            if items.isEmpty {
                emptyListRow("暂无公开追番", systemImage: "movieclapper", theme: theme)
            } else {
                bangumiGridRows(items, theme: theme, onReachEnd: {
                    if bangumiHasMore { Task { await loadBangumiMore() } }
                })
            }
        }
    }

    @ViewBuilder
    private func bangumiGridRows(_ items: [SpaceBangumiItem], theme: MemberThemePalette, onReachEnd: (() -> Void)? = nil) -> some View {
        let triples = chunked(items, size: 3)
        ForEach(Array(triples.enumerated()), id: \.offset) { _, row in
            HStack(alignment: .top, spacing: 10) {
                ForEach(row) { item in
                    Button {
                        activeDestination = .bangumiDetail(item.seasonID)
                    } label: {
                        MemberBangumiGridCard(item: item, palette: theme)
                    }
                    .buttonStyle(.plain)
                }
                if row.count < 3 {
                    ForEach(0..<(3 - row.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .onAppear {
                if row.last?.id == items.last?.id { onReachEnd?() }
            }
        }
    }

    @ViewBuilder
    private func cheeseRows(theme: MemberThemePalette) -> some View {
        switch cheeseState {
        case .loading:
            loadingListRow(theme: theme)
        case .failed:
            retryListRow(theme: theme) { Task { await loadCheeseInitial() } }
        case .loaded(let items):
            if items.isEmpty {
                emptyListRow("暂无课堂内容", systemImage: "graduationcap", theme: theme)
            } else {
                ForEach(items) { item in
                    Button {
                        if let url = item.linkURL { safariURL = url }
                    } label: {
                        MemberCheeseRow(item: item, palette: theme)
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 20))
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(theme.dividerColor)
                    .onAppear {
                        if item.id == items.last?.id, cheeseHasMore {
                            Task { await loadCheeseMore() }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 右上角 `...` 菜单（完整对齐图 3 与 PiliPlus）

    private var moreToolbarMenu: some View {
        Menu {
            if !isOwner {
                Button {
                    showBlockConfirm = true
                } label: {
                    Label(
                        relationState.isBlocked ? "移除黑名单" : "加入黑名单",
                        systemImage: "nosign"
                    )
                }

                if services.account.state.isAuthenticated && isFollowedByTarget {
                    Button {
                        showRemoveFanConfirm = true
                    } label: {
                        Label("移除粉丝", systemImage: "person.badge.minus")
                    }
                }
            }

            if let spaceURL = URL(string: "https://space.bilibili.com/\(mid)") {
                ShareLink(
                    item: spaceURL,
                    subject: Text(displayName),
                    message: Text("分享 UP 主 \(displayName) - \(spaceURL.absoluteString)")
                ) {
                    Label(isOwner ? "分享我的主页" : "分享UP主", systemImage: "square.and.arrow.up")
                }
            }

            Button {
                if let url = URL(string: "https://www.bilibili.com/blackboard/disablelink/go-to-up-space.html?mid=\(mid)") {
                    safariURL = url
                }
            } label: {
                Label("添加至桌面", systemImage: "plus.app")
            }

            Button {
                activeDestination = .webArchive(mid: mid, username: displayName)
            } label: {
                Label("网页投稿", systemImage: "puzzlepiece.extension")
            }

            if !isOwner && services.account.state.isAuthenticated && relationState.isFollowing {
                Button {
                    Task { await loadAndShowFollowTime() }
                } label: {
                    Label("关注时间", systemImage: "clock.badge.checkmark")
                }
            }

            if !reservations.isEmpty {
                Button {
                    showReserveSheet = true
                } label: {
                    Label("预约活动（\(Format.count(reservations.count))）", systemImage: "bell")
                }
            }

            if !isOwner {
                Divider()
                Button(role: .destructive) {
                    uiState.requireLogin(services: services) {
                        showReportSheet = true
                    }
                } label: {
                    Label("举报", systemImage: "exclamationmark.circle")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("更多操作")
    }

    // MARK: - 导航目的地分发

    @ViewBuilder
    private func destinationView(_ dest: Destination) -> some View {
        switch dest {
        case .search(let targetMID, let name):
            MemberSearchView(mid: targetMID, username: name, onOpenVideo: onOpenVideoFromSheet)
        case .webArchive(let targetMID, let name):
            MemberWebArchiveView(mid: targetMID, username: name, onOpenVideo: onOpenVideoFromSheet)
        case .conversation(let conv):
            ConversationDetailView(conversation: conv) { acknowledgedID in
                uiState.acknowledgedConversationIDs.insert(acknowledgedID)
                Task { await uiState.refreshUnread(using: services) }
            }
        case .seasonSeriesDetail(let ss):
            MemberSeasonSeriesDetailView(
                mid: mid,
                item: ss,
                authorName: displayName,
                authorFaceURL: spaceData?.faceURL ?? BilibiliConstants.normalizedHTTPSURL(from: initialFace),
                onOpenVideo: onOpenVideoFromSheet
            )
        case .favoriteFolder(let folder):
            FavoriteFolderDetailView(folder: folder)
        case .subscriptionDetail(let sub):
            SubscriptionDetailView(item: sub)
        case .bangumiDetail(let sid):
            BangumiDetailView(seasonID: sid)
        case .coinLikeList(let mode):
            MemberCoinLikeArchiveListView(
                mid: mid,
                owner: spaceData?.ownerModel ?? Owner(mid: mid, name: displayName, face: initialFace),
                mode: mode,
                onOpenVideo: onOpenVideoFromSheet
            )
        case .contacts(let tab):
            ContactsView(initialTab: tab, targetMID: mid, targetName: displayName)
        case .member(let route):
            MemberSpaceView(
                mid: route.mid,
                initialName: route.initialName,
                initialFace: route.initialFace,
                fromViewAid: route.fromViewAid,
                onOpenVideoFromSheet: onOpenVideoFromSheet
            )
        }
    }

    // MARK: - 辅助列表状态行

    private func loadingListRow(theme: MemberThemePalette) -> some View {
        HStack {
            Spacer()
            ProgressView()
                .tint(theme.secondaryText)
            Spacer()
        }
        .padding(.vertical, 24)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func retryListRow(theme: MemberThemePalette, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 10) {
            Text("加载失败")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
            Button("重试", action: retry)
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func emptyListRow(_ text: String, systemImage: String, theme: MemberThemePalette) -> some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(theme.tertiaryText)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func usernameColor(for data: MemberSpaceData, theme: MemberThemePalette) -> Color {
        switch data.nameHighlight() {
        case .pink: .pink
        case .aprilFoolsGreen: .green
        case .normal: theme.primaryText
        }
    }

    private func chunked<T>(_ array: [T], size: Int) -> [[T]] {
        guard size > 0 else { return [] }
        return stride(from: 0, to: array.count, by: size).map {
            Array(array[$0..<min($0 + size, array.count)])
        }
    }

    // MARK: - 数据加载与业务动作

    private func loadSpace(showLoading: Bool = true) async {
        guard let member = services.member else {
            loadState = .failed
            return
        }
        let isInitialLoad = (spaceData == nil)
        if showLoading && isInitialLoad {
            hasCompletedInitialLoad = false
            contentVisible = false
            loadState = .loading
        }
        do {
            let data = try await member.fetchSpace(mid: mid, fromViewAid: fromViewAid)
            spaceData = data
            relationState = data.relation
            isFollowedByTarget = data.isFollowedByTarget
            reservations = data.reservations

            // 初始化默认选中分区（优先服务端 default_tab，若无则优先投稿/动态）
            if !data.tabs.contains(where: { $0.param == selectedTabParam }) {
                if let def = data.defaultTabParam, data.tabs.contains(where: { $0.param == def }) {
                    selectedTabParam = def
                } else if data.tabs.contains(where: { $0.param == "contribute" }) {
                    selectedTabParam = "contribute"
                } else if let first = data.tabs.first {
                    selectedTabParam = first.param
                }
            }
            if let firstSub = data.tabs.first(where: { $0.param == "contribute" })?.subItems.first,
               !contributeSubItems.contains(where: { $0.id == selectedSubContributeID }) {
                selectedSubContributeID = firstSub.id
            }

            // 预填追番首屏（与 PiliPlus 一致）
            if bangumiItems.isEmpty && !data.homeBangumis.isEmpty {
                bangumiItems = data.homeBangumis
                bangumiPage = 2
                bangumiHasMore = data.homeBangumis.count < data.bangumiCount
                bangumiState = .loaded(bangumiItems)
            }

            if isInitialLoad {
                // 首次载入时并行预取封面图 + 主色板 + 头像缓存 + 首屏分区内容，
                // 全部就绪后一次性无漂移呈现，避免 Sheet 打开后 UI 乱动或中途变色。
                let faceURL = data.faceURL
                async let paletteTask: Void = updatePaletteFromCover()
                async let sectionTask: Void = loadActiveSectionIfNeeded()
                async let avatarWarmTask: Void = warmAvatarCache(url: faceURL)
                _ = await (paletteTask, sectionTask, avatarWarmTask)
                hasCompletedInitialLoad = true
                loadState = .loaded(data)
            } else {
                loadState = .loaded(data)
                await updatePaletteFromCover()
                await loadActiveSectionIfNeeded()
            }
        } catch {
            if !isCancellationError(error) {
                if spaceData == nil {
                    loadState = .failed
                } else {
                    uiState.showToast(AppUIState.errorMessage(for: error, fallback: "刷新失败"))
                }
            }
        }
    }

    private func warmAvatarCache(url: URL?) async {
        guard let url else { return }
        _ = await RemoteImageLoader.shared.loadImage(from: url)
    }

    private func updatePaletteFromCover() async {
        guard let url = primaryCoverURL ?? spaceData?.faceURL else {
            #if canImport(UIKit)
            heroCoverImage = nil
            #endif
            palette = MemberThemePalette.fallback(for: systemColorScheme)
            return
        }
        #if canImport(UIKit)
        let result = await CoverColorExtractor.shared.extractWithImage(from: url)
        if !Task.isCancelled {
            heroCoverImage = result.image
            if let sample = result.sample {
                palette = MemberThemePalette.fromSample(sample)
            } else {
                palette = MemberThemePalette.fallback(for: systemColorScheme)
            }
        }
        #else
        if let sample = await CoverColorExtractor.shared.extract(from: url) {
            palette = MemberThemePalette.fromSample(sample)
        } else {
            palette = MemberThemePalette.fallback(for: systemColorScheme)
        }
        #endif
    }

    private func loadActiveSectionIfNeeded() async {
        switch selectedTabParam {
        case "contribute":
            let subParam = activeContributeSubItem?.param ?? "video"
            switch subParam {
            case "audio": await loadAudioInitial()
            case "opus": await loadOpusInitial()
            case "article": await loadArticleInitial()
            case "ugcSeason": await loadSeasonSeriesInitial()
            default: await loadArchiveInitial()
            }
        case "dynamic":
            if case .loading = dynamicState { await loadDynamicsInitial() }
        case "season_series":
            if case .loading = seasonSeriesState { await loadSeasonSeriesInitial() }
        case "favorite":
            if case .loading = favState { await loadFavorites() }
        case "bangumi":
            if case .loading = bangumiState { await loadBangumiInitial() }
        case "cheese":
            if case .loading = cheeseState { await loadCheeseInitial() }
        default:
            break
        }
    }

    private func reloadCurrentSection() async {
        switch selectedTabParam {
        case "contribute":
            let subParam = activeContributeSubItem?.param ?? "video"
            switch subParam {
            case "audio": await loadAudioInitial()
            case "opus": await loadOpusInitial()
            case "article": await loadArticleInitial()
            case "ugcSeason": await loadSeasonSeriesInitial()
            default: await loadArchiveInitial()
            }
        case "dynamic": await loadDynamicsInitial()
        case "season_series": await loadSeasonSeriesInitial()
        case "favorite": await loadFavorites()
        case "bangumi": await loadBangumiInitial()
        case "cheese": await loadCheeseInitial()
        default: break
        }
    }

    private func activeArchiveKind() -> MemberContributeKind {
        switch activeContributeSubItem?.param ?? "video" {
        case "charging_video": .charging
        case "season_video": .season
        case "series": .series
        case "comic": .comic
        default: .video
        }
    }

    private func loadArchiveInitial() async {
        guard let member = services.member else { archiveState = .failed; return }
        archiveState = .loading
        isLocatingLastWatched = false
        archiveNext = nil
        let kind = activeArchiveKind()
        do {
            let page = try await member.fetchArchive(
                mid: mid,
                kind: kind,
                aid: nil,
                order: kind == .video ? archiveOrder : nil,
                sortAsc: kind == .video ? false : archiveSortAsc,
                page: kind == .charging ? 1 : nil,
                next: nil,
                seasonID: activeContributeSubItem?.seasonID,
                seriesID: activeContributeSubItem?.seriesID,
                includeCursor: false
            )
            archiveItems = page.items
            archiveCount = page.count ?? spaceData?.archiveCount
            archiveNext = page.nextCursor
            archiveHasMore = page.hasNext
            archiveState = .loaded(archiveItems)
        } catch {
            // App 投稿游标失败时自动回退 Web WBI 接口兜底
            if kind == .video, let web = try? await member.fetchWebArchive(
                mid: mid,
                tid: 0,
                specialType: nil,
                keyword: nil,
                order: archiveOrder == .click ? .click : .pubdate,
                page: 1
            ) {
                archiveItems = web.items
                archiveCount = web.totalCount
                archiveHasMore = false
                archiveState = .loaded(archiveItems)
            } else if !isCancellationError(error) {
                archiveState = .failed
            }
        }
    }

    private func loadArchiveMore() async {
        guard let member = services.member, !isLoadingMoreArchive, archiveHasMore else { return }
        isLoadingMoreArchive = true
        defer { isLoadingMoreArchive = false }
        let kind = activeArchiveKind()
        let lastAid = kind == .video ? archiveItems.last?.param : nil
        let nextPage = kind == .charging ? (archiveItems.count / 20 + 1) : nil
        if let page = try? await member.fetchArchive(
            mid: mid,
            kind: kind,
            aid: lastAid,
            order: kind == .video ? archiveOrder : nil,
            sortAsc: kind == .video ? false : archiveSortAsc,
            page: nextPage,
            next: archiveNext,
            seasonID: activeContributeSubItem?.seasonID,
            seriesID: activeContributeSubItem?.seriesID,
            includeCursor: false
        ) {
            let existing = Set(archiveItems.map(\.id))
            archiveItems.append(contentsOf: page.items.filter { !existing.contains($0.id) })
            archiveNext = page.nextCursor
            archiveHasMore = page.hasNext
            archiveState = .loaded(archiveItems)
        }
    }

    private func locateFromViewAid(_ aid: String) async {
        guard let member = services.member else { return }
        isLocatingLastWatched = true
        archiveState = .loading
        do {
            let page = try await member.fetchArchive(
                mid: mid,
                kind: .video,
                aid: aid,
                order: archiveOrder,
                sortAsc: false,
                page: nil,
                next: nil,
                seasonID: nil,
                seriesID: nil,
                includeCursor: true
            )
            archiveItems = page.items
            archiveHasMore = page.hasNext
            archiveState = .loaded(archiveItems)
            uiState.showToast("已定位至上次观看")
        } catch {
            isLocatingLastWatched = false
            await loadArchiveInitial()
        }
    }

    private func loadAudioInitial() async {
        guard let member = services.member else { audioState = .failed; return }
        audioState = .loading
        audioPage = 1
        do {
            let res = try await member.fetchAudio(mid: mid, page: 1)
            audioItems = res.items
            audioHasMore = res.hasMore
            audioState = .loaded(audioItems)
        } catch {
            if !isCancellationError(error) { audioState = .failed }
        }
    }

    private func loadAudioMore() async {
        guard let member = services.member, audioHasMore else { return }
        let next = audioPage + 1
        if let res = try? await member.fetchAudio(mid: mid, page: next) {
            let existing = Set(audioItems.map(\.id))
            audioItems.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            audioPage = next
            audioHasMore = res.hasMore
            audioState = .loaded(audioItems)
        }
    }

    private func loadOpusInitial() async {
        guard let member = services.member else { opusState = .failed; return }
        opusState = .loading
        opusPage = 1
        opusOffset = ""
        do {
            let res = try await member.fetchOpus(mid: mid, page: 1, offset: "")
            opusItems = res.items
            opusOffset = res.nextOffset ?? ""
            opusHasMore = res.hasMore
            opusState = .loaded(opusItems)
        } catch {
            if !isCancellationError(error) { opusState = .failed }
        }
    }

    private func loadOpusMore() async {
        guard let member = services.member, opusHasMore else { return }
        let next = opusPage + 1
        if let res = try? await member.fetchOpus(mid: mid, page: next, offset: opusOffset) {
            let existing = Set(opusItems.map(\.id))
            opusItems.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            opusPage = next
            opusOffset = res.nextOffset ?? ""
            opusHasMore = res.hasMore
            opusState = .loaded(opusItems)
        }
    }

    private func loadArticleInitial() async {
        guard let member = services.member else { articleState = .failed; return }
        articleState = .loading
        articlePage = 1
        do {
            let res = try await member.fetchArticle(mid: mid, page: 1)
            articleItems = res.items
            articleHasMore = res.hasMore
            articleState = .loaded(articleItems)
        } catch {
            if !isCancellationError(error) { articleState = .failed }
        }
    }

    private func loadArticleMore() async {
        guard let member = services.member, articleHasMore else { return }
        let next = articlePage + 1
        if let res = try? await member.fetchArticle(mid: mid, page: next) {
            let existing = Set(articleItems.map(\.id))
            articleItems.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            articlePage = next
            articleHasMore = res.hasMore
            articleState = .loaded(articleItems)
        }
    }

    private func loadSeasonSeriesInitial() async {
        guard let member = services.member else { seasonSeriesState = .failed; return }
        seasonSeriesState = .loading
        seasonSeriesPage = 1
        do {
            let res = try await member.fetchSeasonSeries(mid: mid, page: 1)
            seasonSeriesItems = res.items
            seasonSeriesHasMore = res.hasMore
            seasonSeriesState = .loaded(seasonSeriesItems)
        } catch {
            if !isCancellationError(error) { seasonSeriesState = .failed }
        }
    }

    private func loadSeasonSeriesMore() async {
        guard let member = services.member, seasonSeriesHasMore else { return }
        let next = seasonSeriesPage + 1
        if let res = try? await member.fetchSeasonSeries(mid: mid, page: next) {
            let existing = Set(seasonSeriesItems.map(\.id))
            seasonSeriesItems.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            seasonSeriesPage = next
            seasonSeriesHasMore = res.hasMore
            seasonSeriesState = .loaded(seasonSeriesItems)
        }
    }

    private func loadDynamicsInitial() async {
        guard let member = services.member else { dynamicState = .failed; return }
        dynamicState = .loading
        dynamicNextOffset = nil
        do {
            let res = try await member.fetchMemberDynamics(mid: mid, offset: nil)
            dynamicItems = res.items
            dynamicNextOffset = res.nextOffset
            dynamicHasMore = res.hasMore
            dynamicState = .loaded(dynamicItems)
        } catch {
            if !isCancellationError(error) { dynamicState = .failed }
        }
    }

    private func loadDynamicsMore() async {
        guard let member = services.member, !isLoadingMoreDynamic, dynamicHasMore, let offset = dynamicNextOffset else { return }
        isLoadingMoreDynamic = true
        defer { isLoadingMoreDynamic = false }
        if let res = try? await member.fetchMemberDynamics(mid: mid, offset: offset) {
            let existing = Set(dynamicItems.map(\.id))
            dynamicItems.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            dynamicNextOffset = res.nextOffset
            dynamicHasMore = res.hasMore
            dynamicState = .loaded(dynamicItems)
        }
    }

    private func loadFavorites() async {
        guard let member = services.member else { favState = .failed; return }
        favState = .loading
        do {
            let sec = try await member.fetchSpaceFavorites(mid: mid)
            favSection = sec
            favState = .loaded(sec)
        } catch {
            if !isCancellationError(error) { favState = .failed }
        }
    }

    private func loadBangumiInitial() async {
        guard let member = services.member else { bangumiState = .failed; return }
        bangumiState = .loading
        bangumiPage = 1
        do {
            let res = try await member.fetchArchive(
                mid: mid, kind: .bangumi, aid: nil, order: nil, sortAsc: false,
                page: 1, next: nil, seasonID: nil, seriesID: nil, includeCursor: false
            )
            let mapped = res.items.compactMap { item -> SpaceBangumiItem? in
                guard let sid = item.seasonID ?? Int(item.param), sid > 0 else { return nil }
                return SpaceBangumiItem(
                    seasonID: sid,
                    title: item.title,
                    coverURL: item.coverURL,
                    subtitle: item.publishDate?.formatted(.relative(presentation: .named)) ?? item.publishTimeText,
                    badge: item.badges.first,
                    progressText: nil
                )
            }
            bangumiItems = mapped
            bangumiHasMore = res.hasNext
            bangumiState = .loaded(bangumiItems)
        } catch {
            if !isCancellationError(error) { bangumiState = .failed }
        }
    }

    private func loadBangumiMore() async {
        guard let member = services.member, bangumiHasMore else { return }
        let next = bangumiPage + 1
        if let res = try? await member.fetchArchive(
            mid: mid, kind: .bangumi, aid: nil, order: nil, sortAsc: false,
            page: next, next: nil, seasonID: nil, seriesID: nil, includeCursor: false
        ) {
            let existing = Set(bangumiItems.map(\.id))
            let mapped = res.items.compactMap { item -> SpaceBangumiItem? in
                guard let sid = item.seasonID ?? Int(item.param), sid > 0, !existing.contains(sid) else { return nil }
                return SpaceBangumiItem(
                    seasonID: sid,
                    title: item.title,
                    coverURL: item.coverURL,
                    subtitle: item.publishDate?.formatted(.relative(presentation: .named)) ?? item.publishTimeText,
                    badge: item.badges.first,
                    progressText: nil
                )
            }
            bangumiItems.append(contentsOf: mapped)
            bangumiPage = next
            bangumiHasMore = res.hasNext
            bangumiState = .loaded(bangumiItems)
        }
    }

    private func loadCheeseInitial() async {
        guard let member = services.member else { cheeseState = .failed; return }
        cheeseState = .loading
        cheesePage = 1
        do {
            let res = try await member.fetchCheese(mid: mid, page: 1)
            cheeseItems = res.items
            cheeseHasMore = res.hasMore
            cheeseState = .loaded(cheeseItems)
        } catch {
            if !isCancellationError(error) { cheeseState = .failed }
        }
    }

    private func loadCheeseMore() async {
        guard let member = services.member, cheeseHasMore else { return }
        let next = cheesePage + 1
        if let res = try? await member.fetchCheese(mid: mid, page: next) {
            let existing = Set(cheeseItems.map(\.id))
            cheeseItems.append(contentsOf: res.items.filter { !existing.contains($0.id) })
            cheesePage = next
            cheeseHasMore = res.hasMore
            cheeseState = .loaded(cheeseItems)
        }
    }

    // MARK: - 互动动作（播放最新 / 关注 / 特别关注 / 拉黑 / 私信 / 关注时间 / 动态点赞转发）

    private func openVideo(bvid: String, title: String) {
        guard !bvid.isEmpty else { return }
        if let onOpenVideoFromSheet {
            onOpenVideoFromSheet(bvid, title)
        } else {
            playerRouter.open(bvid: bvid, title: title)
        }
    }

    private func playLatestContent(data: MemberSpaceData) {
        if let latest = data.latestPlayableVideo ?? archiveItems.first(where: { !$0.bvid.isEmpty }) {
            openVideo(bvid: latest.bvid, title: latest.title)
            return
        }
        if let audio = data.latestPlayableAudio ?? audioItems.first {
            if let bvid = audio.bvid, !bvid.isEmpty {
                openVideo(bvid: bvid, title: audio.title)
            } else {
                selectedAudio = audio
            }
            return
        }
        // 若空间聚合里未带首条，实时拉取一条最新视频
        Task {
            guard let member = services.member else { return }
            if let page = try? await member.fetchArchive(
                mid: mid, kind: .video, aid: nil, order: .pubdate, sortAsc: false,
                page: nil, next: nil, seasonID: nil, seriesID: nil, includeCursor: false
            ), let first = page.items.first(where: { !$0.bvid.isEmpty }) {
                openVideo(bvid: first.bvid, title: first.title)
            } else if let audioPage = try? await member.fetchAudio(mid: mid, page: 1),
                      let firstAudio = audioPage.items.first {
                selectedAudio = firstAudio
            } else {
                uiState.showToast("暂无可播放内容")
            }
        }
    }

    private func handlePrimaryFollowTap() async {
        if relationState.isBlocked {
            await toggleBlock()
            return
        }
        guard services.account.state.isAuthenticated else {
            uiState.presentAddAccountLoginSheet()
            return
        }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        do {
            try await services.interactions.setFollowing(true, mid: mid)
            relationState = isFollowedByTarget ? .mutual : .following
            uiState.showToast("已关注 \(displayName)")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "关注失败"))
        }
    }

    private func performUnfollow() async {
        guard services.account.state.isAuthenticated else { return }
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        do {
            try await services.interactions.setFollowing(false, mid: mid)
            relationState = .none
            uiState.showToast("已取消关注")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "取消关注失败"))
        }
    }

    private func toggleSpecialFollow() async {
        guard let member = services.member else { return }
        let targetSpecial = relationState != .special
        isTogglingFollow = true
        defer { isTogglingFollow = false }
        do {
            try await member.setSpecialFollow(targetSpecial, mid: mid)
            relationState = targetSpecial ? .special : (isFollowedByTarget ? .mutual : .following)
            uiState.showToast(targetSpecial ? "已加入特别关注" : "已移除特别关注")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "操作失败"))
        }
    }

    private func toggleBlock() async {
        if relationState.isBlocked {
            if await uiState.unblockUser(mid: mid, using: services) {
                relationState = .none
            }
        } else {
            if await uiState.blockUser(mid: mid, name: displayName, using: services) {
                relationState = .blocked
            }
        }
    }

    private func performRemoveFan() async {
        guard let member = services.member else { return }
        do {
            try await member.removeFan(mid: mid)
            isFollowedByTarget = false
            if relationState == .mutual { relationState = .following }
            uiState.showToast("已移除粉丝")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "移除粉丝失败"))
        }
    }

    private func openDirectMessage() {
        uiState.requireLogin(services: services) {
            let conv = Conversation(
                id: .init(mid: mid, type: 1),
                title: displayName,
                avatarURL: spaceData?.faceURL ?? BilibiliConstants.normalizedHTTPSURL(from: initialFace),
                lastMessage: nil,
                lastMessageAt: nil,
                maxSeqno: 0,
                unread: 0,
                isPinned: false,
                isMuted: false,
                isSpecialFollow: relationState == .special,
                isOfficial: spaceData?.officialVerify == .organizationBlue
            )
            activeDestination = .conversation(conv)
        }
    }

    private func loadAndShowFollowTime() async {
        if followTimeText != nil {
            showFollowTimeAlert = true
            return
        }
        guard let member = services.member else { return }
        do {
            let rel = try await member.fetchUserRelation(mid: mid)
            if let mtime = rel.mtime {
                followTimeText = "关注时间：\(mtime.formatted(date: .numeric, time: .standard))"
            } else {
                followTimeText = "暂无关注时间记录"
            }
            showFollowTimeAlert = true
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "获取关注时间失败"))
        }
    }

    private func repostDynamic(_ post: DynamicPost) async {
        guard let dynamics = services.dynamics else { return }
        uiState.requireLogin(services: services) {
            Task {
                do {
                    try await dynamics.publish(text: "转发动态", reposting: post.id)
                    uiState.showToast("已转发到动态")
                } catch {
                    uiState.showToast(AppUIState.errorMessage(for: error, fallback: "转发动态失败"))
                }
            }
        }
    }

    private func toggleDynamicLike(_ post: DynamicPost) async {
        guard let dynamics = services.dynamics,
              let idx = dynamicItems.firstIndex(where: { $0.id == post.id }) else { return }
        guard services.account.state.isAuthenticated else {
            uiState.presentAddAccountLoginSheet()
            return
        }
        let target = !(dynamicItems[idx].isLiked ?? false)
        dynamicItems[idx].isLiked = target
        dynamicItems[idx].likeCount = max(0, dynamicItems[idx].likeCount + (target ? 1 : -1))
        dynamicState = .loaded(dynamicItems)
        do {
            try await dynamics.setLiked(target, id: post.id)
        } catch {
            dynamicItems[idx].isLiked = !target
            dynamicItems[idx].likeCount = max(0, dynamicItems[idx].likeCount + (target ? -1 : 1))
            dynamicState = .loaded(dynamicItems)
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "点赞失败"))
        }
    }
}

// MARK: - 可选原图跨 App 拖拽修饰符

private struct OptionalDraggableImageModifier: ViewModifier {
    let url: URL?
    let filename: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if let url {
            content.draggable(OriginalImageDragItem(url: url, filename: filename)) {
                BilibiliImage(source: url.absoluteString) {
                    RoundedRectangle(cornerRadius: 12).fill(Color.platformSecondaryFill)
                }
                .frame(width: 120, height: 120)
                .clipShape(.rect(cornerRadius: 14, style: .continuous))
            }
        } else {
            content
        }
    }
}

// MARK: - 空间动态详情弹窗

private struct MemberDynamicDetailSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(\.dismiss) private var dismiss

    let post: DynamicPost
    let onOpenVideo: (String, String) -> Void

    @State private var fullPost: DynamicPost?
    @State private var replies: [Reply] = []
    @State private var isLoading = false
    @State private var selectedRootReply: Reply?
    @State private var showRootReplySheet = false
    @State private var lightboxPayload: ImageLightboxPayload?

    private var displayedPost: DynamicPost { fullPost ?? post }
    private var commentOID: Int? { displayedPost.commentID.flatMap(Int.init) }
    private var commentType: Int { displayedPost.commentType ?? 17 }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    DynamicXPostRow(
                        post: displayedPost,
                        onTapVideo: { bvid, title in
                            dismiss()
                            onOpenVideo(bvid, title)
                        },
                        onTapBangumi: { epID, seasonID, title in
                            if let epID, epID > 0 {
                                dismiss()
                                playerRouter.openPGC(seasonID: seasonID, episodeID: epID, title: title)
                            }
                        },
                        onTapLink: { _ in },
                        onTapImages: { urls, idx in
                            lightboxPayload = ImageLightboxPayload(urls: urls, initialIndex: idx)
                        },
                        onTapComment: {},
                        onToggleLike: {}
                    )

                    Divider()

                    HStack {
                        Text("评论")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if commentOID != nil {
                            Button {
                                uiState.requireLogin(services: services) {
                                    showRootReplySheet = true
                                }
                            } label: {
                                Label("发评论", systemImage: "square.and.pencil")
                                    .font(.caption.weight(.semibold))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    if isLoading && replies.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 28)
                    } else if replies.isEmpty {
                        Text("暂无评论")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                    } else {
                        ForEach(replies) { reply in
                            Button {
                                selectedRootReply = reply
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 10) {
                                        AvatarView(assetName: reply.member.avatar, size: 32)
                                        Text(reply.member.uname)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(reply.member.isVIP ? .pink : .primary)
                                        Spacer()
                                        Text(reply.postedAt, format: .relative(presentation: .named))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    BiliRichTextView(text: reply.content.message, emotes: reply.content.emotes, emoteSize: 18)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 56)
                        }
                    }
                }
            }
            .navigationTitle("动态详情")
            #if os(iOS)
            .platformInlineNavigationTitle()
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            #if !os(macOS)
            .sheet(item: $selectedRootReply) { root in
                if let oid = commentOID {
                    ReplyDetailSheet(
                        aid: oid,
                        commentType: commentType,
                        rootReply: root,
                        onReplyPublished: { _ in }
                    )
                }
            }
            .sheet(isPresented: $showRootReplySheet) {
                if let oid = commentOID {
                    RootReplyComposerSheet(
                        aid: oid,
                        commentType: commentType,
                        videoTitle: displayedPost.authorName ?? "动态",
                        currentVideoContext: nil,
                        services: services,
                        onPublished: { newReply in
                            replies.insert(newReply, at: 0)
                            uiState.showToast("评论已发布")
                        },
                        onError: { msg in uiState.showToast(msg) }
                    )
                }
            }
            #endif
            #if os(iOS)
            .fullScreenCover(item: $lightboxPayload) { payload in
                ImageLightboxView(payload: payload)
            }
            #else
            .imageLightbox(item: $lightboxPayload)
            #endif
        }
        .presentationDetents([.medium, .large])
        .task {
            guard let dynamics = services.dynamics else { return }
            isLoading = true
            defer { isLoading = false }
            async let detailTask = try? await dynamics.detail(id: post.id)
            async let repliesTask = try? await dynamics.replies(for: post, sort: .hot, page: 1)
            if let loaded = await detailTask { fullPost = loaded }
            if let page = await repliesTask { replies = page.items }
        }
    }
}
