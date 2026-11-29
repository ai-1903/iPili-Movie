import Foundation
import Observation

nonisolated struct AppRelease: Codable, Equatable, Identifiable, Sendable {
    struct Asset: Codable, Equatable, Sendable {
        let name: String
        let browserDownloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tag: String
    let body: String?
    let htmlURL: URL
    let assets: [Asset]
    var id: String { tag }

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case body
        case htmlURL = "html_url"
        case assets
    }

    static func versionComponents(_ version: String) -> [Int]? {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let value = trimmed.hasPrefix("v") ? String(trimmed.dropFirst()) : trimmed
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part -> Int? in
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(part)
        }
        return numbers.count == parts.count ? numbers : nil
    }

    static func isNewer(_ remote: String, than local: String) -> Bool {
        guard let remote = versionComponents(remote), let local = versionComponents(local) else { return false }
        for index in 0..<max(remote.count, local.count) {
            let lhs = index < remote.count ? remote[index] : 0
            let rhs = index < local.count ? local[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    /// 主位版本号是否变更（如 1.x.x -> 2.0.0），用于区分大更新与小更新图标/文案。
    static func isMajorUpdate(_ remote: String, from local: String) -> Bool {
        guard let remote = versionComponents(remote),
              let local = versionComponents(local),
              let remoteMajor = remote.first,
              let localMajor = local.first else { return false }
        return remoteMajor > localMajor
    }

    func isMajorUpdate(from currentVersion: String) -> Bool {
        Self.isMajorUpdate(tag, from: currentVersion)
    }

    var preferredDownloadURL: URL {
        platformAssets.first?.browserDownloadURL ?? htmlURL
    }

    var platformAssets: [Asset] {
        #if os(iOS)
        assets.filter { $0.name.lowercased().hasSuffix(".ipa") && !$0.name.lowercased().contains("vision") }
        #elseif os(macOS)
        assets.filter {
            let name = $0.name.lowercased()
            return name.hasSuffix(".dmg") || name.hasSuffix(".pkg") || (name.contains("mac") && name.hasSuffix(".zip"))
        }
        #elseif os(visionOS)
        assets.filter { $0.name.lowercased().contains("vision") && $0.name.lowercased().hasSuffix(".ipa") }
        #else
        []
        #endif
    }
}

nonisolated enum AppUpdateService {
    private static let cachedReleaseKey = "iPili.appUpdate.latestKnownRelease.v1"

    static var currentBundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static func cachedLatestRelease(in defaults: UserDefaults = .standard) -> AppRelease? {
        guard let data = defaults.data(forKey: cachedReleaseKey) else { return nil }
        return try? JSONDecoder().decode(AppRelease.self, from: data)
    }

    static func saveCachedLatestRelease(_ release: AppRelease, in defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(release) {
            defaults.set(data, forKey: cachedReleaseKey)
        }
    }

    static func cachedAvailableRelease(
        currentVersion: String,
        in defaults: UserDefaults = .standard
    ) -> AppRelease? {
        guard let cached = cachedLatestRelease(in: defaults),
              AppRelease.isNewer(cached.tag, than: currentVersion) else { return nil }
        return cached
    }

    /// 优先联网查询 GitHub 最新 Release 并更新本地缓存；无网络/请求失败时自动回退本地缓存比对。
    static func availableRelease(
        currentVersion: String,
        defaults: UserDefaults = .standard,
        allowOfflineFallback: Bool = true
    ) async throws -> AppRelease? {
        let url = URL(string: "https://api.github.com/repos/ai-1903/ipili/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode == 404 { return nil }
            guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
            let release = try JSONDecoder().decode(AppRelease.self, from: data)
            saveCachedLatestRelease(release, in: defaults)
            return AppRelease.isNewer(release.tag, than: currentVersion) ? release : nil
        } catch {
            if allowOfflineFallback, let cached = cachedAvailableRelease(currentVersion: currentVersion, in: defaults) {
                return cached
            }
            throw error
        }
    }

    /// 冷启动静默检查入口：优先联网，无网络时使用本地缓存比对，网络异常且无更新缓存时不报错。
    static func availableReleaseForStartup(
        currentVersion: String = currentBundleVersion,
        defaults: UserDefaults = .standard
    ) async -> AppRelease? {
        (try? await availableRelease(currentVersion: currentVersion, defaults: defaults, allowOfflineFallback: true))
            ?? cachedAvailableRelease(currentVersion: currentVersion, in: defaults)
    }
}

@MainActor
@Observable
final class AppUpdateCoordinator {
    enum ManualCheckResult: Equatable {
        case updateAvailable(AppRelease)
        case upToDate
        case failed(String)
    }

    var presentedRelease: AppRelease?
    var isChecking = false
    @ObservationIgnored private var hasCheckedOnLaunch = false

    func checkOnLaunchIfNeeded(autoCheckEnabled: Bool) async {
        guard autoCheckEnabled, !hasCheckedOnLaunch else { return }
        hasCheckedOnLaunch = true
        let current = AppUpdateService.currentBundleVersion
        if let release = await AppUpdateService.availableReleaseForStartup(currentVersion: current) {
            presentedRelease = release
        }
    }

    func checkManually() async -> ManualCheckResult {
        guard !isChecking else { return .upToDate }
        isChecking = true
        defer { isChecking = false }
        let current = AppUpdateService.currentBundleVersion
        do {
            if let release = try await AppUpdateService.availableRelease(
                currentVersion: current,
                allowOfflineFallback: true
            ) {
                presentedRelease = release
                return .updateAvailable(release)
            }
            return .upToDate
        } catch {
            return .failed("检查更新失败，请稍后重试")
        }
    }
}
