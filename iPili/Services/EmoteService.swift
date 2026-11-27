//
//  EmoteService.swift
//  iPili
//
//  B 站评论表情包拉取缓存（`/x/emote/user/panel/web?business=reply`）、
//  评论图片上传（`/x/dynamic/feed/draw/upload_bfs`）与发表评论（`/x/v2/reply/add`）。
//

import Foundation
import Observation

nonisolated struct EmoteItem: Identifiable, Hashable, Sendable {
    let text: String
    let url: URL
    let size: Int
    var id: String { text }
}

nonisolated struct EmotePackage: Identifiable, Hashable, Sendable {
    let id: Int
    let title: String
    let iconURL: URL?
    let emotes: [EmoteItem]
}

nonisolated struct UploadedReplyPicture: Hashable, Sendable {
    let imgSrc: String
    let width: Int
    let height: Int
    let sizeKB: Double

    func toPayloadDictionary() -> [String: Any] {
        [
            "img_src": imgSrc,
            "img_width": width,
            "img_height": height,
            "img_size": sizeKB,
        ]
    }
}

@MainActor @Observable
final class EmoteStore {
    static let shared = EmoteStore()

    private(set) var packages: [EmotePackage] = []
    private(set) var isLoading = false

    private init() {}

    func loadIfNeeded(using services: AppServices?) async {
        guard packages.isEmpty, !isLoading else { return }
        await reload(using: services)
    }

    func reload(using services: AppServices?) async {
        isLoading = true
        defer { isLoading = false }

        let data: BiliJSON?
        if let account = services?.account as? AccountService, account.state.isAuthenticated {
            let api = SignedInAPI(account: account)
            data = try? await api.request(
                "/x/emote/user/panel/web",
                query: ["business": "reply", "web_location": "333.1245"]
            )
        } else {
            data = await Self.fetchGuestEmotes()
        }

        guard let data else { return }
        let parsed = Self.parsePackages(data)
        if !parsed.isEmpty {
            packages = parsed
            var map: [String: URL] = [:]
            for pkg in parsed {
                for emote in pkg.emotes {
                    map[emote.text] = emote.url
                }
            }
            EmoteImageCache.shared.register(map)
        }
    }

    nonisolated static func parsePackages(_ data: BiliJSON) -> [EmotePackage] {
        let rows = data["packages"].items ?? []
        return rows.enumerated().compactMap { idx, pkg -> EmotePackage? in
            let emotes = (pkg["emote"].items ?? []).compactMap { row -> EmoteItem? in
                guard let text = row["text"].text,
                      let url = row["gif_url"].mediaURL ?? row["url"].mediaURL else { return nil }
                return EmoteItem(text: text, url: url, size: row["meta"]["size"].int ?? 1)
            }
            guard !emotes.isEmpty else { return nil }
            return EmotePackage(
                id: pkg["id"].int ?? idx,
                title: pkg["text"].text ?? "表情 \(idx + 1)",
                iconURL: pkg["url"].mediaURL,
                emotes: emotes
            )
        }
    }

    private nonisolated static func fetchGuestEmotes() async -> BiliJSON? {
        guard let url = URL(string: "https://api.bilibili.com/x/emote/user/panel/web?business=reply&web_location=333.1245") else {
            return nil
        }
        var request = URLRequest(url: url)
        request.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(BilibiliConstants.referer, forHTTPHeaderField: "Referer")
        guard let (raw, _) = try? await URLSession.shared.data(for: request) else { return nil }
        return try? BiliAccountTransport.decodeResponse(raw, writes: false)
    }
}

nonisolated enum ReplyPublisher {
    static func uploadImage(
        using services: AppServices,
        data: Data,
        filename: String = "reply.jpg",
        mimeType: String = "image/jpeg",
        fallbackWidth: Int = 1080,
        fallbackHeight: Int = 1080
    ) async throws -> UploadedReplyPicture {
        guard let account = await MainActor.run(body: { services.account as? AccountService }) else {
            throw ServiceError.unavailable
        }
        let api = SignedInAPI(account: account)
        let format: BiliImageUpload.Format = mimeType.contains("png") ? .png : (mimeType.contains("gif") ? .gif : .jpeg)
        let upload = BiliImageUpload(data: data, format: format)
        let response = try await api.request("/x/dynamic/feed/draw/upload_bfs", upload: upload)
        guard let src = response["image_url"].text, !src.isEmpty else {
            throw ServiceError.invalidResponse
        }
        let width = response["image_width"].int ?? fallbackWidth
        let height = response["image_height"].int ?? fallbackHeight
        let sizeKB = max(1.0, Double(data.count) / 1024.0)
        return UploadedReplyPicture(imgSrc: src, width: width, height: height, sizeKB: sizeKB)
    }

    static func postReply(
        using services: AppServices,
        oid: Int,
        type: Int = 1,
        message: String,
        root: Int? = nil,
        parent: Int? = nil,
        pictures: [UploadedReplyPicture] = [],
        syncToDynamic: Bool = false,
        atNameToMid: [String: Int] = [:]
    ) async throws -> Reply {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard oid > 0, !trimmed.isEmpty || !pictures.isEmpty else {
            throw ServiceError.invalidInput
        }
        guard let account = await MainActor.run(body: { services.account as? AccountService }) else {
            throw ServiceError.unavailable
        }
        let api = SignedInAPI(account: account)
        var form: [String: String] = [
            "oid": String(oid),
            "type": String(type),
            "message": trimmed.isEmpty ? "分享图片" : trimmed,
            "plat": "1",
        ]
        if let root, root > 0 { form["root"] = String(root) }
        if let parent, parent > 0 { form["parent"] = String(parent) }
        if syncToDynamic { form["sync_to_dynamic"] = "1" }
        if !atNameToMid.isEmpty,
           let atData = try? JSONSerialization.data(withJSONObject: atNameToMid) {
            form["at_name_to_mid"] = String(decoding: atData, as: UTF8.self)
        }
        if !pictures.isEmpty {
            let payload = pictures.map { $0.toPayloadDictionary() }
            if let picData = try? JSONSerialization.data(withJSONObject: payload) {
                form["pictures"] = String(decoding: picData, as: UTF8.self)
            }
        }

        let data = try await api.request("/x/v2/reply/add", form: form)
        if let parsed = BilibiliVideoRepository.parseBiliJSONReply(data["reply"]) {
            return parsed
        }
        let profile = await MainActor.run { services.account.state.profile }
        return Reply(
            rpid: data["rpid"].int ?? Int(Date().timeIntervalSince1970),
            ctime: Int(Date().timeIntervalSince1970),
            like: 0,
            member: ReplyMember(
                mid: profile.map { String($0.mid) } ?? "0",
                uname: profile?.name ?? "我",
                avatar: profile?.avatarURL?.absoluteString,
                isVIP: profile?.vip.isActive == true
            ),
            content: ReplyContent(
                message: trimmed.isEmpty ? "分享图片" : trimmed,
                emotes: [:],
                pictures: pictures.compactMap { BilibiliConstants.normalizedHTTPSURL(from: $0.imgSrc) }
            )
        )
    }

    /// 评论点赞 / 取消点赞（`/x/v2/reply/action`）。
    static func setReplyLiked(
        using services: AppServices,
        oid: Int,
        type: Int = 1,
        rpid: Int,
        liked: Bool
    ) async throws {
        guard oid > 0, rpid > 0,
              let account = await MainActor.run(body: { services.account as? AccountService }) else {
            throw ServiceError.unavailable
        }
        let api = SignedInAPI(account: account)
        _ = try await api.request(
            "/x/v2/reply/action",
            form: [
                "oid": String(oid),
                "type": String(type),
                "rpid": String(rpid),
                "action": liked ? "1" : "0",
            ]
        )
    }

    /// 查看楼中楼对话（参照 PiliPlus `/x/v2/reply/dialog/cursor`）。
    static func fetchDialog(
        using services: AppServices?,
        oid: Int,
        type: Int = 1,
        root: Int,
        dialog: Int
    ) async throws -> [Reply] {
        guard oid > 0, root > 0, dialog > 0 else { return [] }
        let query: [String: String] = [
            "oid": String(oid),
            "type": String(type),
            "root": String(root),
            "dialog": String(dialog),
            "size": "30",
        ]
        if let account = await MainActor.run(body: { services?.account as? AccountService }),
           await MainActor.run(body: { account.state.isAuthenticated }) {
            let api = SignedInAPI(account: account)
            let data = try await api.request("/x/v2/reply/dialog/cursor", query: query)
            return (data["replies"].items ?? []).compactMap(BilibiliVideoRepository.parseBiliJSONReply)
        }
        var components = URLComponents(string: "https://api.bilibili.com/x/v2/reply/dialog/cursor")!
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: components.url!)
        req.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(BilibiliConstants.referer, forHTTPHeaderField: "Referer")
        let (raw, _) = try await URLSession.shared.data(for: req)
        let data = try BiliAccountTransport.decodeResponse(raw, writes: false)
        return (data["replies"].items ?? []).compactMap(BilibiliVideoRepository.parseBiliJSONReply)
    }
}
