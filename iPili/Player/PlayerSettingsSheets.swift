import SwiftUI

enum PlayerSettingsTab: String, CaseIterable, Identifiable {
    case danmaku = "弹幕设置"
    case playback = "播放设置"
    case sponsorSegment = "提交片段"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .danmaku: "captions.bubble.fill"
        case .playback: "play.rectangle.fill"
        case .sponsorSegment: "scissors"
        }
    }
}

/// 播放器内设置面板容器：
/// - 竖屏时使用常规 NavigationStack 子页；
/// - 横屏时使用全屏 Detent + 左右双栏（左栏功能菜单、右栏详情）。
struct PlayerSettingsContainerSheet: View {
    @Environment(\.dismiss) private var dismiss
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
    let onToast: (String) -> Void

    @State private var selectedTab: PlayerSettingsTab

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
        self.onToast = onToast
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        Group {
            if isLandscape {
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
        .presentationDetents(isLandscape ? [.large] : [.medium, .large])
    }

    private var landscapeSplitBody: some View {
        HStack(spacing: 0) {
            NavigationStack {
                List {
                    ForEach(PlayerSettingsTab.allCases) { tab in
                        Button {
                            selectedTab = tab
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: tab.systemImage)
                                    .foregroundStyle(selectedTab == tab ? Color.accentColor : .secondary)
                                    .frame(width: 22)
                                Text(tab.rawValue)
                                    .foregroundStyle(.primary)
                                    .fontWeight(selectedTab == tab ? .semibold : .regular)
                                Spacer()
                            }
                            .padding(.vertical, 4)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(selectedTab == tab ? Color.accentColor.opacity(0.14) : Color.clear)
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
            .frame(width: 240)

            Divider()

            NavigationStack {
                detailContent(for: selectedTab)
            }
            .frame(maxWidth: .infinity)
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
                onToast: onToast
            )
        case .sponsorSegment:
            SponsorSegmentSubmitView(
                video: video,
                currentTime: playerController.currentTime,
                onSubmitted: { msg in
                    onToast(msg)
                    dismiss()
                }
            )
        }
    }
}

// MARK: - 播放设置详情页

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
    let onToast: (String) -> Void

    @State private var safariURL: IdentifiablePlayerURL?
    @State private var sleepMinutes: Int = 15

    var body: some View {
        @Bindable var settings = services.settings

        Form {
            Section("快捷操作") {
                if let video {
                    Button {
                        if let url = URL(string: "https://www.bilibili.com/video/\(video.bvid)") {
                            safariURL = IdentifiablePlayerURL(url: url)
                        }
                    } label: {
                        Label("查看笔记", systemImage: "note.text")
                    }

                    Button {
                        Task {
                            await uiState.saveCoverImage(urlString: video.pic, title: video.title)
                        }
                    } label: {
                        Label("保存封面", systemImage: "photo.badge.arrow.down")
                    }
                }

                Button {
                    onReloadVideo()
                } label: {
                    Label("重载视频", systemImage: "arrow.clockwise")
                }

                NavigationLink {
                    PlayerSleepTimerPage(
                        selectedMinutes: $sleepMinutes,
                        remainingSeconds: sleepTimerRemainingSeconds,
                        onApply: onScheduleSleepTimer
                    )
                } label: {
                    LabeledContent("定时关闭", value: sleepTimerRemainingSeconds.map { "剩余 \($0 / 60) 分" } ?? "关闭")
                }
            }

            Section("画质与音频") {
                Toggle("超分辨率增强", isOn: $settings.preferences.superResolutionEnabled)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("播放器音量")
                        Spacer()
                        Text("\(Int(settings.preferences.playerVolume * 100))%")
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
                        title: "解码设置",
                        options: DecoderPreference.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.preferredDecoder
                    )
                } label: {
                    LabeledContent("解码设置", value: settings.preferences.preferredDecoder.label)
                }

                NavigationLink {
                    SettingsValuePickerPage(
                        title: "播放顺序",
                        options: PlaybackOrderMode.allCases.map { ($0, $0.label, nil) },
                        selection: $settings.preferences.playOrder
                    )
                } label: {
                    LabeledContent("播放顺序", value: settings.preferences.playOrder.label)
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
                    LabeledContent("弹幕列表", value: "\(danmakuController.loadedCount) 条")
                }

                NavigationLink("播放信息") {
                    PlayerPlaybackInfoView(
                        video: video,
                        currentCID: currentCID,
                        controller: playerController
                    )
                }

                if let video {
                    Button(role: .destructive) {
                        if let url = URL(string: "https://www.bilibili.com/appeal/?aid=\(video.aid)") {
                            safariURL = IdentifiablePlayerURL(url: url)
                        }
                    } label: {
                        Label("举报稿件", systemImage: "exclamationmark.triangle")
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
                Button("应用定时") {
                    onApply(selectedMinutes)
                    dismiss()
                }
                .frame(maxWidth: .infinity, alignment: .center)

                if remainingSeconds != nil {
                    Button("取消当前定时", role: .destructive) {
                        onApply(0)
                        dismiss()
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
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
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
        }
        .navigationTitle("弹幕列表（\(items.count)）")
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
            LabeledContent("当前倍速", value: String(format: "%.2gx", controller.playbackRate))
        }
        .navigationTitle("播放信息")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct SponsorSegmentSubmitView: View {
    let video: Video?
    let currentTime: Double
    let onSubmitted: (String) -> Void

    @State private var category = "恰饭/赞助"
    @State private var startTime: Double
    @State private var endTime: Double

    private let categories = ["恰饭/赞助", "片头曲", "片尾曲", "一键三连提醒", "精彩时刻"]

    init(video: Video?, currentTime: Double, onSubmitted: @escaping (String) -> Void) {
        self.video = video
        self.currentTime = currentTime
        self.onSubmitted = onSubmitted
        _startTime = State(initialValue: max(0, currentTime - 5))
        _endTime = State(initialValue: currentTime + 15)
    }

    var body: some View {
        Form {
            Section("片段类型") {
                NavigationLink {
                    SettingsValuePickerPage(
                        title: "选择片段类型",
                        options: categories.map { ($0, $0, nil) },
                        selection: $category
                    )
                } label: {
                    LabeledContent("类型", value: category)
                }
            }

            Section("起止时间") {
                LabeledContent("开始时间", value: Format.duration(startTime))
                Button("设为当前时间点（\(Format.duration(currentTime))）") {
                    startTime = currentTime
                    if endTime <= startTime { endTime = startTime + 10 }
                }
                LabeledContent("结束时间", value: Format.duration(endTime))
                Button("结束时间 +15 秒") {
                    endTime += 15
                }
            }

            Section {
                Button("提交片段标记") {
                    onSubmitted("已记录「\(category)」片段（\(Format.duration(startTime)) - \(Format.duration(endTime))）")
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .disabled(video == nil || endTime <= startTime)
            }
        }
        .navigationTitle("提交片段")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct IdentifiablePlayerURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
