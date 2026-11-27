//
//  SearchView.swift
//  iPili
//
//  未进入搜索结果时以无框列表展示搜索历史（点击即收起输入法、左滑删除/置顶，
//  滚动自动收起键盘）；搜索结果支持长按稍后再看与拉黑（带安全内边距背景避免阴影异常）。
//

import SwiftUI

struct SearchView: View {
    /// 当前搜索框中正在输入的文本（用于实时筛选历史记录）。
    let draftQuery: String
    /// 已提交的关键词；空串表示尚未进入搜索结果页。
    let submittedQuery: String
    let historyStore: SearchHistoryStore
    let onSelectHistory: (String) -> Void

    @Environment(\.videoRepository) private var repository
    @Environment(PlayerRouter.self) private var playerRouter
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @State private var state: LoadState<[Video]> = .loaded([])

    var body: some View {
        Group {
            if submittedQuery.isEmpty {
                historyView
            } else {
                LoadableContent(state: state, retry: { Task { await search() } }) { videos in
                    let visible = videos.filter {
                        !uiState.blockedMIDs.contains($0.owner.mid)
                            && !services.settings.blocks($0.owner.name, in: .creators)
                    }
                    if visible.isEmpty {
                        ContentUnavailableView.search(text: submittedQuery)
                    } else {
                        List(visible) { video in
                            Button {
                                KeyboardHelper.dismiss()
                                playerRouter.open(video)
                            } label: {
                                VideoRow(video: video)
                                    .padding(8)
                                    .background(Color(.systemBackground), in: .rect(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contextMenu {
                                VideoContextMenu(
                                    video: video,
                                    onWatchLater: {
                                        Task { await uiState.addWatchLater(video: video, using: services) }
                                    },
                                    onBlock: {
                                        Task {
                                            await uiState.blockUser(
                                                mid: video.owner.mid,
                                                name: video.owner.name,
                                                using: services
                                            )
                                        }
                                    }
                                )
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                        }
                        .listStyle(.plain)
                        .scrollDismissesKeyboard(.immediately)
                    }
                }
            }
        }
        .task(id: submittedQuery) { await search() }
    }

    @ViewBuilder
    private var historyView: some View {
        let filtered = historyStore.filteredItems(matching: draftQuery)
        let trimmedDraft = draftQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if historyStore.items.isEmpty {
            ContentUnavailableView("搜索视频", systemImage: "magnifyingglass",
                                   description: Text("输入关键词，点按键盘上的“搜索”提交"))
        } else if filtered.isEmpty {
            ContentUnavailableView("无匹配的历史记录", systemImage: "magnifyingglass",
                                   description: Text("点按键盘上的“搜索”查找“\(trimmedDraft)”"))
        } else {
            List {
                Section {
                    ForEach(filtered) { item in
                        Button {
                            KeyboardHelper.dismiss()
                            onSelectHistory(item.query)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "clock")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 34, height: 34)
                                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))

                                Text(item.query)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer(minLength: 8)

                                if item.isPinned {
                                    Image(systemName: "pin.fill")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                withAnimation {
                                    historyStore.delete(item)
                                }
                            } label: {
                                Label("删除", systemImage: "trash")
                            }

                            Button {
                                withAnimation {
                                    historyStore.togglePin(item)
                                }
                            } label: {
                                Label(item.isPinned ? "取消置顶" : "置顶",
                                      systemImage: item.isPinned ? "pin.slash" : "pin")
                            }
                            .tint(.orange)
                        }
                    }
                } header: {
                    Text("搜索历史")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func search() async {
        guard !submittedQuery.isEmpty else { state = .loaded([]); return }
        state = .loading
        do { state = .loaded(try await repository.searchVideos(matching: submittedQuery)) }
        catch { state = .failed }
    }
}

#Preview("搜索历史") {
    let store = SearchHistoryStore(storageKey: "preview.history")
    store.record("原神")
    store.record("手冲咖啡")
    return NavigationStack {
        SearchView(draftQuery: "", submittedQuery: "", historyStore: store, onSelectHistory: { _ in })
            .navigationTitle("搜索")
    }
    .environment(PlayerRouter())
    .environment(AppServices.live(persistent: false))
    .environment(AppUIState())
}
