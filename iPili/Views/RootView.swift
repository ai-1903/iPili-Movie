//
//  RootView.swift
//  iPili
//
//  主导航：系统 TabView；搜索使用 Tab(role: .search) 与其余入口隔离，并挂载 searchable。
//  点击任意视频通过 PlayerRouter 立即进入全屏播放器（支持多层级路径返回）。
//

import SwiftUI
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState

    @State private var searchText = ""
    @State private var submittedQuery = ""
    @State private var playerRouter = PlayerRouter()
    @State private var pipManager = PictureInPictureManager()
    @State private var searchHistory = SearchHistoryStore()

    var body: some View {
        @Bindable var bindableUIState = uiState

        ZStack {
            #if os(iOS)
            GeometryReader { geo in
                let hostSize = pipManager.preferredPiPHostSize(for: geo.size)
                PiPBackgroundHostView(manager: pipManager)
                    .frame(width: hostSize.width, height: hostSize.height)
                    .opacity(0.001)
                    .allowsHitTesting(false)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            #endif

            TabView {
                Tab("Today", systemImage: "text.rectangle.page") {
                    HomeView()
                }
                Tab("动态", systemImage: "bubble.left.and.bubble.right") {
                    DynamicsView()
                }
                Tab("番剧", systemImage: "movieclapper") {
                    BangumiView()
                }
                Tab("资料库", systemImage: "rectangle.stack") {
                    LibraryView()
                }
                Tab("搜索", systemImage: "magnifyingglass", role: .search) {
                    NavigationStack {
                        SearchView(
                            draftQuery: searchText,
                            submittedQuery: submittedQuery,
                            historyStore: searchHistory,
                            onSelectHistory: { keyword in
                                KeyboardHelper.dismiss()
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
                        KeyboardHelper.dismiss()
                        if !trimmed.isEmpty {
                            searchHistory.record(trimmed)
                        }
                    }
                    .onChange(of: searchText) { _, newValue in
                        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            submittedQuery = ""
                        } else if !submittedQuery.isEmpty && trimmed != submittedQuery {
                            submittedQuery = ""
                        }
                    }
                }
            }
            // 选中搜索 Tab 即激活搜索，搜索在底部栏区域交互。
            .tabViewSearchActivation(.searchTabSelection)

            if let toast = uiState.toastMessage {
                VStack {
                    Text(toast)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: .capsule)
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                        .padding(.top, 56)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .environment(playerRouter)
        .environment(pipManager)
        .onAppear {
            pipManager.router = playerRouter
            pipManager.autoPiPOnBackground = services.settings.preferences.autoPiPOnBackground
        }
        .onChange(of: services.settings.preferences.autoPiPOnBackground) { _, enabled in
            pipManager.autoPiPOnBackground = enabled
        }
        .onChange(of: playerRouter.stack) { _, newStack in
            if !newStack.isEmpty {
                pipManager.recordRouteStack(newStack)
            }
            pipManager.updateAutoStartFromInline()
        }
        .sheet(isPresented: $bindableUIState.isAccountSheetPresented, onDismiss: {
            uiState.handleAccountSheetDismissed()
        }) {
            AccountSheetContainer()
                .environment(playerRouter)
                .environment(pipManager)
        }
        .fullScreenCover(isPresented: $playerRouter.isPresented) {
            VideoPlayerScreen(router: playerRouter, pipManager: pipManager)
        }
        .sheet(item: Binding(
            get: { uiState.presentedProgramSeasonID.map { IdentifiableSeasonID(id: $0) } },
            set: { uiState.presentedProgramSeasonID = $0?.id }
        )) { wrapped in
            NavigationStack {
                BangumiDetailView(seasonID: wrapped.id, showCloseButton: true)
            }
            .environment(playerRouter)
        }
        .fileExporter(
            isPresented: Binding(
                get: { uiState.pendingImageExport != nil },
                set: { if !$0 { uiState.pendingImageExport = nil } }
            ),
            document: uiState.pendingImageExport.map { ExportableImageDocument(data: $0.data) },
            contentType: .jpeg,
            defaultFilename: uiState.pendingImageExport?.filename ?? "iPili_cover.jpg"
        ) { result in
            if case .success = result {
                uiState.showToast("封面已保存到文件")
            }
            uiState.pendingImageExport = nil
        }
    }
}

private struct IdentifiableSeasonID: Identifiable {
    let id: Int
}

#Preview {
    RootView()
        .environment(AppServices.live(persistent: false))
        .environment(AppUIState())
}
