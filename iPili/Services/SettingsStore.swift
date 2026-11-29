import Foundation
import Observation

nonisolated enum BlockedNameScope: String, Codable, CaseIterable, Sendable {
    case creators, comments, both

    func includes(_ scope: Self) -> Bool { self == .both || self == scope }
}

nonisolated struct BlockedNameRule: Identifiable, Codable, Sendable {
    let id: UUID
    let name: String
    let scope: BlockedNameScope
}

nonisolated enum BlockRuleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case danmaku = "danmaku"
    case keyword = "keyword"
    case creator = "creator"
    case comment = "comment"
    case dynamic = "dynamic"
    case zone = "zone"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .danmaku: "弹幕屏蔽词"
        case .keyword: "标题关键词"
        case .creator: "UP 主/用户名"
        case .comment: "评论关键词"
        case .dynamic: "动态关键词"
        case .zone: "分区关键词"
        }
    }
}

nonisolated struct BlockRuleFolder: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var kind: BlockRuleKind
    var isEnabled: Bool

    init(id: UUID = UUID(), name: String, kind: BlockRuleKind, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isEnabled = isEnabled
    }
}

nonisolated struct BlockRuleItem: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var pattern: String
    var isRegex: Bool
    var kind: BlockRuleKind
    var danmakuTab: DanmakuBlockTabKind?
    var cloudRuleID: Int?
    var folderID: UUID?
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        pattern: String,
        isRegex: Bool = false,
        kind: BlockRuleKind,
        danmakuTab: DanmakuBlockTabKind? = nil,
        cloudRuleID: Int? = nil,
        folderID: UUID? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.pattern = pattern
        self.isRegex = isRegex
        self.kind = kind
        self.danmakuTab = danmakuTab
        self.cloudRuleID = cloudRuleID
        self.folderID = folderID
        self.isEnabled = isEnabled
    }

    var resolvedDanmakuTab: DanmakuBlockTabKind {
        if let danmakuTab { return danmakuTab }
        return isRegex ? .regex : .keyword
    }
}

nonisolated enum SubtitleAppearancePreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case `default` = "default"
    case classic = "classic"
    case largeText = "largeText"
    case transparent = "transparent"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .default: "默认"
        case .classic: "经典"
        case .largeText: "大号文字"
        case .transparent: "透明背景"
        }
    }
}

nonisolated enum SubtitleAutoPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "off"
    case on = "on"
    case withoutAI = "withoutAI"
    case auto = "auto"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: "默认关闭"
        case .on: "默认开启（含 AI）"
        case .withoutAI: "优先非 AI 字幕"
        case .auto: "自动选择中文字幕"
        }
    }
}

nonisolated enum PlaybackOrderMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case sequential = "sequential"
    case singleLoop = "singleLoop"
    case listLoop = "listLoop"
    case pauseAfter = "pauseAfter"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sequential: "顺序播放"
        case .singleLoop: "单集循环"
        case .listLoop: "列表循环"
        case .pauseAfter: "播完暂停"
        }
    }
}

nonisolated enum DecoderPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case hardware = "hardware"
    case software = "software"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hardware: "硬解优先（推荐）"
        case .software: "软解兼容"
        }
    }
}

nonisolated enum VideoCodecPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case hevc = "HEVC"
    case avc = "AVC"
    case av1 = "AV1"

    var id: String { rawValue }
    var label: String { rawValue }
}

nonisolated enum RcmdSourceOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case web = "web"
    case app = "app"
    case desktop = "desktop"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .web: "Web 推荐"
        case .app: "App 推荐"
        case .desktop: "桌面端推荐"
        }
    }
}

nonisolated enum FullscreenOrientationOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case landscape = "landscape"
    case portrait = "portrait"
    case keepCurrent = "keepCurrent"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: "按视频比例自动判断"
        case .landscape: "始终横屏"
        case .portrait: "始终竖屏"
        case .keepCurrent: "不改变当前方向"
        }
    }
}

nonisolated enum BottomProgressBehaviorOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case alwaysShow = "alwaysShow"
    case alwaysHide = "alwaysHide"
    case onlyFullscreen = "onlyFullscreen"
    case onlyHideFullscreen = "onlyHideFullscreen"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .alwaysShow: "始终展示"
        case .alwaysHide: "始终隐藏"
        case .onlyFullscreen: "仅全屏展示"
        case .onlyHideFullscreen: "仅全屏隐藏"
        }
    }
}

nonisolated enum UnreadBadgeModeOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case number = "number"
    case dot = "dot"
    case hidden = "hidden"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .number: "数字"
        case .dot: "红点"
        case .hidden: "隐藏"
        }
    }
}

nonisolated enum PGCSkipBehaviorOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "off"
    case manual = "manual"
    case autoSkip = "autoSkip"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: "关闭"
        case .manual: "手动提示跳过"
        case .autoSkip: "自动跳过片头片尾"
        }
    }
}

nonisolated struct ContentPreferences: Codable, Equatable, Sendable {
    // 精简设置
    var simplifiedSettings: Bool = false

    // 通用（对齐 extra_settings）
    var useSystemBrowser: Bool = false
    var enableHaptics: Bool = true
    var slideDismissSecondaryPage: Bool = true
    var enableLivePhoto: Bool = true
    var silentDownloadImage: Bool = false
    var enableImageLongPressMenu: Bool = true
    var enableAISummary: Bool = false
    var autoCheckUpdate: Bool = true
    var enableHTTP2: Bool = true
    var networkRetryCount: Int = 2
    var networkRetryDelayMs: Int = 200
    var maxCacheSizeMB: Int = 512

    // 推荐（对齐 recommend_settings）
    var rcmdSource: RcmdSourceOption = .web
    var enableSaveLastRcmd: Bool = true
    var showLastRcmdTip: Bool = true
    var enableHomeRecommendFilter: Bool = false
    var minLikeRatioPercent: Int = 0
    var minPlayCountFilter: Int = 0
    var minDurationFilterSeconds: Int = 0
    var exemptFollowedUpFromFilter: Bool = true
    var applyFilterToRelatedVideos: Bool = true
    var hidePromotedContent: Bool = true
    var enableRelatedVideos: Bool = true
    var showHotRecommendEntry: Bool = true

    // 播放器（对齐 play_settings）
    var autoplay: Bool = true
    var preInitPlayer: Bool = false
    var backgroundPlayback: Bool = true
    var autoPiPOnBackground: Bool = true
    var enableBackgroundAudioService: Bool = true
    var showFsLockBtn: Bool = true
    var showFsScreenshotBtn: Bool = true
    var showFsBatteryLevel: Bool = true
    var showFsActionItems: Bool = true
    var enableHorizontalSwipeSeek: Bool = true
    var useRelativeSlide: Bool = false
    var sliderDurationSeconds: Int = 90
    var enableDoubleTapPlayPause: Bool = true
    var enableDoubleTapSeek: Bool = true
    var doubleTapSeekSeconds: Int = 10
    var enableSlideVolumeBrightness: Bool = true
    var enableSlideFullscreen: Bool = true
    var fullscreenGestureReverse: Bool = false
    var enableLongPressSpeed: Bool = true
    var longPressSpeed: Double = 2.0
    var defaultPlaybackSpeed: Double = 1.0
    var showSeekPreview: Bool = true
    var showHighEnergyProgressBar: Bool = false
    var enablePinchResizeVideo: Bool = true
    var enableDragSubtitle: Bool = false
    var alwaysExpandIntro: Bool = false
    var showVideoArgueMsg: Bool = true
    var showVideoChapters: Bool = true
    var showContinuePlayingPartTip: Bool = true
    var reversePlayFromFirst: Bool = true
    var enableVerticalExpand: Bool = false
    var autoEnterFullscreen: Bool = false
    var autoExitFullscreen: Bool = true
    var longShowControls: Bool = false
    var showOnlineWatchingCount: Bool = false
    var defaultFullscreenOrientation: FullscreenOrientationOption = .auto
    var bottomProgressBehavior: BottomProgressBehaviorOption = .alwaysShow
    var tempPlayerConfig: Bool = false
    var playOrder: PlaybackOrderMode = .sequential
    var defaultQuality: Int = 80
    var cellularQuality: Int = 64
    var defaultAudioQuality: Int = 30280
    var cellularAudioQuality: Int = 30232
    var liveQuality: Int = 400
    var cellularLiveQuality: Int = 150
    var preferredCodec: VideoCodecPreference = .hevc
    var cellularPreferredCodec: VideoCodecPreference = .avc
    var preferredDecoder: DecoderPreference = .hardware
    var superResolutionEnabled: Bool = false
    var playerVolume: Double = 1.0
    var subtitlePreset: SubtitleAppearancePreset = .default
    var subtitleAutoPreference: SubtitleAutoPreference = .off
    var autoEnableSubtitle: Bool = false

    // 搜索
    var saveSearchHistory: Bool = true
    var enableSearchSuggestion: Bool = true
    var showHotwords: Bool = true
    var showTrendingSearch: Bool = true
    var enableSearchDefaultWord: Bool = false

    // 弹幕（对齐 dm_settings）
    var danmakuEnabled: Bool = true
    var enableTapDanmaku: Bool = true
    var danmakuSmartFilterLevel: Int = 3
    var danmakuBlockScroll: Bool = false
    var danmakuBlockTop: Bool = false
    var danmakuBlockBottom: Bool = false
    var danmakuBlockColor: Bool = false
    var danmakuBlockSpecial: Bool = false
    var danmakuShowVIPColorful: Bool = true
    var danmakuShowArea: Double = 0.5
    var danmakuOpacity: Double = 0.85
    var danmakuFontSize: Double = 16.0
    var danmakuFullscreenFontSize: Double = 20.0
    var danmakuScrollDuration: Double = 7.5
    var danmakuStaticDuration: Double = 4.5
    var danmakuLineHeight: Double = 1.35
    var danmakuAvoidOverlap: Bool = false
    var danmakuMergeDuplicates: Bool = true

    // 评论（对齐 reply_settings）
    var showVideoReply: Bool = true
    var showBangumiReply: Bool = true
    var defaultShowCommentTab: Bool = false
    var defaultReplySort: ReplySortMode = .hot
    var subReplySort: ReplySortMode = .hot
    var replyCollapseLines: Int = 6
    var replyFoldDepth: Int = 3
    var saveReplyDraft: Bool = true
    var enableCommentAntifraud: Bool = false
    var antiGoodsReply: Bool = false
    var blockReplyAtCount: Int = 0
    var blockAtOnlyReply: Bool = false
    var filterIntroCopyReply: Bool = false
    var enableReplyWordSearch: Bool = false
    var showReplyIPLocation: Bool = true
    var expandFoldedReplies: Bool = false
    var enableCommentEmotes: Bool = true

    // 视频播放（对齐 video_settings）
    var enableHardwareDecode: Bool = true
    var enableGuest1080P: Bool = true
    var cdnService: String = "默认"
    var disableAudioCDN: Bool = false
    var bufferSizeMB: Int = 32
    var bufferSeconds: Int = 30
    var rememberPlaybackPosition: Bool = true
    var autoPlayNextEpisode: Bool = true
    var enableSponsorBlock: Bool = true
    var sponsorBlockServer = SponsorBlockClient.defaultServer
    var sponsorSkipModes: [String: SponsorSkipMode] = [:]
    var sponsorTrackSkips = false
    var sponsorUserID: String? = nil
    var pgcSkipType: PGCSkipBehaviorOption = .manual
    var skipIntroOutroSeconds: Int = 0
    var enableAudioOnlyMode: Bool = false

    // 外观 & 个性化（对齐 style_settings + dyn_settings，移除纯黑主题/应用主题/默认启动页/弹簧参数/首页标签页/Navbar编辑）
    var enableLandscapeAdapt: Bool = true
    var uiScale: Double = 1.0
    var imageQualityPercent: Int = 80
    var previewImageQualityPercent: Int = 100
    var toastOpacity: Double = 0.9
    var showFanMedal: Bool = true
    var showAvatarDecorate: Bool = true
    var enableEmoteTooltip: Bool = false
    var showPgcTimeline: Bool = true
    var enableQuickFavorite: Bool = false
    var darkVideoPage: Bool = true
    var removePlayerSafeArea: Bool = false
    var showVideoDurationBadge: Bool = true
    var showCreatorVerifyBadge: Bool = true
    var compactCardDensity: Bool = false
    // 动态相关
    var checkUnreadDynamic: Bool = true
    var dynamicCheckPeriodMinutes: Int = 5
    var showDynDispute: Bool = false
    var enableDynAntifraud: Bool = false
    var antiGoodsDyn: Bool = false
    var showDynActionBar: Bool = true
    var showDynInteraction: Bool = true
    var defaultDynamicTab: String = "all"

    // 同步 & 消息
    var syncHistoryToBilibili: Bool = true
    var webdav: WebDAVConfig = WebDAVConfig()
    var msgBadgeMode: UnreadBadgeModeOption = .number
    var disableLikeMsg: Bool = false
    var showInboxUnreadBadge: Bool = true
    var mergeSystemNotifications: Bool = true
    var inboxRefreshIntervalSeconds: Int = 60

    // 高级选项
    var useWbiForDanmaku: Bool = true
    var preferHighBitrateAudio: Bool = true
    var disableSSLVerification: Bool = false
    var enableProxy: Bool = false
    var proxyHost: String = ""
    var proxyPort: String = ""
    var enableDebugOverlay: Bool = false

    init(autoplay: Bool = true, danmakuEnabled: Bool = true, defaultReplySort: ReplySortMode = .hot) {
        self.autoplay = autoplay
        self.danmakuEnabled = danmakuEnabled
        self.defaultReplySort = defaultReplySort
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ContentPreferences()
        func dec<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decode(T.self, forKey: key)) ?? fallback
        }
        simplifiedSettings = dec(.simplifiedSettings, d.simplifiedSettings)
        useSystemBrowser = dec(.useSystemBrowser, d.useSystemBrowser)
        enableHaptics = dec(.enableHaptics, d.enableHaptics)
        slideDismissSecondaryPage = dec(.slideDismissSecondaryPage, d.slideDismissSecondaryPage)
        enableLivePhoto = dec(.enableLivePhoto, d.enableLivePhoto)
        silentDownloadImage = dec(.silentDownloadImage, d.silentDownloadImage)
        enableImageLongPressMenu = dec(.enableImageLongPressMenu, d.enableImageLongPressMenu)
        enableAISummary = dec(.enableAISummary, d.enableAISummary)
        autoCheckUpdate = dec(.autoCheckUpdate, d.autoCheckUpdate)
        enableHTTP2 = dec(.enableHTTP2, d.enableHTTP2)
        networkRetryCount = dec(.networkRetryCount, d.networkRetryCount)
        networkRetryDelayMs = dec(.networkRetryDelayMs, d.networkRetryDelayMs)
        maxCacheSizeMB = dec(.maxCacheSizeMB, d.maxCacheSizeMB)
        rcmdSource = dec(.rcmdSource, d.rcmdSource)
        enableSaveLastRcmd = dec(.enableSaveLastRcmd, d.enableSaveLastRcmd)
        showLastRcmdTip = dec(.showLastRcmdTip, d.showLastRcmdTip)
        enableHomeRecommendFilter = dec(.enableHomeRecommendFilter, d.enableHomeRecommendFilter)
        minLikeRatioPercent = dec(.minLikeRatioPercent, d.minLikeRatioPercent)
        minPlayCountFilter = dec(.minPlayCountFilter, d.minPlayCountFilter)
        minDurationFilterSeconds = dec(.minDurationFilterSeconds, d.minDurationFilterSeconds)
        exemptFollowedUpFromFilter = dec(.exemptFollowedUpFromFilter, d.exemptFollowedUpFromFilter)
        applyFilterToRelatedVideos = dec(.applyFilterToRelatedVideos, d.applyFilterToRelatedVideos)
        hidePromotedContent = dec(.hidePromotedContent, d.hidePromotedContent)
        enableRelatedVideos = dec(.enableRelatedVideos, d.enableRelatedVideos)
        showHotRecommendEntry = dec(.showHotRecommendEntry, d.showHotRecommendEntry)
        autoplay = dec(.autoplay, d.autoplay)
        preInitPlayer = dec(.preInitPlayer, d.preInitPlayer)
        backgroundPlayback = dec(.backgroundPlayback, d.backgroundPlayback)
        autoPiPOnBackground = dec(.autoPiPOnBackground, d.autoPiPOnBackground)
        enableBackgroundAudioService = dec(.enableBackgroundAudioService, d.enableBackgroundAudioService)
        showFsLockBtn = dec(.showFsLockBtn, d.showFsLockBtn)
        showFsScreenshotBtn = dec(.showFsScreenshotBtn, d.showFsScreenshotBtn)
        showFsBatteryLevel = dec(.showFsBatteryLevel, d.showFsBatteryLevel)
        showFsActionItems = dec(.showFsActionItems, d.showFsActionItems)
        enableHorizontalSwipeSeek = dec(.enableHorizontalSwipeSeek, d.enableHorizontalSwipeSeek)
        useRelativeSlide = dec(.useRelativeSlide, d.useRelativeSlide)
        sliderDurationSeconds = dec(.sliderDurationSeconds, d.sliderDurationSeconds)
        enableDoubleTapPlayPause = dec(.enableDoubleTapPlayPause, d.enableDoubleTapPlayPause)
        enableDoubleTapSeek = dec(.enableDoubleTapSeek, d.enableDoubleTapSeek)
        doubleTapSeekSeconds = dec(.doubleTapSeekSeconds, d.doubleTapSeekSeconds)
        enableSlideVolumeBrightness = dec(.enableSlideVolumeBrightness, d.enableSlideVolumeBrightness)
        enableSlideFullscreen = dec(.enableSlideFullscreen, d.enableSlideFullscreen)
        fullscreenGestureReverse = dec(.fullscreenGestureReverse, d.fullscreenGestureReverse)
        enableLongPressSpeed = dec(.enableLongPressSpeed, d.enableLongPressSpeed)
        longPressSpeed = dec(.longPressSpeed, d.longPressSpeed)
        defaultPlaybackSpeed = dec(.defaultPlaybackSpeed, d.defaultPlaybackSpeed)
        showSeekPreview = dec(.showSeekPreview, d.showSeekPreview)
        showHighEnergyProgressBar = dec(.showHighEnergyProgressBar, d.showHighEnergyProgressBar)
        enablePinchResizeVideo = dec(.enablePinchResizeVideo, d.enablePinchResizeVideo)
        enableDragSubtitle = dec(.enableDragSubtitle, d.enableDragSubtitle)
        alwaysExpandIntro = dec(.alwaysExpandIntro, d.alwaysExpandIntro)
        showVideoArgueMsg = dec(.showVideoArgueMsg, d.showVideoArgueMsg)
        showVideoChapters = dec(.showVideoChapters, d.showVideoChapters)
        showContinuePlayingPartTip = dec(.showContinuePlayingPartTip, d.showContinuePlayingPartTip)
        reversePlayFromFirst = dec(.reversePlayFromFirst, d.reversePlayFromFirst)
        enableVerticalExpand = dec(.enableVerticalExpand, d.enableVerticalExpand)
        autoEnterFullscreen = dec(.autoEnterFullscreen, d.autoEnterFullscreen)
        autoExitFullscreen = dec(.autoExitFullscreen, d.autoExitFullscreen)
        longShowControls = dec(.longShowControls, d.longShowControls)
        showOnlineWatchingCount = dec(.showOnlineWatchingCount, d.showOnlineWatchingCount)
        defaultFullscreenOrientation = dec(.defaultFullscreenOrientation, d.defaultFullscreenOrientation)
        bottomProgressBehavior = dec(.bottomProgressBehavior, d.bottomProgressBehavior)
        tempPlayerConfig = dec(.tempPlayerConfig, d.tempPlayerConfig)
        playOrder = dec(.playOrder, d.playOrder)
        defaultQuality = dec(.defaultQuality, d.defaultQuality)
        cellularQuality = dec(.cellularQuality, d.cellularQuality)
        defaultAudioQuality = dec(.defaultAudioQuality, d.defaultAudioQuality)
        cellularAudioQuality = dec(.cellularAudioQuality, d.cellularAudioQuality)
        liveQuality = dec(.liveQuality, d.liveQuality)
        cellularLiveQuality = dec(.cellularLiveQuality, d.cellularLiveQuality)
        preferredCodec = dec(.preferredCodec, d.preferredCodec)
        cellularPreferredCodec = dec(.cellularPreferredCodec, d.cellularPreferredCodec)
        preferredDecoder = dec(.preferredDecoder, d.preferredDecoder)
        superResolutionEnabled = dec(.superResolutionEnabled, d.superResolutionEnabled)
        playerVolume = dec(.playerVolume, d.playerVolume)
        subtitlePreset = dec(.subtitlePreset, d.subtitlePreset)
        subtitleAutoPreference = dec(.subtitleAutoPreference, d.subtitleAutoPreference)
        autoEnableSubtitle = dec(.autoEnableSubtitle, d.autoEnableSubtitle)
        saveSearchHistory = dec(.saveSearchHistory, d.saveSearchHistory)
        enableSearchSuggestion = dec(.enableSearchSuggestion, d.enableSearchSuggestion)
        showHotwords = dec(.showHotwords, d.showHotwords)
        showTrendingSearch = dec(.showTrendingSearch, d.showTrendingSearch)
        enableSearchDefaultWord = dec(.enableSearchDefaultWord, d.enableSearchDefaultWord)
        danmakuEnabled = dec(.danmakuEnabled, d.danmakuEnabled)
        enableTapDanmaku = dec(.enableTapDanmaku, d.enableTapDanmaku)
        danmakuSmartFilterLevel = dec(.danmakuSmartFilterLevel, d.danmakuSmartFilterLevel)
        danmakuBlockScroll = dec(.danmakuBlockScroll, d.danmakuBlockScroll)
        danmakuBlockTop = dec(.danmakuBlockTop, d.danmakuBlockTop)
        danmakuBlockBottom = dec(.danmakuBlockBottom, d.danmakuBlockBottom)
        danmakuBlockColor = dec(.danmakuBlockColor, d.danmakuBlockColor)
        danmakuBlockSpecial = dec(.danmakuBlockSpecial, d.danmakuBlockSpecial)
        danmakuShowVIPColorful = dec(.danmakuShowVIPColorful, d.danmakuShowVIPColorful)
        danmakuShowArea = dec(.danmakuShowArea, d.danmakuShowArea)
        danmakuOpacity = dec(.danmakuOpacity, d.danmakuOpacity)
        danmakuFontSize = dec(.danmakuFontSize, d.danmakuFontSize)
        danmakuFullscreenFontSize = dec(.danmakuFullscreenFontSize, d.danmakuFullscreenFontSize)
        danmakuScrollDuration = dec(.danmakuScrollDuration, d.danmakuScrollDuration)
        danmakuStaticDuration = dec(.danmakuStaticDuration, d.danmakuStaticDuration)
        danmakuLineHeight = dec(.danmakuLineHeight, d.danmakuLineHeight)
        danmakuAvoidOverlap = dec(.danmakuAvoidOverlap, d.danmakuAvoidOverlap)
        danmakuMergeDuplicates = dec(.danmakuMergeDuplicates, d.danmakuMergeDuplicates)
        showVideoReply = dec(.showVideoReply, d.showVideoReply)
        showBangumiReply = dec(.showBangumiReply, d.showBangumiReply)
        defaultShowCommentTab = dec(.defaultShowCommentTab, d.defaultShowCommentTab)
        defaultReplySort = dec(.defaultReplySort, d.defaultReplySort)
        subReplySort = dec(.subReplySort, d.subReplySort)
        replyCollapseLines = dec(.replyCollapseLines, d.replyCollapseLines)
        replyFoldDepth = dec(.replyFoldDepth, d.replyFoldDepth)
        saveReplyDraft = dec(.saveReplyDraft, d.saveReplyDraft)
        enableCommentAntifraud = dec(.enableCommentAntifraud, d.enableCommentAntifraud)
        antiGoodsReply = dec(.antiGoodsReply, d.antiGoodsReply)
        blockReplyAtCount = dec(.blockReplyAtCount, d.blockReplyAtCount)
        blockAtOnlyReply = dec(.blockAtOnlyReply, d.blockAtOnlyReply)
        filterIntroCopyReply = dec(.filterIntroCopyReply, d.filterIntroCopyReply)
        enableReplyWordSearch = dec(.enableReplyWordSearch, d.enableReplyWordSearch)
        showReplyIPLocation = dec(.showReplyIPLocation, d.showReplyIPLocation)
        expandFoldedReplies = dec(.expandFoldedReplies, d.expandFoldedReplies)
        enableCommentEmotes = dec(.enableCommentEmotes, d.enableCommentEmotes)
        enableHardwareDecode = dec(.enableHardwareDecode, d.enableHardwareDecode)
        enableGuest1080P = dec(.enableGuest1080P, d.enableGuest1080P)
        cdnService = dec(.cdnService, d.cdnService)
        disableAudioCDN = dec(.disableAudioCDN, d.disableAudioCDN)
        bufferSizeMB = dec(.bufferSizeMB, d.bufferSizeMB)
        bufferSeconds = dec(.bufferSeconds, d.bufferSeconds)
        rememberPlaybackPosition = dec(.rememberPlaybackPosition, d.rememberPlaybackPosition)
        autoPlayNextEpisode = dec(.autoPlayNextEpisode, d.autoPlayNextEpisode)
        enableSponsorBlock = dec(.enableSponsorBlock, d.enableSponsorBlock)
        sponsorBlockServer = dec(.sponsorBlockServer, d.sponsorBlockServer)
        sponsorSkipModes = dec(.sponsorSkipModes, d.sponsorSkipModes)
        sponsorTrackSkips = dec(.sponsorTrackSkips, d.sponsorTrackSkips)
        sponsorUserID = dec(.sponsorUserID, d.sponsorUserID)
        pgcSkipType = dec(.pgcSkipType, d.pgcSkipType)
        skipIntroOutroSeconds = dec(.skipIntroOutroSeconds, d.skipIntroOutroSeconds)
        enableAudioOnlyMode = dec(.enableAudioOnlyMode, d.enableAudioOnlyMode)
        enableLandscapeAdapt = dec(.enableLandscapeAdapt, d.enableLandscapeAdapt)
        uiScale = dec(.uiScale, d.uiScale)
        imageQualityPercent = dec(.imageQualityPercent, d.imageQualityPercent)
        previewImageQualityPercent = dec(.previewImageQualityPercent, d.previewImageQualityPercent)
        toastOpacity = dec(.toastOpacity, d.toastOpacity)
        showFanMedal = dec(.showFanMedal, d.showFanMedal)
        showAvatarDecorate = dec(.showAvatarDecorate, d.showAvatarDecorate)
        enableEmoteTooltip = dec(.enableEmoteTooltip, d.enableEmoteTooltip)
        showPgcTimeline = dec(.showPgcTimeline, d.showPgcTimeline)
        enableQuickFavorite = dec(.enableQuickFavorite, d.enableQuickFavorite)
        darkVideoPage = dec(.darkVideoPage, d.darkVideoPage)
        removePlayerSafeArea = dec(.removePlayerSafeArea, d.removePlayerSafeArea)
        showVideoDurationBadge = dec(.showVideoDurationBadge, d.showVideoDurationBadge)
        showCreatorVerifyBadge = dec(.showCreatorVerifyBadge, d.showCreatorVerifyBadge)
        compactCardDensity = dec(.compactCardDensity, d.compactCardDensity)
        checkUnreadDynamic = dec(.checkUnreadDynamic, d.checkUnreadDynamic)
        dynamicCheckPeriodMinutes = dec(.dynamicCheckPeriodMinutes, d.dynamicCheckPeriodMinutes)
        showDynDispute = dec(.showDynDispute, d.showDynDispute)
        enableDynAntifraud = dec(.enableDynAntifraud, d.enableDynAntifraud)
        antiGoodsDyn = dec(.antiGoodsDyn, d.antiGoodsDyn)
        showDynActionBar = dec(.showDynActionBar, d.showDynActionBar)
        showDynInteraction = dec(.showDynInteraction, d.showDynInteraction)
        defaultDynamicTab = dec(.defaultDynamicTab, d.defaultDynamicTab)
        syncHistoryToBilibili = dec(.syncHistoryToBilibili, d.syncHistoryToBilibili)
        webdav = dec(.webdav, d.webdav)
        msgBadgeMode = dec(.msgBadgeMode, d.msgBadgeMode)
        disableLikeMsg = dec(.disableLikeMsg, d.disableLikeMsg)
        showInboxUnreadBadge = dec(.showInboxUnreadBadge, d.showInboxUnreadBadge)
        mergeSystemNotifications = dec(.mergeSystemNotifications, d.mergeSystemNotifications)
        inboxRefreshIntervalSeconds = dec(.inboxRefreshIntervalSeconds, d.inboxRefreshIntervalSeconds)
        useWbiForDanmaku = dec(.useWbiForDanmaku, d.useWbiForDanmaku)
        preferHighBitrateAudio = dec(.preferHighBitrateAudio, d.preferHighBitrateAudio)
        disableSSLVerification = dec(.disableSSLVerification, d.disableSSLVerification)
        enableProxy = dec(.enableProxy, d.enableProxy)
        proxyHost = dec(.proxyHost, d.proxyHost)
        proxyPort = dec(.proxyPort, d.proxyPort)
        enableDebugOverlay = dec(.enableDebugOverlay, d.enableDebugOverlay)
    }
}

@MainActor @Observable
final class SettingsStore {
    private(set) var blockedNames: [BlockedNameRule]
    private(set) var ruleFolders: [BlockRuleFolder]
    private(set) var ruleItems: [BlockRuleItem]
    var preferences: ContentPreferences {
        didSet {
            if preferences != oldValue {
                save()
            }
        }
    }

    func sponsorUserID() -> String {
        if let id = preferences.sponsorUserID { return id }
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        preferences.sponsorUserID = id
        return id
    }

    private let defaults: UserDefaults?
    private static let key = "iPili.contentSettings.v1"
    private static let sponsorDefaultMigratedKey = "iPili.contentSettings.sponsorDefaultMigrated.v1"

    private struct Stored: Codable {
        let blockedNames: [BlockedNameRule]
        let preferences: ContentPreferences
        let ruleFolders: [BlockRuleFolder]?
        let ruleItems: [BlockRuleItem]?
    }

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        let saved = defaults?.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(Stored.self, from: $0)
        }
        blockedNames = saved?.blockedNames ?? []
        var loadedPreferences = saved?.preferences ?? ContentPreferences()
        var needsSave = false
        if let defaults, !defaults.bool(forKey: Self.sponsorDefaultMigratedKey) {
            defaults.set(true, forKey: Self.sponsorDefaultMigratedKey)
            if saved != nil && !loadedPreferences.enableSponsorBlock {
                loadedPreferences.enableSponsorBlock = true
                needsSave = true
            }
        }
        preferences = loadedPreferences
        ruleFolders = saved?.ruleFolders ?? []
        ruleItems = saved?.ruleItems ?? []
        if needsSave {
            save()
        }
    }

    func setPreferences(_ value: ContentPreferences) {
        preferences = value
        save()
    }

    // MARK: - WebDAV 配置导入 / 导出

    func exportJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(
            Stored(
                blockedNames: blockedNames,
                preferences: preferences,
                ruleFolders: ruleFolders,
                ruleItems: ruleItems
            )
        )
    }

    func importJSONData(_ data: Data) throws {
        let decoded = try JSONDecoder().decode(Stored.self, from: data)
        blockedNames = decoded.blockedNames
        preferences = decoded.preferences
        ruleFolders = decoded.ruleFolders ?? []
        ruleItems = decoded.ruleItems ?? []
        save()
    }

    func resetDanmakuSettings() {
        let d = ContentPreferences()
        preferences.danmakuSmartFilterLevel = d.danmakuSmartFilterLevel
        preferences.danmakuBlockScroll = d.danmakuBlockScroll
        preferences.danmakuBlockTop = d.danmakuBlockTop
        preferences.danmakuBlockBottom = d.danmakuBlockBottom
        preferences.danmakuBlockColor = d.danmakuBlockColor
        preferences.danmakuBlockSpecial = d.danmakuBlockSpecial
        preferences.danmakuShowVIPColorful = d.danmakuShowVIPColorful
        preferences.danmakuShowArea = d.danmakuShowArea
        preferences.danmakuOpacity = d.danmakuOpacity
        preferences.danmakuFontSize = d.danmakuFontSize
        preferences.danmakuFullscreenFontSize = d.danmakuFullscreenFontSize
        preferences.danmakuScrollDuration = d.danmakuScrollDuration
        preferences.danmakuStaticDuration = d.danmakuStaticDuration
        preferences.danmakuLineHeight = d.danmakuLineHeight
        preferences.danmakuAvoidOverlap = d.danmakuAvoidOverlap
        preferences.danmakuMergeDuplicates = d.danmakuMergeDuplicates
        save()
    }

    /// 将 B 站云端弹幕屏蔽规则同步合并到本地（去重保留已有的本地分组与自定义项）。
    func mergeCloudDanmakuRules(_ cloudRules: [CloudDanmakuFilterRule]) {
        for cloud in cloudRules {
            let exists = ruleItems.contains { item in
                item.kind == .danmaku && (
                    (item.cloudRuleID != nil && item.cloudRuleID == cloud.id) ||
                    (item.resolvedDanmakuTab == cloud.type && item.pattern == cloud.filter)
                )
            }
            if !exists {
                ruleItems.append(BlockRuleItem(
                    pattern: cloud.filter,
                    isRegex: cloud.type == .regex,
                    kind: .danmaku,
                    danmakuTab: cloud.type,
                    cloudRuleID: cloud.id,
                    folderID: nil,
                    isEnabled: true
                ))
            }
        }
        save()
    }

    // MARK: - 规则文件夹 & 屏蔽词规则 CRUD

    func addFolder(name: String, kind: BlockRuleKind) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ruleFolders.append(BlockRuleFolder(name: trimmed, kind: kind, isEnabled: true))
        save()
    }

    func setFolderEnabled(_ id: UUID, enabled: Bool) {
        guard let idx = ruleFolders.firstIndex(where: { $0.id == id }) else { return }
        ruleFolders[idx].isEnabled = enabled
        save()
    }

    func deleteFolder(_ id: UUID) {
        ruleFolders.removeAll { $0.id == id }
        for index in ruleItems.indices where ruleItems[index].folderID == id {
            ruleItems[index].folderID = nil
        }
        save()
    }

    func upsertRule(_ item: BlockRuleItem) {
        let trimmed = item.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var normalized = item
        normalized.pattern = trimmed
        if let idx = ruleItems.firstIndex(where: { $0.id == normalized.id }) {
            ruleItems[idx] = normalized
        } else {
            ruleItems.insert(normalized, at: 0)
        }
        save()
    }

    func deleteRules(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        ruleItems.removeAll { ids.contains($0.id) }
        save()
    }

    func isRuleActive(_ rule: BlockRuleItem) -> Bool {
        guard rule.isEnabled else { return false }
        if let folderID = rule.folderID,
           let folder = ruleFolders.first(where: { $0.id == folderID }) {
            return folder.isEnabled
        }
        return true
    }

    func matchesBlockedDanmaku(_ text: String) -> Bool {
        for rule in ruleItems where rule.kind == .danmaku && isRuleActive(rule) {
            switch rule.resolvedDanmakuTab {
            case .keyword:
                if text.localizedCaseInsensitiveContains(rule.pattern) { return true }
            case .regex:
                if text.range(of: rule.pattern, options: .regularExpression) != nil { return true }
            case .user:
                continue
            }
        }
        return false
    }

    // MARK: - 既有用户名屏蔽规则（保持兼容）

    func addBlockedName(_ name: String, scope: BlockedNameScope) throws {
        try setBlockedName(id: nil, name: name, scope: scope)
    }

    func setBlockedName(id: UUID?, name: String, scope: BlockedNameScope) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Self.normalized(trimmed)
        guard !key.isEmpty else { throw ServiceError.invalidInput }
        if let id, !blockedNames.contains(where: { $0.id == id }) { throw ServiceError.invalidInput }

        let match = blockedNames.first { Self.normalized($0.name) == key }
        let ruleID = id ?? match?.id ?? UUID()
        if let match, match.id != ruleID { throw ServiceError.invalidInput }
        let rule = BlockedNameRule(id: ruleID, name: trimmed, scope: scope)
        if let index = blockedNames.firstIndex(where: { $0.id == ruleID }) {
            blockedNames[index] = rule
        } else {
            blockedNames.append(rule)
        }
        save()
    }

    func removeBlockedName(_ id: UUID) {
        blockedNames.removeAll { $0.id == id }
        save()
    }

    func blocks(_ name: String, in scope: BlockedNameScope) -> Bool {
        let key = Self.normalized(name)
        if blockedNames.contains(where: { $0.scope.includes(scope) && Self.normalized($0.name) == key }) {
            return true
        }
        return ruleItems.contains { rule in
            rule.kind == .creator && isRuleActive(rule) && Self.normalized(rule.pattern) == key
        }
    }

    func visibleDynamics(_ posts: [DynamicPost], blockedIDs: Set<Int> = []) -> [DynamicPost] {
        posts.filter { post in
            post.authorID.map { !blockedIDs.contains($0) } != false &&
                post.authorName.map { !blocks($0, in: .creators) } != false
        }
    }

    func visibleReplies(_ replies: [Reply]) -> [Reply] {
        replies.compactMap { reply in
            guard !blocks(reply.member.uname, in: .comments) else { return nil }
            var reply = reply
            reply.previewReplies = visibleReplies(reply.previewReplies)
            return reply
        }
    }

    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(
            Stored(
                blockedNames: blockedNames,
                preferences: preferences,
                ruleFolders: ruleFolders,
                ruleItems: ruleItems
            )
        ) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
