//
//  LibraryCollectionsStore.swift
//  iPili
//
//  全局共享的「最近添加」收藏夹与订阅列表状态，供 iPadOS/macOS 侧边栏「最近添加」分组
//  与 iPhone/顶栏「资料库」总览页共同订阅，避免重复拉取与增删改不同步。
//

import Foundation
import Observation

@MainActor
@Observable
final class LibraryCollectionsStore {
    var recentCollections: [RecentCollectionCard] = []
    var isLoading = false

    @ObservationIgnored private var loadedGeneration: Int? = nil

    func loadIfNeeded(using services: AppServices) async {
        let generation = services.accountGeneration
        guard services.account.state.isAuthenticated else {
            recentCollections = []
            loadedGeneration = generation
            return
        }
        if loadedGeneration == generation && !recentCollections.isEmpty {
            return
        }
        await refresh(using: services)
    }

    func refresh(using services: AppServices) async {
        let generation = services.accountGeneration
        guard services.account.state.isAuthenticated else {
            recentCollections = []
            loadedGeneration = generation
            return
        }
        isLoading = true
        defer { isLoading = false }
        if let cards = try? await services.subscriptions.recentCollections(limit: 20) {
            recentCollections = cards
            loadedGeneration = generation
        }
    }

    func removeCard(_ card: RecentCollectionCard, using services: AppServices, uiState: AppUIState) async {
        do {
            switch card.source {
            case .favoriteFolder(let folder):
                try await services.interactions.deleteFavoriteFolder(id: folder.id)
                uiState.showToast("已删除收藏夹")
            case .subscription(let sub):
                try await services.subscriptions.cancelSubscription(sub)
                uiState.showToast("已取消订阅")
            }
            recentCollections.removeAll { $0.id == card.id }
        } catch {
            uiState.showToast(AppUIState.errorMessage(for: error, fallback: "操作失败"))
        }
    }

    func removeFavoriteFolderLocally(id: Int) {
        recentCollections.removeAll {
            if case .favoriteFolder(let folder) = $0.source { return folder.id == id }
            return false
        }
    }

    func removeSubscriptionLocally(id: Int) {
        recentCollections.removeAll {
            if case .subscription(let sub) = $0.source { return sub.id == id }
            return false
        }
    }
}
