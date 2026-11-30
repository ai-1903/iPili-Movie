//
//  FavoriteFoldersSheet.swift
//  iPili
//
//  公共「添加到收藏夹」弹窗，供播放器互动栏、用户主页投稿左滑与多栏视频长按菜单复用。
//

import SwiftUI

struct FavoriteFoldersSheet: View {
    @Environment(\.dismiss) private var dismiss

    let videoKey: VideoKey
    let services: AppServices
    let onSaved: (VideoRelation) -> Void

    @State private var folders: [FavoriteFolder] = []
    @State private var originalSelection: Set<Int> = []
    @State private var selectedIDs: Set<Int> = []
    @State private var state: LoadState<[FavoriteFolder]> = .loading
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(videoKey: VideoKey, services: AppServices, onSaved: @escaping (VideoRelation) -> Void) {
        self.videoKey = videoKey
        self.services = services
        self.onSaved = onSaved
    }

    init(key: VideoKey, services: AppServices, onSaved: @escaping (VideoRelation) -> Void) {
        self.init(videoKey: key, services: services, onSaved: onSaved)
    }

    init(video: Video, services: AppServices, onSaved: @escaping (VideoRelation) -> Void) {
        self.init(videoKey: VideoKey(video), services: services, onSaved: onSaved)
    }

    var body: some View {
        NavigationStack {
            LoadableContent(state: state, retry: { Task { await loadFolders() } }) { list in
                if list.isEmpty {
                    ContentUnavailableView("暂无收藏夹", systemImage: "star")
                } else {
                    List(list) { folder in
                        Button {
                            if selectedIDs.contains(folder.id) {
                                selectedIDs.remove(folder.id)
                            } else {
                                selectedIDs.insert(folder.id)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(folder.title)
                                        .foregroundStyle(.primary)
                                    Text("\(Format.count(folder.mediaCount)) 个内容")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: selectedIDs.contains(folder.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedIDs.contains(folder.id) ? Color.accentColor : Color.secondary)
                                    .font(.title3)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("添加到收藏夹")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("完成") {
                            Task { await save() }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .alert("保存失败", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task { await loadFolders() }
    }

    private func loadFolders() async {
        state = .loading
        do {
            let list = try await services.interactions.folders(for: videoKey)
            folders = list
            originalSelection = Set(list.filter(\.containsVideo).map(\.id))
            selectedIDs = originalSelection
            state = .loaded(list)
        } catch {
            state = .failed
        }
    }

    private func save() async {
        let add = selectedIDs.subtracting(originalSelection)
        let remove = originalSelection.subtracting(selectedIDs)
        if add.isEmpty && remove.isEmpty {
            dismiss()
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let updated = try await services.interactions.updateFavorites(for: videoKey, add: add, remove: remove)
            onSaved(updated)
            dismiss()
        } catch {
            errorMessage = AppUIState.errorMessage(for: error, fallback: "更新收藏失败")
        }
    }
}
