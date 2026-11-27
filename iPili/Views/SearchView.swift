//
//  SearchView.swift
//  iPili
//
//  关键词输入、提交与清除由系统 searchable 处理；此处只呈现提交后的结果。
//

import SwiftUI

struct SearchView: View {
    /// 已提交的关键词；空串表示尚未搜索。
    let query: String
    @Environment(\.videoRepository) private var repository
    @Environment(PlayerRouter.self) private var playerRouter
    @State private var state: LoadState<[Video]> = .loaded([])

    var body: some View {
        Group {
            if query.isEmpty {
                ContentUnavailableView("搜索视频", systemImage: "magnifyingglass",
                                       description: Text("输入关键词，点按键盘上的“搜索”提交"))
            } else {
                LoadableContent(state: state, retry: { Task { await search() } }) { videos in
                    if videos.isEmpty {
                        ContentUnavailableView.search(text: query)
                    } else {
                        List(videos) { video in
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
        .task(id: query) { await search() }
    }

    private func search() async {
        guard !query.isEmpty else { state = .loaded([]); return }
        state = .loading
        do { state = .loaded(try await repository.searchVideos(matching: query)) }
        catch { state = .failed }
    }
}

#Preview("结果") { NavigationStack { SearchView(query: "咖啡") }.environment(PlayerRouter()) }
#Preview("无结果") { NavigationStack { SearchView(query: "不存在的词") }.environment(PlayerRouter()) }
