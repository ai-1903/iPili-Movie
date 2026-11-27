//
//  ReplyDetailSheet.swift
//  iPili
//
//  楼中楼嵌套评论弹窗：默认 Medium Detent，可上拉展开至 Large Detent；
//  独立渲染根评论与子回复层级关系，Large Detent 底部预留评论输入框。
//

import SwiftUI

struct ReplyDetailSheet: View {
    @Environment(AppServices.self) private var services: AppServices?
    @Environment(\.videoRepository) private var repository
    @Environment(\.dismiss) private var dismiss

    let aid: Int
    let rootReply: Reply

    @State private var detent: PresentationDetent = .medium
    @State private var subReplies: [Reply] = []
    @State private var nextPage = 1
    @State private var totalCount: Int = 0
    @State private var isLoading = false
    @State private var isEnd = false
    @State private var loadError = false

    @State private var draftText = ""
    @State private var showLoginAlert = false

    var body: some View {
        let visible = services?.settings.visibleReplies(subReplies) ?? subReplies
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // 1. 根评论区域
                    if services?.settings.blocks(rootReply.member.uname, in: .comments) != true {
                        rootReplyCard
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                    }

                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 6)

                    // 2. 子回复标题栏
                    HStack {
                        Text(totalCount > 0 ? "全部回复（\(totalCount)）" : "全部回复")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                    // 3. 嵌套子回复列表（带左侧层级指示线）
                    if loadError && subReplies.isEmpty {
                        VStack(spacing: 10) {
                            Text("加载回复失败")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.7))
                            Button("重试") {
                                Task { await loadFirstPage() }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 32)
                    } else if isLoading && subReplies.isEmpty {
                        ProgressView("加载回复中...")
                            .tint(.white)
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                    } else if visible.isEmpty && !isEnd {
                        Button("加载更多回复") { Task { await loadMore() } }
                            .padding(.vertical, 24)
                    } else if visible.isEmpty {
                        Text("暂无更多回复")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.5))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                    } else {
                        ForEach(visible) { item in
                            nestedReplyRow(item)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .onAppear {
                                    if item.id == visible.last?.id && !isEnd {
                                        Task { await loadMore() }
                                    }
                                }
                            Divider()
                                .overlay(Color.white.opacity(0.08))
                                .padding(.leading, 68)
                        }

                        if isLoading {
                            ProgressView("加载更多...")
                                .tint(.white)
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        } else if isEnd {
                            Text("已显示全部回复")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.4))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                    }
                }
            }
            .background(Color(.systemBackground))
            .navigationTitle("评论详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("关闭")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if detent == .large {
                    commentInputBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.25), value: detent)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        .task(id: rootReply.rpid) {
            await loadFirstPage()
        }
        .alert("发表回复", isPresented: $showLoginAlert) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("登录后即可发表评论与回复，该功能将在后续阶段接入。")
        }
    }

    private var rootReplyCard: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(assetName: rootReply.member.avatar, size: 40)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(rootReply.member.uname)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(rootReply.postedAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.55))
                }

                Text(rootReply.content.message)
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.95))
                    .multilineTextAlignment(.leading)

                HStack(spacing: 12) {
                    if rootReply.like > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "heart")
                            Text(Format.count(rootReply.like))
                        }
                    }
                    if let location = rootReply.location, !location.isEmpty {
                        Text(location)
                    }
                }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private func nestedReplyRow(_ item: Reply) -> some View {
        HStack(alignment: .top, spacing: 10) {
            // 层级缩进竖线
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.18))
                .frame(width: 2)
                .padding(.leading, 8)
                .padding(.vertical, 2)

            AvatarView(assetName: item.member.avatar, size: 30)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.member.uname)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(item.postedAt, format: .relative(presentation: .named))
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                }

                Text(item.content.message)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.88))
                    .multilineTextAlignment(.leading)

                HStack(spacing: 12) {
                    if item.like > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "heart")
                            Text(Format.count(item.like))
                        }
                    }
                    if let location = item.location, !location.isEmpty {
                        Text(location)
                    }
                }
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.45))
                .padding(.top, 2)
            }
        }
    }

    /// Large Detent 底部预留评论输入区域。
    private var commentInputBar: some View {
        VStack(spacing: 0) {
            Divider().overlay(Color.white.opacity(0.14))
            HStack(spacing: 10) {
                TextField("回复 @\(rootReply.member.uname)...", text: $draftText)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.1), in: .capsule)
                    .submitLabel(.send)
                    .onSubmit { submitDraft() }

                Button {
                    submitDraft()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                         ? Color.white.opacity(0.3)
                                         : Color.accentColor)
                }
                .disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("发送回复")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }

    private func submitDraft() {
        guard !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        showLoginAlert = true
    }

    private func loadFirstPage() async {
        loadError = false
        subReplies = rootReply.previewReplies
        totalCount = max(rootReply.subReplyCount, rootReply.previewReplies.count)
        nextPage = 1
        isEnd = false
        isLoading = true
        defer { isLoading = false }

        do {
            let page = try await repository.subReplies(aid: aid, rootRPID: rootReply.rpid, page: 1)
            subReplies = page.items
            nextPage = page.next
            isEnd = page.isEnd
            if let count = page.allCount {
                totalCount = count
            }
        } catch {
            if subReplies.isEmpty {
                loadError = true
            }
        }
    }

    private func loadMore() async {
        guard !isLoading, !isEnd else { return }
        isLoading = true
        defer { isLoading = false }
        if let page = try? await repository.subReplies(aid: aid, rootRPID: rootReply.rpid, page: nextPage) {
            let existingIDs = Set(subReplies.map(\.id))
            let fresh = page.items.filter { !existingIDs.contains($0.id) }
            subReplies.append(contentsOf: fresh)
            nextPage = page.next
            isEnd = page.isEnd || fresh.isEmpty
            if let count = page.allCount {
                totalCount = count
            }
        }
    }
}
