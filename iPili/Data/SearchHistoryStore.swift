//
//  SearchHistoryStore.swift
//  iPili
//
//  本地搜索历史存储：支持去重记录、置顶/取消置顶、删除、按关键词实时筛选与 UserDefaults 持久化。
//

import Foundation
import Observation

nonisolated struct SearchHistoryItem: Identifiable, Codable, Hashable, Sendable {
    let query: String
    var isPinned: Bool
    var updatedAt: Date

    var id: String { query }
}

@Observable
@MainActor
final class SearchHistoryStore {
    private(set) var items: [SearchHistoryItem] = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let storageKey: String
    @ObservationIgnored private let maxCount = 50

    init(defaults: UserDefaults = .standard, storageKey: String = "ipili.search.history.v1") {
        self.defaults = defaults
        self.storageKey = storageKey
        load()
    }

    /// 按输入词筛选历史记录（置顶优先，其次按最近使用倒序）。
    func filteredItems(matching draft: String) -> [SearchHistoryItem] {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let ordered = sortedItems()
        guard !key.isEmpty else { return ordered }
        return ordered.filter { $0.query.localizedCaseInsensitiveContains(key) }
    }

    func record(_ rawQuery: String) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if let index = items.firstIndex(where: { $0.query.caseInsensitiveCompare(query) == .orderedSame }) {
            let wasPinned = items[index].isPinned
            items.remove(at: index)
            items.insert(SearchHistoryItem(query: query, isPinned: wasPinned, updatedAt: Date()), at: 0)
        } else {
            items.insert(SearchHistoryItem(query: query, isPinned: false, updatedAt: Date()), at: 0)
        }
        if items.count > maxCount {
            // 优先保留置顶项与最近项
            items = Array(sortedItems().prefix(maxCount))
        }
        persist()
    }

    func togglePin(_ item: SearchHistoryItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isPinned.toggle()
        items[index].updatedAt = Date()
        persist()
    }

    func delete(_ item: SearchHistoryItem) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    private func sortedItems() -> [SearchHistoryItem] {
        items.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SearchHistoryItem].self, from: data) else {
            return
        }
        items = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
