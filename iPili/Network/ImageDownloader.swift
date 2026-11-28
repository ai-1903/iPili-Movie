import Foundation

nonisolated enum ImageDownloader {
    static func downloadData(from url: URL) async -> Data? {
        var req = URLRequest(url: url)
        req.setValue(BilibiliConstants.referer, forHTTPHeaderField: "Referer")
        req.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              !data.isEmpty else { return nil }
        return data
    }
}
