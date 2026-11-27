import SwiftUI

/// 已下载二级页：实时订阅 DownloadService，支持暂停/继续/重试/删除、断网本地播放与底部展开搜索栏。
struct DownloadsListView: View {
    @Environment(AppServices.self) private var services
    @Environment(AppUIState.self) private var uiState
    @Environment(PlayerRouter.self) private var playerRouter

    @State private var items: [DownloadItem] = []
    @State private var searchText = ""

    private var filteredItems: [DownloadItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.key.video.bvid.localizedCaseInsensitiveContains(trimmed)
                || $0.option.title.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        Group {
            if !services.account.state.isAuthenticated {
                ContentUnavailableView {
                    Label("登录后查看已下载", systemImage: "arrow.down.circle")
                } description: {
                    Text("下载内容按当前账号隔离保存")
                } actions: {
                    Button("登录") { uiState.presentAccountSheet() }
                        .buttonStyle(.borderedProminent)
                }
            } else if filteredItems.isEmpty {
                if searchText.isEmpty {
                    ContentUnavailableView("暂无离线下载", systemImage: "arrow.down.circle",
                                           description: Text("在视频详情页中点击「离线下载」即可缓存至本地"))
                } else {
                    ContentUnavailableView.search(text: searchText)
                }
            } else {
                List {
                    ForEach(filteredItems) { item in
                        downloadRow(item)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("删除", systemImage: "trash", role: .destructive) {
                                    Task { await remove(item) }
                                }
                            }
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("已下载")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .libraryBottomSearch(text: $searchText, prompt: "搜索已下载视频")
        .task(id: services.accountGeneration) {
            await services.synchronizeDownloads()
            for await snapshot in await services.downloads.updates() {
                items = snapshot
            }
        }
    }

    private func downloadRow(_ item: DownloadItem) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(.secondarySystemFill))
                Image(systemName: icon(for: item.phase))
                    .font(.title3)
                    .foregroundStyle(color(for: item.phase))
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text(item.option.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(statusText(for: item))
                        .font(.caption)
                        .foregroundStyle(color(for: item.phase))
                }

                if item.phase == .downloading || item.phase == .queued {
                    if let progress = item.progress {
                        ProgressView(value: progress)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                    }
                }
            }

            Spacer(minLength: 8)

            actionControl(for: item)
        }
        .padding(.vertical, 4)
        .contentShape(.rect)
        .onTapGesture {
            if item.phase == .completed {
                Task { await playLocal(item) }
            }
        }
    }

    @ViewBuilder
    private func actionControl(for item: DownloadItem) -> some View {
        switch item.phase {
        case .completed:
            Button {
                Task { await playLocal(item) }
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放")

        case .downloading, .queued:
            Button {
                Task { try? await services.downloads.pause(item.id) }
            } label: {
                Image(systemName: "pause.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("暂停")

        case .paused, .failed:
            Button {
                Task {
                    do {
                        try await services.downloads.resume(item.id)
                    } catch {
                        uiState.showToast(AppUIState.errorMessage(for: error, fallback: "恢复下载失败"))
                    }
                }
            } label: {
                Image(systemName: "arrow.clockwise.circle")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("继续下载")
        }
    }

    private func icon(for phase: DownloadItem.Phase) -> String {
        switch phase {
        case .completed: "checkmark.circle.fill"
        case .downloading: "arrow.down.circle"
        case .queued: "clock"
        case .paused: "pause.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private func color(for phase: DownloadItem.Phase) -> Color {
        switch phase {
        case .completed: .green
        case .downloading: .accentColor
        case .queued: .secondary
        case .paused: .orange
        case .failed: .red
        }
    }

    private func statusText(for item: DownloadItem) -> String {
        switch item.phase {
        case .completed:
            if let bytes = item.option.estimatedBytes, bytes > 0 {
                return "已完成 · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"
            }
            return "已完成"
        case .downloading:
            if let p = item.progress { return "下载中 \(Int((p * 100).rounded()))%" }
            return "下载中..."
        case .queued:
            return "等待下载"
        case .paused:
            return "已暂停"
        case .failed:
            return "下载失败"
        }
    }

    private func playLocal(_ item: DownloadItem) async {
        do {
            let url = try await services.downloads.localPlaybackURL(item.id)
            playerRouter.openLocalDownload(title: item.title, bvid: item.key.video.bvid, url: url)
        } catch {
            uiState.showToast("本地视频文件不可用")
        }
    }

    private func remove(_ item: DownloadItem) async {
        do {
            try await services.downloads.remove(item.id)
        } catch {
            uiState.showToast("删除下载失败")
        }
    }
}
