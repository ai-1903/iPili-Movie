//
//  BilibiliGuestSession.swift
//  iPili
//
//  游客态 Cookie 初始化（buvid3 / buvid4 / b_nut），参考 PiliPlus AnonymousAccount._getBuvid。
//

import Foundation

actor BilibiliGuestSession {
    struct Credentials: Sendable {
        let buvid3: String
        let buvid4: String
        let bNut: String

        var cookieHeader: String {
            var parts = ["buvid3=\(buvid3)", "b_nut=\(bNut)"]
            if !buvid4.isEmpty {
                parts.append("buvid4=\(buvid4)")
            }
            return parts.joined(separator: "; ")
        }
    }

    private let session: URLSession
    private var cached: Credentials?
    private var inFlightTask: Task<Credentials, Never>?

    private enum DefaultsKey {
        static let buvid3 = "ipili.guest.buvid3"
        static let buvid4 = "ipili.guest.buvid4"
        static let bNut = "ipili.guest.b_nut"
    }

    init(session: URLSession) {
        self.session = session
        let defaults = UserDefaults.standard
        if let b3 = defaults.string(forKey: DefaultsKey.buvid3), !b3.isEmpty {
            let b4 = defaults.string(forKey: DefaultsKey.buvid4) ?? ""
            let bNut = defaults.string(forKey: DefaultsKey.bNut) ?? String(Int(Date().timeIntervalSince1970))
            self.cached = Credentials(buvid3: b3, buvid4: b4, bNut: bNut)
        }
    }

    func cookieHeader() async -> String {
        if let cached {
            return cached.cookieHeader
        }
        if let inFlightTask {
            return await inFlightTask.value.cookieHeader
        }

        let task = Task<Credentials, Never> {
            await fetchOrFallbackCredentials()
        }
        inFlightTask = task
        let creds = await task.value
        cached = creds
        inFlightTask = nil
        persist(creds)
        return creds.cookieHeader
    }

    private func fetchOrFallbackCredentials() async -> Credentials {
        let nowSec = String(Int(Date().timeIntervalSince1970))
        if let url = URL(string: "https://api.bilibili.com/x/frontend/finger/spi") {
            var request = URLRequest(url: url)
            request.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue(BilibiliConstants.referer, forHTTPHeaderField: "Referer")
            if let (data, response) = try? await session.data(for: request),
               let http = response as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               let decoded = try? JSONDecoder().decode(SPIResponse.self, from: data),
               decoded.code == 0,
               let spi = decoded.data,
               !spi.b3.isEmpty {
                return Credentials(buvid3: spi.b3, buvid4: spi.b4 ?? "", bNut: nowSec)
            }
        }
        return Credentials(buvid3: Self.generateFallbackBuvid3(), buvid4: "", bNut: nowSec)
    }

    private func persist(_ creds: Credentials) {
        let defaults = UserDefaults.standard
        defaults.set(creds.buvid3, forKey: DefaultsKey.buvid3)
        defaults.set(creds.buvid4, forKey: DefaultsKey.buvid4)
        defaults.set(creds.bNut, forKey: DefaultsKey.bNut)
    }

    private static func generateFallbackBuvid3() -> String {
        let randomDigits = String(format: "%05d", Int.random(in: 0..<100_000))
        return "\(UUID().uuidString.uppercased())\(randomDigits)infoc"
    }
}

private nonisolated struct SPIResponse: Decodable, Sendable {
    let code: Int
    let data: SPIData?
}

private nonisolated struct SPIData: Decodable, Sendable {
    let b3: String
    let b4: String?

    enum CodingKeys: String, CodingKey {
        case b3 = "b_3"
        case b4 = "b_4"
    }
}
