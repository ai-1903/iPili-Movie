//
//  CommentsView.swift
//  iPili
//
//  只读评论列表；发表评论留到登录阶段。
//

import SwiftUI

struct CommentsView: View {
    let videoID: Video.ID
    @Environment(\.videoRepository) private var repository
    @State private var state: LoadState<[Comment]> = .loading

    var body: some View {
        LoadableContent(state: state, retry: { Task { await load() } }) { comments in
            CommentList(comments: comments)
        }
        .navigationTitle("评论")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: videoID) { await load() }
    }

    private func load() async {
        state = .loading
        do { state = .loaded(try await repository.comments(forVideoID: videoID)) }
        catch { state = .failed }
    }
}

struct CommentList: View {
    let comments: [Comment]

    var body: some View {
        if comments.isEmpty {
            ContentUnavailableView("暂无评论", systemImage: "text.bubble",
                                   description: Text("这个视频还没有评论"))
        } else {
            List(comments) { CommentRow(comment: $0) }
                .listStyle(.plain)
        }
    }
}

struct CommentRow: View {
    let comment: Comment

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(assetName: comment.author.avatarAsset, size: 36)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(comment.author.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(comment.postedAt, format: .relative(presentation: .named))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(comment.body).font(.body)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

#Preview("评论") { NavigationStack { CommentList(comments: SampleData.comments["v1"] ?? []) } }
#Preview("空状态") { NavigationStack { CommentList(comments: []) } }
