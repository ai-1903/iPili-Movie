//
//  ImageLightboxView.swift
//  iPili
//
//  图片灯箱、照片相册保存和全局封面导出。
//

import Photos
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
    var onPageChange: ((Int) -> Void)?
    var onClose: (() -> Void)?

    @State private var currentIndex: Int
    @State private var dragOffset: CGFloat = 0
    @State private var isSaving = false
    @State private var statusBanner: String?

    init(
        payload: ImageLightboxPayload,
        onPageChange: ((Int) -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.onPageChange = onPageChange
        self.onClose = onClose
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
                                Task { await save([url]) }
                            } label: {
                                Label("保存图片", systemImage: "square.and.arrow.down")
                            }

                            if payload.urls.count > 1 {
                                Button {
                                    Task { await save(payload.urls) }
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
                            close()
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
                                Task { await save([url]) }
                            } label: {
                                Label("保存图片", systemImage: "square.and.arrow.down")
                            }
                        }
                        if payload.urls.count > 1 {
                            Button {
                                Task { await save(payload.urls) }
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
                        close()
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
        .environment(\.colorScheme, .dark)
        .onChange(of: currentIndex) { _, index in onPageChange?(index) }
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
    }

    private func save(_ urls: [URL]) async {
        guard !isSaving else { return }
        isSaving = true
        defer { isSaving = false }

        let authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard authorization == .authorized || authorization == .limited else {
            showStatus("保存到 iPili 相册需要照片读写权限")
            return
        }
        showStatus("正在获取原图…")
        var images: [Data] = []
        for url in urls {
            if let data = await ImageDownloader.downloadData(from: url) { images.append(data) }
        }
        guard !images.isEmpty else {
            showStatus("下载图片失败")
            return
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", "iPili")
        let album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
        let originals = images
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let collection: PHAssetCollectionChangeRequest?
                if let album {
                    collection = PHAssetCollectionChangeRequest(for: album)
                } else {
                    collection = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "iPili")
                }
                guard let collection else { return }
                let placeholders = originals.compactMap { data in
                    let creation = PHAssetCreationRequest.forAsset()
                    creation.addResource(with: .photo, data: data, options: nil)
                    return creation.placeholderForCreatedAsset
                }
                collection.addAssets(placeholders as NSArray)
            }
            let failed = urls.count - originals.count
            showStatus(failed == 0 ? "已保存到 iPili 相册" : "已保存 \(originals.count) 张，\(failed) 张下载失败")
        } catch {
            showStatus("保存到 iPili 相册失败")
        }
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

private struct LightboxSourceFrames: PreferenceKey {
    static let defaultValue: [URL: CGRect] = [:]

    static func reduce(value: inout [URL: CGRect], nextValue: () -> [URL: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    func imageLightboxSource(_ url: URL) -> some View {
        background {
            GeometryReader { geometry in
                Color.clear.preference(key: LightboxSourceFrames.self, value: [url: geometry.frame(in: .global)])
            }
        }
    }

    func imageLightbox(item: Binding<ImageLightboxPayload?>) -> some View {
        modifier(InlineImageLightbox(item: item))
    }
}

private struct InlineImageLightbox: ViewModifier {
    @Binding var item: ImageLightboxPayload?
    @State private var sources: [URL: CGRect] = [:]

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(LightboxSourceFrames.self) { sources = $0 }
            .accessibilityHidden(item != nil)
            .overlay {
                if let item {
                    InlineImageLightboxPresentation(payload: item, sources: sources) {
                        self.item = nil
                    }
                    .id(item.id)
                    .ignoresSafeArea()
                }
            }
    }
}

private struct InlineImageLightboxPresentation: View {
    let payload: ImageLightboxPayload
    let sources: [URL: CGRect]
    let onClose: () -> Void
    @State private var activePage: Int?
    @State private var expanded = false
    @State private var closing = false

    var body: some View {
        GeometryReader { geometry in
            let bounds = geometry.frame(in: .global)
            let index = activePage ?? payload.initialIndex
            let source = payload.urls.indices.contains(index) ? sources[payload.urls[index]] : nil
            ImageLightboxView(payload: payload, onPageChange: { activePage = $0 }) {
                guard !closing else { return }
                closing = true
                withAnimation(.easeInOut(duration: 0.22), completionCriteria: .logicallyComplete) {
                    expanded = false
                } completion: {
                    onClose()
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .scaleEffect(
                x: expanded ? 1 : (source?.width ?? bounds.width) / max(1, bounds.width),
                y: expanded ? 1 : (source?.height ?? bounds.height) / max(1, bounds.height)
            )
            .offset(
                x: expanded ? 0 : (source?.midX ?? bounds.midX) - bounds.midX,
                y: expanded ? 0 : (source?.midY ?? bounds.midY) - bounds.midY
            )
            .opacity(expanded ? 1 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.24)) { expanded = true }
            }
        }
    }
}
