//
//  DanmakuController.swift
//  iPili
//
//  弹幕分片拉取（6 分钟/片）、100ms 桶索引与轨道防重叠调度引擎。
//  支持确定性时间点重建（关闭弹幕后再开启时，立即还原与从 0 秒连续播放一致的在屏弹幕与位置）。
//

import CoreGraphics
import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@Observable
@MainActor
final class DanmakuController {
    struct ActiveSprite: Identifiable {
        let id: Int64
        let content: String
        let mode: DanmakuMode
        let colorRGB: UInt32
        let isVIPColorful: Bool
        let fontSize: CGFloat
        let textWidth: CGFloat
        let track: Int
        let spawnMediaTime: Double
        let duration: Double
    }

    static let segmentDurationSeconds: Double = 360.0
    static let trackHeight: CGFloat = 25.0
    /// 最长飘屏时间（15s），用于重开弹幕时回溯重建当前画面。
    static let maxLookbackWindowSeconds: Double = 15.0

    private(set) var activeSprites: [ActiveSprite] = []
    private(set) var loadedCount: Int = 0
    var preferences: ContentPreferences = ContentPreferences()
    var isFullscreen: Bool = false
    @ObservationIgnored var blockedTextMatcher: ((String) -> Bool)? = nil

    /// 供播放器「弹幕列表」面板按时间顺序浏览已加载的弹幕。
    var allLoadedItems: [DanmakuItem] {
        buckets.keys.sorted().flatMap { buckets[$0] ?? [] }
    }

    var effectiveTrackHeight: CGFloat {
        let baseFont = isFullscreen ? preferences.danmakuFullscreenFontSize : preferences.danmakuFontSize
        return max(20, CGFloat(baseFont * preferences.danmakuLineHeight))
    }

    @ObservationIgnored private var currentCID: Int = 0
    @ObservationIgnored private var repository: (any VideoRepository)?
    @ObservationIgnored private var loadedSegments: Set<Int> = []
    @ObservationIgnored private var loadingSegments: Set<Int> = []
    @ObservationIgnored private var buckets: [Int: [DanmakuItem]] = [:]
    @ObservationIgnored private var seenIDs: Set<Int64> = []
    @ObservationIgnored private var lastEmittedBucket: Int = -1
    @ObservationIgnored private var lastCanvasSize: CGSize = .zero
    @ObservationIgnored private var pendingRebuildTime: Double?
    @ObservationIgnored private let textWidths: NSCache<NSString, NSNumber> = {
        let cache = NSCache<NSString, NSNumber>()
        cache.countLimit = 4_096
        return cache
    }()

    /// 记录各滚动轨道最后一条弹幕的调度信息（用于防重叠碰撞检测）
    @ObservationIgnored private var segmentRetryAfter: [Int: Date] = [:]
    @ObservationIgnored private var overflowTrack = 0
    @ObservationIgnored private var scrollTrackStates: [Int: (spawnTime: Double, duration: Double, width: CGFloat, mode: DanmakuMode)] = [:]
    /// 记录顶/底固定轨道的过期媒体时间
    @ObservationIgnored private var topTrackExpiry: [Int: Double] = [:]
    @ObservationIgnored private var bottomTrackExpiry: [Int: Double] = [:]

    /// 重置并绑定到新的视频分 P（cid），自动预拉取第 1 分片。
    func configure(cid: Int, repository: any VideoRepository) {
        guard cid != currentCID else { return }
        reset()
        self.currentCID = cid
        self.repository = repository
        guard cid > 0 else { return }
        ensureSegmentLoaded(for: 0)
    }

    /// 供单元测试或离线数据注入弹幕。
    func injectItems(_ items: [DanmakuItem], for cid: Int) {
        if cid != currentCID {
            reset()
            currentCID = cid
        }
        loadedSegments.insert(1)
        for item in items where seenIDs.insert(item.id).inserted {
            let bucket = max(0, item.progressMs / 100)
            buckets[bucket, default: []].append(item)
        }
        for key in buckets.keys {
            buckets[key]?.sort { lhs, rhs in
                if lhs.progressMs != rhs.progressMs { return lhs.progressMs < rhs.progressMs }
                return lhs.id < rhs.id
            }
        }
        loadedCount = seenIDs.count
    }

    func reset() {
        currentCID = 0
        loadedSegments.removeAll()
        segmentRetryAfter.removeAll()
        loadingSegments.removeAll()
        buckets.removeAll()
        seenIDs.removeAll()
        pendingRebuildTime = nil
        clearScreen(at: 0)
        loadedCount = 0
    }

    /// 拖动进度条或重新播放时清空在屏弹幕并重置发射游标。
    func clearScreen(at mediaTime: Double) {
        activeSprites.removeAll()
        scrollTrackStates.removeAll()
        overflowTrack = 0
        topTrackExpiry.removeAll()
        bottomTrackExpiry.removeAll()
        lastEmittedBucket = Int(floor(mediaTime * 10.0)) - 1
    }

    /// 关闭弹幕后重新打开、或首次就绪时：回溯可能仍在屏内的窗口并以每条弹幕真实时间点 `progressSeconds`
    /// 确定性重建当前时间点在屏的弹幕及其位置（与从 0 秒连续播放至该时刻一致）。
    func rebuildScreen(at mediaTime: Double, canvasSize: CGSize) {
        lastCanvasSize = canvasSize
        clearScreen(at: mediaTime)
        guard currentCID > 0, canvasSize.width > 40, canvasSize.height > 40 else { return }

        ensureSegmentLoaded(for: mediaTime)
        let segment = max(1, Int(mediaTime / Self.segmentDurationSeconds) + 1)
        if !loadedSegments.contains(segment) {
            pendingRebuildTime = mediaTime
            return
        }
        pendingRebuildTime = nil

        let currentBucket = max(0, Int(floor(mediaTime * 10.0)))
        let startTime = max(0, mediaTime - Self.maxLookbackWindowSeconds)
        let startBucket = max(0, Int(floor(startTime * 10.0)))

        let areaRatio = max(0.25, min(1.0, preferences.danmakuShowArea))
        let rowHeight = effectiveTrackHeight
        let maxScrollTracks = max(1, Int((canvasSize.height * areaRatio) / rowHeight))
        let maxFixedTracks = max(2, min(5, Int((canvasSize.height * min(0.5, areaRatio)) / rowHeight)))

        if startBucket <= currentBucket {
            for bucket in startBucket...currentBucket {
                guard let items = buckets[bucket] else { continue }
                for item in items {
                    let spawnTime = item.progressSeconds
                    guard spawnTime <= mediaTime else { continue }
                    spawn(
                        item: item,
                        at: spawnTime,
                        canvasWidth: canvasSize.width,
                        maxScrollTracks: maxScrollTracks,
                        maxFixedTracks: maxFixedTracks
                    )
                }
            }
        }

        // 只保留在当前 mediaTime 仍在屏内的弹幕
        activeSprites.removeAll { sprite in
            mediaTime < sprite.spawnMediaTime || mediaTime >= sprite.spawnMediaTime + sprite.duration
        }
        lastEmittedBucket = currentBucket
    }

    /// 根据当前媒体时间推进弹幕状态：预加载分片、清理过期弹幕、发射新弹幕。
    func update(
        mediaTime: Double,
        isEnabled: Bool,
        canvasSize: CGSize
    ) {
        lastCanvasSize = canvasSize
        if pendingRebuildTime != nil { pendingRebuildTime = mediaTime }
        guard isEnabled, currentCID > 0, canvasSize.width > 40, canvasSize.height > 40 else {
            if !activeSprites.isEmpty {
                activeSprites.removeAll()
            }
            return
        }

        ensureSegmentLoaded(for: mediaTime)

        // 1. 移除已过期或早于当前时间的弹幕
        activeSprites.removeAll { sprite in
            mediaTime < sprite.spawnMediaTime - 0.1 || mediaTime >= sprite.spawnMediaTime + sprite.duration
        }

        // 2. 计算当前 100ms 桶并检测大幅时间跳变
        let currentBucket = max(0, Int(floor(mediaTime * 10.0)))
        if lastEmittedBucket < 0 || currentBucket < lastEmittedBucket || currentBucket - lastEmittedBucket > 20 {
            lastEmittedBucket = currentBucket - 1
        }
        guard currentBucket > lastEmittedBucket else { return }

        let areaRatio = max(0.25, min(1.0, preferences.danmakuShowArea))
        let rowHeight = effectiveTrackHeight
        let maxScrollTracks = max(1, Int((canvasSize.height * areaRatio) / rowHeight))
        let maxFixedTracks = max(2, min(5, Int((canvasSize.height * min(0.5, areaRatio)) / rowHeight)))

        for bucket in (lastEmittedBucket + 1)...currentBucket {
            guard let items = buckets[bucket] else { continue }
            for item in items {
                let spawnTime = min(mediaTime, max(0, item.progressSeconds))
                spawn(
                    item: item,
                    at: spawnTime,
                    canvasWidth: canvasSize.width,
                    maxScrollTracks: maxScrollTracks,
                    maxFixedTracks: maxFixedTracks
                )
            }
        }
        lastEmittedBucket = currentBucket
    }

    // MARK: - 轨道分配与碰撞检测

    private func shouldFilter(_ item: DanmakuItem) -> Bool {
        if preferences.danmakuSmartFilterLevel > 0, item.weight > 0, item.weight < preferences.danmakuSmartFilterLevel {
            return true
        }
        switch item.mode {
        case .scroll, .reverse:
            if preferences.danmakuBlockScroll { return true }
        case .top:
            if preferences.danmakuBlockTop { return true }
        case .bottom:
            if preferences.danmakuBlockBottom { return true }
        }
        if preferences.danmakuBlockColor && item.colorRGB != 0xFFFFFF {
            return true
        }
        if preferences.danmakuBlockSpecial && item.pool != 0 {
            return true
        }
        if let matcher = blockedTextMatcher, matcher(item.content) {
            return true
        }
        return false
    }

    private func spawn(
        item: DanmakuItem,
        at mediaTime: Double,
        canvasWidth: CGFloat,
        maxScrollTracks: Int,
        maxFixedTracks: Int
    ) {
        guard !shouldFilter(item) else { return }
        let preferredSize = CGFloat(isFullscreen ? preferences.danmakuFullscreenFontSize : preferences.danmakuFontSize)
        let fontSize = max(12, preferredSize)
        let textWidth = measuredWidth(item.content, fontSize: fontSize)

        switch item.mode {
        case .scroll, .reverse:
            let baseDuration = max(3.0, min(15.0, preferences.danmakuScrollDuration))
            guard let track = allocateScrollTrack(
                at: mediaTime,
                newWidth: textWidth,
                newDuration: baseDuration,
                canvasWidth: canvasWidth,
                maxTracks: maxScrollTracks,
                mode: item.mode
            ) else { return }

            scrollTrackStates[track] = (mediaTime, baseDuration, textWidth, item.mode)
            activeSprites.append(ActiveSprite(
                id: item.id,
                content: item.content,
                mode: item.mode,
                colorRGB: item.colorRGB,
                isVIPColorful: item.isVIPColorful,
                fontSize: fontSize,
                textWidth: textWidth,
                track: track,
                spawnMediaTime: mediaTime,
                duration: baseDuration
            ))

        case .top:
            let fixedDuration = max(2.0, min(10.0, preferences.danmakuStaticDuration))
            guard let track = allocateFixedTrack(at: mediaTime, expiryMap: topTrackExpiry, maxTracks: maxFixedTracks) else {
                return
            }
            topTrackExpiry[track] = mediaTime + fixedDuration
            activeSprites.append(ActiveSprite(
                id: item.id,
                content: item.content,
                mode: .top,
                colorRGB: item.colorRGB,
                isVIPColorful: item.isVIPColorful,
                fontSize: fontSize,
                textWidth: textWidth,
                track: track,
                spawnMediaTime: mediaTime,
                duration: fixedDuration
            ))

        case .bottom:
            let fixedDuration = max(2.0, min(10.0, preferences.danmakuStaticDuration))
            guard let track = allocateFixedTrack(at: mediaTime, expiryMap: bottomTrackExpiry, maxTracks: maxFixedTracks) else {
                return
            }
            bottomTrackExpiry[track] = mediaTime + fixedDuration
            activeSprites.append(ActiveSprite(
                id: item.id,
                content: item.content,
                mode: .bottom,
                colorRGB: item.colorRGB,
                isVIPColorful: item.isVIPColorful,
                fontSize: fontSize,
                textWidth: textWidth,
                track: track,
                spawnMediaTime: mediaTime,
                duration: fixedDuration
            ))
        }
    }

    private func allocateScrollTrack(
        at now: Double,
        newWidth: CGFloat,
        newDuration: Double,
        canvasWidth: CGFloat,
        maxTracks: Int,
        mode: DanmakuMode
    ) -> Int? {
        let newSpeed = (canvasWidth + newWidth) / CGFloat(newDuration)
        for track in 0..<maxTracks {
            guard let prev = scrollTrackStates[track] else { return track }
            let elapsed = now - prev.spawnTime
            if elapsed >= prev.duration {
                return track
            }
            guard elapsed > 0, prev.mode == mode else { continue }

            let prevSpeed = (canvasWidth + prev.width) / CGFloat(prev.duration)
            let prevTailX = canvasWidth + prev.width - prevSpeed * CGFloat(elapsed)
            guard prevTailX < canvasWidth - 10 else { continue }
            let prevRemainingTime = prev.duration - elapsed
            let newHeadAtPrevExit = canvasWidth - newSpeed * CGFloat(prevRemainingTime)
            if newHeadAtPrevExit >= 0 {
                return track
            }
        }
        guard !preferences.danmakuAvoidOverlap else { return nil }
        let track = overflowTrack % maxTracks
        overflowTrack = (track + 1) % maxTracks
        return track
    }

    private func allocateFixedTrack(at now: Double, expiryMap: [Int: Double], maxTracks: Int) -> Int? {
        for track in 0..<maxTracks {
            if let expiry = expiryMap[track], expiry > now {
                continue
            }
            return track
        }
        return nil
    }

    // MARK: - 分片加载

    private func ensureSegmentLoaded(for mediaTime: Double) {
        let segment = max(1, Int(mediaTime / Self.segmentDurationSeconds) + 1)
        loadSegmentIfNeeded(segment)

        let remainder = mediaTime.truncatingRemainder(dividingBy: Self.segmentDurationSeconds)
        if remainder > Self.segmentDurationSeconds - 30 {
            loadSegmentIfNeeded(segment + 1)
        }
    }

    private func loadSegmentIfNeeded(_ segmentIndex: Int) {
        guard currentCID > 0,
              let repository,
              (segmentRetryAfter[segmentIndex] ?? .distantPast) <= Date(),
              !loadedSegments.contains(segmentIndex),
              !loadingSegments.contains(segmentIndex) else { return }

        let targetCID = currentCID
        loadingSegments.insert(segmentIndex)

        Task { [weak self] in
            let items = try? await repository.danmakuSegment(cid: targetCID, segmentIndex: segmentIndex)
            guard let self, self.currentCID == targetCID else { return }
            self.loadingSegments.remove(segmentIndex)
            guard let items else {
                self.segmentRetryAfter[segmentIndex] = Date().addingTimeInterval(2)
                return
            }
            self.segmentRetryAfter[segmentIndex] = nil
            self.loadedSegments.insert(segmentIndex)

            var touchedBuckets: Set<Int> = []
            for item in items where self.seenIDs.insert(item.id).inserted {
                let bucket = max(0, item.progressMs / 100)
                self.buckets[bucket, default: []].append(item)
                touchedBuckets.insert(bucket)
            }
            for bucket in touchedBuckets {
                self.buckets[bucket]?.sort { lhs, rhs in
                    if lhs.progressMs != rhs.progressMs { return lhs.progressMs < rhs.progressMs }
                    return lhs.id < rhs.id
                }
            }
            self.loadedCount = self.seenIDs.count

            if let targetTime = self.pendingRebuildTime, self.lastCanvasSize.width > 40 {
                self.pendingRebuildTime = nil
                self.rebuildScreen(at: targetTime, canvasSize: self.lastCanvasSize)
            }
        }
    }

    private static func displayFontSize(for rawSize: Int) -> CGFloat {
        switch rawSize {
        case ..<20: return 15
        case 20...28: return 17
        default: return 20
        }
    }

    private func measuredWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        let key = "\(fontSize):\(text)" as NSString
        if let width = textWidths.object(forKey: key) {
            return CGFloat(width.doubleValue)
        }
        #if canImport(UIKit)
        let font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
        #elseif canImport(AppKit)
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        #endif
        let size = (text as NSString).size(withAttributes: [.font: font])
        let width = ceil(size.width) + 8
        textWidths.setObject(NSNumber(value: Double(width)), forKey: key)
        return width
    }
}
