import SwiftUI

enum PlayerSettingsTab: String, CaseIterable, Identifiable {
    case danmaku = "弹幕设置"
    case playback = "播放设置"
    case sponsorSegment = "提交片段"

    var id: String { rawValue }
}

/// 播放器内设置面板容器：
/// - iPadOS / macOS（以及 iPhone 竖屏）统一使用标准单栏 NavigationStack 层级菜单，不分栏；
/// - 仅在 iPhone 横屏（`verticalSizeClass == .compact` 且横屏）时使用左右双栏适配紧凑高度。
struct PlayerSettingsContainerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let initialTab: PlayerSettingsTab
    let isLandscape: Bool
    let video: Video?
    let currentCID: Int
    let playerController: PlayerController
    let danmakuController: DanmakuController
    let onReloadVideo: () -> Void
    let onScheduleSleepTimer: (Int) -> Void
    let sleepTimerRemainingSeconds: Int?
    var onSaveCover: ((String?, String) -> Void)? = nil
    let onToast: (String) -> Void

    @State private var selectedTab: PlayerSettingsTab

    private var shouldUseLandscapeSplit: Bool {
        #if os(iOS)
        return isLandscape && verticalSizeClass == .compact
        #else
        return false
        #endif
    }

    init(
        initialTab: PlayerSettingsTab,
        isLandscape: Bool,
        video: Video?,
        currentCID: Int,
        playerController: PlayerController,
        danmakuController: DanmakuController,
        onReloadVideo: @escaping () -> Void,
        onScheduleSleepTimer: @escaping (Int) -> Void,
        sleepTimerRemainingSeconds: Int?,
        onSaveCover: ((String?, String) -> Void)? = nil,
        onToast: @escaping (String) -> Void
    ) {
        self.initialTab = initialTab
        self.isLandscape = isLandscape
        self.video = video
        self.currentCID = currentCID
        self.playerController = playerController
        self.danmakuController = danmakuController
        self.onReloadVideo = onReloadVideo
        self.onScheduleSleepTimer = onScheduleSleepTimer
        self.sleepTimerRemainingSeconds = sleepTimerRemainingSeconds
        self.onSaveCover = onSaveCover
        self.onToast = onToast
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        Group {
            if shouldUseLandscapeSplit {
                landscapeSplitBody
            } else {
                NavigationStack {
                    detailContent(for: selectedTab)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(role: .close) { dismiss() }
                            }
                        }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents(shouldUseLandscapeSplit ? [.large] : [.medium, .large])
    }

    /// 横屏左右等宽双栏：左侧采用标准原生 Form/List Row 组件，两侧严格 1:1 等宽。
    private var landscapeSplitBody: some View {
        GeometryReader { geo in
            let halfWidth = geo.size.width / 2.0
            HStack(spacing: 0) {
                NavigationStack {
                    List {
                        Section {
                            ForEach(PlayerSettingsTab.allCases) { tab in
                                Button {
                                    selectedTab = tab
                                } label: {
                                    HStack {
                                        Text(tab.rawValue)
                                            .foregroundStyle(.white)
                                        Spacer()
                                        if selectedTab == tab {
                                            Image(systemName: "checkmark")
                                                .font(.footnote.weight(.semibold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                    .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .navigationTitle("播放器设置")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(role: .close) { dismiss() }
                        }
                    }
                }
                .frame(width: halfWidth)

                Divider()

                NavigationStack {
                    detailContent(for: selectedTab)
                }
                .frame(width: halfWidth)
            }
        }
    }

    @ViewBuilder
    private func detailContent(for tab: PlayerSettingsTab) -> some View {
        switch tab {
        case .danmaku:
            DanmakuSettingsPage()
        case .playback:
            PlayerPlaybackSettingsDetailView(
                video: video,
                currentCID: currentCID,
                playerController: playerController,
                danmakuController: danmakuController,
                sleepTimerRemainingSeconds: sleepTimerRemainingSeconds,
                onReloadVideo: {
                    onReloadVideo()
                    dismiss()
                },
                onScheduleSleepTimer: onScheduleSleepTimer,
                onSaveCover: onSaveCover,
                onToast: onToast
            )
        case .sponsorSegment:
            SponsorSegmentSubmitView(
                video: video,
                currentCID: currentCID,
                currentTime: playerController.currentTime,
                duration: playerController.duration,
                onSubmitted: { msg in
                    playerController.refreshSponsorSegments()
                    onToast(msg)
                    dismiss()
                }
            )
        }
    }
}

// MARK: - 播放设置详情页（无图标、全部白色文字、App 内查看笔记、修复举报 avid 参数）

private struct PlayerPlaybackSettingsDetailView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    let video: Video?
    let currentCID: Int
    let playerController: PlayerController
    let danmakuController: DanmakuController
    let sleepTimerRemainingSeconds: Int?
    let onReloadVideo: () -> Void
    let onScheduleSleepTimer: (Int) -> Void
    var onSaveCover: ((String?, String) -> Void)? = nil
    let onToast: (String) -> Void

    @State private var safariURL: IdentifiablePlayerURL?
    @State private var sleepMinutes: Int = 15

    var body: some View {
        @Bindable var settings = services.settings

        Form {
            Section("快捷操作") {
                if let video {
                    NavigationLink {
                        VideoNotesListView(aid: video.aid, videoTitle: video.title)
                    } label: {
                        Text("查看笔记")
                            .foregroundStyle(.white)
                    }

                    Button {
                        if let onSaveCover {
                            onSaveCover(video.pic, video.title)
                        } else {
                            Task {
                                await uiState.saveCoverImage(urlString: video.pic, title: video.title)
                            }
                        }
                    } label: {
                        Text("保存封面")
                            .foregroundStyle(.white)
                    }
                }

                Button {
                    onReloadVideo()
                } label: {
                    Text("重载视频")
                        .foregroundStyle(.white)
                }

                NavigationLink {
                    PlayerSleepTimerPage(
                        selectedMinutes: $sleepMinutes,
                        remainingSeconds: sleepTimerRemainingSeconds,
                        onApply: onScheduleSleepTimer
                    )
                } label: {
                    LabeledContent("定时关闭", value: sleepTimerRemainingSeconds.map { "剩余 \($0 / 60) 分" } ?? "关闭")
                        .foregroundStyle(.white)
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("重要信息")
                        .font(.headline)
                        .foregroundStyle(.white)
                    #if os(iOS)
                    Text("iOS 内建的动态软件和硬件系统将协助 \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") 以更低能耗播放视频。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    #else
                    Text("iOS 内建的动态软件和硬件系统将协助 Mac 以更低能耗播放视频。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    #endif
                }
                .padding(.vertical, 2)
            }

            Section("画质与音频") {
                Toggle("超分辨率增强", isOn: $settings.preferences.superResolutionEnabled)
                    .foregroundStyle(.white)
                    .disabled(true)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("播放器音量")
                            .foregroundStyle(.white)
                        Spacer()
                        Text(Format.percent(Int(settings.preferences.playerVolume * 100)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.preferences.playerVolume, in: 0...1)
                        .onChange(of: settings.preferences.playerVolume) { _, newValue in
                            playerController.setVolume(Float(newValue))
                        }
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "播放顺序",
                        options: PlaybackOrderMode.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.playOrder
                    )
                } label: {
                    LabeledContent("播放顺序", value: settings.preferences.playOrder.label)
                        .foregroundStyle(.white)
                }
            }

            Section("信息与工具") {
                NavigationLink {
                    PlayerDanmakuListView(
                        items: danmakuController.allLoadedItems,
                        onSeek: { sec in
                            playerController.seek(to: sec)
                            onToast("已跳转至 \(Format.duration(sec))")
                        }
                    )
                } label: {
                    LabeledContent("弹幕列表", value: "\(Format.count(danmakuController.loadedCount)) 条")
                        .foregroundStyle(.white)
                }

                NavigationLink {
                    PlayerPlaybackInfoView(
                        video: video,
                        currentCID: currentCID,
                        controller: playerController
                    )
                } label: {
                    Text("播放信息")
                        .foregroundStyle(.white)
                }

                if let video {
                    Button {
                        if let url = URL(string: "https://www.bilibili.com/appeal/?avid=\(video.aid)") {
                            safariURL = IdentifiablePlayerURL(url: url)
                        }
                    } label: {
                        Text("举报稿件")
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .navigationTitle("播放设置")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $safariURL) { wrapped in
            SafariSheetView(url: wrapped.url)
                .ignoresSafeArea()
                .presentationDetents([.large])
        }
        #endif
    }
}

// MARK: - App 内部视频笔记列表与阅读器（对齐 PiliPlus NoteListPage）

struct VideoNotesListView: View {
    let aid: Int
    let videoTitle: String

    @State private var notes: [VideoNoteSummary] = []
    @State private var total = 0
    @State private var page = 1
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading && notes.isEmpty {
                ProgressView("加载视频笔记…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, notes.isEmpty {
                ContentUnavailableView {
                    Label("加载失败", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("重试") { Task { await load(reset: true) } }
                        .foregroundStyle(.white)
                }
            } else if notes.isEmpty {
                ContentUnavailableView("暂无视频笔记", systemImage: "note.text", description: Text("该视频下暂时还没有公开笔记"))
            } else {
                List {
                    ForEach(notes) { note in
                        NavigationLink {
                            VideoNoteReaderView(note: note)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                AvatarView(assetName: note.authorFace?.absoluteString, size: 34)
                                VStack(alignment: .leading, spacing: 5) {
                                    HStack(spacing: 6) {
                                        Text(note.authorName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(note.authorIsVIP ? .pink : .primary)
                                        Spacer()
                                        if !note.pubtime.isEmpty {
                                            Text(note.pubtime)
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    if !note.summary.isEmpty {
                                        Text(note.summary)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(4)
                                    }
                                    Text("查看全部")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onAppear {
                            if note.id == notes.last?.id, notes.count < total, !isLoading {
                                Task { await load(reset: false) }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(total > 0 ? "笔记 (\(Format.count(total)))" : "笔记")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            await load(reset: true)
        }
    }

    private func load(reset: Bool) async {
        isLoading = true
        defer { isLoading = false }
        let targetPage = reset ? 1 : page + 1
        do {
            let result = try await VideoNoteService.shared.fetchNotes(aid: aid, page: targetPage)
            total = result.total
            if reset {
                notes = result.items
            } else {
                let existing = Set(notes.map(\.id))
                notes.append(contentsOf: result.items.filter { !existing.contains($0.id) })
            }
            page = targetPage
            errorMessage = nil
        } catch {
            if !isCancellationError(error) {
                errorMessage = AppUIState.errorMessage(for: error, fallback: "加载笔记失败")
            }
        }
    }
}

struct VideoNoteReaderView: View {
    let note: VideoNoteSummary

    @State private var detail: VideoNoteDetail?
    @State private var isLoading = true
    @State private var lightboxPayload: ImageLightboxPayload?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(detail?.title ?? note.title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)

                HStack(spacing: 10) {
                    AvatarView(assetName: note.authorFace?.absoluteString, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.authorName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(note.authorIsVIP ? .pink : .primary)
                        if !note.pubtime.isEmpty {
                            Text(note.pubtime)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }

                Divider()

                if isLoading {
                    ProgressView("加载笔记正文…")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                } else if let detail {
                    ForEach(Array(detail.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                            .font(.body)
                            .foregroundStyle(.primary)
                            .lineSpacing(5)
                            .textSelection(.enabled)
                    }

                    if !detail.imageURLs.isEmpty {
                        VStack(spacing: 12) {
                            ForEach(Array(detail.imageURLs.enumerated()), id: \.offset) { idx, imgURL in
                                Button {
                                    lightboxPayload = ImageLightboxPayload(urls: detail.imageURLs, initialIndex: idx)
                                } label: {
                                    Color(.secondarySystemFill)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 220)
                                        .overlay {
                                            BilibiliImage(source: imgURL.absoluteString) {
                                                ProgressView()
                                            }
                                            .scaledToFill()
                                        }
                                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("笔记详情")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .task {
            isLoading = true
            defer { isLoading = false }
            detail = try? await VideoNoteService.shared.fetchNoteDetail(note: note)
        }
        .fullScreenCover(item: $lightboxPayload) { payload in
            ImageLightboxView(payload: payload)
        }
    }
}

private struct PlayerSleepTimerPage: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedMinutes: Int
    let remainingSeconds: Int?
    let onApply: (Int) -> Void

    private let choices = [0, 10, 15, 30, 45, 60, 90, 120]

    var body: some View {
        Form {
            Section("选择定时关闭时长") {
                Picker("时长", selection: $selectedMinutes) {
                    ForEach(choices, id: \.self) { min in
                        Text(min == 0 ? "关闭定时" : "\(min) 分钟后暂停").tag(min)
                    }
                }
                #if os(iOS)
                .pickerStyle(.wheel)
                #endif
            }

            Section {
                Button {
                    onApply(selectedMinutes)
                    dismiss()
                } label: {
                    Text("应用定时")
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                if remainingSeconds != nil {
                    Button(role: .destructive) {
                        onApply(0)
                        dismiss()
                    } label: {
                        Text("取消当前定时")
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
        }
        .navigationTitle("定时关闭")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct PlayerDanmakuListView: View {
    let items: [DanmakuItem]
    let onSeek: (Double) -> Void

    @State private var searchText = ""

    private var filtered: [DanmakuItem] {
        let key = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return items }
        return items.filter { $0.content.localizedCaseInsensitiveContains(key) }
    }

    var body: some View {
        List(filtered) { item in
            Button {
                onSeek(item.progressSeconds)
            } label: {
                HStack(spacing: 10) {
                    Text(Format.duration(item.progressSeconds))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 48, alignment: .leading)
                    Text(item.content)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
        }
        .navigationTitle("弹幕列表（\(Format.count(items.count))）")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .searchable(text: $searchText, prompt: "搜索弹幕内容")
    }
}

private struct PlayerPlaybackInfoView: View {
    let video: Video?
    let currentCID: Int
    let controller: PlayerController

    var body: some View {
        List {
            if let video {
                LabeledContent("标题", value: video.title)
                LabeledContent("BVID", value: video.bvid)
                LabeledContent("AVID", value: "\(video.aid)")
            }
            LabeledContent("CID", value: "\(currentCID)")
            LabeledContent("清晰度", value: controller.playInfo?.desc(for: controller.selectedQuality) ?? "\(controller.selectedQuality)")
            LabeledContent("分辨率", value: "\(Int(controller.presentationSize.width)) × \(Int(controller.presentationSize.height))")
            LabeledContent("总时长", value: Format.duration(controller.duration))
            LabeledContent("当前倍速", value: String(format: "%.2gx", locale: Locale.autoupdatingCurrent, controller.playbackRate))
        }
        .navigationTitle("播放信息")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct SponsorSegmentSubmitView: View {
    @Environment(AppServices.self) private var services: AppServices?

    let video: Video?
    let currentCID: Int
    let currentTime: Double
    let duration: Double
    let onSubmitted: (String) -> Void

    @State private var category: SponsorCategory = .sponsor
    @State private var startTime: Double
    @State private var endTime: Double
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private let categories: [SponsorCategory] = [
        .sponsor, .selfpromo, .intro, .outro, .padding, .interaction, .poiHighlight, .exclusiveAccess
    ]

    init(video: Video?, currentCID: Int, currentTime: Double, duration: Double, onSubmitted: @escaping (String) -> Void) {
        self.video = video
        self.currentCID = currentCID
        self.currentTime = currentTime
        self.duration = duration
        self.onSubmitted = onSubmitted
        let start = max(0, currentTime - 5)
        let maxEnd = duration > 0 ? duration : (currentTime + 15)
        _startTime = State(initialValue: start)
        _endTime = State(initialValue: min(maxEnd, max(start + 1, currentTime + 15)))
    }

    private var canSubmit: Bool {
        guard let video, video.bvid.hasPrefix("BV"), currentCID > 0, duration > 0, !isSubmitting else {
            return false
        }
        switch category.defaultAction {
        case "full":
            return true
        case "poi":
            return startTime >= 0 && startTime <= duration
        default:
            return startTime >= 0 && endTime > startTime && endTime <= duration
        }
    }

    var body: some View {
        Form {
            Section("片段类型") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "选择片段类型",
                        options: categories.map { ($0, $0.title, nil) },
                        selection: $category
                    )
                } label: {
                    LabeledContent("类型", value: category.title)
                }
            }

            if category.defaultAction != "full" {
                Section("起止时间") {
                    LabeledContent("开始时间", value: Format.duration(startTime))
                    Button {
                        startTime = currentTime
                        if category.defaultAction == "poi" {
                            endTime = startTime
                        } else if endTime <= startTime {
                            endTime = min(duration > 0 ? duration : startTime + 10, startTime + 10)
                        }
                    } label: {
                        Text("设为当前时间点（\(Format.duration(currentTime))）")
                            .foregroundStyle(.white)
                    }

                    if category.defaultAction == "skip" {
                        LabeledContent("结束时间", value: Format.duration(endTime))
                        Button {
                            let target = endTime + 15
                            endTime = duration > 0 ? min(duration, target) : target
                        } label: {
                            Text("结束时间 +15 秒")
                                .foregroundStyle(.white)
                        }
                    }
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button {
                    Task { await submitSegment() }
                } label: {
                    Group {
                        if isSubmitting {
                            ProgressView().tint(.white)
                        } else {
                            Text("提交片段标记")
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .disabled(!canSubmit)
            }
        }
        .navigationTitle("提交片段")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func submitSegment() async {
        guard let video, let settings = services?.settings else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        let client = SponsorBlockClient(server: settings.preferences.sponsorBlockServer)
        let userID = settings.sponsorUserID()
        let submitStart: Double
        let submitEnd: Double
        switch category.defaultAction {
        case "full":
            submitStart = 0
            submitEnd = 0
        case "poi":
            submitStart = startTime
            submitEnd = startTime
        default:
            submitStart = startTime
            submitEnd = endTime
        }

        do {
            try await client.submit(
                bvid: video.bvid,
                cid: currentCID,
                duration: duration,
                category: category,
                start: submitStart,
                end: submitEnd,
                userID: userID
            )
            onSubmitted("已提交「\(category.title)」片段")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct IdentifiablePlayerURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
