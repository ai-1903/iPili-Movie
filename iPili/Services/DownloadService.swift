import AVFoundation
import Foundation
import OSLog

private let downloadLogger = Logger(subsystem: "com.icerya.iPili", category: "DownloadService")

nonisolated struct DownloadOption: Identifiable, Codable, Equatable, Sendable {
    let quality: Int
    let title: String
    let estimatedBytes: Int64?
    var id: Int { quality }
}

nonisolated struct DownloadItem: Identifiable, Codable, Sendable {
    enum Phase: String, Codable, Sendable { case queued, downloading, paused, failed, completed }
    let id: UUID
    let key: PlaybackKey
    let title: String
    let option: DownloadOption
    var quality: Int { option.quality }
    var phase: Phase
    var progress: Double?
    var coverURL: URL? = nil
}

nonisolated protocol DownloadsAPI: Sendable {
    func updates() async -> AsyncStream<[DownloadItem]>
    func options(for key: PlaybackKey) async throws -> [DownloadOption]
    func enqueue(_ key: PlaybackKey, option: DownloadOption, title: String?, coverURL: URL?) async throws -> DownloadItem.ID
    func pause(_ id: DownloadItem.ID) async throws
    func resume(_ id: DownloadItem.ID) async throws
    func remove(_ id: DownloadItem.ID) async throws
    func localPlaybackURL(_ id: DownloadItem.ID) async throws -> URL
}

extension DownloadsAPI {
    nonisolated func enqueue(_ key: PlaybackKey, option: DownloadOption) async throws -> DownloadItem.ID {
        try await enqueue(key, option: option, title: nil, coverURL: nil)
    }

    nonisolated func enqueue(_ key: PlaybackKey, option: DownloadOption, title: String?) async throws -> DownloadItem.ID {
        try await enqueue(key, option: option, title: title, coverURL: nil)
    }
}

private nonisolated final class MediaDownloadDelegate: NSObject, URLSessionDownloadDelegate {
    enum Event: Sendable {
        case progress(String, Double?)
        case finished(String, URL?)
        case failed(String)
        case drained(String)
    }

    private let continuation: AsyncStream<Event>.Continuation
    private let staging: URL

    init(staging: URL, continuation: AsyncStream<Event>.Continuation) {
        self.staging = staging
        self.continuation = continuation
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let id = task.taskDescription else { return }
        let fraction = totalBytesExpectedToWrite > 0
            ? min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) : nil
        continuation.yield(.progress(id, fraction))
    }

    func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let id = task.taskDescription else { return }
        guard let response = task.response as? HTTPURLResponse, response.statusCode == 200 else {
            continuation.yield(.finished(id, nil))
            return
        }
        do {
            let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, response.expectedContentLength < 0 || Int64(size) == response.expectedContentLength else {
                continuation.yield(.finished(id, nil))
                return
            }
            try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
            guard let transfer = UUID(uuidString: id) else { return }
            let file = staging.appendingPathComponent(transfer.uuidString).appendingPathExtension("mp4")
            try FileManager.default.moveItem(at: location, to: file)
            continuation.yield(.finished(id, file))
        } catch {
            continuation.yield(.finished(id, nil))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if error != nil, let id = task.taskDescription { continuation.yield(.failed(id)) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let identifier = session.configuration.identifier else { return }
        continuation.yield(.drained(identifier))
    }
}

@MainActor enum DownloadBackgroundEvents {
    private static var handlers: [String: () -> Void] = [:]
    private static var finished: Set<String> = []

    static func register(_ identifier: String, handler: @escaping () -> Void) {
        if finished.remove(identifier) != nil { handler() }
        else { handlers[identifier] = handler }
    }

    static func finish(_ identifier: String) {
        if let handler = handlers.removeValue(forKey: identifier) { handler() }
        else { finished.insert(identifier) }
    }
}

actor DownloadService: DownloadsAPI {
    private struct Record: Codable {
        let owner: Int
        var item: DownloadItem
        var transfer: UUID?
    }

    private enum SourceMedia: Sendable {
        case single(URL)
        case dash(video: DashMediaStream, audio: DashMediaStream?)
    }

    private struct Source: Sendable {
        let media: SourceMedia
        let option: DownloadOption
    }

    private let api: SignedInAPI
    private let directory: URL
    private let session: URLSession
    private let dashSession: URLSession
    private let events: AsyncStream<MediaDownloadDelegate.Event>
    private var records: [UUID: Record] = [:]
    private var dashTasks: [UUID: Task<Void, Never>] = [:]
    private var observers: [UUID: (mid: Int?, generation: Int, stream: AsyncStream<[DownloadItem]>.Continuation)] = [:]
    private var activeMID: Int?
    private var activeGeneration = -1
    private var listening = false
    private var verifying: Set<UUID> = []

    init(api: SignedInAPI, persistent: Bool) {
        self.api = api
        let support = URL.applicationSupportDirectory.appendingPathComponent("iPiliDownloads", isDirectory: true)
        let directory = persistent ? support : URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        self.directory = directory
        let channel = AsyncStream.makeStream(of: MediaDownloadDelegate.Event.self)
        self.events = channel.stream
        #if os(iOS)
        let configuration: URLSessionConfiguration = persistent
            ? .background(withIdentifier: "com.icerya.iPili.downloads") : .ephemeral
        #else
        let configuration: URLSessionConfiguration = .ephemeral
        #endif
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        let delegate = MediaDownloadDelegate(staging: directory.appendingPathComponent("staging"),
                                             continuation: channel.continuation)
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let dashConfig = URLSessionConfiguration.default
        dashConfig.httpShouldSetCookies = false
        dashConfig.httpCookieStorage = nil
        dashConfig.timeoutIntervalForRequest = 30
        self.dashSession = URLSession(configuration: dashConfig)
        if let data = try? Data(contentsOf: directory.appendingPathComponent("tasks.json")),
           let stored = try? JSONDecoder().decode([UUID: Record].self, from: data) {
            self.records = stored
        }
    }

    func activate(mid: Int?, generation: Int) async {
        guard generation >= activeGeneration else { return }
        activeMID = mid
        activeGeneration = generation
        let stale = observers.filter { $0.value.generation < generation }
        for (token, observer) in stale {
            observer.stream.yield([])
            observer.stream.finish()
            observers.removeValue(forKey: token)
        }
        publish()
        await prepare()
    }

    func prepare() async {
        guard !listening else { return }
        listening = true
        let recovering = records
        let tasks = await session.allTasks
        let running = Set(tasks.compactMap(\.taskDescription))
        for (id, original) in recovering {
            guard let record = records[id], record.transfer == original.transfer, record.item.phase == original.item.phase,
                  record.item.phase == .downloading || record.item.phase == .queued else { continue }
            if let transfer = record.transfer {
                if running.contains(transfer.uuidString) { continue }
                if record.item.phase == .downloading {
                    let staged = directory.appendingPathComponent("staging")
                        .appendingPathComponent(transfer.uuidString).appendingPathExtension("mp4")
                    if FileManager.default.fileExists(atPath: staged.path) {
                        await receive(.finished(transfer.uuidString, staged))
                        continue
                    }
                    if FileManager.default.fileExists(atPath: fileURL(id).path) {
                        var completed = record
                        completed.transfer = nil
                        completed.item.phase = .completed
                        completed.item.progress = 1
                        try? save(completed)
                        continue
                    }
                    // Give the background session time to deliver pending delegate events.
                    Task { [weak self] in
                        try? await Task.sleep(for: .seconds(5))
                        await self?.reconcile(id, transfer: transfer)
                    }
                    continue
                }
            }
            records[id]?.transfer = nil
            records[id]?.item.phase = .paused
        }
        Task { [weak self, events] in
            for await event in events { await self?.receive(event) }
        }
        if !records.isEmpty { try? persist() }
    }

    func updates() async -> AsyncStream<[DownloadItem]> {
        let token = UUID()
        let channel = AsyncStream.makeStream(of: [DownloadItem].self, bufferingPolicy: .bufferingNewest(1))
        let context = await api.account.downloadContext()
        let mid = context.mid
        if context.generation < activeGeneration {
            channel.continuation.yield([])
            channel.continuation.finish()
            return channel.stream
        }
        observers[token] = (mid, context.generation, channel.continuation)
        channel.continuation.yield(items(for: mid))
        channel.continuation.onTermination = { [weak self] _ in Task { await self?.removeObserver(token) } }
        return channel.stream
    }

    private func removeObserver(_ token: UUID) { observers.removeValue(forKey: token) }

    func options(for key: PlaybackKey) async throws -> [DownloadOption] {
        guard key.cid > 0, key.video.aid > 0 else { throw ServiceError.invalidInput }
        let account = try await api.account.snapshot()

        // 参考 PiliPlus `lib/http/download.dart`：请求 fnval=4048 获取完整 1080P+ / 1080P60 / 4K / HDR 等 DASH 清晰度列表
        if let data = try? await api.request("/x/player/wbi/playurl", query: [
            "bvid": key.video.bvid,
            "cid": String(key.cid),
            "qn": "127",
            "fnval": BilibiliDashParser.dashFnval,
            "fnver": "0",
            "fourk": "1",
            "try_look": "1",
        ], signed: true, expectedGeneration: account.generation) {
            let dash = data["dash"]
            let allVideos = BilibiliDashParser.parseVideos(from: dash)
            let compatibleVideos = allVideos.filter(BilibiliDashParser.isAVPlayerCompatibleVideo)
            let videoPool = compatibleVideos.isEmpty ? allVideos : compatibleVideos
            if !videoPool.isEmpty {
                let audios = BilibiliDashParser.parseAudios(from: dash)
                let bestAudioBandwidth = audios.max(by: { $0.bandwidth < $1.bandwidth })?.bandwidth ?? 0
                let duration = dash["duration"].double ?? Double(dash["duration"].int ?? 0)
                let supportFormats = data["support_formats"].items ?? []
                let acceptQuality = (data["accept_quality"].items ?? []).compactMap(\.int)
                let acceptDesc = (data["accept_description"].items ?? []).map { $0.text ?? "" }

                let uniqueQNs = Array(Set(videoPool.map(\.id))).sorted(by: >)
                var options: [DownloadOption] = []
                for qn in uniqueQNs {
                    guard let sample = videoPool.first(where: { $0.id == qn }) else { continue }
                    let formatTitle = supportFormats.first(where: { $0["quality"].int == qn })?["new_description"].text
                        ?? supportFormats.first(where: { $0["quality"].int == qn })?["display_desc"].text
                        ?? (acceptQuality.firstIndex(of: qn).flatMap { acceptDesc.indices.contains($0) ? acceptDesc[$0] : nil })
                        ?? Self.fallbackQualityTitle(for: qn)
                    let estBytes: Int64? = duration > 0 && sample.bandwidth > 0
                        ? Int64(Double(sample.bandwidth + bestAudioBandwidth) * duration / 8.0)
                        : nil
                    options.append(DownloadOption(quality: qn, title: formatTitle, estimatedBytes: estBytes))
                }
                if !options.isEmpty {
                    return options
                }
            }
        }

        // 回退：传统单文件 MP4 探测
        var options: [DownloadOption] = []
        for quality in [80, 64, 32, 16] {
            do {
                let candidate = try await source(key, quality: quality, generation: account.generation)
                if !options.contains(where: { $0.quality == candidate.option.quality }) { options.append(candidate.option) }
            } catch ServiceError.unavailable { continue }
        }
        return options
    }

    private static func fallbackQualityTitle(for qn: Int) -> String {
        switch qn {
        case 127: return "8K 超高清"
        case 126: return "杜比视界"
        case 125: return "HDR 真彩色"
        case 120: return "4K 超清"
        case 116: return "1080P60 高帧率"
        case 112: return "1080P+ 高码率"
        case 80: return "1080P 高清"
        case 64: return "720P 高清"
        case 32: return "480P 清晰"
        case 16: return "360P 流畅"
        default: return "\(qn)P"
        }
    }

    func enqueue(_ key: PlaybackKey, option: DownloadOption, title: String? = nil, coverURL: URL? = nil) async throws -> UUID {
        let account = try await api.account.snapshot()
        await activate(mid: account.mid, generation: account.generation)
        try await api.account.check(account.generation)
        if let existing = records.values.first(where: {
            $0.owner == account.mid && $0.item.key == key && $0.item.quality == option.quality
        }) { return existing.item.id }
        let id = UUID()
        let displayTitle = (title?.isEmpty == false ? title! : key.video.bvid)
        let item = DownloadItem(id: id, key: key, title: displayTitle, option: option, phase: .queued, progress: nil, coverURL: coverURL)
        records[id] = Record(owner: account.mid, item: item)
        do { try persist() }
        catch { records.removeValue(forKey: id); throw error }
        publish()
        try await start(id, generation: account.generation)
        return id
    }

    func pause(_ id: UUID) async throws {
        var record = try await owned(id)
        guard record.item.phase == .queued || record.item.phase == .downloading else { return }
        let transfer = record.transfer
        record.transfer = nil
        record.item.phase = .paused
        record.item.progress = nil
        try save(record)
        dashTasks.removeValue(forKey: id)?.cancel()
        await cancel(transfer)
    }

    func resume(_ id: UUID) async throws {
        let generation = try await api.account.snapshot().generation
        var record = try await owned(id)
        try await api.account.check(generation)
        guard record.item.phase == .paused || record.item.phase == .failed else { return }
        record.item.phase = .queued
        try save(record)
        try await start(id, generation: generation)
    }

    func remove(_ id: UUID) async throws {
        let record = try await owned(id)
        records.removeValue(forKey: id)
        do { try persist() }
        catch { records[id] = record; throw error }
        publish()
        dashTasks.removeValue(forKey: id)?.cancel()
        await cancel(record.transfer)
        do { try FileManager.default.removeItem(at: fileURL(id)) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileNoSuchFileError {}
    }

    func localPlaybackURL(_ id: UUID) async throws -> URL {
        let record = try await owned(id)
        let url = fileURL(id)
        guard record.item.phase == .completed, FileManager.default.fileExists(atPath: url.path) else {
            throw ServiceError.unavailable
        }
        return url
    }

    private func owned(_ id: UUID) async throws -> Record {
        let account = try await api.account.snapshot()
        guard let record = records[id], record.owner == account.mid else { throw ServiceError.unavailable }
        return record
    }

    private func source(_ key: PlaybackKey, quality: Int, generation: Int) async throws -> Source {
        guard key.cid > 0, key.video.aid > 0 else { throw ServiceError.invalidInput }

        // 1. 优先请求 DASH（fnval=4048）支持 1080P / 1080P+ / 1080P60 / 4K / HDR 下载；
        //    离线下载优先选择 H.264 (avc) 以确保 AVAssetExportSession .mp4 无损混流 100% 兼容（若无 AVC 则自动回退 HEVC）。
        if let dashData = try? await api.request("/x/player/wbi/playurl", query: [
            "bvid": key.video.bvid,
            "cid": String(key.cid),
            "qn": String(quality),
            "fnval": BilibiliDashParser.dashFnval,
            "fnver": "0",
            "fourk": "1",
            "try_look": "1",
        ], signed: true, expectedGeneration: generation),
           let picked = BilibiliDashParser.selectSource(from: dashData, preferredQuality: quality, preferredCodec: "avc") {
            let title = dashData["support_formats"].items?.first(where: { $0["quality"].int == picked.actualQuality })?["new_description"].text
                ?? Self.fallbackQualityTitle(for: picked.actualQuality)
            let estBytes: Int64? = picked.source.durationSeconds > 0 && picked.source.video.bandwidth > 0
                ? Int64(Double(picked.source.video.bandwidth + (picked.source.audio?.bandwidth ?? 0)) * picked.source.durationSeconds / 8.0)
                : nil
            return Source(
                media: .dash(video: picked.source.video, audio: picked.source.audio),
                option: DownloadOption(quality: picked.actualQuality, title: title, estimatedBytes: estBytes)
            )
        }

        // 2. 回退至传统单文件 MP4
        let data = try await api.request("/x/player/wbi/playurl", query: [
            "bvid": key.video.bvid, "cid": String(key.cid), "qn": String(quality), "fnval": "1",
            "platform": "html5", "high_quality": "1", "fourk": "1"
        ], signed: true, expectedGeneration: generation)
        guard let segments = data["durl"].items, segments.count == 1,
              let first = segments.first, let url = first["url"].mediaURL, url.scheme == "https",
              let actualQuality = data["quality"].int else { throw ServiceError.unavailable }
        let title = data["support_formats"].items?.first(where: { $0["quality"].int == actualQuality })?["new_description"].text
        return Source(media: .single(url), option: DownloadOption(quality: actualQuality, title: title ?? String(actualQuality),
                                                                  estimatedBytes: first["size"].integer))
    }

    private func start(_ id: UUID, generation: Int) async throws {
        guard let record = records[id], record.item.phase == .queued else { return }
        let transfer = UUID()
        var queued = record
        queued.transfer = transfer
        try save(queued)
        do {
            let source = try await source(record.item.key, quality: record.item.quality, generation: generation)
            guard var current = records[id], current.transfer == transfer else { return }
            if let required = source.option.estimatedBytes,
               let available = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                    .volumeAvailableCapacityForImportantUsage, required > available {
                throw ServiceError.insufficientStorage
            }
            switch source.media {
            case .single(let url):
                var request = URLRequest(url: url)
                request.httpShouldHandleCookies = false
                for (name, value) in BilibiliConstants.mediaHeaders { request.setValue(value, forHTTPHeaderField: name) }
                let task = session.downloadTask(with: request)
                task.taskDescription = transfer.uuidString
                current.item.phase = .downloading
                do { try save(current) }
                catch { task.cancel(); throw error }
                task.resume()

            case .dash(let videoStream, let audioStream):
                current.item.phase = .downloading
                current.item.progress = 0
                try save(current)
                dashTasks[id]?.cancel()
                dashTasks[id] = Task { [weak self] in
                    await self?.runDashDownload(id: id, transfer: transfer, video: videoStream, audio: audioStream)
                }
            }
        } catch {
            fail(id, transfer: transfer)
            throw error
        }
    }

    /// 下载 DASH 视频轨 + 音频轨，并通过 AVMutableComposition + AVAssetExportPresetPassthrough 无损封装为本地 MP4。
    private func runDashDownload(id: UUID, transfer: UUID, video: DashMediaStream, audio: DashMediaStream?) async {
        let stagingDir = directory.appendingPathComponent("staging", isDirectory: true)
        // 注意：AVURLAsset 依赖扩展名识别容器类型，不识别 `.m4s`（会抛出 AVError -11828 Cannot Open）；
        // 使用标准 `.mp4` / `.m4a` 扩展名确保 AVFoundation 正常解析 fMP4 轨道。
        let videoTemp = stagingDir.appendingPathComponent("\(transfer.uuidString)_v.mp4")
        let audioTemp = stagingDir.appendingPathComponent("\(transfer.uuidString)_a.m4a")
        let muxedTemp = stagingDir.appendingPathComponent("\(transfer.uuidString)_muxed.mp4")

        defer {
            dashTasks.removeValue(forKey: id)
            try? FileManager.default.removeItem(at: videoTemp)
            try? FileManager.default.removeItem(at: audioTemp)
            try? FileManager.default.removeItem(at: muxedTemp)
        }

        do {
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let videoWeight = audio != nil ? 0.78 : 0.95

            try await downloadDashTrack(stream: video, destination: videoTemp) { [weak self] frac in
                await self?.updateProgress(id: id, transfer: transfer, progress: frac * videoWeight)
            }
            try Task.checkCancellation()

            if let audio {
                try await downloadDashTrack(stream: audio, destination: audioTemp) { [weak self] frac in
                    await self?.updateProgress(id: id, transfer: transfer, progress: videoWeight + frac * 0.17)
                }
                try Task.checkCancellation()
                updateProgress(id: id, transfer: transfer, progress: 0.96)
                try await muxTracks(videoURL: videoTemp, audioURL: audioTemp, outputURL: muxedTemp)
                updateProgress(id: id, transfer: transfer, progress: 0.99)
            } else {
                try FileManager.default.moveItem(at: videoTemp, to: muxedTemp)
            }

            try Task.checkCancellation()
            guard var current = records[id], current.transfer == transfer else { return }
            let target = fileURL(id)
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.moveItem(at: muxedTemp, to: target)
            current.transfer = nil
            current.item.phase = .completed
            current.item.progress = 1
            try save(current)
        } catch is CancellationError {
            return
        } catch {
            downloadLogger.error("DASH download/mux failed for \(id.uuidString, privacy: .public): \(error.localizedDescription, privacy: .public)")
            fail(id, transfer: transfer)
        }
    }

    private func updateProgress(id: UUID, transfer: UUID, progress: Double) {
        guard var current = records[id], current.transfer == transfer else { return }
        current.item.progress = min(max(progress, 0), 0.99)
        records[id] = current
        publish()
    }

    private func downloadDashTrack(
        stream: DashMediaStream,
        destination: URL,
        onProgress: @escaping @Sendable (Double) async -> Void
    ) async throws {
        var lastError: Error = ServiceError.unavailable
        let candidates = BilibiliCDNOptimizer.prioritizedURLs(from: stream.allURLs)
        for candidateURL in candidates {
            try Task.checkCancellation()
            do {
                try await DashTrackDownloader.download(
                    url: candidateURL,
                    to: destination,
                    onProgress: onProgress
                )
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                downloadLogger.warning("DASH track candidate failed (\(candidateURL.host ?? "", privacy: .public)): \(error.localizedDescription, privacy: .public)")
                lastError = error
                continue
            }
        }
        throw lastError
    }

    private func muxTracks(videoURL: URL, audioURL: URL, outputURL: URL) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        guard let srcVideo = videoTracks.first else { throw ServiceError.unavailable }
        let videoDur = try await videoAsset.load(.duration)

        if let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compVideo.insertTimeRange(CMTimeRange(start: .zero, duration: videoDur), of: srcVideo, at: .zero)
        }

        if let srcAudio = try await audioAsset.loadTracks(withMediaType: .audio).first,
           let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            let audioDur = try await audioAsset.load(.duration)
            let insertDur = CMTimeMinimum(videoDur, audioDur)
            try compAudio.insertTimeRange(CMTimeRange(start: .zero, duration: insertDur), of: srcAudio, at: .zero)
        }

        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        // 优先无损 Passthrough 封装为 `.mp4`；若遇到少数 `hev1` 轨道被 `.mp4` 拒收，则回退 `.mov` 无损或高质量重封装。
        if let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) {
            exporter.shouldOptimizeForNetworkUse = true
            do {
                try await exporter.export(to: outputURL, as: .mp4)
                return
            } catch {
                downloadLogger.warning("Passthrough .mp4 export failed, retrying fallback: \(error.localizedDescription, privacy: .public)")
                try? FileManager.default.removeItem(at: outputURL)
            }
        }

        if let movExporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough),
           movExporter.supportedFileTypes.contains(.mov) {
            movExporter.shouldOptimizeForNetworkUse = true
            do {
                try await movExporter.export(to: outputURL, as: .mov)
                return
            } catch {
                try? FileManager.default.removeItem(at: outputURL)
            }
        }

        guard let fallbackExporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ServiceError.unavailable
        }
        fallbackExporter.shouldOptimizeForNetworkUse = true
        try await fallbackExporter.export(to: outputURL, as: .mp4)
    }

    private func receive(_ event: MediaDownloadDelegate.Event) async {
        let transfer: String
        switch event {
        case .progress(let id, _), .finished(let id, _), .failed(let id): transfer = id
        case .drained(let identifier):
            await DownloadBackgroundEvents.finish(identifier)
            return
        }
        guard let uuid = UUID(uuidString: transfer),
              let (id, record) = records.first(where: { $0.value.transfer == uuid }) else {
            if case .finished(_, let file?) = event { try? FileManager.default.removeItem(at: file) }
            return
        }
        switch event {
        case .progress(_, let fraction):
            var updated = record
            updated.item.progress = fraction
            records[id] = updated
            publish()
        case .failed, .finished(_, nil): fail(id, transfer: uuid)
        case .drained: return
        case .finished(_, let file?):
            guard verifying.insert(uuid).inserted else { return }
            defer {
                verifying.remove(uuid)
                try? FileManager.default.removeItem(at: file)
            }
            let asset = AVURLAsset(url: file)
            let tracks = try? await asset.loadTracks(withMediaType: .video)
            guard (try? await asset.load(.isPlayable)) == true, tracks?.isEmpty == false else {
                fail(id, transfer: uuid)
                return
            }
            guard var current = records[id], current.transfer == uuid else { return }
            do {
                let target = fileURL(id)
                if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
                try FileManager.default.moveItem(at: file, to: target)
                current.transfer = nil
                current.item.phase = .completed
                current.item.progress = 1
                try save(current)
            } catch { fail(id, transfer: uuid) }
        }
    }

    private func reconcile(_ id: UUID, transfer: UUID) async {
        let active = await session.allTasks.contains { $0.taskDescription == transfer.uuidString }
        if !active, !verifying.contains(transfer) { fail(id, transfer: transfer) }
    }

    private func fail(_ id: UUID, transfer: UUID) {
        guard var record = records[id], record.transfer == transfer else { return }
        record.transfer = nil
        record.item.phase = .failed
        record.item.progress = nil
        try? save(record)
    }

    private func cancel(_ transfer: UUID?) async {
        guard let transfer else { return }
        let tasks = await session.allTasks
        tasks.first(where: { $0.taskDescription == transfer.uuidString })?.cancel()
    }

    private func fileURL(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString).appendingPathExtension("mp4")
    }

    private func persist() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var location = directory
        try? location.setResourceValues(values)
        try JSONEncoder().encode(records).write(to: directory.appendingPathComponent("tasks.json"), options: .atomic)
    }

    private func save(_ record: Record) throws {
        let id = record.item.id
        let previous = records.updateValue(record, forKey: id)
        do { try persist() }
        catch { records[id] = previous; throw error }
        publish()
    }

    private func items(for mid: Int?) -> [DownloadItem] {
        guard let mid else { return [] }
        return records.values.filter { $0.owner == mid }.map(\.item)
            .sorted { $0.id.uuidString < $1.id.uuidString }
    }

    private func publish() {
        for observer in observers.values {
            if observer.generation == activeGeneration {
                observer.stream.yield(observer.mid == activeMID ? items(for: activeMID) : [])
            }
        }
    }
}

/// 基于 `URLSessionDownloadTask` 的高吞吐 DASH 单轨下载器（替代逐字节 AsyncBytes 循环，避免高 CPU 占用并支持即时取消）。
private nonisolated final class DashTrackDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let onProgress: @Sendable (Double) async -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var lastReported: Double = -0.02
    private var finished = false

    private init(destination: URL, onProgress: @escaping @Sendable (Double) async -> Void) {
        self.destination = destination
        self.onProgress = onProgress
        super.init()
    }

    static func download(
        url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double) async -> Void
    ) async throws {
        let delegate = DashTrackDownloader(destination: destination, onProgress: onProgress)
        let config = URLSessionConfiguration.default
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)

        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        for (name, value) in BilibiliConstants.mediaHeaders {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let task = session.downloadTask(with: request)

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                delegate.setContinuation(cont)
                task.resume()
            }
            session.finishTasksAndInvalidate()
        } onCancel: {
            task.cancel()
            session.invalidateAndCancel()
        }
    }

    private func setContinuation(_ cont: CheckedContinuation<Void, Error>) {
        lock.lock()
        continuation = cont
        lock.unlock()
    }

    private func complete(_ result: Result<Void, Error>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let frac = min(1.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        lock.lock()
        let shouldReport = (frac - lastReported >= 0.015) || frac >= 1.0
        if shouldReport { lastReported = frac }
        lock.unlock()
        if shouldReport {
            let cb = onProgress
            Task { await cb(frac) }
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let http = downloadTask.response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            complete(.failure(ServiceError.unavailable))
            return
        }
        do {
            let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0 else {
                complete(.failure(ServiceError.unavailable))
                return
            }
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            let cb = onProgress
            Task { await cb(1.0) }
            complete(.success(()))
        } catch {
            complete(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                complete(.failure(CancellationError()))
            } else {
                complete(.failure(error))
            }
        }
    }
}
