import Foundation
import Observation

nonisolated enum BlockedNameScope: String, Codable, CaseIterable, Sendable {
    case creators, comments, both

    func includes(_ scope: Self) -> Bool { self == .both || self == scope }
}

nonisolated struct BlockedNameRule: Identifiable, Codable, Sendable {
    let id: UUID
    let name: String
    let scope: BlockedNameScope
}

nonisolated struct ContentPreferences: Codable, Equatable, Sendable {
    var autoplay = true
    var danmakuEnabled = true
    var defaultReplySort: ReplySortMode = .hot

}

@MainActor @Observable
final class SettingsStore {
    private(set) var blockedNames: [BlockedNameRule]
    private(set) var preferences: ContentPreferences
    private let defaults: UserDefaults?
    private static let key = "iPili.contentSettings.v1"

    private struct Stored: Codable {
        let blockedNames: [BlockedNameRule]
        let preferences: ContentPreferences
    }

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        let saved = defaults?.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(Stored.self, from: $0)
        }
        blockedNames = saved?.blockedNames ?? []
        preferences = saved?.preferences ?? ContentPreferences()
    }

    func setPreferences(_ value: ContentPreferences) {
        preferences = value
        save()
    }

    func addBlockedName(_ name: String, scope: BlockedNameScope) throws {
        try setBlockedName(id: nil, name: name, scope: scope)
    }

    func setBlockedName(id: UUID?, name: String, scope: BlockedNameScope) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = Self.normalized(trimmed)
        guard !key.isEmpty else { throw ServiceError.invalidInput }
        if let id, !blockedNames.contains(where: { $0.id == id }) { throw ServiceError.invalidInput }

        let match = blockedNames.first { Self.normalized($0.name) == key }
        let ruleID = id ?? match?.id ?? UUID()
        if let match, match.id != ruleID { throw ServiceError.invalidInput }
        let rule = BlockedNameRule(id: ruleID, name: trimmed, scope: scope)
        if let index = blockedNames.firstIndex(where: { $0.id == ruleID }) {
            blockedNames[index] = rule
        } else {
            blockedNames.append(rule)
        }
        save()
    }

    func removeBlockedName(_ id: UUID) {
        blockedNames.removeAll { $0.id == id }
        save()
    }

    func blocks(_ name: String, in scope: BlockedNameScope) -> Bool {
        let key = Self.normalized(name)
        return blockedNames.contains { $0.scope.includes(scope) && Self.normalized($0.name) == key }
    }

    func visibleDynamics(_ posts: [DynamicPost], blockedIDs: Set<Int> = []) -> [DynamicPost] {
        posts.filter { post in
            post.authorID.map { !blockedIDs.contains($0) } != false &&
                post.authorName.map { !blocks($0, in: .creators) } != false
        }
    }

    func visibleReplies(_ replies: [Reply]) -> [Reply] {
        replies.compactMap { reply in
            guard !blocks(reply.member.uname, in: .comments) else { return nil }
            var reply = reply
            reply.previewReplies = visibleReplies(reply.previewReplies)
            return reply
        }
    }

    private static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }

    private func save() {
        guard let defaults, let data = try? JSONEncoder().encode(
            Stored(blockedNames: blockedNames, preferences: preferences)
        ) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
