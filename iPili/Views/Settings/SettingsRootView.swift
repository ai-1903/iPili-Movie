import SwiftUI

/// iOS 系统设置风格的完整设置主页：
/// - 顶部独立 Group：「精简设置」（隐藏进阶/非高频项，但搜索仍可搜到）
/// - 5 大分组：【通用、推荐、播放器、搜索】、【弹幕、评论、视频播放、黑名单】、【外观、个性化】、【同步、消息】、【高级选项】
/// - 底部原生搜索框（可搜索全部设置项并扁平展示）
struct SettingsRootView: View {
    enum Category: String, Hashable, Identifiable {
        case general, recommend, player, search
        case danmaku, comments, videoPlay, blocklist
        case appearance, personalization
        case sync, messages
        case advanced

        var id: String { rawValue }
    }

    private struct SearchableEntry: Identifiable {
        let id: String
        let title: String
        let categoryName: String
        let keywords: [String]
        let category: Category
        let isAdvanced: Bool
    }

    @Environment(AppServices.self) private var services
    @State private var searchText = ""

    private var simplified: Bool {
        services.settings.preferences.simplifiedSettings
    }

    private static let allEntries: [SearchableEntry] = [
        .init(id: "gen.browser", title: "外部浏览器打开链接", categoryName: "通用", keywords: ["浏览器", "safari", "链接"], category: .general, isAdvanced: false),
        .init(id: "gen.haptics", title: "触感反馈", categoryName: "通用", keywords: ["震动", "触感"], category: .general, isAdvanced: false),
        .init(id: "rec.filter", title: "推荐流过滤", categoryName: "推荐", keywords: ["推荐", "过滤", "播放量", "时长"], category: .recommend, isAdvanced: false),
        .init(id: "rec.promo", title: "隐藏推广与广告卡片", categoryName: "推荐", keywords: ["推广", "广告"], category: .recommend, isAdvanced: false),
        .init(id: "rec.related", title: "展示相关视频推荐", categoryName: "推荐", keywords: ["相关视频"], category: .recommend, isAdvanced: false),
        .init(id: "play.autoplay", title: "自动播放", categoryName: "播放器", keywords: ["自动播放", "开播"], category: .player, isAdvanced: false),
        .init(id: "play.bg", title: "后台播放与画中画", categoryName: "播放器", keywords: ["后台", "画中画", "pip"], category: .player, isAdvanced: false),
        .init(id: "play.gesture", title: "播放器手势（滑动快进/双击/长按倍速）", categoryName: "播放器", keywords: ["滑动", "快进", "快退", "倍速", "手势"], category: .player, isAdvanced: false),
        .init(id: "play.quality", title: "默认清晰度", categoryName: "播放器", keywords: ["清晰度", "1080", "画质"], category: .player, isAdvanced: false),
        .init(id: "play.decoder", title: "解码设置", categoryName: "播放器", keywords: ["硬解", "软解", "解码"], category: .player, isAdvanced: true),
        .init(id: "play.subtitle", title: "字幕外观预设", categoryName: "播放器", keywords: ["字幕", "预设", "大号", "透明"], category: .player, isAdvanced: false),
        .init(id: "search.history", title: "记录搜索历史", categoryName: "搜索", keywords: ["搜索", "历史"], category: .search, isAdvanced: false),
        .init(id: "search.hot", title: "展示搜索热词与今日推荐", categoryName: "搜索", keywords: ["热词", "今日推荐", "热搜"], category: .search, isAdvanced: false),
        .init(id: "dm.enable", title: "默认开启弹幕", categoryName: "弹幕", keywords: ["弹幕", "开关"], category: .danmaku, isAdvanced: false),
        .init(id: "dm.smart", title: "智能屏蔽与类型屏蔽", categoryName: "弹幕", keywords: ["屏蔽", "智能", "滚动", "顶部", "底部", "彩色"], category: .danmaku, isAdvanced: false),
        .init(id: "dm.vip", title: "显示会员彩色弹幕", categoryName: "弹幕", keywords: ["会员", "大会员", "彩色", "渐变"], category: .danmaku, isAdvanced: false),
        .init(id: "dm.style", title: "弹幕显示区域、字体与速度", categoryName: "弹幕", keywords: ["区域", "字体", "不透明度", "时长", "行高"], category: .danmaku, isAdvanced: false),
        .init(id: "dm.rules", title: "弹幕屏蔽词管理", categoryName: "弹幕", keywords: ["屏蔽词", "正则", "文件夹"], category: .danmaku, isAdvanced: false),
        .init(id: "cmt.sort", title: "默认评论排序", categoryName: "评论", keywords: ["评论", "最热", "最新"], category: .comments, isAdvanced: false),
        .init(id: "cmt.ip", title: "显示评论 IP 属地", categoryName: "评论", keywords: ["ip", "属地"], category: .comments, isAdvanced: false),
        .init(id: "vp.resume", title: "记忆播放进度与自动连播", categoryName: "视频播放", keywords: ["续播", "连播", "片头"], category: .videoPlay, isAdvanced: false),
        .init(id: "blk.users", title: "黑名单与屏蔽规则", categoryName: "黑名单", keywords: ["黑名单", "拉黑", "屏蔽"], category: .blocklist, isAdvanced: false),
        .init(id: "app.badges", title: "显示时长角标与认证徽章", categoryName: "外观", keywords: ["时长", "认证", "闪电"], category: .appearance, isAdvanced: false),
        .init(id: "per.density", title: "紧凑卡片密度", categoryName: "个性化", keywords: ["紧凑", "密度"], category: .personalization, isAdvanced: true),
        .init(id: "sync.history", title: "同步观看历史到 BiliBili", categoryName: "同步", keywords: ["同步", "历史", "上报"], category: .sync, isAdvanced: false),
        .init(id: "msg.badge", title: "消息未读角标与系统消息聚合", categoryName: "消息", keywords: ["消息", "未读", "系统消息"], category: .messages, isAdvanced: false),
        .init(id: "adv.wbi", title: "弹幕 WBI 签名与高码率音频", categoryName: "高级选项", keywords: ["wbi", "音频", "调试"], category: .advanced, isAdvanced: true),
    ]

    private var matchingEntries: [SearchableEntry] {
        let key = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }
        return Self.allEntries.filter { entry in
            entry.title.localizedCaseInsensitiveContains(key)
                || entry.categoryName.localizedCaseInsensitiveContains(key)
                || entry.keywords.contains { $0.localizedCaseInsensitiveContains(key) }
        }
    }

    var body: some View {
        @Bindable var settings = services.settings

        List {
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if matchingEntries.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    ForEach(matchingEntries) { entry in
                        NavigationLink(value: entry.category) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title)
                                    .foregroundStyle(.primary)
                                Text(entry.categoryName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                // 顶部独立 Group：精简设置
                Section {
                    Toggle(isOn: $settings.preferences.simplifiedSettings) {
                        HStack(spacing: 12) {
                            SettingsIconBadge(systemImage: "sparkles", tint: .indigo)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("精简设置")
                                Text("隐藏低频进阶项，仍可通过底部搜索找到")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Group 1：通用、推荐、播放器、搜索
                Section {
                    categoryRow("通用", icon: "gear", tint: .gray, category: .general)
                    categoryRow("推荐", icon: "flame.fill", tint: .orange, category: .recommend)
                    categoryRow("播放器", icon: "play.rectangle.fill", tint: .blue, category: .player)
                    categoryRow("搜索", icon: "magnifyingglass", tint: .teal, category: .search)
                }

                // Group 2：弹幕、评论、视频播放、黑名单
                Section {
                    categoryRow("弹幕", icon: "captions.bubble.fill", tint: .pink, category: .danmaku)
                    categoryRow("评论", icon: "text.bubble.fill", tint: .green, category: .comments)
                    categoryRow("视频播放", icon: "film.fill", tint: .purple, category: .videoPlay)
                    categoryRow("黑名单", icon: "hand.raised.fill", tint: .red, category: .blocklist)
                }

                // Group 3：外观、个性化
                Section {
                    categoryRow("外观", icon: "circle.lefthalf.filled", tint: .primary, category: .appearance)
                    if !simplified {
                        categoryRow("个性化", icon: "slider.horizontal.3", tint: .cyan, category: .personalization)
                    }
                }

                // Group 4：同步、消息
                Section {
                    categoryRow("同步", icon: "arrow.triangle.2.circlepath", tint: .blue, category: .sync)
                    categoryRow("消息", icon: "bell.badge.fill", tint: .red, category: .messages)
                }

                // Group 5：高级选项
                if !simplified {
                    Section {
                        categoryRow("高级选项", icon: "wrench.and.screwdriver.fill", tint: .gray, category: .advanced)
                    }
                }
            }
        }
        .navigationTitle("设置")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "搜索设置")
        .toolbar {
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
        }
        #else
        .searchable(text: $searchText, prompt: "搜索设置")
        #endif
        .navigationDestination(for: Category.self) { category in
            destinationView(for: category)
        }
    }

    private func categoryRow(_ title: String, icon: String, tint: Color, category: Category) -> some View {
        NavigationLink(value: category) {
            HStack(spacing: 12) {
                SettingsIconBadge(systemImage: icon, tint: tint)
                Text(title)
            }
        }
    }

    @ViewBuilder
    private func destinationView(for category: Category) -> some View {
        switch category {
        case .general:
            GeneralSettingsPage()
        case .recommend:
            RecommendSettingsPage()
        case .player:
            PlayerSettingsPage()
        case .search:
            SearchSettingsPage()
        case .danmaku:
            DanmakuSettingsPage()
        case .comments:
            CommentsSettingsPage()
        case .videoPlay:
            VideoPlaybackSettingsPage()
        case .blocklist:
            BlocklistSettingsPage()
        case .appearance:
            AppearanceSettingsPage()
        case .personalization:
            PersonalizationSettingsPage()
        case .sync:
            SyncSettingsPage()
        case .messages:
            MessagesSettingsPage()
        case .advanced:
            AdvancedSettingsPage()
        }
    }
}

// MARK: - 1. 通用设置

private struct GeneralSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("触感反馈", isOn: $settings.preferences.enableHaptics)
                Toggle("默认使用系统外部浏览器打开链接", isOn: $settings.preferences.useSystemBrowser)
            }
        }
        .navigationTitle("通用")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 2. 推荐设置

private struct RecommendSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                NavigationLink {
                    SettingsToggleSubpage(
                        title: "推荐流过滤",
                        footer: "开启后将自动隐藏低于指定播放量或时长的推荐视频。",
                        isEnabled: $settings.preferences.enableHomeRecommendFilter
                    ) {
                        Section("过滤阈值") {
                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "最低播放量",
                                    options: [
                                        (0, "不限制", nil),
                                        (1_000, "1,000 播放以上", nil),
                                        (10_000, "1 万播放以上", nil),
                                        (50_000, "5 万播放以上", nil),
                                        (100_000, "10 万播放以上", nil),
                                    ],
                                    selection: $settings.preferences.minPlayCountFilter
                                )
                            } label: {
                                LabeledContent("最低播放量", value: settings.preferences.minPlayCountFilter == 0 ? "不限制" : "\(settings.preferences.minPlayCountFilter)")
                            }

                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "最短时长",
                                    options: [
                                        (0, "不限制", nil),
                                        (30, "30 秒以上", nil),
                                        (60, "1 分钟以上", nil),
                                        (180, "3 分钟以上", nil),
                                        (300, "5 分钟以上", nil),
                                    ],
                                    selection: $settings.preferences.minDurationFilterSeconds
                                )
                            } label: {
                                LabeledContent("最短时长", value: settings.preferences.minDurationFilterSeconds == 0 ? "不限制" : "\(settings.preferences.minDurationFilterSeconds) 秒")
                            }
                        }
                    }
                } label: {
                    LabeledContent("推荐流过滤", value: settings.preferences.enableHomeRecommendFilter ? "已开启" : "关闭")
                }

                Toggle("隐藏推广与广告卡片", isOn: $settings.preferences.hidePromotedContent)
                Toggle("详情页展示相关视频", isOn: $settings.preferences.enableRelatedVideos)
            }
        }
        .navigationTitle("推荐")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 3. 播放器设置

private struct PlayerSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("播放行为") {
                Toggle("进入详情页自动播放", isOn: $settings.preferences.autoplay)
                NavigationLink {
                    SettingsToggleSubpage(
                        title: "后台播放",
                        footer: "切回桌面或锁屏时继续播放音频，并可选择自动开启画中画。",
                        isEnabled: $settings.preferences.backgroundPlayback
                    ) {
                        Section {
                            Toggle("切后台自动进入画中画", isOn: $settings.preferences.autoPiPOnBackground)
                        }
                    }
                } label: {
                    LabeledContent("后台播放", value: settings.preferences.backgroundPlayback ? "已开启" : "关闭")
                }
            }

            Section("手势与控制") {
                Toggle("左右滑动快进/快退", isOn: $settings.preferences.enableHorizontalSwipeSeek)
                Toggle("双击屏幕播放/暂停", isOn: $settings.preferences.enableDoubleTapPlayPause)
                NavigationLink {
                    SettingsToggleSubpage(
                        title: "长按倍速播放",
                        isEnabled: $settings.preferences.enableLongPressSpeed
                    ) {
                        Section("倍速倍率") {
                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "长按倍速",
                                    options: [
                                        (1.5, "1.5x", nil),
                                        (2.0, "2.0x", "推荐"),
                                        (3.0, "3.0x", nil),
                                    ],
                                    selection: $settings.preferences.longPressSpeed
                                )
                            } label: {
                                LabeledContent("长按倍速", value: String(format: "%.1fx", settings.preferences.longPressSpeed))
                            }
                        }
                    }
                } label: {
                    LabeledContent("长按倍速", value: settings.preferences.enableLongPressSpeed ? String(format: "%.1fx", settings.preferences.longPressSpeed) : "关闭")
                }
            }

            Section("画质、解码与字幕") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "默认清晰度",
                        options: [
                            (112, "1080P+ 高码率", "需大会员"),
                            (80, "1080P 高清", "推荐"),
                            (64, "720P 高清", nil),
                            (32, "480P 清晰", nil),
                            (16, "360P 流畅", nil),
                        ],
                        selection: $settings.preferences.defaultQuality
                    )
                } label: {
                    LabeledContent("默认清晰度", value: qualityLabel(settings.preferences.defaultQuality))
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "解码设置",
                        options: DecoderPreference.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.preferredDecoder
                    )
                } label: {
                    LabeledContent("解码设置", value: settings.preferences.preferredDecoder.label)
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "字幕外观预设",
                        options: SubtitleAppearancePreset.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.subtitlePreset
                    )
                } label: {
                    LabeledContent("字幕外观预设", value: settings.preferences.subtitlePreset.label)
                }

                Toggle("有可用字幕时自动开启", isOn: $settings.preferences.autoEnableSubtitle)
            }
        }
        .navigationTitle("播放器")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func qualityLabel(_ qn: Int) -> String {
        switch qn {
        case 112: "1080P+"
        case 80: "1080P"
        case 64: "720P"
        case 32: "480P"
        default: "360P"
        }
    }
}

// MARK: - 4. 搜索设置

private struct SearchSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("记录本地搜索历史", isOn: $settings.preferences.saveSearchHistory)
                Toggle("展示搜索热词", isOn: $settings.preferences.showHotwords)
                Toggle("展示今日推荐（大家都在搜）", isOn: $settings.preferences.showTrendingSearch)
            }
        }
        .navigationTitle("搜索")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 5. 弹幕设置（与播放器内弹幕设置共用数据源）

struct DanmakuSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("基础") {
                Toggle("默认开启弹幕", isOn: $settings.preferences.danmakuEnabled)
                Toggle("显示会员彩色弹幕", isOn: $settings.preferences.danmakuShowVIPColorful)
                Toggle("合并重复弹幕", isOn: $settings.preferences.danmakuMergeDuplicates)
            }

            Section("智能屏蔽（等级 \(settings.preferences.danmakuSmartFilterLevel)）") {
                Slider(
                    value: Binding(
                        get: { Double(settings.preferences.danmakuSmartFilterLevel) },
                        set: { settings.preferences.danmakuSmartFilterLevel = Int($0.rounded()) }
                    ),
                    in: 0...10,
                    step: 1
                )
            }

            Section("屏蔽词与按类型屏蔽") {
                NavigationLink("屏蔽词管理") {
                    BlockRuleListView(kind: .danmaku, title: "弹幕屏蔽词管理")
                }
                Toggle("屏蔽滚动弹幕", isOn: $settings.preferences.danmakuBlockScroll)
                Toggle("屏蔽顶部弹幕", isOn: $settings.preferences.danmakuBlockTop)
                Toggle("屏蔽底部弹幕", isOn: $settings.preferences.danmakuBlockBottom)
                Toggle("屏蔽彩色弹幕", isOn: $settings.preferences.danmakuBlockColor)
                Toggle("屏蔽高级/特殊弹幕", isOn: $settings.preferences.danmakuBlockSpecial)
            }

            Section("显示参数") {
                sliderRow("显示区域", value: $settings.preferences.danmakuShowArea, range: 0.25...1.0, format: { "\(Int($0 * 100))%" })
                sliderRow("不透明度", value: $settings.preferences.danmakuOpacity, range: 0.1...1.0, format: { "\(Int($0 * 100))%" })
                sliderRow("字体大小", value: $settings.preferences.danmakuFontSize, range: 12...28, format: { "\(Int($0.rounded())) pt" })
                sliderRow("全屏字体大小", value: $settings.preferences.danmakuFullscreenFontSize, range: 14...32, format: { "\(Int($0.rounded())) pt" })
                sliderRow("滚动弹幕时长", value: $settings.preferences.danmakuScrollDuration, range: 3...15, format: { String(format: "%.1f 秒", $0) })
                sliderRow("静态弹幕时长", value: $settings.preferences.danmakuStaticDuration, range: 2...10, format: { String(format: "%.1f 秒", $0) })
                sliderRow("弹幕行高", value: $settings.preferences.danmakuLineHeight, range: 1.0...2.0, format: { String(format: "%.2fx", $0) })
            }

            Section {
                Button(role: .destructive) {
                    services.settings.resetDanmakuSettings()
                } label: {
                    Text("重置设置")
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
        .navigationTitle("弹幕设置")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        format: (Double) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Text(format(value.wrappedValue))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 6. 评论设置

private struct CommentsSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "默认评论排序",
                        options: [
                            (ReplySortMode.hot, "按热度（最热）", nil),
                            (ReplySortMode.latest, "按时间（最新）", nil),
                        ],
                        selection: $settings.preferences.defaultReplySort
                    )
                } label: {
                    LabeledContent("默认评论排序", value: settings.preferences.defaultReplySort == .hot ? "最热" : "最新")
                }

                Toggle("显示评论 IP 属地", isOn: $settings.preferences.showReplyIPLocation)
                Toggle("渲染 BiliBili 评论表情", isOn: $settings.preferences.enableCommentEmotes)
                Toggle("自动展开折叠评论", isOn: $settings.preferences.expandFoldedReplies)
            }
        }
        .navigationTitle("评论")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 7. 视频播放设置

private struct VideoPlaybackSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("记忆上次播放进度", isOn: $settings.preferences.rememberPlaybackPosition)
                Toggle("分 P / 合集自动连播", isOn: $settings.preferences.autoPlayNextEpisode)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "默认播放顺序",
                        options: PlaybackOrderMode.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.playOrder
                    )
                } label: {
                    LabeledContent("默认播放顺序", value: settings.preferences.playOrder.label)
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "默认倍速",
                        options: [
                            (0.5, "0.5x", nil),
                            (0.75, "0.75x", nil),
                            (1.0, "1.0x（正常）", nil),
                            (1.25, "1.25x", nil),
                            (1.5, "1.5x", nil),
                            (2.0, "2.0x", nil),
                        ],
                        selection: $settings.preferences.defaultPlaybackSpeed
                    )
                } label: {
                    LabeledContent("默认倍速", value: String(format: "%.2gx", settings.preferences.defaultPlaybackSpeed))
                }
            }
        }
        .navigationTitle("视频播放")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

// MARK: - 8. 黑名单与屏蔽规则

private struct BlocklistSettingsPage: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var blockedUsers: [BlockedUser] = []
    @State private var state: LoadState<[BlockedUser]> = .loading

    var body: some View {
        List {
            Section("本地屏蔽规则") {
                NavigationLink("弹幕屏蔽词管理") {
                    BlockRuleListView(kind: .danmaku, title: "弹幕屏蔽词管理")
                }
                NavigationLink("标题 / 动态关键词屏蔽") {
                    BlockRuleListView(kind: .keyword, title: "关键词屏蔽")
                }
                NavigationLink("UP 主 / 评论用户名屏蔽") {
                    BlockRuleListView(kind: .creator, title: "用户名屏蔽")
                }
            }

            Section("账号云端黑名单") {
                if !services.account.state.isAuthenticated {
                    Text("登录后可查看和管理 BiliBili 账号黑名单")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    switch state {
                    case .loading:
                        ProgressView("加载黑名单…")
                    case .failed:
                        Button("加载失败，点按重试") {
                            Task { await loadBlockedUsers() }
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
                            }
                            .swipeActions(edge: .trailing) {
                                Button("取消拉黑", role: .destructive) {
                                    Task { await unblock(user) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("黑名单")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            await loadBlockedUsers()
        }
    }

    private func loadBlockedUsers() async {
        guard services.account.state.isAuthenticated else { return }
        state = .loading
        do {
            let page = try await services.blocking.page(after: nil)
            blockedUsers = page.items
            state = .loaded(blockedUsers)
        } catch {
            if !isCancellationError(error) {
                state = .failed
            }
        }
    }

    private func unblock(_ user: BlockedUser) async {
        do {
            try await services.blocking.setBlocked(false, mid: user.mid)
            blockedUsers.removeAll { $0.mid == user.mid }
            state = .loaded(blockedUsers)
            uiState.showToast("已取消拉黑")
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "操作失败"))
        }
    }
}

// MARK: - 9. 外观 / 个性化 / 同步 / 消息 / 高级选项

private struct AppearanceSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("视频封面显示时长角标", isOn: $settings.preferences.showVideoDurationBadge)
                Toggle("显示官方认证闪电徽章", isOn: $settings.preferences.showCreatorVerifyBadge)
            }
        }
        .navigationTitle("外观")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct PersonalizationSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("紧凑卡片密度", isOn: $settings.preferences.compactCardDensity)
            }
        }
        .navigationTitle("个性化")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct SyncSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("播放视频时同步观看历史到 BiliBili", isOn: $settings.preferences.syncHistoryToBilibili)
            }
        }
        .navigationTitle("同步")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct MessagesSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("显示消息未读红点角标", isOn: $settings.preferences.showInboxUnreadBadge)
                Toggle("系统通知聚合为单个会话", isOn: $settings.preferences.mergeSystemNotifications)
            }
        }
        .navigationTitle("消息")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct AdvancedSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                Toggle("弹幕拉取优先使用 WBI 签名接口", isOn: $settings.preferences.useWbiForDanmaku)
                Toggle("优先选择高码率音轨", isOn: $settings.preferences.preferHighBitrateAudio)
                Toggle("播放器显示调试统计覆盖层", isOn: $settings.preferences.enableDebugOverlay)
            }
        }
        .navigationTitle("高级选项")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
