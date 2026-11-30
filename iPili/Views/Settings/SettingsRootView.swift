import SwiftUI

/// iOS 系统设置风格的完整设置主页（全量对齐 PiliPlus 可支持的 iOS 设置项，含 WebDAV 同步与弹幕云端屏蔽词同步）：
/// - 顶部独立 Group：「精简设置」（隐藏低频进阶项，但底部搜索仍可搜到全部项）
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
    }

    @Environment(AppServices.self) private var services
    @State private var searchText = ""

    private var simplified: Bool {
        services.settings.preferences.simplifiedSettings
    }

    private static let allEntries: [SearchableEntry] = [
        .init(id: "gen.browser", title: "外部浏览器打开链接", categoryName: "通用", keywords: ["浏览器", "safari", "链接"], category: .general),
        .init(id: "gen.haptics", title: "震动/触感反馈", categoryName: "通用", keywords: ["震动", "触感"], category: .general),
        .init(id: "gen.slide", title: "侧滑关闭二级页面", categoryName: "通用", keywords: ["侧滑", "手势", "返回"], category: .general),
        .init(id: "gen.livephoto", title: "预览 Live Photo / 图片保存", categoryName: "通用", keywords: ["live", "photo", "静默下载", "图片菜单"], category: .general),
        .init(id: "gen.ai", title: "启用 AI 总结与检查更新", categoryName: "通用", keywords: ["ai", "总结", "更新"], category: .general),
        .init(id: "gen.cache", title: "最大缓存大小与 HTTP/2 重试", categoryName: "通用", keywords: ["缓存", "http2", "重试"], category: .general),
        .init(id: "rec.source", title: "首页推荐来源与刷新保留", categoryName: "推荐", keywords: ["推荐来源", "刷新", "上次看到"], category: .recommend),
        .init(id: "rec.filter", title: "推荐流过滤（点赞率/时长/播放量/关键词）", categoryName: "推荐", keywords: ["推荐", "过滤", "点赞率", "播放量", "时长", "关键词", "分区"], category: .recommend),
        .init(id: "rec.exempt", title: "已关注 UP 豁免与相关视频过滤", categoryName: "推荐", keywords: ["豁免", "相关视频", "推广", "热门"], category: .recommend),
        .init(id: "play.autoplay", title: "自动播放与提前初始化播放器", categoryName: "播放器", keywords: ["自动播放", "初始化"], category: .player),
        .init(id: "play.bg", title: "后台播放、画中画与后台音频服务", categoryName: "播放器", keywords: ["后台", "画中画", "pip", "音频"], category: .player),
        .init(id: "play.gesture", title: "播放手势（滑动快进/双击/长按倍速/亮音量/全屏手势）", categoryName: "播放器", keywords: ["滑动", "快进", "快退", "双击", "长按", "倍速", "亮度", "音量", "手势"], category: .player),
        .init(id: "play.fs", title: "全屏控件（锁定/截图/电量/操作按钮/全屏方向）", categoryName: "播放器", keywords: ["全屏", "锁定", "截图", "电量", "方向", "底部进度条"], category: .player),
        .init(id: "play.extra", title: "高能进度条、缩略图预览、双指缩放与在线人数", categoryName: "播放器", keywords: ["高能", "预览", "双指", "在看", "简介", "分段", "分p"], category: .player),
        .init(id: "play.subtitle", title: "字幕自动偏好、外观预设与拖拽调整", categoryName: "播放器", keywords: ["字幕", "预设", "大号", "透明", "ai"], category: .player),
        .init(id: "search.all", title: "搜索历史、搜索建议、热词、今日推荐与默认词", categoryName: "搜索", keywords: ["搜索", "历史", "建议", "热词", "今日推荐", "默认词"], category: .search),
        .init(id: "dm.base", title: "弹幕开关、点击弹幕、会员彩色弹幕与合并重复", categoryName: "弹幕", keywords: ["弹幕", "开关", "会员", "彩色", "合并"], category: .danmaku),
        .init(id: "dm.block", title: "弹幕屏蔽词管理（关键词/正则/用户/云端同步）", categoryName: "弹幕", keywords: ["屏蔽词", "正则", "用户", "同步", "智能屏蔽"], category: .danmaku),
        .init(id: "dm.style", title: "弹幕显示区域、不透明度、字号、时长与行高", categoryName: "弹幕", keywords: ["区域", "字体", "不透明度", "时长", "行高", "重置"], category: .danmaku),
        .init(id: "cmt.all", title: "评论显示、排序、折叠行数、防带货与关键词过滤", categoryName: "评论", keywords: ["评论", "最热", "最新", "楼中楼", "折叠", "带货", "反诈", "ip", "表情"], category: .comments),
        .init(id: "vp.quality", title: "硬解、免登录 1080P、默认/蜂窝画质音质与编码", categoryName: "视频播放", keywords: ["硬解", "1080", "画质", "音质", "蜂窝", "hevc", "av1", "直播"], category: .videoPlay),
        .init(id: "vp.cdn", title: "CDN、缓冲设置、空降助手与番剧跳过片头片尾", categoryName: "视频播放", keywords: ["cdn", "缓冲", "空降助手", "片头", "片尾", "连播", "续播"], category: .videoPlay),
        .init(id: "blk.users", title: "云端黑名单、本地屏蔽词规则与 Buvid 设置", categoryName: "黑名单", keywords: ["黑名单", "拉黑", "屏蔽", "buvid"], category: .blocklist),
        .init(id: "app.ui", title: "横屏适配、界面缩放、图片质量、勋章与头像装饰", categoryName: "外观", keywords: ["横屏", "缩放", "图片质量", "勋章", "装饰", "时长", "认证"], category: .appearance),
        .init(id: "per.dyn", title: "动态展示、未读检查、反诈、带货过滤、快速收藏与追番表", categoryName: "个性化", keywords: ["动态", "未读", "带货", "快速收藏", "追番", "紧凑"], category: .personalization),
        .init(id: "sync.webdav", title: "WebDAV 配置备份与恢复同步", categoryName: "同步", keywords: ["webdav", "备份", "恢复", "同步", "云端"], category: .sync),
        .init(id: "sync.history", title: "观看历史同步与弹幕屏蔽词云端同步", categoryName: "同步", keywords: ["历史", "同步", "屏蔽词"], category: .sync),
        .init(id: "msg.all", title: "消息未读标记、禁用收到的赞与系统通知聚合", categoryName: "消息", keywords: ["消息", "未读", "收到的赞", "系统消息"], category: .messages),
        .init(id: "adv.all", title: "WBI 弹幕、代理设置、SSL 验证、调试覆盖层与清缓存", categoryName: "高级选项", keywords: ["wbi", "代理", "proxy", "ssl", "调试", "缓存"], category: .advanced),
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
        .platformInlineNavigationTitle()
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
        case .general: GeneralSettingsPage()
        case .recommend: RecommendSettingsPage()
        case .player: PlayerSettingsPage()
        case .search: SearchSettingsPage()
        case .danmaku: DanmakuSettingsPage()
        case .comments: CommentsSettingsPage()
        case .videoPlay: VideoPlaybackSettingsPage()
        case .blocklist: BlocklistSettingsPage()
        case .appearance: AppearanceSettingsPage()
        case .personalization: PersonalizationSettingsPage()
        case .sync: SyncSettingsPage()
        case .messages: MessagesSettingsPage()
        case .advanced: AdvancedSettingsPage()
        }
    }
}

// MARK: - 1. 通用设置（对齐 PiliPlus extra_settings iOS 项）

private struct GeneralSettingsPage: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(AppUpdateCoordinator.self) private var updateCoordinator: AppUpdateCoordinator?

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("交互与浏览") {
                Toggle("震动 / 触感反馈", isOn: $settings.preferences.enableHaptics)
                Toggle("侧滑关闭二级页面", isOn: $settings.preferences.slideDismissSecondaryPage)
                Toggle("使用外部浏览器打开链接", isOn: $settings.preferences.useSystemBrowser)
                Toggle("启用 AI 总结", isOn: $settings.preferences.enableAISummary)
                Toggle("启动时检查更新", isOn: $settings.preferences.autoCheckUpdate)
                Button {
                    Task {
                        guard let updateCoordinator else { return }
                        switch await updateCoordinator.checkManually() {
                        case .updateAvailable:
                            break
                        case .upToDate:
                            uiState.showToast("当前已是最新版本（v\(AppUpdateService.currentBundleVersion)）")
                        case .failed(let message):
                            uiState.showToast(message)
                        }
                    }
                } label: {
                    HStack {
                        Text("立即检查更新")
                        Spacer()
                        if updateCoordinator?.isChecking == true {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("v\(AppUpdateService.currentBundleVersion)")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(updateCoordinator?.isChecking == true)
            }

            Section("图片与媒体") {
                Toggle("预览 Live Photo", isOn: $settings.preferences.enableLivePhoto)
                Toggle("静默下载图片", isOn: $settings.preferences.silentDownloadImage)
                Toggle("长按显示图片菜单", isOn: $settings.preferences.enableImageLongPressMenu)
            }

            Section("网络与缓存") {
                Toggle("启用 HTTP/2", isOn: $settings.preferences.enableHTTP2)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "连接重试次数",
                        options: [0, 1, 2, 3, 5, 8].map { ($0, $0 == 0 ? "禁用 (0)" : "\($0.formatted()) 次", nil) },
                        selection: $settings.preferences.networkRetryCount
                    )
                } label: {
                    LabeledContent("连接重试次数", value: "\(settings.preferences.networkRetryCount.formatted()) 次")
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "连接重试间隔",
                        options: [0, 100, 200, 500, 1000].map { ($0, "\($0.formatted()) ms", nil) },
                        selection: $settings.preferences.networkRetryDelayMs
                    )
                } label: {
                    LabeledContent("连接重试间隔", value: "\(settings.preferences.networkRetryDelayMs.formatted()) ms")
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "最大缓存大小",
                        options: [128, 256, 512, 1024, 2048].map { ($0, "\($0.formatted()) MB", nil) },
                        selection: $settings.preferences.maxCacheSizeMB
                    )
                } label: {
                    LabeledContent("最大缓存大小", value: "\(settings.preferences.maxCacheSizeMB.formatted()) MB")
                }
            }
        }
        .navigationTitle("通用")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}

// MARK: - 2. 推荐设置（对齐 PiliPlus recommend_settings）

private struct RecommendSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("推荐流") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "首页推荐来源",
                        options: RcmdSourceOption.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.rcmdSource
                    )
                } label: {
                    LabeledContent("首页推荐来源", value: settings.preferences.rcmdSource.label)
                }

                Toggle("保留首页推荐刷新", isOn: $settings.preferences.enableSaveLastRcmd)
                Toggle("显示上次看到位置提示", isOn: $settings.preferences.showLastRcmdTip)
                Toggle("显示热门推荐入口", isOn: $settings.preferences.showHotRecommendEntry)
                Toggle("隐藏推广与广告卡片", isOn: $settings.preferences.hidePromotedContent)
                Toggle("详情页展示相关视频", isOn: $settings.preferences.enableRelatedVideos)
            }

            Section("推荐过滤") {
                NavigationLink {
                    SettingsToggleSubpage(
                        title: "推荐流数值过滤",
                        footer: "开启后将自动隐藏低于指定点赞率、播放量或时长的推荐视频。",
                        isEnabled: $settings.preferences.enableHomeRecommendFilter
                    ) {
                        Section("过滤阈值") {
                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "最低点赞率",
                                    options: [0, 1, 2, 3, 4].map { ($0, $0 == 0 ? "不限制" : Format.percent($0), nil) },
                                    selection: $settings.preferences.minLikeRatioPercent
                                )
                            } label: {
                                LabeledContent("最低点赞率", value: settings.preferences.minLikeRatioPercent == 0 ? "不限制" : Format.percent(settings.preferences.minLikeRatioPercent))
                            }

                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "最低播放量",
                                    options: [0, 50, 100, 500, 1_000, 10_000, 50_000].map { ($0, $0 == 0 ? "不限制" : "\(Format.count($0)) 播放以上", nil) },
                                    selection: $settings.preferences.minPlayCountFilter
                                )
                            } label: {
                                LabeledContent("最低播放量", value: settings.preferences.minPlayCountFilter == 0 ? "不限制" : "\(Format.count(settings.preferences.minPlayCountFilter))")
                            }

                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "最短视频时长",
                                    options: [0, 30, 60, 90, 120, 300].map { ($0, $0 == 0 ? "不限制" : "\($0.formatted()) 秒以上", nil) },
                                    selection: $settings.preferences.minDurationFilterSeconds
                                )
                            } label: {
                                LabeledContent("最短视频时长", value: settings.preferences.minDurationFilterSeconds == 0 ? "不限制" : "\(settings.preferences.minDurationFilterSeconds.formatted()) 秒")
                            }
                        }
                    }
                } label: {
                    LabeledContent("推荐流数值过滤", value: settings.preferences.enableHomeRecommendFilter ? "已开启" : "关闭")
                }

                NavigationLink("标题关键词过滤") {
                    BlockRuleListView(kind: .keyword, title: "标题关键词过滤")
                }
                NavigationLink("分区关键词过滤") {
                    BlockRuleListView(kind: .zone, title: "分区关键词过滤")
                }
                Toggle("已关注 UP 豁免推荐过滤", isOn: $settings.preferences.exemptFollowedUpFromFilter)
                Toggle("过滤器应用于详情页相关视频", isOn: $settings.preferences.applyFilterToRelatedVideos)
            }
        }
        .navigationTitle("推荐")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}

// MARK: - 3. 播放器设置（对齐 PiliPlus play_settings iOS 项）

private struct PlayerSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("播放与后台") {
                Toggle("进入详情页自动播放", isOn: $settings.preferences.autoplay)
                Toggle("提前初始化播放器", isOn: $settings.preferences.preInitPlayer)
                    .disabled(true)
                NavigationLink {
                    SettingsToggleSubpage(
                        title: "后台播放",
                        footer: "切回桌面或锁屏时继续播放音频，并可选择自动开启画中画。",
                        isEnabled: $settings.preferences.backgroundPlayback
                    ) {
                        Section {
                            Toggle("后台画中画（PiP）", isOn: $settings.preferences.autoPiPOnBackground)
                            Toggle("后台音频服务", isOn: $settings.preferences.enableBackgroundAudioService)
                                .disabled(true)
                        }
                    }
                } label: {
                    LabeledContent("后台播放", value: settings.preferences.backgroundPlayback ? "已开启" : "关闭")
                }
                Toggle("播放器设置仅对当前生效", isOn: $settings.preferences.tempPlayerConfig)
                    .disabled(true)
            }

            Section("手势与进度控制") {
                NavigationLink {
                    SettingsToggleSubpage(
                        title: "左右滑动快进/快退",
                        isEnabled: $settings.preferences.enableHorizontalSwipeSeek
                    ) {
                        Section("滑动参数") {
                            Toggle("使用相对时长（按视频总长百分比）", isOn: $settings.preferences.useRelativeSlide)
                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "滑动快进/快退时长",
                                    options: [25, 50, 90, 100].map { ($0, settings.preferences.useRelativeSlide ? Format.percent($0) : "\($0.formatted())s", nil) },
                                    selection: $settings.preferences.sliderDurationSeconds
                                )
                            } label: {
                                LabeledContent("滑动总跨度", value: settings.preferences.useRelativeSlide ? Format.percent(settings.preferences.sliderDurationSeconds) : "\(settings.preferences.sliderDurationSeconds.formatted())s")
                            }
                        }
                    }
                } label: {
                    LabeledContent("左右滑动快进/快退", value: settings.preferences.enableHorizontalSwipeSeek ? "已开启" : "关闭")
                }

                NavigationLink {
                    SettingsToggleSubpage(
                        title: "双击快退/快进",
                        footer: "开启后左侧双击快退、右侧双击快进；关闭则双击均为播放/暂停。",
                        isEnabled: $settings.preferences.enableDoubleTapSeek
                    ) {
                        Section("跨度") {
                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "双击快进/快退时长",
                                    options: [5, 10, 15, 30].map { ($0, "\($0.formatted()) 秒", nil) },
                                    selection: $settings.preferences.doubleTapSeekSeconds
                                )
                            } label: {
                                LabeledContent("单次跨度", value: "\(settings.preferences.doubleTapSeekSeconds.formatted()) 秒")
                            }
                        }
                    }
                } label: {
                    LabeledContent("双击快退/快进", value: settings.preferences.enableDoubleTapSeek ? "\(settings.preferences.doubleTapSeekSeconds.formatted())s" : "关闭")
                }

                Toggle("左右侧滑动调节亮度/音量", isOn: $settings.preferences.enableSlideVolumeBrightness)
                    .disabled(true)
                Toggle("中间滑动进入/退出全屏", isOn: $settings.preferences.enableSlideFullscreen)
                    .disabled(true)
                Toggle("全屏手势反向", isOn: $settings.preferences.fullscreenGestureReverse)
                    .disabled(true)
                Toggle("启用双指缩小视频", isOn: $settings.preferences.enablePinchResizeVideo)
                    .disabled(true)

                NavigationLink {
                    SettingsToggleSubpage(
                        title: "长按倍速播放",
                        isEnabled: $settings.preferences.enableLongPressSpeed
                    ) {
                        Section("倍速倍率") {
                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "长按倍速",
                                    options: [(1.5, "1.5x", nil), (2.0, "2.0x", "推荐"), (3.0, "3.0x", nil)],
                                    selection: $settings.preferences.longPressSpeed
                                )
                            } label: {
                                LabeledContent("长按倍速", value: String(format: "%.1fx", locale: Locale.autoupdatingCurrent, settings.preferences.longPressSpeed))
                            }
                        }
                    }
                } label: {
                    LabeledContent("长按倍速", value: settings.preferences.enableLongPressSpeed ? String(format: "%.1fx", locale: Locale.autoupdatingCurrent, settings.preferences.longPressSpeed) : "关闭")
                }
            }

            Section("全屏与界面显示") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "默认全屏方向",
                        options: FullscreenOrientationOption.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.defaultFullscreenOrientation
                    )
                } label: {
                    LabeledContent("默认全屏方向", value: settings.preferences.defaultFullscreenOrientation.label)
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "底部进度条展示",
                        options: BottomProgressBehaviorOption.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.bottomProgressBehavior
                    )
                } label: {
                    LabeledContent("底部进度条展示", value: settings.preferences.bottomProgressBehavior.label)
                }

                Toggle("自动全屏", isOn: $settings.preferences.autoEnterFullscreen).disabled(true)
                Toggle("自动退出全屏", isOn: $settings.preferences.autoExitFullscreen).disabled(true)
                Toggle("全屏显示锁定按钮", isOn: $settings.preferences.showFsLockBtn).disabled(true)
                Toggle("全屏显示截图按钮", isOn: $settings.preferences.showFsScreenshotBtn).disabled(true)
                Toggle("全屏显示电池电量", isOn: $settings.preferences.showFsBatteryLevel).disabled(true)
                Toggle("全屏展示点赞/投币/收藏按钮", isOn: $settings.preferences.showFsActionItems).disabled(true)
                Toggle("滑动跳转预览视频缩略图", isOn: $settings.preferences.showSeekPreview).disabled(true)
                Toggle("显示高能进度条", isOn: $settings.preferences.showHighEnergyProgressBar).disabled(true)
                Toggle("显示同时在看人数", isOn: $settings.preferences.showOnlineWatchingCount).disabled(true)
                Toggle("默认展开视频简介", isOn: $settings.preferences.alwaysExpandIntro).disabled(true)
                Toggle("显示视频警告/争议信息", isOn: $settings.preferences.showVideoArgueMsg).disabled(true)
                Toggle("显示视频分段信息", isOn: $settings.preferences.showVideoChapters).disabled(true)
                Toggle("显示继续播放分 P 提示", isOn: $settings.preferences.showContinuePlayingPartTip).disabled(true)
                Toggle("倒序播放从首集开始", isOn: $settings.preferences.reversePlayFromFirst).disabled(true)
                Toggle("延长播放控件显示时间（30s）", isOn: $settings.preferences.longShowControls).disabled(true)
                Toggle("竖屏扩大展示", isOn: $settings.preferences.enableVerticalExpand).disabled(true)
            }

            Section("字幕") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "自动启用字幕偏好",
                        options: SubtitleAutoPreference.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.subtitleAutoPreference
                    )
                } label: {
                    LabeledContent("自动启用字幕", value: settings.preferences.subtitleAutoPreference.label)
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

                Toggle("启用拖拽字幕调整底部边距", isOn: $settings.preferences.enableDragSubtitle)
                    .disabled(true)
            }
        }
        .navigationTitle("播放器")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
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
                Toggle("搜索实时联想建议", isOn: $settings.preferences.enableSearchSuggestion)
                Toggle("展示搜索热词（搜索发现）", isOn: $settings.preferences.showHotwords)
                Toggle("展示今日推荐（大家都在搜）", isOn: $settings.preferences.showTrendingSearch)
                Toggle("展示搜索框默认词", isOn: $settings.preferences.enableSearchDefaultWord)
            }
        }
        .navigationTitle("搜索")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}

// MARK: - 5. 弹幕设置（与播放器内弹幕设置共用数据源，接入 3 分栏屏蔽词与云端同步）

struct DanmakuSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("基础") {
                Toggle("弹幕开关", isOn: $settings.preferences.danmakuEnabled)
                Toggle("启用点击弹幕", isOn: $settings.preferences.enableTapDanmaku)
                Toggle("显示会员彩色弹幕", isOn: $settings.preferences.danmakuShowVIPColorful)
                Toggle("弹幕不重叠", isOn: $settings.preferences.danmakuAvoidOverlap)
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
                    DanmakuBlocklistManagerView()
                }
                Toggle("屏蔽滚动弹幕", isOn: $settings.preferences.danmakuBlockScroll)
                Toggle("屏蔽顶部弹幕", isOn: $settings.preferences.danmakuBlockTop)
                Toggle("屏蔽底部弹幕", isOn: $settings.preferences.danmakuBlockBottom)
                Toggle("屏蔽彩色弹幕", isOn: $settings.preferences.danmakuBlockColor)
                Toggle("屏蔽高级/特殊弹幕", isOn: $settings.preferences.danmakuBlockSpecial)
            }

            Section("显示参数") {
                sliderRow("显示区域", value: $settings.preferences.danmakuShowArea, range: 0.25...1.0, format: { Format.percent(Int($0 * 100)) })
                sliderRow("不透明度", value: $settings.preferences.danmakuOpacity, range: 0.1...1.0, format: { Format.percent(Int($0 * 100)) })
                sliderRow("字体大小", value: $settings.preferences.danmakuFontSize, range: 12...28, format: { "\(Int($0.rounded()).formatted()) pt" })
                sliderRow("全屏字体大小", value: $settings.preferences.danmakuFullscreenFontSize, range: 14...32, format: { "\(Int($0.rounded()).formatted()) pt" })
                sliderRow("滚动弹幕时长", value: $settings.preferences.danmakuScrollDuration, range: 3...15, format: { String(format: "%.1f 秒", locale: Locale.autoupdatingCurrent, $0) })
                sliderRow("静态弹幕时长", value: $settings.preferences.danmakuStaticDuration, range: 2...10, format: { String(format: "%.1f 秒", locale: Locale.autoupdatingCurrent, $0) })
                sliderRow("弹幕行高", value: $settings.preferences.danmakuLineHeight, range: 1.0...2.0, format: { String(format: "%.2fx", locale: Locale.autoupdatingCurrent, $0) })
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
        .platformInlineNavigationTitle()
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

// MARK: - 6. 评论设置（对齐 PiliPlus reply_settings）

private struct CommentsSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("展示与排序") {
                Toggle("显示视频评论", isOn: $settings.preferences.showVideoReply)
                Toggle("显示番剧评论", isOn: $settings.preferences.showBangumiReply)
                Toggle("默认展示评论区", isOn: $settings.preferences.defaultShowCommentTab)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "默认评论排序",
                        options: [(ReplySortMode.hot, "按热度（最热）", nil), (ReplySortMode.latest, "按时间（最新）", nil)],
                        selection: $settings.preferences.defaultReplySort
                    )
                } label: {
                    LabeledContent("评论展示", value: settings.preferences.defaultReplySort == .hot ? "最热" : "最新")
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "楼中楼评论展示",
                        options: [(ReplySortMode.hot, "按热度（最热）", nil), (ReplySortMode.latest, "按时间（最新）", nil)],
                        selection: $settings.preferences.subReplySort
                    )
                } label: {
                    LabeledContent("楼中楼评论展示", value: settings.preferences.subReplySort == .hot ? "最热" : "最新")
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "评论折叠行数",
                        options: [0, 3, 5, 6, 8, 10].map { ($0, $0 == 0 ? "不折叠" : "\($0.formatted()) 行", nil) },
                        selection: $settings.preferences.replyCollapseLines
                    )
                } label: {
                    LabeledContent("评论折叠行数", value: settings.preferences.replyCollapseLines == 0 ? "不折叠" : "\(settings.preferences.replyCollapseLines.formatted()) 行")
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "线程式评论折叠阈值",
                        options: [0, 2, 3, 5, 8, 12].map { ($0, $0 == 0 ? "不折叠" : "\($0.formatted()) 层", nil) },
                        selection: $settings.preferences.replyFoldDepth
                    )
                } label: {
                    LabeledContent("线程式评论折叠阈值", value: settings.preferences.replyFoldDepth == 0 ? "不折叠" : "\(settings.preferences.replyFoldDepth.formatted())")
                }

                Toggle("显示评论 IP 属地", isOn: $settings.preferences.showReplyIPLocation)
                Toggle("渲染 BiliBili 评论表情", isOn: $settings.preferences.enableCommentEmotes)
                Toggle("展示评论区搜索关键词", isOn: $settings.preferences.enableReplyWordSearch)
                Toggle("记录未发送评论草稿", isOn: $settings.preferences.saveReplyDraft)
            }

            Section("评论净化与屏蔽") {
                Toggle("发评反诈（发送后检查评论可见性）", isOn: $settings.preferences.enableCommentAntifraud)
                Toggle("屏蔽带货评论", isOn: $settings.preferences.antiGoodsReply)
                Toggle("屏蔽只包含 @ 的评论", isOn: $settings.preferences.blockAtOnlyReply)
                Toggle("屏蔽复制简介评论", isOn: $settings.preferences.filterIntroCopyReply)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "屏蔽评论 @ 数量阈值",
                        options: [0, 2, 3, 5, 8].map { ($0, $0 == 0 ? "禁用" : "屏蔽 \($0.formatted()) 个 @ 及以上", nil) },
                        selection: $settings.preferences.blockReplyAtCount
                    )
                } label: {
                    LabeledContent("屏蔽评论 @ 数量", value: settings.preferences.blockReplyAtCount == 0 ? "禁用" : "≥ \(settings.preferences.blockReplyAtCount.formatted()) 个")
                }

                NavigationLink("评论关键词过滤") {
                    BlockRuleListView(kind: .comment, title: "评论关键词过滤")
                }
            }
        }
        .navigationTitle("评论")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}

// MARK: - 7. 视频播放设置（对齐 PiliPlus video_settings）

private struct VideoPlaybackSettingsPage: View {
    @Environment(AppServices.self) private var services

    private let videoQualities: [(Int, String, String?)] = [
        (120, "4K 超清", "需大会员"),
        (116, "1080P 60帧", "需大会员"),
        (112, "1080P+ 高码率", "需大会员"),
        (80, "1080P 高清", "推荐"),
        (64, "720P 高清", nil),
        (32, "480P 清晰", nil),
        (16, "360P 流畅", nil),
    ]

    private let audioQualities: [(Int, String, String?)] = [
        (30251, "Hi-Res 无损", "需大会员"),
        (30250, "杜比全景声", "需大会员"),
        (30280, "192K 高品质", "推荐"),
        (30232, "132K 标准", nil),
        (30216, "64K 流畅", nil),
    ]

    private let liveQualities: [(Int, String, String?)] = [
        (10000, "原画", nil),
        (400, "蓝光", "推荐"),
        (250, "超清", nil),
        (150, "高清", nil),
        (80, "流畅", nil),
    ]

    private var deviceDisplayName: String {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        "Mac"
        #endif
    }

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("重要信息")
                        .font(.headline)
                    Text("iOS 内建的动态软件和硬件系统将协助 \(deviceDisplayName) 以更低能耗播放视频。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }

            Section("画质与音质") {
                Toggle("免登录 1080P", isOn: $settings.preferences.enableGuest1080P)

                NavigationLink {
                    SettingsValuePickerPage(title: "默认画质", options: videoQualities, selection: $settings.preferences.defaultQuality)
                } label: {
                    LabeledContent("默认画质", value: videoQualities.first(where: { $0.0 == settings.preferences.defaultQuality })?.1 ?? "\(settings.preferences.defaultQuality)")
                }

                NavigationLink {
                    SettingsValuePickerPage(title: "蜂窝网络画质", options: videoQualities, selection: $settings.preferences.cellularQuality)
                } label: {
                    LabeledContent("蜂窝网络画质", value: videoQualities.first(where: { $0.0 == settings.preferences.cellularQuality })?.1 ?? "\(settings.preferences.cellularQuality)")
                }

                NavigationLink {
                    SettingsValuePickerPage(title: "默认音质", options: audioQualities, selection: $settings.preferences.defaultAudioQuality)
                } label: {
                    LabeledContent("默认音质", value: audioQualities.first(where: { $0.0 == settings.preferences.defaultAudioQuality })?.1 ?? "\(settings.preferences.defaultAudioQuality)")
                }

                NavigationLink {
                    SettingsValuePickerPage(title: "蜂窝网络音质", options: audioQualities, selection: $settings.preferences.cellularAudioQuality)
                } label: {
                    LabeledContent("蜂窝网络音质", value: audioQualities.first(where: { $0.0 == settings.preferences.cellularAudioQuality })?.1 ?? "\(settings.preferences.cellularAudioQuality)")
                }
                .disabled(true)

                NavigationLink {
                    SettingsValuePickerPage(title: "直播默认画质", options: liveQualities, selection: $settings.preferences.liveQuality)
                } label: {
                    LabeledContent("直播默认画质", value: liveQualities.first(where: { $0.0 == settings.preferences.liveQuality })?.1 ?? "\(settings.preferences.liveQuality)")
                }
                .disabled(true)

                NavigationLink {
                    SettingsValuePickerPage(title: "蜂窝直播默认画质", options: liveQualities, selection: $settings.preferences.cellularLiveQuality)
                } label: {
                    LabeledContent("蜂窝直播画质", value: liveQualities.first(where: { $0.0 == settings.preferences.cellularLiveQuality })?.1 ?? "\(settings.preferences.cellularLiveQuality)")
                }
                .disabled(true)
            }

            Section("编码、CDN 与缓冲") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "首选解码格式",
                        options: VideoCodecPreference.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.preferredCodec
                    )
                } label: {
                    LabeledContent("首选解码格式", value: settings.preferences.preferredCodec.label)
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "蜂窝首选解码格式",
                        options: VideoCodecPreference.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.cellularPreferredCodec
                    )
                } label: {
                    LabeledContent("蜂窝首选解码格式", value: settings.preferences.cellularPreferredCodec.label)
                }
                .disabled(true)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "CDN 设置",
                        options: ["默认", "腾讯 CDN (cos)", "阿里 CDN (ali)", "华为 CDN (hw)", "美团 CDN (mt)"].map { ($0, $0, nil) },
                        selection: $settings.preferences.cdnService
                    )
                } label: {
                    LabeledContent("CDN 设置", value: settings.preferences.cdnService)
                }
                .disabled(true)

                Toggle("音频不跟随 CDN 设置", isOn: $settings.preferences.disableAudioCDN)
                    .disabled(true)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "缓冲大小",
                        options: [16, 32, 64, 128, 256].map { ($0, "\($0.formatted()) MB", nil) },
                        selection: $settings.preferences.bufferSizeMB
                    )
                } label: {
                    LabeledContent("缓冲大小", value: "\(settings.preferences.bufferSizeMB.formatted()) MB")
                }
                .disabled(true)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "缓冲时长",
                        options: [10, 20, 30, 60, 120].map { ($0, "\($0.formatted()) 秒", nil) },
                        selection: $settings.preferences.bufferSeconds
                    )
                } label: {
                    LabeledContent("缓冲时长", value: "\(settings.preferences.bufferSeconds.formatted()) 秒")
                }
                .disabled(true)
            }

            Section("续播、顺序与跳过") {
                Toggle("记忆上次播放进度", isOn: $settings.preferences.rememberPlaybackPosition)
                Toggle("分 P / 合集自动连播", isOn: $settings.preferences.autoPlayNextEpisode)
                Toggle("内容跳过（跳过推广/片头片尾）", isOn: $settings.preferences.enableSponsorBlock)

                if settings.preferences.enableSponsorBlock {
                    Toggle("跳过成功匿名上报", isOn: $settings.preferences.sponsorTrackSkips)
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "番剧片头/片尾跳过",
                        options: PGCSkipBehaviorOption.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.pgcSkipType
                    )
                } label: {
                    LabeledContent("番剧片头/片尾跳过", value: settings.preferences.pgcSkipType.label)
                }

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
                        options: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map { ($0, $0 == 1.0 ? "1.0x（正常）" : String(format: "%.2gx", locale: Locale.autoupdatingCurrent, $0), nil) },
                        selection: $settings.preferences.defaultPlaybackSpeed
                    )
                } label: {
                    LabeledContent("默认倍速", value: String(format: "%.2gx", locale: Locale.autoupdatingCurrent, settings.preferences.defaultPlaybackSpeed))
                }
            }
        }
        .navigationTitle("视频播放")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}

// MARK: - 8. 黑名单与屏蔽规则（对齐 PiliPlus privacy_settings）

private struct BlocklistSettingsPage: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var blockedUsers: [BlockedUser] = []
    @State private var state: LoadState<[BlockedUser]> = .loading

    var body: some View {
        List {
            Section("本地与云端屏蔽规则") {
                NavigationLink("弹幕屏蔽词管理") {
                    DanmakuBlocklistManagerView()
                }
                NavigationLink("标题关键词屏蔽") {
                    BlockRuleListView(kind: .keyword, title: "标题关键词屏蔽")
                }
                NavigationLink("评论关键词屏蔽") {
                    BlockRuleListView(kind: .comment, title: "评论关键词屏蔽")
                }
                NavigationLink("动态关键词屏蔽") {
                    BlockRuleListView(kind: .dynamic, title: "动态关键词屏蔽")
                }
                NavigationLink("UP 主 / 用户名屏蔽") {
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
                                    Text("UID \(String(user.mid))")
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
        .platformInlineNavigationTitle()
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

// MARK: - 9. 外观设置（对齐 PiliPlus style_settings，已剔除纯黑主题/应用主题/默认启动页/弹簧参数/首页标签页/Navbar编辑）

private struct AppearanceSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("布局与图片") {
                Toggle("横屏适配", isOn: $settings.preferences.enableLandscapeAdapt)
                Toggle("播放页移除安全边距", isOn: $settings.preferences.removePlayerSafeArea)
                Toggle("视频播放页使用深色主题", isOn: $settings.preferences.darkVideoPage)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "图片质量",
                        options: [50, 60, 70, 80, 90, 100].map { ($0, Format.percent($0), nil) },
                        selection: $settings.preferences.imageQualityPercent
                    )
                } label: {
                    LabeledContent("图片质量", value: Format.percent(settings.preferences.imageQualityPercent))
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "查看大图质量",
                        options: [60, 80, 90, 100].map { ($0, Format.percent($0), nil) },
                        selection: $settings.preferences.previewImageQualityPercent
                    )
                } label: {
                    LabeledContent("查看大图质量", value: Format.percent(settings.preferences.previewImageQualityPercent))
                }
            }

            Section("角标与装饰") {
                Toggle("视频封面显示时长角标", isOn: $settings.preferences.showVideoDurationBadge)
                Toggle("显示官方认证闪电徽章", isOn: $settings.preferences.showCreatorVerifyBadge)
                Toggle("显示粉丝勋章", isOn: $settings.preferences.showFanMedal)
                Toggle("展示头像/评论/动态装饰", isOn: $settings.preferences.showAvatarDecorate)
                Toggle("点击表情显示 Tooltip", isOn: $settings.preferences.enableEmoteTooltip)
                Toggle("展示追番时间表", isOn: $settings.preferences.showPgcTimeline)
            }
        }
        .navigationTitle("外观")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}

// MARK: - 10. 个性化（动态设置 + 快速收藏 + 密度，对齐 PiliPlus dyn_settings）

private struct PersonalizationSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("动态设置") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "默认动态展示标签",
                        options: [("all", "全部", nil), ("video", "投稿", nil), ("pgc", "番剧", nil), ("article", "专栏", nil)],
                        selection: $settings.preferences.defaultDynamicTab
                    )
                } label: {
                    LabeledContent("动态默认展示", value: dynLabel(settings.preferences.defaultDynamicTab))
                }

                NavigationLink {
                    SettingsToggleSubpage(
                        title: "检查未读动态",
                        isEnabled: $settings.preferences.checkUnreadDynamic
                    ) {
                        Section("检查周期") {
                            NavigationLink {
                                SettingsValuePickerPage(
                                    title: "检查周期",
                                    options: [1, 3, 5, 10, 15, 30].map { ($0, "\($0.formatted()) 分钟", nil) },
                                    selection: $settings.preferences.dynamicCheckPeriodMinutes
                                )
                            } label: {
                                LabeledContent("周期", value: "\(settings.preferences.dynamicCheckPeriodMinutes.formatted()) 分钟")
                            }
                        }
                    }
                } label: {
                    LabeledContent("检查未读动态", value: settings.preferences.checkUnreadDynamic ? "\(settings.preferences.dynamicCheckPeriodMinutes.formatted()) 分钟" : "关闭")
                }

                Toggle("显示动态警告/争议信息", isOn: $settings.preferences.showDynDispute)
                Toggle("发布/转发动态反诈", isOn: $settings.preferences.enableDynAntifraud)
                Toggle("屏蔽带货动态", isOn: $settings.preferences.antiGoodsDyn)
                Toggle("动态详情展示底部操作栏", isOn: $settings.preferences.showDynActionBar)
                Toggle("显示动态互动内容", isOn: $settings.preferences.showDynInteraction)
                NavigationLink("动态关键词过滤") {
                    BlockRuleListView(kind: .dynamic, title: "动态关键词过滤")
                }
            }

            Section("效率与卡片") {
                Toggle("快速收藏（一键收藏至默认收藏夹）", isOn: $settings.preferences.enableQuickFavorite)
                Toggle("紧凑卡片密度", isOn: $settings.preferences.compactCardDensity)
            }
        }
        .navigationTitle("个性化")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }

    private func dynLabel(_ raw: String) -> String {
        switch raw {
        case "video": "投稿"
        case "pgc": "番剧"
        case "article": "专栏"
        default: "全部"
        }
    }
}

// MARK: - 11. 同步（含完整 WebDAV 备份/恢复 + B 站云端历史与弹幕屏蔽词同步）

private struct SyncSettingsPage: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var isBusy = false

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("WebDAV 配置同步") {
                TextField("服务器地址（如 https://dav.jianguoyun.com/dav）", text: $settings.preferences.webdav.uri)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .autocorrectionDisabled()
                TextField("用户名", text: $settings.preferences.webdav.username)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                SecureField("应用密码", text: $settings.preferences.webdav.password)
                TextField("远程目录（默认 /iPili）", text: $settings.preferences.webdav.directory)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()

                Button("测试连接") {
                    Task { await testWebDAV() }
                }
                .disabled(isBusy || !settings.preferences.webdav.isValid)

                Button("立即备份设置到 WebDAV") {
                    Task { await backupWebDAV() }
                }
                .disabled(isBusy || !settings.preferences.webdav.isValid)

                Button("从 WebDAV 恢复设置") {
                    Task { await restoreWebDAV() }
                }
                .disabled(isBusy || !settings.preferences.webdav.isValid)
            }

            Section("BiliBili 云端同步") {
                Toggle("播放视频时同步观看历史到 BiliBili", isOn: $settings.preferences.syncHistoryToBilibili)
                NavigationLink("弹幕屏蔽词云端同步") {
                    DanmakuBlocklistManagerView()
                }
            }
        }
        .navigationTitle("同步")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }

    private func testWebDAV() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await WebDAVSyncService.shared.testConnection(config: services.settings.preferences.webdav)
            uiState.showToast("WebDAV 连接成功")
        } catch {
            uiState.showToast(error.localizedDescription)
        }
    }

    private func backupWebDAV() async {
        isBusy = true
        defer { isBusy = false }
        do {
            let payload = try services.settings.exportJSONData()
            try await WebDAVSyncService.shared.backup(data: payload, config: services.settings.preferences.webdav)
            uiState.showToast("设置已备份到 WebDAV")
        } catch {
            uiState.showToast("备份失败：\(error.localizedDescription)")
        }
    }

    private func restoreWebDAV() async {
        isBusy = true
        defer { isBusy = false }
        do {
            let data = try await WebDAVSyncService.shared.restore(config: services.settings.preferences.webdav)
            try services.settings.importJSONData(data)
            uiState.showToast("已从 WebDAV 恢复设置")
        } catch {
            uiState.showToast("恢复失败：\(error.localizedDescription)")
        }
    }
}

// MARK: - 12. 消息设置

private struct MessagesSettingsPage: View {
    @Environment(AppServices.self) private var services

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "消息未读标记",
                        options: UnreadBadgeModeOption.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.msgBadgeMode
                    )
                } label: {
                    LabeledContent("消息未读标记", value: settings.preferences.msgBadgeMode.label)
                }

                Toggle("显示消息未读角标", isOn: $settings.preferences.showInboxUnreadBadge)
                Toggle("消息页禁用「收到的赞」入口", isOn: $settings.preferences.disableLikeMsg)
                Toggle("系统通知聚合为单个会话", isOn: $settings.preferences.mergeSystemNotifications)

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "消息刷新周期",
                        options: [30, 60, 120, 300].map { ($0, "\($0.formatted()) 秒", nil) },
                        selection: $settings.preferences.inboxRefreshIntervalSeconds
                    )
                } label: {
                    LabeledContent("刷新周期", value: "\(settings.preferences.inboxRefreshIntervalSeconds.formatted()) 秒")
                }
            }
        }
        .navigationTitle("消息")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}

// MARK: - 13. 高级选项

private struct AdvancedSettingsPage: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    var body: some View {
        @Bindable var settings = services.settings
        Form {
            Section("协议与调试") {
                Toggle("弹幕拉取优先使用 WBI 签名接口", isOn: $settings.preferences.useWbiForDanmaku)
                Toggle("优先选择高码率音轨", isOn: $settings.preferences.preferHighBitrateAudio)
                Toggle("禁用 SSL 证书验证（谨慎开启）", isOn: $settings.preferences.disableSSLVerification)
                Toggle("播放器显示调试统计覆盖层", isOn: $settings.preferences.enableDebugOverlay)
            }

            Section("代理配置") {
                NavigationLink {
                    SettingsToggleSubpage(
                        title: "设置代理",
                        isEnabled: $settings.preferences.enableProxy
                    ) {
                        Section("代理服务器") {
                            TextField("Host（如 127.0.0.1）", text: $settings.preferences.proxyHost)
                                #if os(iOS)
                                .textInputAutocapitalization(.never)
                                #endif
                                .autocorrectionDisabled()
                            TextField("Port（如 7890）", text: $settings.preferences.proxyPort)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                        }
                    }
                } label: {
                    LabeledContent("自定义代理", value: settings.preferences.enableProxy ? "\(settings.preferences.proxyHost):\(settings.preferences.proxyPort)" : "关闭")
                }
            }

            Section("缓存清理") {
                Button(role: .destructive) {
                    URLCache.shared.removeAllCachedResponses()
                    uiState.showToast("已清除网络与图片缓存")
                } label: {
                    Text("清除网络与图片缓存")
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
        .navigationTitle("高级选项")
        #if os(iOS)
        .platformInlineNavigationTitle()
        #endif
    }
}
