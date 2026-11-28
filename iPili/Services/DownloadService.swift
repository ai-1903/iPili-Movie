import AVFoundation
import Foundation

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

    private struct Source: Sendable {
        let url: URL
        let option: DownloadOption
    }

    private let api: SignedInAPI
    private let directory: URL
    private let session: URLSession
    private let events: AsyncStream<MediaDownloadDelegate.Event>
    private var records: [UUID: Record] = [:]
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
        let account = try await api.account.snapshot()
        var options: [DownloadOption] = []
        // A server may downgrade a request. Only advertise the actual, complete MP4 variants.
        for quality in [80, 64, 32, 16] {
            do {
                let candidate = try await source(key, quality: quality, generation: account.generation)
                if !options.contains(where: { $0.quality == candidate.option.quality }) { options.append(candidate.option) }
            } catch ServiceError.unavailable { continue }
        }
        return options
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
        let data = try await api.request("/x/player/wbi/playurl", query: [
            "bvid": key.video.bvid, "cid": String(key.cid), "qn": String(quality), "fnval": "1",
            "platform": "html5", "high_quality": "1", "fourk": "1"
        ], signed: true, expectedGeneration: generation)
        guard let segments = data["durl"].items, segments.count == 1,
              let first = segments.first, let url = first["url"].mediaURL, url.scheme == "https",
              let quality = data["quality"].int else { throw ServiceError.unavailable }
        let title = data["support_formats"].items?.first(where: { $0["quality"].int == quality })?["new_description"].text
        return Source(url: url, option: DownloadOption(quality: quality, title: title ?? String(quality),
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
            guard source.option.quality == record.item.quality else { throw ServiceError.unavailable }
            if let required = source.option.estimatedBytes,
               let available = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                    .volumeAvailableCapacityForImportantUsage, required > available {
                throw ServiceError.insufficientStorage
            }
            var request = URLRequest(url: source.url)
            request.httpShouldHandleCookies = false
            for (name, value) in BilibiliConstants.mediaHeaders { request.setValue(value, forHTTPHeaderField: name) }
            let task = session.downloadTask(with: request)
            task.taskDescription = transfer.uuidString
            current.item.phase = .downloading
            do { try save(current) }
            catch { task.cancel(); throw error }
            task.resume()
        } catch {
            fail(id, transfer: transfer)
            throw error
        }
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
