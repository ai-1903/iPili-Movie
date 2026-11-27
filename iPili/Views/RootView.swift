//
//  RootView.swift
//  iPili
//
//  主导航：系统 TabView；搜索使用 Tab(role: .search) 与其余入口隔离，并挂载 searchable。
//  点击任意视频通过 PlayerRouter 立即进入全屏播放器（支持多层级路径返回）。
//

import SwiftUI

struct RootView: View {
    @State private var searchText = ""
    @State private var submittedQuery = ""
    @State private var playerRouter = PlayerRouter()
    @State private var searchHistory = SearchHistoryStore()

    var body: some View {
        TabView {
            Tab("Today", systemImage: "text.rectangle.page") {
                HomeView()
            }
            Tab("动态", systemImage: "bubble.left.and.bubble.right") {
                PlaceholderTab(title: "动态", systemImage: "bubble.left.and.bubble.right")
            }
            Tab("番剧", systemImage: "movieclapper") {
                PlaceholderTab(title: "番剧", systemImage: "movieclapper")
            }
            Tab("资料库", systemImage: "rectangle.stack") {
                PlaceholderTab(title: "资料库", systemImage: "rectangle.stack")
            }
            Tab("搜索", systemImage: "magnifyingglass", role: .search) {
                NavigationStack {
                    SearchView(
                        draftQuery: searchText,
                        submittedQuery: submittedQuery,
                        historyStore: searchHistory,
                        onSelectHistory: { keyword in
                            searchText = keyword
                            submittedQuery = keyword
                            searchHistory.record(keyword)
                        }
                    )
                    .navigationTitle("搜索")
                }
                .searchable(text: $searchText, prompt: "搜索视频或 UP 主")
                .onSubmit(of: .search) {
                    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    submittedQuery = trimmed
                    if !trimmed.isEmpty {
                        searchHistory.record(trimmed)
                    }
                }
                .onChange(of: searchText) { _, newValue in
                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty || trimmed != submittedQuery {
                        submittedQuery = ""
                    }
                }
            }
        }
        // 选中搜索 Tab 即激活搜索，搜索在底部栏区域交互。
        .tabViewSearchActivation(.searchTabSelection)
        .environment(playerRouter)
        .fullScreenCover(isPresented: $playerRouter.isPresented) {
            VideoPlayerScreen(router: playerRouter)
        }
    }
}

/// 后续阶段才实现的入口，统一使用系统空状态。
private struct PlaceholderTab: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label(title, systemImage: systemImage)
            } description: {
                Text("该功能将在后续阶段提供")
            }
            .navigationTitle(title)
        }
    }
}

#Preview { RootView() }
