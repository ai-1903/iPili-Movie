//
//  DashToHLSResourceLoader.swift
//  iPili
//
//  将 B 站 DASH（音视频分离 fMP4 `.m4s`）轻量桥接为虚拟 HLS（fMP4 `#EXT-X-MAP` + `#EXT-X-BYTERANGE`），
//  由原生 AVPlayer 直连 CDN 播放 1080P / 1080P+ / 1080P60 / 4K / HDR，完整保留 VideoToolbox 硬解与原生画中画。
//

import AVFoundation
import Foundation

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
    static let masterURL = URL(string: "\(scheme)://master.m3u8")!
    private static let videoPlaylistPath = "video.m3u8"
    private static let audioPlaylistPath = "audio.m3u8"

    let source: DashPlaybackSource
    private let queue = DispatchQueue(label: "com.icerya.iPili.dash-hls-loader")
    private let session: URLSession

    init(source: DashPlaybackSource) {
        self.source = source
        let config = URLSessionConfiguration.ephemeral
        config.httpAdditionalHeaders = BilibiliConstants.mediaHeaders
        config.timeoutIntervalForRequest = 15
        self.session = URLSession(configuration: config)
        super.init()
    }

    func makeAsset() -> AVURLAsset {
        let asset = AVURLAsset(
            url: Self.masterURL,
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

        let host = url.host ?? ""
        if host == "master.m3u8" {
            let playlist = buildMasterPlaylist()
            respond(loadingRequest, m3u8: playlist)
            return true
        }

        if host == Self.videoPlaylistPath {
            serveMediaPlaylist(for: source.video, loadingRequest: loadingRequest)
            return true
        }

        if host == Self.audioPlaylistPath, let audio = source.audio {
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
            lines.append("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"audio\",NAME=\"Audio\",DEFAULT=YES,AUTOSELECT=YES,URI=\"\(Self.scheme)://\(Self.audioPlaylistPath)\"")
            streamInf += ",AUDIO=\"audio\""
        }
        if !codecs.isEmpty {
            streamInf += ",CODECS=\"\(codecs.joined(separator: ","))\""
        }
        lines.append(streamInf)
        lines.append("\(Self.scheme)://\(Self.videoPlaylistPath)")
        return lines.joined(separator: "\n") + "\n"
    }

    private func serveMediaPlaylist(for stream: DashMediaStream, loadingRequest: AVAssetResourceLoadingRequest) {
        Task { [weak self] in
            guard let self else { return }
            let playlist = await self.buildMediaPlaylist(for: stream)
            self.queue.async {
                self.respond(loadingRequest, m3u8: playlist)
            }
        }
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

    private func buildMediaPlaylist(for stream: DashMediaStream) async -> String {
        let initSpan = Self.parseByteRange(stream.initRange)
        let indexSpan = Self.parseByteRange(stream.indexRange)

        // 优先拉取并解析 MP4 `sidx` Box，生成精确字节分片列表（支持快速 Seek 与按需缓冲）
        if let indexSpan, let (segments, activeURL) = await fetchSIDXSegments(stream: stream, indexSpan: indexSpan) {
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

        // 兜底：无 sidx 时生成单段整文件播放列表
        let totalDur = max(source.durationSeconds, 1)
        var lines: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-TARGETDURATION:\(Int(ceil(totalDur)))",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD"
        ]
        if let initSpan {
            let len = initSpan.end - initSpan.start + 1
            lines.append("#EXT-X-MAP:URI=\"\(stream.url.absoluteString)\",BYTERANGE=\"\(len)@\(initSpan.start)\"")
        }
        lines.append(String(format: "#EXTINF:%.3f,", totalDur))
        lines.append(stream.url.absoluteString)
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }

    private struct SIDXSegment {
        let offset: UInt64
        let size: UInt64
        let duration: Double
    }

    private func fetchSIDXSegments(
        stream: DashMediaStream,
        indexSpan: (start: UInt64, end: UInt64)
    ) async -> ([SIDXSegment], URL)? {
        for candidateURL in stream.allURLs {
            var request = URLRequest(url: candidateURL)
            request.setValue("bytes=\(indexSpan.start)-\(indexSpan.end)", forHTTPHeaderField: "Range")
            for (k, v) in BilibiliConstants.mediaHeaders {
                request.setValue(v, forHTTPHeaderField: k)
            }
            do {
                let (data, response) = try await session.data(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    continue
                }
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
