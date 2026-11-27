//
//  SearchView.swift
//  iPili
//
//  未进入搜索结果时以无框列表展示搜索历史（clock 图标、无副标题、左滑删除/置顶，
//  并按当前输入实时筛选）；提交关键词后展示搜索结果列表。
//

import SwiftUI

struct SearchView: View {
    /// 当前搜索框中正在输入的文本（用于实时筛选历史记录）。
    let draftQuery: String
    /// 已提交的关键词；空串表示尚未进入搜索结果页。
    let submittedQuery: String
    let historyStore: SearchHistoryStore
    let onSelectHistory: (String) -> Void

    @Environment(AppServices.self) private var services: AppServices?
    @Environment(\.videoRepository) private var repository
    @Environment(PlayerRouter.self) private var playerRouter
    @State private var state: LoadState<[Video]> = .loaded([])

    var body: some View {
        Group {
            if submittedQuery.isEmpty {
                historyView
            } else {
                LoadableContent(state: state, retry: { Task { await search() } }) { videos in
                    let visible = videos.filter { services?.settings.blocks($0.owner.name, in: .creators) != true }
                    if visible.isEmpty {
                        ContentUnavailableView.search(text: submittedQuery)
                    } else {
                        List(visible) { video in
                            Button {
                                playerRouter.open(video)
                            } label: {
                                VideoRow(video: video)
                            }
                            .buttonStyle(.plain)
                        }
                        .listStyle(.plain)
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
}

#Preview("结果") {
    NavigationStack {
        SearchView(draftQuery: "咖啡", submittedQuery: "咖啡", historyStore: SearchHistoryStore(storageKey: "preview.res"), onSelectHistory: { _ in })
    }
    .environment(PlayerRouter())
}
