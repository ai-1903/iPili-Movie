import Foundation
#if os(iOS)
import CoreSpotlight
import UniformTypeIdentifiers
import OSLog
#endif

nonisolated struct LibrarySpotlightRoute: Equatable, Sendable {
    let owner: Int
    let domain: String
    let key: String

    var identifier: String { "ipili-library:\(owner):\(domain):\(key)" }

    init(owner: Int, domain: String, key: String) {
        self.owner = owner
        self.domain = domain
        self.key = key
    }

    init?(identifier: String) {
        let parts = identifier.split(separator: ":")
        guard parts.count == 4, parts[0] == "ipili-library",
              let owner = Int(parts[1]), owner > 0 else { return nil }
        self.init(owner: owner, domain: String(parts[2]), key: String(parts[3]))
    }
}

@MainActor
final class LibrarySpotlight {
    nonisolated struct Entry: Equatable, Sendable {
        let key: String
        let title: String
        var subtitle: String? = nil
        var videoID: String? = nil

        var keywords: [String] {
            var terms: [String] = []
            var seen = Set<String>()
            func add(_ term: String) {
                guard !term.isEmpty, seen.insert(term).inserted else { return }
                terms.append(term)
            }

            if let identifier = videoID ?? (key.hasPrefix("BV") ? key : nil) { add(identifier) }
            for source in [subtitle, title].compactMap({ $0 }) {
                let text = source.trimmingCharacters(in: .whitespacesAndNewlines)
                if source == subtitle { add(text) }
                var previousHan: Character?
                for character in text.prefix(160) {
                    if character.unicodeScalars.first?.properties.isIdeographic == true {
                        if let previousHan { add(String(previousHan) + String(character)) }
                        previousHan = character
                    } else {
                        previousHan = nil
                    }
                }
            }
            return terms
        }
    }

    #if os(iOS)
    private let index = CSSearchableIndex(name: "iPili.library")
    private let logger = Logger(subsystem: "com.icerya.iPili", category: "LibrarySpotlight")
    private let ownerKey = "ipili.spotlight.owner"
    private let identifiersKey = "ipili.spotlight.identifiers"
    private var identifiers: [String: [String]] {
        get { UserDefaults.standard.dictionary(forKey: identifiersKey) as? [String: [String]] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: identifiersKey) }
    }
    private var tail: Task<Void, Never>?

    private func enqueue(_ operation: @escaping @MainActor () async throws -> Void) {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let previous = tail
        let logger = logger
        tail = Task {
            await previous?.value
            do { try await operation() }
            catch is CancellationError {}
            catch { logger.error("Spotlight index operation failed: \(error.localizedDescription, privacy: .private)") }
        }
    }

    private func reconcileOwner(_ owner: Int?) async throws {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: ownerKey) as? Int != owner else { return }
        try await index.deleteAllSearchableItems()
        identifiers = [:]
        if let owner { defaults.set(owner, forKey: ownerKey) }
        else { defaults.removeObject(forKey: ownerKey) }
    }
    #endif

    func synchronizeAccount(_ account: AccountService) {
        #if os(iOS)
        enqueue { [self] in
            let owner = try? account.snapshot().mid
            try await reconcileOwner(owner)
        }
        #endif
    }

    func update(_ entries: [Entry], domain: String, owner: Int, generation: Int,
                account: AccountService, replacing: Bool = false) {
        #if os(iOS)
        enqueue { [self] in
            try account.check(generation)
            try await reconcileOwner(owner)
            let items = entries.filter { !$0.key.isEmpty && !$0.title.isEmpty }.map { entry in
                let attributes = CSSearchableItemAttributeSet(contentType: UTType.content)
                attributes.title = entry.title
                attributes.displayName = entry.title
                attributes.keywords = entry.keywords
                attributes.contentDescription = entry.subtitle
                let route = LibrarySpotlightRoute(owner: owner, domain: domain, key: entry.key)
                let item = CSSearchableItem(uniqueIdentifier: route.identifier,
                                            domainIdentifier: "\(owner):\(domain)", attributeSet: attributes)
                item.expirationDate = domain == "downloads" ? .distantFuture : Date().addingTimeInterval(30 * 24 * 60 * 60)
                return item
            }
            let newIDs = Set(items.map(\.uniqueIdentifier))
            let previousIDs = Set(identifiers[domain] ?? [])
            if !items.isEmpty { try await index.indexSearchableItems(items) }
            if replacing {
                let stale = previousIDs.subtracting(newIDs)
                if !stale.isEmpty { try await index.deleteSearchableItems(withIdentifiers: Array(stale)) }
            }
            identifiers[domain] = Array(replacing ? newIDs : previousIDs.union(newIDs))
        }
        #endif
    }

    func remove(domain: String, key: String? = nil, owner: Int, generation: Int, account: AccountService) {
        #if os(iOS)
        enqueue { [self] in
            try account.check(generation)
            try await reconcileOwner(owner)
            if let key {
                let route = LibrarySpotlightRoute(owner: owner, domain: domain, key: key)
                try await index.deleteSearchableItems(withIdentifiers: [route.identifier])
                identifiers[domain]?.removeAll { $0 == route.identifier }
            } else {
                try await index.deleteSearchableItems(withDomainIdentifiers: ["\(owner):\(domain)"])
                identifiers.removeValue(forKey: domain)
            }
        }
        #endif
    }
}
