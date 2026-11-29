//
//  DashToHLSResourceLoader.swift
//  iPili
//
//  将 B 站 DASH（音视频分离 fMP4 `.m4s`）轻量桥接为虚拟 HLS（fMP4 `#EXT-X-MAP` + `#EXT-X-BYTERANGE`），
//  由原生 AVPlayer 直连 CDN 播放 1080P / 1080P+ / 1080P60 / 4K / HDR，完整保留 VideoToolbox 硬解与原生画中画。
//

import AVFoundation
import Foundation

// MARK: - B 站 CDN 节点优选与 PCDN/MCDN 规避（参考 PiliPlus `lib/utils/video_utils.dart`）

nonisolated enum BilibiliCDNOptimizer {
    private static let preferredMirrorHosts = [
        "upos-sz-mirrorcos.bilivideo.com",
        "upos-sz-mirrorali.bilivideo.com",
        "upos-sz-mirrorhw.bilivideo.com",
    ]

    /// 判断 URL 是否属于容易挂起/限速的 PCDN / MCDN 节点。
    static func isLowQualityCDN(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host.contains(".mcdn.bilivideo.") || host.hasSuffix(".szbdyd.com") || host == "szbdyd.com" {
            return true
        }
        if isIPv4Host(host) {
            return true
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           components.queryItems?.contains(where: { $0.name == "os" && $0.value?.lowercased() == "mcdn" }) == true {
            return true
        }
        return false
    }

    /// 判断 URL 是否为稳定的 B 站官方镜像 CDN（如 `upos-sz-mirror*`、`upos-tf-*`、`akamaized`）。
    static func isPreferredMirrorCDN(_ url: URL) -> Bool {
        guard !isLowQualityCDN(url), let host = url.host?.lowercased() else { return false }
        if host.contains("upos-") && !host.contains("-302") && (host.hasSuffix(".bilivideo.com") || host.hasSuffix(".bilivideo.cn")) {
            return true
        }
        if host.hasSuffix(".akamaized.net") {
            return true
        }
        return false
    }

    /// 对候选流地址按稳定性重排：优先官方镜像 CDN，其次普通非 PCDN 节点，必要时为 `/upgcxcode/` 补充镜像重写，最后保留原始 PCDN 兜底。
    static func prioritizedURLs(from urls: [URL]) -> [URL] {
        guard !urls.isEmpty else { return [] }
        var tier1Mirror: [URL] = []
        var tier2Standard: [URL] = []
        var tier3Rewritten: [URL] = []
        var tier4Fallback: [URL] = []
        var seen = Set<String>()

        func appendUnique(_ url: URL, to list: inout [URL]) {
            if seen.insert(url.absoluteString).inserted {
                list.append(url)
            }
        }

        for url in urls {
            if isPreferredMirrorCDN(url) {
                appendUnique(url, to: &tier1Mirror)
            } else if !isLowQualityCDN(url) {
                appendUnique(url, to: &tier2Standard)
            } else {
                appendUnique(url, to: &tier4Fallback)
            }
        }

        // 若接口返回的地址中缺少官方镜像 CDN，但路径为标准 `/upgcxcode/`，参考 PiliPlus 重写 host 到稳定镜像节点
        if tier1Mirror.isEmpty {
            if let source = (tier2Standard + tier4Fallback).first(where: { $0.path.contains("/upgcxcode/") }) {
                for mirrorHost in preferredMirrorHosts {
                    if var comps = URLComponents(url: source, resolvingAgainstBaseURL: false) {
                        comps.scheme = "https"
                        comps.host = mirrorHost
                        comps.port = nil
                        if let rewritten = comps.url {
                            appendUnique(rewritten, to: &tier3Rewritten)
                        }
                    }
                }
            }
        }

        return tier1Mirror + tier2Standard + tier3Rewritten + tier4Fallback
    }

    private static func isIPv4Host(_ host: String) -> Bool {
        let parts = host.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let num = Int(part), (0...255).contains(num) else { return false }
            return true
        }
    }
}

// MARK: - DASH 解析与轨道选择（参考 PiliPlus `lib/http/video.dart` & `lib/http/download.dart`）

nonisolated enum BilibiliDashParser {
    /// 与 PiliPlus 一致的 fnval：16(DASH) | 64(HDR) | 128(4K) | 256(杜比音频) | 512(杜比视界) | 1024(8K) | 2048(AV1)
    static let dashFnval = "4048"

    static func parseVideos(from dash: BiliJSON) -> [DashMediaStream] {
        (dash["video"].items ?? []).compactMap(parseStream)
    }

    static func parseAudios(from dash: BiliJSON) -> [DashMediaStream] {
        var list = (dash["audio"].items ?? []).compactMap(parseStream)
        if let dolby = dash["dolby"]["audio"].items {
            list.append(contentsOf: dolby.compactMap(parseStream))
        }
        if let flac = dash["flac"]["audio"].object != nil ? parseStream(dash["flac"]["audio"]) : nil {
            list.append(flac)
        }
        return list
    }

    static func parseStream(_ item: BiliJSON) -> DashMediaStream? {
        guard let id = item["id"].int,
              let url = item["baseUrl"].mediaURL ?? item["base_url"].mediaURL else {
            return nil
        }
        let backups = (item["backupUrl"].items ?? item["backup_url"].items ?? []).compactMap(\.mediaURL)
        let segmentBase = item["SegmentBase"].object != nil ? item["SegmentBase"] : item["segment_base"]
        let initRange = segmentBase["Initialization"].text ?? segmentBase["initialization"].text ?? ""
        let indexRange = segmentBase["indexRange"].text ?? segmentBase["index_range"].text ?? ""
        return DashMediaStream(
            id: id,
            url: url,
            backupURLs: backups,
            bandwidth: item["bandwidth"].int ?? 0,
            codecs: item["codecs"].text ?? "",
            width: item["width"].int ?? 0,
            height: item["height"].int ?? 0,
            frameRate: item["frameRate"].text ?? item["frame_rate"].text ?? "",
            initRange: initRange,
            indexRange: indexRange,
            mimeType: item["mimeType"].text ?? item["mime_type"].text ?? ""
        )
    }

    /// 判断编码是否被原生 AVPlayer 广泛硬件支持（优先 AVC / HEVC，避免在不支持 AV1 的设备上黑屏）。
    static func isAVPlayerCompatibleVideo(_ stream: DashMediaStream) -> Bool {
        let c = stream.codecs.lowercased()
        if c.hasPrefix("avc") || c.hasPrefix("hvc") || c.hasPrefix("hev") {
            return true
        }
        if c.isEmpty { return true }
        return false
    }

    /// 按目标清晰度与编码偏好挑选最佳 DASH 视频轨与音频轨。
    static func selectSource(
        from data: BiliJSON,
        preferredQuality: Int?,
        preferredCodec: String? = nil,
        preferredAudioQuality: Int? = nil
    ) -> (source: DashPlaybackSource, actualQuality: Int)? {
        let dash = data["dash"]
        let allVideos = parseVideos(from: dash)
        guard !allVideos.isEmpty else { return nil }

        let compatibleVideos = allVideos.filter(isAVPlayerCompatibleVideo)
        let pool = compatibleVideos.isEmpty ? allVideos : compatibleVideos

        let targetQN = preferredQuality ?? data["quality"].int ?? 80
        // 优先精确匹配目标清晰度；否则选不高于目标清晰度的最高档；再否则选可用最高档
        let uniqueQNs = Array(Set(pool.map(\.id))).sorted(by: >)
        let chosenQN: Int = {
            if uniqueQNs.contains(targetQN) { return targetQN }
            if let lowerOrEqual = uniqueQNs.first(where: { $0 <= targetQN }) { return lowerOrEqual }
            return uniqueQNs.first ?? targetQN
        }()

        let candidates = pool.filter { $0.id == chosenQN }
        let selectedVideo = pickVideoByCodec(candidates, preferredCodec: preferredCodec) ?? candidates[0]

        let audios = parseAudios(from: dash)
        let selectedAudio = pickAudio(audios, preferredAudioQuality: preferredAudioQuality)
        let duration = dash["duration"].double ?? Double(dash["duration"].int ?? 0)

        return (
            DashPlaybackSource(
                durationSeconds: max(duration, 1),
                video: selectedVideo,
                audio: selectedAudio
            ),
            chosenQN
        )
    }

    private static func pickVideoByCodec(_ streams: [DashMediaStream], preferredCodec: String?) -> DashMediaStream? {
        guard !streams.isEmpty else { return nil }
        let pref = (preferredCodec ?? "").lowercased()
        if pref.contains("hev") || pref.contains("h265") || pref.contains("hvc") {
            if let hevc = streams.first(where: { $0.codecs.lowercased().hasPrefix("hev") || $0.codecs.lowercased().hasPrefix("hvc") }) {
                return hevc
            }
        } else if pref.contains("avc") || pref.contains("h264") {
            if let avc = streams.first(where: { $0.codecs.lowercased().hasPrefix("avc") }) {
                return avc
            }
        }
        // 默认优先 HEVC（高画质省流量、全系 Apple Silicon / A10+ 硬解），其次 AVC
        return streams.first(where: { $0.codecs.lowercased().hasPrefix("hev") || $0.codecs.lowercased().hasPrefix("hvc") })
            ?? streams.first(where: { $0.codecs.lowercased().hasPrefix("avc") })
            ?? streams.max(by: { $0.bandwidth < $1.bandwidth })
    }

    private static func pickAudio(_ audios: [DashMediaStream], preferredAudioQuality: Int?) -> DashMediaStream? {
        guard !audios.isEmpty else { return nil }
        // AVPlayer 对标准 AAC（mp4a / 30216 / 30232 / 30280）兼容性最好
        let aacAudios = audios.filter { $0.codecs.lowercased().hasPrefix("mp4a") || [30216, 30232, 30280].contains($0.id) }
        let pool = aacAudios.isEmpty ? audios : aacAudios
        if let preferredAudioQuality, let exact = pool.first(where: { $0.id == preferredAudioQuality }) {
            return exact
        }
        return pool.max(by: { $0.bandwidth < $1.bandwidth })
    }
}

// MARK: - 虚拟 HLS (fMP4) 资源加载器

final class DashToHLSResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let scheme = "ipili-dash"
    private static let videoPlaylistPath = "video.m3u8"
    private static let audioPlaylistPath = "audio.m3u8"

    let source: DashPlaybackSource
    let masterURL: URL
    private let sessionID: String
    private let preferredCDNIndex: Int
    private let queue = DispatchQueue(label: "com.icerya.iPili.dash-hls-loader")
    private let session: URLSession
    private let lock = NSLock()
    private var inFlightTasks: [UUID: Task<Void, Never>] = [:]
    private var isInvalidated = false

    init(source: DashPlaybackSource, preferredCDNIndex: Int = 0) {
        self.source = source
        self.preferredCDNIndex = max(0, preferredCDNIndex)
        let sid = UUID().uuidString.lowercased()
        self.sessionID = sid
        self.masterURL = URL(string: "\(Self.scheme)://\(sid)/master.m3u8")!
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = BilibiliConstants.mediaHeaders
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        self.session = URLSession(configuration: config)
        super.init()
    }

    deinit {
        invalidate()
    }

    /// 取消所有进行中的 `sidx` 探测任务并释放底层 `URLSession`。
    func invalidate() {
        lock.lock()
        guard !isInvalidated else {
            lock.unlock()
            return
        }
        isInvalidated = true
        let tasks = Array(inFlightTasks.values)
        inFlightTasks.removeAll()
        lock.unlock()

        for task in tasks {
            task.cancel()
        }
        session.invalidateAndCancel()
    }

    func makeAsset() -> AVURLAsset {
        let asset = AVURLAsset(
            url: masterURL,
            options: ["AVURLAssetHTTPHeaderFieldsKey": BilibiliConstants.mediaHeaders]
        )
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url, url.scheme == Self.scheme else {
            return false
        }

        let name = url.lastPathComponent.isEmpty ? (url.host ?? "") : url.lastPathComponent
        if name == "master.m3u8" {
            let playlist = buildMasterPlaylist()
            respond(loadingRequest, m3u8: playlist)
            return true
        }

        if name == Self.videoPlaylistPath {
            serveMediaPlaylist(for: source.video, loadingRequest: loadingRequest)
            return true
        }

        if name == Self.audioPlaylistPath, let audio = source.audio {
            serveMediaPlaylist(for: audio, loadingRequest: loadingRequest)
            return true
        }

        loadingRequest.finishLoading(with: NSError(domain: "DashToHLS", code: 404))
        return true
    }

    private func buildMasterPlaylist() -> String {
        var lines: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-INDEPENDENT-SEGMENTS"
        ]

        var streamInf = "#EXT-X-STREAM-INF:BANDWIDTH=\(max(source.video.bandwidth, 1_000_000))"
        if source.video.width > 0 && source.video.height > 0 {
            streamInf += ",RESOLUTION=\(source.video.width)x\(source.video.height)"
        }
        var codecs: [String] = []
        if !source.video.codecs.isEmpty { codecs.append(source.video.codecs) }
        if let audio = source.audio {
            if !audio.codecs.isEmpty { codecs.append(audio.codecs) }
            lines.append("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio\",NAME=\"Audio\",DEFAULT=YES,AUTOSELECT=YES,URI=\"\(Self.scheme)://\(sessionID)/\(Self.audioPlaylistPath)\"")
            streamInf += ",AUDIO=\"audio\""
        }
        if !codecs.isEmpty {
            streamInf += ",CODECS=\"\(codecs.joined(separator: ","))\""
        }
        lines.append(streamInf)
        lines.append("\(Self.scheme)://\(sessionID)/\(Self.videoPlaylistPath)")
        return lines.joined(separator: "\n") + "\n"
    }

    private func serveMediaPlaylist(for stream: DashMediaStream, loadingRequest: AVAssetResourceLoadingRequest) {
        let taskID = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            defer { self.removeTask(taskID) }
            let playlist = await self.buildMediaPlaylist(for: stream)
            guard !Task.isCancelled else { return }
            self.queue.async {
                guard !loadingRequest.isCancelled else { return }
                if let playlist {
                    self.respond(loadingRequest, m3u8: playlist)
                } else {
                    loadingRequest.finishLoading(with: NSError(domain: "DashToHLS", code: 502))
                }
            }
        }
        registerTask(task, id: taskID)
    }

    private func registerTask(_ task: Task<Void, Never>, id: UUID) {
        lock.lock()
        if isInvalidated {
            lock.unlock()
            task.cancel()
            return
        }
        inFlightTasks[id] = task
        lock.unlock()
    }

    private func removeTask(_ id: UUID) {
        lock.lock()
        inFlightTasks.removeValue(forKey: id)
        lock.unlock()
    }

    private func respond(_ loadingRequest: AVAssetResourceLoadingRequest, m3u8: String) {
        guard let data = m3u8.data(using: .utf8) else {
            loadingRequest.finishLoading(with: NSError(domain: "DashToHLS", code: 500))
            return
        }
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = "application/vnd.apple.mpegurl"
            info.contentLength = Int64(data.count)
            info.isByteRangeAccessSupported = false
        }
        loadingRequest.dataRequest?.respond(with: data)
        loadingRequest.finishLoading()
    }

    private func buildMediaPlaylist(for stream: DashMediaStream) async -> String? {
        let initSpan = Self.parseByteRange(stream.initRange)
        let indexSpan = Self.parseByteRange(stream.indexRange)

        // 拉取并解析 MP4 `sidx` Box，生成精确字节分片列表（支持快速起播、快速 Seek 与按需缓冲）；
        // 不再使用「单段整文件」兜底，失败时直接返回 nil 交由 PlayerController 快速切换 CDN 或回退 durl。
        guard let indexSpan, let (segments, activeURL) = await fetchSIDXSegments(stream: stream, indexSpan: indexSpan) else {
            return nil
        }

        let maxDur = max(1, Int(ceil(segments.map(\.duration).max() ?? 10)))
        var lines: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-TARGETDURATION:\(maxDur)",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD"
        ]
        if let initSpan {
            let len = initSpan.end - initSpan.start + 1
            lines.append("#EXT-X-MAP:URI=\"\(activeURL.absoluteString)\",BYTERANGE=\"\(len)@\(initSpan.start)\"")
        }
        for seg in segments {
            lines.append(String(format: "#EXTINF:%.6f,", seg.duration))
            lines.append("#EXT-X-BYTERANGE:\(seg.size)@\(seg.offset)")
            lines.append(activeURL.absoluteString)
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }

    private struct SIDXSegment {
        let offset: UInt64
        let size: UInt64
        let duration: Double
    }

    private func rotatedCandidates(for stream: DashMediaStream) -> [URL] {
        let prioritized = BilibiliCDNOptimizer.prioritizedURLs(from: stream.allURLs)
        guard !prioritized.isEmpty else { return [] }
        let start = preferredCDNIndex % prioritized.count
        if start == 0 { return prioritized }
        return Array(prioritized[start...]) + Array(prioritized[..<start])
    }

    private func fetchSIDXSegments(
        stream: DashMediaStream,
        indexSpan: (start: UInt64, end: UInt64)
    ) async -> ([SIDXSegment], URL)? {
        let candidates = rotatedCandidates(for: stream)
        let expectedRangeBytes = Int64(indexSpan.end - indexSpan.start + 1)
        let maxAllowedBytes = max(expectedRangeBytes * 4, 256 * 1024)

        for candidateURL in candidates {
            if Task.isCancelled { return nil }
            var request = URLRequest(url: candidateURL)
            request.setValue("bytes=\(indexSpan.start)-\(indexSpan.end)", forHTTPHeaderField: "Range")
            for (k, v) in BilibiliConstants.mediaHeaders {
                request.setValue(v, forHTTPHeaderField: k)
            }
            do {
                let (bytes, response) = try await session.bytes(for: request)
                guard let http = response as? HTTPURLResponse else { continue }
                // 严格防护：若边缘节点忽略 Range 返回 200 OK 且体积过大，立刻中止避免把整部视频拉入内存
                guard http.statusCode == 206 || ((200...299).contains(http.statusCode) && http.expectedContentLength > 0 && http.expectedContentLength <= maxAllowedBytes) else {
                    continue
                }
                if http.expectedContentLength > maxAllowedBytes {
                    continue
                }
                var data = Data()
                data.reserveCapacity(Int(min(expectedRangeBytes, 65_536)))
                var exceeded = false
                for try await byte in bytes {
                    if Task.isCancelled { return nil }
                    data.append(byte)
                    if Int64(data.count) > maxAllowedBytes {
                        exceeded = true
                        break
                    }
                }
                if exceeded { continue }
                if let segments = Self.parseSIDXBox(data: data, indexEndOffset: indexSpan.end), !segments.isEmpty {
                    return (segments, candidateURL)
                }
            } catch {
                continue
            }
        }
        return nil
    }

    /// 解析 ISO BMFF `sidx` box（兼容 version 0 与 version 1）。
    private static func parseSIDXBox(data: Data, indexEndOffset: UInt64) -> [SIDXSegment]? {
        let bytes = [UInt8](data)
        guard bytes.count >= 32 else { return nil }

        // 定位 `sidx` fourcc（0x73 0x69 0x64 0x78）
        var boxStart = 0
        while boxStart + 8 <= bytes.count {
            let size = Int(readUInt32(bytes, at: boxStart))
            if bytes[boxStart + 4] == 0x73,
               bytes[boxStart + 5] == 0x69,
               bytes[boxStart + 6] == 0x64,
               bytes[boxStart + 7] == 0x78 {
                break
            }
            guard size >= 8 else { return nil }
            boxStart += size
        }
        guard boxStart + 12 <= bytes.count else { return nil }

        let version = bytes[boxStart + 8]
        var cursor = boxStart + 12
        // reference_ID (4) + timescale (4)
        guard cursor + 8 <= bytes.count else { return nil }
        let timescale = readUInt32(bytes, at: cursor + 4)
        guard timescale > 0 else { return nil }
        cursor += 8

        let firstOffset: UInt64
        if version == 0 {
            guard cursor + 8 <= bytes.count else { return nil }
            firstOffset = UInt64(readUInt32(bytes, at: cursor + 4))
            cursor += 8
        } else {
            guard cursor + 16 <= bytes.count else { return nil }
            firstOffset = readUInt64(bytes, at: cursor + 8)
            cursor += 16
        }

        // reserved (2) + reference_count (2)
        guard cursor + 4 <= bytes.count else { return nil }
        let refCount = Int(readUInt16(bytes, at: cursor + 2))
        cursor += 4
        guard refCount > 0, cursor + refCount * 12 <= bytes.count else { return nil }

        var currentOffset = indexEndOffset + 1 + firstOffset
        var segments: [SIDXSegment] = []
        segments.reserveCapacity(refCount)

        for _ in 0..<refCount {
            let firstWord = readUInt32(bytes, at: cursor)
            let subsegmentDuration = readUInt32(bytes, at: cursor + 4)
            cursor += 12

            let referencedSize = UInt64(firstWord & 0x7FFF_FFFF)
            let dur = Double(subsegmentDuration) / Double(timescale)
            if referencedSize > 0, dur > 0 {
                segments.append(SIDXSegment(offset: currentOffset, size: referencedSize, duration: dur))
            }
            currentOffset += referencedSize
        }
        return segments
    }

    private static func parseByteRange(_ raw: String) -> (start: UInt64, end: UInt64)? {
        let parts = raw.split(separator: "-")
        guard parts.count == 2,
              let start = UInt64(parts[0]),
              let end = UInt64(parts[1]),
              end >= start else { return nil }
        return (start, end)
    }

    private static func readUInt16(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    private static func readUInt32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private static func readUInt64(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        (UInt64(readUInt32(bytes, at: offset)) << 32) | UInt64(readUInt32(bytes, at: offset + 4))
    }
}
