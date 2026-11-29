import Foundation

nonisolated struct AppRelease: Decodable, Identifiable, Sendable {
    struct Asset: Decodable, Sendable {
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

    static func isNewer(_ remote: String, than local: String) -> Bool {
        func components(_ version: String) -> [Int]? {
            let trimmed = version.lowercased()
            let value = trimmed.hasPrefix("v") ? String(trimmed.dropFirst()) : trimmed
            let parts = value.split(separator: ".", omittingEmptySubsequences: false)
            let numbers = parts.compactMap { part -> Int? in
                guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
                return Int(part)
            }
            return numbers.count == parts.count ? numbers : nil
        }

        guard let remote = components(remote), let local = components(local) else { return false }
        for index in 0..<max(remote.count, local.count) {
            let lhs = index < remote.count ? remote[index] : 0
            let rhs = index < local.count ? local[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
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
    static func availableRelease(currentVersion: String) async throws -> AppRelease? {
        let url = URL(string: "https://api.github.com/repos/ai-1903/ipili/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { return nil }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        let release = try JSONDecoder().decode(AppRelease.self, from: data)
        return AppRelease.isNewer(release.tag, than: currentVersion) ? release : nil
    }
}
