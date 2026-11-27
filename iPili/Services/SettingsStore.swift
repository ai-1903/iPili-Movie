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

    var id: String { rawValue }

    var label: String {
        switch self {
        case .danmaku: "弹幕屏蔽词"
        case .keyword: "标题/动态关键词"
        case .creator: "UP 主/评论用户名"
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
    var folderID: UUID?
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        pattern: String,
        isRegex: Bool = false,
        kind: BlockRuleKind,
        folderID: UUID? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.pattern = pattern
        self.isRegex = isRegex
        self.kind = kind
        self.folderID = folderID
        self.isEnabled = isEnabled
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

nonisolated struct ContentPreferences: Codable, Equatable, Sendable {
    // 精简设置
    var simplifiedSettings: Bool = false

    // 通用
    var useSystemBrowser: Bool = false
    var enableHaptics: Bool = true

    // 推荐
    var enableHomeRecommendFilter: Bool = false
    var minPlayCountFilter: Int = 0
    var minDurationFilterSeconds: Int = 0
    var hidePromotedContent: Bool = true
    var enableRelatedVideos: Bool = true

    // 播放器
    var autoplay: Bool = true
    var backgroundPlayback: Bool = true
    var autoPiPOnBackground: Bool = true
    var enableHorizontalSwipeSeek: Bool = true
    var enableDoubleTapPlayPause: Bool = true
    var enableLongPressSpeed: Bool = true
    var longPressSpeed: Double = 2.0
    var defaultPlaybackSpeed: Double = 1.0
    var playOrder: PlaybackOrderMode = .sequential
    var defaultQuality: Int = 80
    var preferredDecoder: DecoderPreference = .hardware
    var superResolutionEnabled: Bool = false
    var playerVolume: Double = 1.0
    var subtitlePreset: SubtitleAppearancePreset = .default
    var autoEnableSubtitle: Bool = false

    // 搜索
    var saveSearchHistory: Bool = true
    var showHotwords: Bool = true
    var showTrendingSearch: Bool = true

    // 弹幕
    var danmakuEnabled: Bool = true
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
    var danmakuMergeDuplicates: Bool = true

    // 评论
    var defaultReplySort: ReplySortMode = .hot
    var showReplyIPLocation: Bool = true
    var expandFoldedReplies: Bool = false
    var enableCommentEmotes: Bool = true

    // 视频播放
    var rememberPlaybackPosition: Bool = true
    var autoPlayNextEpisode: Bool = true
    var skipIntroOutroSeconds: Int = 0
    var enableAudioOnlyMode: Bool = false

    // 外观 & 个性化
    var showVideoDurationBadge: Bool = true
    var showCreatorVerifyBadge: Bool = true
    var compactCardDensity: Bool = false

    // 同步 & 消息
    var syncHistoryToBilibili: Bool = true
    var showInboxUnreadBadge: Bool = true
    var mergeSystemNotifications: Bool = true

    // 高级选项
    var useWbiForDanmaku: Bool = true
    var preferHighBitrateAudio: Bool = true
    var enableDebugOverlay: Bool = false

    init(autoplay: Bool = true, danmakuEnabled: Bool = true, defaultReplySort: ReplySortMode = .hot) {
        self.autoplay = autoplay
        self.danmakuEnabled = danmakuEnabled
        self.defaultReplySort = defaultReplySort
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ContentPreferences()
        simplifiedSettings = (try? c.decode(Bool.self, forKey: .simplifiedSettings)) ?? d.simplifiedSettings
        useSystemBrowser = (try? c.decode(Bool.self, forKey: .useSystemBrowser)) ?? d.useSystemBrowser
        enableHaptics = (try? c.decode(Bool.self, forKey: .enableHaptics)) ?? d.enableHaptics
        enableHomeRecommendFilter = (try? c.decode(Bool.self, forKey: .enableHomeRecommendFilter)) ?? d.enableHomeRecommendFilter
        minPlayCountFilter = (try? c.decode(Int.self, forKey: .minPlayCountFilter)) ?? d.minPlayCountFilter
        minDurationFilterSeconds = (try? c.decode(Int.self, forKey: .minDurationFilterSeconds)) ?? d.minDurationFilterSeconds
        hidePromotedContent = (try? c.decode(Bool.self, forKey: .hidePromotedContent)) ?? d.hidePromotedContent
        enableRelatedVideos = (try? c.decode(Bool.self, forKey: .enableRelatedVideos)) ?? d.enableRelatedVideos
        autoplay = (try? c.decode(Bool.self, forKey: .autoplay)) ?? d.autoplay
        backgroundPlayback = (try? c.decode(Bool.self, forKey: .backgroundPlayback)) ?? d.backgroundPlayback
        autoPiPOnBackground = (try? c.decode(Bool.self, forKey: .autoPiPOnBackground)) ?? d.autoPiPOnBackground
        enableHorizontalSwipeSeek = (try? c.decode(Bool.self, forKey: .enableHorizontalSwipeSeek)) ?? d.enableHorizontalSwipeSeek
        enableDoubleTapPlayPause = (try? c.decode(Bool.self, forKey: .enableDoubleTapPlayPause)) ?? d.enableDoubleTapPlayPause
        enableLongPressSpeed = (try? c.decode(Bool.self, forKey: .enableLongPressSpeed)) ?? d.enableLongPressSpeed
        longPressSpeed = (try? c.decode(Double.self, forKey: .longPressSpeed)) ?? d.longPressSpeed
        defaultPlaybackSpeed = (try? c.decode(Double.self, forKey: .defaultPlaybackSpeed)) ?? d.defaultPlaybackSpeed
        playOrder = (try? c.decode(PlaybackOrderMode.self, forKey: .playOrder)) ?? d.playOrder
        defaultQuality = (try? c.decode(Int.self, forKey: .defaultQuality)) ?? d.defaultQuality
        preferredDecoder = (try? c.decode(DecoderPreference.self, forKey: .preferredDecoder)) ?? d.preferredDecoder
        superResolutionEnabled = (try? c.decode(Bool.self, forKey: .superResolutionEnabled)) ?? d.superResolutionEnabled
        playerVolume = (try? c.decode(Double.self, forKey: .playerVolume)) ?? d.playerVolume
        subtitlePreset = (try? c.decode(SubtitleAppearancePreset.self, forKey: .subtitlePreset)) ?? d.subtitlePreset
        autoEnableSubtitle = (try? c.decode(Bool.self, forKey: .autoEnableSubtitle)) ?? d.autoEnableSubtitle
        saveSearchHistory = (try? c.decode(Bool.self, forKey: .saveSearchHistory)) ?? d.saveSearchHistory
        showHotwords = (try? c.decode(Bool.self, forKey: .showHotwords)) ?? d.showHotwords
        showTrendingSearch = (try? c.decode(Bool.self, forKey: .showTrendingSearch)) ?? d.showTrendingSearch
        danmakuEnabled = (try? c.decode(Bool.self, forKey: .danmakuEnabled)) ?? d.danmakuEnabled
        danmakuSmartFilterLevel = (try? c.decode(Int.self, forKey: .danmakuSmartFilterLevel)) ?? d.danmakuSmartFilterLevel
        danmakuBlockScroll = (try? c.decode(Bool.self, forKey: .danmakuBlockScroll)) ?? d.danmakuBlockScroll
        danmakuBlockTop = (try? c.decode(Bool.self, forKey: .danmakuBlockTop)) ?? d.danmakuBlockTop
        danmakuBlockBottom = (try? c.decode(Bool.self, forKey: .danmakuBlockBottom)) ?? d.danmakuBlockBottom
        danmakuBlockColor = (try? c.decode(Bool.self, forKey: .danmakuBlockColor)) ?? d.danmakuBlockColor
        danmakuBlockSpecial = (try? c.decode(Bool.self, forKey: .danmakuBlockSpecial)) ?? d.danmakuBlockSpecial
        danmakuShowVIPColorful = (try? c.decode(Bool.self, forKey: .danmakuShowVIPColorful)) ?? d.danmakuShowVIPColorful
        danmakuShowArea = (try? c.decode(Double.self, forKey: .danmakuShowArea)) ?? d.danmakuShowArea
        danmakuOpacity = (try? c.decode(Double.self, forKey: .danmakuOpacity)) ?? d.danmakuOpacity
        danmakuFontSize = (try? c.decode(Double.self, forKey: .danmakuFontSize)) ?? d.danmakuFontSize
        danmakuFullscreenFontSize = (try? c.decode(Double.self, forKey: .danmakuFullscreenFontSize)) ?? d.danmakuFullscreenFontSize
        danmakuScrollDuration = (try? c.decode(Double.self, forKey: .danmakuScrollDuration)) ?? d.danmakuScrollDuration
        danmakuStaticDuration = (try? c.decode(Double.self, forKey: .danmakuStaticDuration)) ?? d.danmakuStaticDuration
        danmakuLineHeight = (try? c.decode(Double.self, forKey: .danmakuLineHeight)) ?? d.danmakuLineHeight
        danmakuMergeDuplicates = (try? c.decode(Bool.self, forKey: .danmakuMergeDuplicates)) ?? d.danmakuMergeDuplicates
        defaultReplySort = (try? c.decode(ReplySortMode.self, forKey: .defaultReplySort)) ?? d.defaultReplySort
        showReplyIPLocation = (try? c.decode(Bool.self, forKey: .showReplyIPLocation)) ?? d.showReplyIPLocation
        expandFoldedReplies = (try? c.decode(Bool.self, forKey: .expandFoldedReplies)) ?? d.expandFoldedReplies
        enableCommentEmotes = (try? c.decode(Bool.self, forKey: .enableCommentEmotes)) ?? d.enableCommentEmotes
        rememberPlaybackPosition = (try? c.decode(Bool.self, forKey: .rememberPlaybackPosition)) ?? d.rememberPlaybackPosition
        autoPlayNextEpisode = (try? c.decode(Bool.self, forKey: .autoPlayNextEpisode)) ?? d.autoPlayNextEpisode
        skipIntroOutroSeconds = (try? c.decode(Int.self, forKey: .skipIntroOutroSeconds)) ?? d.skipIntroOutroSeconds
        enableAudioOnlyMode = (try? c.decode(Bool.self, forKey: .enableAudioOnlyMode)) ?? d.enableAudioOnlyMode
        showVideoDurationBadge = (try? c.decode(Bool.self, forKey: .showVideoDurationBadge)) ?? d.showVideoDurationBadge
        showCreatorVerifyBadge = (try? c.decode(Bool.self, forKey: .showCreatorVerifyBadge)) ?? d.showCreatorVerifyBadge
        compactCardDensity = (try? c.decode(Bool.self, forKey: .compactCardDensity)) ?? d.compactCardDensity
        syncHistoryToBilibili = (try? c.decode(Bool.self, forKey: .syncHistoryToBilibili)) ?? d.syncHistoryToBilibili
        showInboxUnreadBadge = (try? c.decode(Bool.self, forKey: .showInboxUnreadBadge)) ?? d.showInboxUnreadBadge
        mergeSystemNotifications = (try? c.decode(Bool.self, forKey: .mergeSystemNotifications)) ?? d.mergeSystemNotifications
        useWbiForDanmaku = (try? c.decode(Bool.self, forKey: .useWbiForDanmaku)) ?? d.useWbiForDanmaku
        preferHighBitrateAudio = (try? c.decode(Bool.self, forKey: .preferHighBitrateAudio)) ?? d.preferHighBitrateAudio
        enableDebugOverlay = (try? c.decode(Bool.self, forKey: .enableDebugOverlay)) ?? d.enableDebugOverlay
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

    private let defaults: UserDefaults?
    private static let key = "iPili.contentSettings.v1"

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
        preferences = saved?.preferences ?? ContentPreferences()
        ruleFolders = saved?.ruleFolders ?? []
        ruleItems = saved?.ruleItems ?? []
    }

    func setPreferences(_ value: ContentPreferences) {
        preferences = value
        save()
    }

    func resetDanmakuSettings() {
        let defaults = ContentPreferences()
        preferences.danmakuSmartFilterLevel = defaults.danmakuSmartFilterLevel
        preferences.danmakuBlockScroll = defaults.danmakuBlockScroll
        preferences.danmakuBlockTop = defaults.danmakuBlockTop
        preferences.danmakuBlockBottom = defaults.danmakuBlockBottom
        preferences.danmakuBlockColor = defaults.danmakuBlockColor
        preferences.danmakuBlockSpecial = defaults.danmakuBlockSpecial
        preferences.danmakuShowVIPColorful = defaults.danmakuShowVIPColorful
        preferences.danmakuShowArea = defaults.danmakuShowArea
        preferences.danmakuOpacity = defaults.danmakuOpacity
        preferences.danmakuFontSize = defaults.danmakuFontSize
        preferences.danmakuFullscreenFontSize = defaults.danmakuFullscreenFontSize
        preferences.danmakuScrollDuration = defaults.danmakuScrollDuration
        preferences.danmakuStaticDuration = defaults.danmakuStaticDuration
        preferences.danmakuLineHeight = defaults.danmakuLineHeight
        preferences.danmakuMergeDuplicates = defaults.danmakuMergeDuplicates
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
            if rule.isRegex {
                if text.range(of: rule.pattern, options: .regularExpression) != nil {
                    return true
                }
            } else if text.localizedCaseInsensitiveContains(rule.pattern) {
                return true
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
