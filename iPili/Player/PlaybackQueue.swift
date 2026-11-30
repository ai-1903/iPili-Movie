//
//  PlaybackQueue.swift
//  iPili
//
//  通用连播队列组件：不绑定特定数据来源，可供收藏夹、订阅合集、UP 主合集/系列、
//  稍后再看以及未来的本地「播放列表」功能统一复用。
//

import Observation
import SwiftUI

/// 播放队列来源标识（便于播放器展示来源名称，也为未来本地播放列表预留扩展）。
nonisolated enum PlaybackQueueSource: Hashable, Codable, Sendable {
    case favoriteFolder(id: Int, title: String)
    case subscription(id: Int, title: String)
    case seasonSeries(id: String, title: String)
    case watchLater
    case localPlaylist(id: String, title: String)
    case custom(title: String)

    var displayTitle: String {
        switch self {
        case .favoriteFolder(_, let title): return title
        case .subscription(_, let title): return title
        case .seasonSeries(_, let title): return title
        case .watchLater: return "稍后再看"
        case .localPlaylist(_, let title): return title
        case .custom(let title): return title
        }
    }

    var badgeText: String {
        switch self {
        case .favoriteFolder: return "收藏夹"
        case .subscription: return "订阅列表"
        case .seasonSeries: return "合集"
        case .watchLater: return "稍后再看"
        case .localPlaylist: return "播放列表"
        case .custom: return "播放队列"
        }
    }
}

/// 队列内单条可播条目（可序列化，直接支持未来本地播放列表持久化）。
nonisolated struct PlaybackQueueItem: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let bvid: String
    var aid: Int? = nil
    var cid: Int? = nil
    let title: String
    var authorName: String? = nil
    var coverURL: URL? = nil
    var durationSeconds: Int? = nil
    var localFileURL: URL? = nil

    init(
        id: String? = nil,
        bvid: String,
        aid: Int? = nil,
        cid: Int? = nil,
        title: String,
        authorName: String? = nil,
        coverURL: URL? = nil,
        durationSeconds: Int? = nil,
        localFileURL: URL? = nil
    ) {
        self.id = id ?? (cid.map { "\(bvid)#\($0)" } ?? bvid)
        self.bvid = bvid
        self.aid = aid
        self.cid = cid
        self.title = title
        self.authorName = authorName
        self.coverURL = coverURL
        self.durationSeconds = durationSeconds
        self.localFileURL = localFileURL
    }

    init?(favoriteVideo: FavoriteVideo) {
        guard let key = favoriteVideo.video, !key.bvid.isEmpty else { return nil }
        self.init(
            id: "fav-\(favoriteVideo.id)-\(key.bvid)",
            bvid: key.bvid,
            aid: key.aid,
            title: favoriteVideo.title,
            authorName: favoriteVideo.upperName,
            coverURL: favoriteVideo.coverURL,
            durationSeconds: favoriteVideo.durationSeconds
        )
    }

    init?(archiveItem: SpaceArchiveItem, fallbackAuthor: String? = nil) {
        guard !archiveItem.bvid.isEmpty else { return nil }
        self.init(
            id: "arc-\(archiveItem.bvid)",
            bvid: archiveItem.bvid,
            aid: archiveItem.aid,
            title: archiveItem.title,
            authorName: archiveItem.authorName ?? fallbackAuthor,
            coverURL: archiveItem.coverURL,
            durationSeconds: archiveItem.durationSeconds > 0 ? archiveItem.durationSeconds : nil
        )
    }

    init(video: Video) {
        self.init(
            id: "vid-\(video.bvid)",
            bvid: video.bvid,
            aid: video.aid,
            cid: video.cid > 0 ? video.cid : nil,
            title: video.title,
            authorName: video.owner.name,
            coverURL: BilibiliConstants.normalizedHTTPSURL(from: video.pic),
            durationSeconds: video.duration > 0 ? video.duration : nil
        )
    }
}

/// 播放完当前条目时的队列推进结果。
nonisolated enum PlaybackQueueAdvanceResult: Equatable, Sendable {
    case play(PlaybackQueueItem)
    case replayCurrent
    case pause
    case endOfQueue
}

/// 通用播放队列状态容器：支持顺序、列表循环、单集循环、播完暂停、随机打乱、插队、重排与移除。
@MainActor
@Observable
final class PlaybackQueue {
    var title: String = ""
    var source: PlaybackQueueSource? = nil
    var items: [PlaybackQueueItem] = []
    var currentIndex: Int = 0

    /// 预热 @Observable 属性的 KeyPath 元数据。
    ///
    /// `items`/`currentIndex` 的 getter 首次执行时，Swift 运行时需要反解 KeyPath 类族的
    /// 泛型元数据（demangler 递归）。若首次访问恰好发生在播放器首次呈现的深层视图构建栈中
    /// （`moreMenuButton` 的 Menu 内容读取 `router.queue.isEmpty`），会撞到 1MB 主线程栈的
    /// 保护页导致 SIGSEGV。把这次一次性元数据初始化提前到 PlayerRouter 创建时（栈很浅）。
    init() {
        _ = isEmpty
        _ = count
        _ = currentIndex
    }

    var isEmpty: Bool { items.isEmpty }
    var count: Int { items.count }

    var currentItem: PlaybackQueueItem? {
        guard items.indices.contains(currentIndex) else { return nil }
        return items[currentIndex]
    }

    var nextItem: PlaybackQueueItem? {
        guard items.indices.contains(currentIndex + 1) else { return nil }
        return items[currentIndex + 1]
    }

    func canStepNext(for mode: PlaybackOrderMode) -> Bool {
        guard !items.isEmpty else { return false }
        if currentIndex + 1 < items.count { return true }
        return mode == .listLoop && items.count > 1
    }

    func canStepPrevious(for mode: PlaybackOrderMode) -> Bool {
        guard !items.isEmpty else { return false }
        if currentIndex > 0 { return true }
        return mode == .listLoop && items.count > 1
    }

    /// 替换为新的播放队列。
    func replace(
        title: String? = nil,
        source: PlaybackQueueSource,
        items: [PlaybackQueueItem],
        startIndex: Int = 0
    ) {
        self.source = source
        self.title = title ?? source.displayTitle
        self.items = items
        if items.isEmpty {
            self.currentIndex = 0
        } else {
            self.currentIndex = min(max(0, startIndex), items.count - 1)
        }
    }

    /// 追加更多条目（如收藏夹/合集分页加载后无缝追加至队列尾部，自动去重）。
    func appendUnique(_ moreItems: [PlaybackQueueItem]) {
        guard !moreItems.isEmpty else { return }
        var seen = Set(items.map(\.bvid))
        let fresh = moreItems.filter { seen.insert($0.bvid).inserted }
        items.append(contentsOf: fresh)
    }

    /// 下一首播放（插队到当前条目的紧后一位）。
    func insertNext(_ item: PlaybackQueueItem) {
        if items.isEmpty {
            items = [item]
            currentIndex = 0
            if source == nil {
                source = .custom(title: "播放队列")
                title = "播放队列"
            }
            return
        }
        // 若已在队列中且非当前项，先移除再插到当前项后面
        if let existing = items.firstIndex(where: { $0.id == item.id }) {
            guard existing != currentIndex else { return }
            items.remove(at: existing)
            if existing < currentIndex {
                currentIndex = max(0, currentIndex - 1)
            }
        }
        let target = min(currentIndex + 1, items.count)
        items.insert(item, at: target)
    }

    /// 跳转到指定索引。
    @discardableResult
    func select(at index: Int) -> PlaybackQueueItem? {
        guard items.indices.contains(index) else { return nil }
        currentIndex = index
        return items[index]
    }

    /// 跳转到指定条目 ID。
    @discardableResult
    func select(id: PlaybackQueueItem.ID) -> PlaybackQueueItem? {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return nil }
        currentIndex = idx
        return items[idx]
    }

    /// 按播放顺序模式在自然播完后推进。
    func advanceAfterCompletion(mode: PlaybackOrderMode) -> PlaybackQueueAdvanceResult {
        guard !items.isEmpty else {
            return mode == .singleLoop ? .replayCurrent : .endOfQueue
        }
        switch mode {
        case .pauseAfter:
            return .pause
        case .singleLoop:
            return .replayCurrent
        case .sequential:
            if currentIndex + 1 < items.count {
                currentIndex += 1
                return .play(items[currentIndex])
            }
            return .endOfQueue
        case .listLoop:
            if currentIndex + 1 < items.count {
                currentIndex += 1
                return .play(items[currentIndex])
            } else if items.count == 1 {
                return .replayCurrent
            } else {
                currentIndex = 0
                return .play(items[0])
            }
        }
    }

    /// 手动切换下一条。
    @discardableResult
    func stepNext(mode: PlaybackOrderMode) -> PlaybackQueueItem? {
        guard !items.isEmpty else { return nil }
        if currentIndex + 1 < items.count {
            currentIndex += 1
            return items[currentIndex]
        }
        if mode == .listLoop && items.count > 1 {
            currentIndex = 0
            return items[0]
        }
        return nil
    }

    /// 手动切换上一条。
    @discardableResult
    func stepPrevious(mode: PlaybackOrderMode) -> PlaybackQueueItem? {
        guard !items.isEmpty else { return nil }
        if currentIndex > 0 {
            currentIndex -= 1
            return items[currentIndex]
        }
        if mode == .listLoop && items.count > 1 {
            currentIndex = items.count - 1
            return items[currentIndex]
        }
        return nil
    }

    /// 保留当前正在播放条目在第一位，将其余条目随机打乱。
    func shuffleUpcoming() {
        guard items.count > 2, items.indices.contains(currentIndex) else { return }
        let current = items[currentIndex]
        var others = items
        others.remove(at: currentIndex)
        others.shuffle()
        items = [current] + others
        currentIndex = 0
    }

    /// 移除队列中指定条目。
    func remove(id: PlaybackQueueItem.ID) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: idx)
        if items.isEmpty {
            currentIndex = 0
        } else if idx < currentIndex {
            currentIndex = max(0, currentIndex - 1)
        } else if currentIndex >= items.count {
            currentIndex = items.count - 1
        }
    }

    func remove(atOffsets offsets: IndexSet) {
        let currentID = currentItem?.id
        items.remove(atOffsets: offsets)
        if items.isEmpty {
            currentIndex = 0
            return
        }
        if let currentID, let newIndex = items.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIndex
        } else {
            currentIndex = min(currentIndex, items.count - 1)
        }
    }

    func move(fromOffsets sourceOffsets: IndexSet, toOffset destination: Int) {
        let currentID = currentItem?.id
        items.move(fromOffsets: sourceOffsets, toOffset: destination)
        if let currentID, let newIndex = items.firstIndex(where: { $0.id == currentID }) {
            currentIndex = newIndex
        }
    }

    func clear() {
        title = ""
        source = nil
        items = []
        currentIndex = 0
    }
}

// MARK: - 通用播放队列面板组件（可供播放器 Sheet 与未来本地播放列表复用）

struct PlaybackQueueSheetView: View {
    @Environment(\.dismiss) private var dismiss

    let queue: PlaybackQueue
    @Binding var orderMode: PlaybackOrderMode
    let onSelectItem: (PlaybackQueueItem) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if queue.isEmpty {
                    ContentUnavailableView(
                        "播放队列为空",
                        systemImage: "list.bullet.rectangle",
                        description: Text("从收藏夹、合集或播放列表点击「播放」即可创建连播队列")
                    )
                } else {
                    List {
                        Section {
                            ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, item in
                                let isCurrent = index == queue.currentIndex
                                Button {
                                    onSelectItem(item)
                                } label: {
                                    PlaybackQueueItemRow(
                                        item: item,
                                        index: index + 1,
                                        isCurrent: isCurrent
                                    )
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(
                                    isCurrent
                                        ? Color.accentColor.opacity(0.14)
                                        : Color.clear
                                )
                            }
                            .onDelete { offsets in
                                queue.remove(atOffsets: offsets)
                            }
                            .onMove { from, to in
                                queue.move(fromOffsets: from, toOffset: to)
                            }
                        } header: {
                            HStack(spacing: 10) {
                                if let badge = queue.source?.badgeText {
                                    Text(badge)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.18), in: .capsule)
                                        .foregroundStyle(Color.accentColor)
                                }
                                Text("第 \(min(queue.currentIndex + 1, queue.count).formatted()) / \(queue.count.formatted()) 个")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    orderMode = nextOrderMode(after: orderMode)
                                } label: {
                                    Label(orderMode.label, systemImage: orderModeIcon(orderMode))
                                        .font(.caption.weight(.medium))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(Color.accentColor)
                            }
                            .textCase(nil)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle(queue.title.isEmpty ? "播放队列" : queue.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                if !queue.isEmpty {
                    ToolbarItemGroup(placement: toolbarTrailingPlacement) {
                        Button {
                            withAnimation(.snappy) {
                                queue.shuffleUpcoming()
                            }
                        } label: {
                            Label("随机后续", systemImage: "shuffle")
                        }
                        #if os(iOS)
                        EditButton()
                        #endif
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    private var toolbarTrailingPlacement: ToolbarItemPlacement {
        #if os(macOS)
        .primaryAction
        #else
        .topBarTrailing
        #endif
    }

    private func nextOrderMode(after mode: PlaybackOrderMode) -> PlaybackOrderMode {
        let all = PlaybackOrderMode.allCases
        guard let idx = all.firstIndex(of: mode) else { return .sequential }
        return all[(idx + 1) % all.count]
    }

    private func orderModeIcon(_ mode: PlaybackOrderMode) -> String {
        switch mode {
        case .sequential: "text.line.first.and.arrowtriangle.forward"
        case .listLoop: "repeat"
        case .singleLoop: "repeat.1"
        case .pauseAfter: "pause.circle"
        }
    }
}

private struct PlaybackQueueItemRow: View {
    let item: PlaybackQueueItem
    let index: Int
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if isCurrent {
                    Image(systemName: "waveform")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                } else {
                    Text(index, format: .number)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 24, alignment: .center)

            CoverView(
                assetName: item.coverURL?.absoluteString,
                duration: item.durationSeconds.flatMap { $0 > 0 ? TimeInterval($0) : nil }
            )
            .frame(width: 96)

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.subheadline.weight(isCurrent ? .bold : .medium))
                    .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    .lineLimit(2)

                if let author = item.authorName, !author.isEmpty {
                    Text(author)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
    }
}
