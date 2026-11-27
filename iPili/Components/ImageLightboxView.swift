//
//  ImageLightboxView.swift
//  iPili
//
//  全屏 SwiftUI 图片灯箱（支持多图翻页、缩放、下滑关闭，长按「保存图片 / 保存全部图片」
//  通过系统文件导出实现，不额外申请相册权限）及全局封面保存工具。
//

import SwiftUI
import UniformTypeIdentifiers

struct ImageLightboxPayload: Identifiable, Hashable {
    let id = UUID()
    let urls: [URL]
    let initialIndex: Int
}

struct ExportableImageDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.jpeg, .png, .image] }
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ImageLightboxView: View {
    @Environment(\.dismiss) private var dismiss

    let payload: ImageLightboxPayload

    @State private var currentIndex: Int
    @State private var dragOffset: CGFloat = 0
    @State private var exportDoc: ExportableImageDocument?
    @State private var exportFilename = "iPili_image.jpg"
    @State private var showFileExporter = false
    @State private var exportAllQueue: [URL] = []
    @State private var statusBanner: String?

    init(payload: ImageLightboxPayload) {
        self.payload = payload
        let clamped = max(0, min(payload.initialIndex, max(0, payload.urls.count - 1)))
        self._currentIndex = State(initialValue: clamped)
    }

    var body: some View {
        ZStack {
            Color.black
                .opacity(max(0.25, 1.0 - abs(dragOffset) / 360.0))
                .ignoresSafeArea()

            TabView(selection: $currentIndex) {
                ForEach(Array(payload.urls.enumerated()), id: \.offset) { idx, url in
                    ZoomableImagePage(url: url)
                        .tag(idx)
                        .contextMenu {
                            Button {
                                Task { await prepareExport(url: url, index: idx) }
                            } label: {
                                Label("保存图片", systemImage: "square.and.arrow.down")
                            }

                            if payload.urls.count > 1 {
                                Button {
                                    exportAllQueue = payload.urls
                                    Task { await exportNextInQueue() }
                                } label: {
                                    Label("保存全部图片（\(payload.urls.count) 张）", systemImage: "square.and.arrow.down.on.square")
                                }
                            }

                            ShareLink(item: url) {
                                Label("系统分享", systemImage: "square.and.arrow.up")
                            }
                        }
                }
            }
            #if os(iOS)
            .tabViewStyle(.page(indexDisplayMode: payload.urls.count > 1 ? .automatic : .never))
            #endif
            .offset(y: dragOffset)
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onChanged { value in
                        guard abs(value.translation.height) > abs(value.translation.width) else { return }
                        dragOffset = value.translation.height
                    }
                    .onEnded { value in
                        if abs(value.translation.height) > 120 {
                            dismiss()
                        } else {
                            withAnimation(.snappy) { dragOffset = 0 }
                        }
                    }
            )

            // 顶部控制栏
            VStack {
                HStack {
                    if payload.urls.count > 1 {
                        Text("\(currentIndex + 1) / \(payload.urls.count)")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .glassEffect(.regular, in: .capsule)
                    }
                    Spacer()
                    Menu {
                        if payload.urls.indices.contains(currentIndex) {
                            let url = payload.urls[currentIndex]
                            Button {
                                Task { await prepareExport(url: url, index: currentIndex) }
                            } label: {
                                Label("保存图片", systemImage: "square.and.arrow.down")
                            }
                        }
                        if payload.urls.count > 1 {
                            Button {
                                exportAllQueue = payload.urls
                                Task { await exportNextInQueue() }
                            } label: {
                                Label("保存全部图片", systemImage: "square.and.arrow.down.on.square")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                    }
                    .glassEffect(.regular.interactive(), in: .circle)

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                if let statusBanner {
                    Text(statusBanner)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: .capsule)
                        .padding(.top, 8)
                }

                Spacer()
            }
        }
        .preferredColorScheme(.dark)
        .fileExporter(
            isPresented: $showFileExporter,
            document: exportDoc,
            contentType: .jpeg,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success:
                showStatus("已保存到文件")
            case .failure:
                showStatus("已取消保存")
            }
            if !exportAllQueue.isEmpty {
                Task { await exportNextInQueue() }
            }
        }
    }

    private func prepareExport(url: URL, index: Int) async {
        showStatus("正在获取原图...")
        guard let data = await ImageDownloader.downloadData(from: url) else {
            showStatus("下载图片失败")
            return
        }
        exportFilename = "iPili_\(Int(Date().timeIntervalSince1970))_\(index + 1).jpg"
        exportDoc = ExportableImageDocument(data: data)
        showFileExporter = true
    }

    private func exportNextInQueue() async {
        guard !exportAllQueue.isEmpty else { return }
        let next = exportAllQueue.removeFirst()
        let idx = payload.urls.count - exportAllQueue.count
        await prepareExport(url: next, index: idx)
    }

    private func showStatus(_ text: String) {
        withAnimation(.snappy) { statusBanner = text }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.snappy) {
                if statusBanner == text { statusBanner = nil }
            }
        }
    }
}

private struct ZoomableImagePage: View {
    let url: URL
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0

    var body: some View {
        GeometryReader { geo in
            BilibiliImage(source: url.absoluteString) {
                ProgressView()
                    .tint(.white)
            }
            .aspectRatio(contentMode: .fit)
            .frame(width: geo.size.width, height: geo.size.height)
            .scaleEffect(scale)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        scale = max(1.0, min(4.0, lastScale * value.magnification))
                    }
                    .onEnded { _ in
                        lastScale = scale
                        if scale < 1.05 {
                            withAnimation(.snappy) {
                                scale = 1.0
                                lastScale = 1.0
                            }
                        }
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.snappy) {
                    if scale > 1.2 {
                        scale = 1.0
                        lastScale = 1.0
                    } else {
                        scale = 2.2
                        lastScale = 2.2
                    }
                }
            }
        }
    }
}

nonisolated enum ImageDownloader {
    static func downloadData(from url: URL) async -> Data? {
        var req = URLRequest(url: url)
        req.setValue(BilibiliConstants.referer, forHTTPHeaderField: "Referer")
        req.setValue(BilibiliConstants.pcUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: req),
              (response as? HTTPURLResponse)?.statusCode == 200,
              !data.isEmpty else { return nil }
        return data
    }
}
