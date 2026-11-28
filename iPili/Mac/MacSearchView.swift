#if os(macOS)
import SwiftUI

struct MacSearchView: View {
    struct Request: Equatable {
        let query: String
        private let id = UUID()
    }

    @Environment(\.videoRepository) private var repository
    @State private var state: LoadState<[Video]> = .loading
    @State private var displayedRequest: Request?

    let history: SearchHistoryStore
    let draft: String
    let request: Request?
    let submit: (String) -> Void
    let retry: (Request) -> Void

    var body: some View {
        ScrollView {
            if let request {
                LoadableContent(state: displayedRequest == request ? state : .loading, retry: { retry(Request(query: request.query)) }) { videos in
                    if videos.isEmpty {
                        ContentUnavailableView.search(text: request.query)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 22, alignment: .top)], spacing: 28) {
                            ForEach(videos) { video in
                                MacVideoLink(video: video)
                            }
                        }
                        .frame(maxWidth: 1920)
                        .frame(maxWidth: .infinity)
                    }
                }
            } else {
                searchHistory
            }
        }
        .contentMargins(28, for: .scrollContent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: request) {
            guard let request else { return }
            await search(request)
        }
    }

    private var searchHistory: some View {
        let items = history.filteredItems(matching: draft)
        return VStack(alignment: .leading, spacing: 12) {
            if items.isEmpty {
                Text("输入关键词搜索视频")
                    .foregroundStyle(.secondary)
            } else {
                Text("最近搜索").font(.headline)
                ForEach(items) { item in
                    Button { submit(item.query) } label: {
                        Label(item.query, systemImage: item.isPinned ? "pin" : "clock")
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(item.isPinned ? "取消置顶" : "置顶") { history.togglePin(item) }
                        Button("删除", role: .destructive) { history.delete(item) }
                    }
                }
            }
        }
        .frame(maxWidth: 760, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func search(_ request: Request) async {
        state = .loading
        displayedRequest = request
        do {
            let videos: [Video]
            if repository is SampleVideoRepository {
                videos = try await repository.searchVideos(matching: request.query)
            } else {
                let result = try await SearchService.shared.search(keyword: request.query, filter: SearchFilterState())
                guard case .videos(let results) = result else { throw RepositoryError.notFound }
                videos = results
            }
            try Task.checkCancellation()
            var ids = Set<Video.ID>()
            state = .loaded(videos.filter { ids.insert($0.id).inserted })
        } catch {
            guard !Task.isCancelled else { return }
            state = .failed
        }
    }
}
#endif
