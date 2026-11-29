import SwiftUI

@MainActor
@Observable
final class SearchPagination {
    private(set) var state: LoadState<SearchResultPayload> = .loading
    private(set) var nextPage: Int?
    private(set) var failedToLoadMore = false

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var fetchPage: ((Int) async throws -> SearchResultPage)?

    func start(keyword: String, filter: SearchFilterState, repository: any VideoRepository) {
        cancel()
        state = .loading
        nextPage = nil
        failedToLoadMore = false
        guard !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        fetchPage = { page in
            if filter.category == .video,
               let bvid = BilibiliLinkParser.standaloneBVID(in: keyword) {
                let video = try await repository.videoDetail(bvid: bvid)
                return SearchResultPage(payload: .videos([video]), nextPage: nil)
            }
            if repository is SampleVideoRepository, filter.category == .video {
                let videos = try await repository.searchVideos(matching: keyword)
                let result = SearchResultPayload.videos([]).appending(.videos(videos))
                return SearchResultPage(payload: result, nextPage: nil)
            }
            return try await SearchService.shared.searchPage(keyword: keyword, filter: filter, page: page)
        }
        load(page: 1, after: nil)
    }

    var needsInitialLoad: Bool {
        if case .loading = state { return task == nil }
        return false
    }

    func loadMore(page: Int) {
        guard page == nextPage, case .loaded(let payload) = state else { return }
        load(page: page, after: payload)
    }

    func cancel() {
        task?.cancel()
        task = nil
    }

    private func load(page: Int, after previous: SearchResultPayload?) {
        guard task == nil, let fetchPage else { return }
        failedToLoadMore = false
        task = Task { [weak self] in
            do {
                let result = try await fetchPage(page)
                try Task.checkCancellation()
                guard let self else { return }
                self.task = nil
                let merged = previous?.appending(result.payload) ?? result.payload
                self.state = .loaded(merged)
                self.nextPage = result.nextPage
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.task = nil
                if previous == nil {
                    self.state = .failed
                } else {
                    self.failedToLoadMore = true
                }
            }
        }
    }
}

struct SearchPaginationFooter: View {
    let pagination: SearchPagination
    let page: Int

    var body: some View {
        Group {
            if pagination.failedToLoadMore {
                Button("重试加载更多") { pagination.loadMore(page: page) }
            } else {
                ProgressView("加载更多…")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .onAppear {
            if !pagination.failedToLoadMore {
                pagination.loadMore(page: page)
            }
        }
    }
}
