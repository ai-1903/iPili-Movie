//
//  ImageLightboxView.swift
//  iPili
//
//  原生图片灯箱（iOS/iPadOS 通过 UIViewControllerRepresentable 包装 QLPreviewController + 自定义 Menu 按钮）
//  与全应用统一的相册保存工具（PHPhotoLibrary）。
//

import Photos
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import QuickLook
import UIKit
#endif

struct ImageLightboxPayload: Identifiable, Hashable {
    let id = UUID()
    let urls: [URL]
    let initialIndex: Int
}

// MARK: - 统一相册保存服务（直接写入系统「照片」iPili 相册）

enum PhotoLibrarySaver {
    struct SaveResult: Sendable {
        let savedCount: Int
        let failedCount: Int
        let message: String
    }

    static func saveImages(from urls: [URL], singleSuccessMessage: String = "已保存到相册") async -> SaveResult {
        guard !urls.isEmpty else {
            return SaveResult(savedCount: 0, failedCount: 0, message: "暂无可保存的图片")
        }

        let authorization = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard authorization == .authorized || authorization == .limited else {
            return SaveResult(savedCount: 0, failedCount: urls.count, message: "保存图片需要照片权限，请在系统设置中开启")
        }

        var downloaded: [Data] = []
        downloaded.reserveCapacity(urls.count)
        for url in urls {
            if let data = await ImageDownloader.downloadData(from: url) {
                downloaded.append(data)
            }
        }
        guard !downloaded.isEmpty else {
            return SaveResult(savedCount: 0, failedCount: urls.count, message: "下载图片失败")
        }

        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", "iPili")
        let album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
        let originals = downloaded

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let collection: PHAssetCollectionChangeRequest?
                if let album {
                    collection = PHAssetCollectionChangeRequest(for: album)
                } else {
                    collection = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "iPili")
                }
                let placeholders = originals.compactMap { data -> PHObjectPlaceholder? in
                    let creation = PHAssetCreationRequest.forAsset()
                    creation.addResource(with: .photo, data: data, options: nil)
                    return creation.placeholderForCreatedAsset
                }
                collection?.addAssets(placeholders as NSArray)
            }
            let failed = urls.count - originals.count
            let msg: String
            if failed == 0 {
                msg = urls.count == 1 ? singleSuccessMessage : "已保存全部 \(Format.count(originals.count)) 张图片到相册"
            } else {
                msg = "已保存 \(Format.count(originals.count)) 张，\(Format.count(failed)) 张下载失败"
            }
            return SaveResult(savedCount: originals.count, failedCount: failed, message: msg)
        } catch {
            return SaveResult(savedCount: 0, failedCount: urls.count, message: "保存到相册失败")
        }
    }
}

// MARK: - 图片灯箱视图

struct ImageLightboxView: View {
    @Environment(\.dismiss) private var dismiss

    let payload: ImageLightboxPayload
    var onPageChange: ((Int) -> Void)?
    var onClose: (() -> Void)?

    @State private var statusBanner: String?

    init(
        payload: ImageLightboxPayload,
        onPageChange: ((Int) -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.payload = payload
        self.onPageChange = onPageChange
        self.onClose = onClose
    }

    var body: some View {
        #if os(iOS)
        ZStack(alignment: .top) {
            QLImageLightboxRepresentable(
                payload: payload,
                onPageChange: onPageChange,
                onClose: { close() },
                onStatusMessage: { showStatus($0) }
            )
            .ignoresSafeArea()

            if let statusBanner {
                Text(statusBanner)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: .capsule)
                    .padding(.top, 64)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(.dark)
        #else
        MacFallbackLightboxView(payload: payload, onClose: close)
        #endif
    }

    private func close() {
        if let onClose { onClose() } else { dismiss() }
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

#if os(iOS)
/// 使用原生 `QLPreviewController` 包装的灯箱控制器，注入自定义 Menu 按钮（保存当前/保存全部/系统分享）与关闭按钮。
private struct QLImageLightboxRepresentable: UIViewControllerRepresentable {
    let payload: ImageLightboxPayload
    var onPageChange: ((Int) -> Void)?
    let onClose: () -> Void
    let onStatusMessage: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            payload: payload,
            onPageChange: onPageChange,
            onClose: onClose,
            onStatusMessage: onStatusMessage
        )
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let preview = CustomQLPreviewController()
        preview.dataSource = context.coordinator
        preview.delegate = context.coordinator
        preview.onInstallBarButtons = { [weak coordinator = context.coordinator] vc in
            coordinator?.installNavigationButtons(on: vc)
        }
        context.coordinator.previewController = preview
        context.coordinator.installNavigationButtons(on: preview)

        let nav = UINavigationController(rootViewController: preview)
        nav.overrideUserInterfaceStyle = .dark
        nav.view.backgroundColor = .black
        context.coordinator.navigationController = nav
        context.coordinator.startLoadingFiles()
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    /// 子类化 QLPreviewController，在每次 `viewWillAppear` / `viewDidAppear` 时保底注入自定义按钮（防止 QuickLook 重置导航栏）。
    private final class CustomQLPreviewController: QLPreviewController {
        var onInstallBarButtons: ((QLPreviewController) -> Void)?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            onInstallBarButtons?(self)
        }

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            onInstallBarButtons?(self)
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            onInstallBarButtons?(self)
        }
    }

    private final class PreviewFileItem: NSObject, QLPreviewItem {
        let previewItemURL: URL?
        let previewItemTitle: String?

        init(url: URL, title: String) {
            self.previewItemURL = url
            self.previewItemTitle = title
        }
    }

    @MainActor
    final class Coordinator: NSObject, QLPreviewControllerDataSource, QLPreviewControllerDelegate {
        let payload: ImageLightboxPayload
        let onPageChange: ((Int) -> Void)?
        let onClose: () -> Void
        let onStatusMessage: (String) -> Void

        weak var previewController: QLPreviewController?
        weak var navigationController: UINavigationController?

        private let tempDir: URL
        private var localFiles: [Int: URL] = [:]
        private var orderedReadyIndices: [Int] = []
        private var loadTask: Task<Void, Never>?
        private var isSaving = false
        private weak var spinnerView: UIActivityIndicatorView?

        init(
            payload: ImageLightboxPayload,
            onPageChange: ((Int) -> Void)?,
            onClose: @escaping () -> Void,
            onStatusMessage: @escaping (String) -> Void
        ) {
            self.payload = payload
            self.onPageChange = onPageChange
            self.onClose = onClose
            self.onStatusMessage = onStatusMessage
            self.tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("iPiliQuickLook_\(payload.id.uuidString)", isDirectory: true)
            super.init()
        }

        deinit {
            loadTask?.cancel()
            try? FileManager.default.removeItem(at: tempDir)
        }

        func installNavigationButtons(on vc: QLPreviewController) {
            let closeItem = UIBarButtonItem(
                barButtonSystemItem: .close,
                target: self,
                action: #selector(handleClose)
            )
            let menuItem = UIBarButtonItem(
                image: UIImage(systemName: "ellipsis.circle"),
                menu: buildActionMenu()
            )
            vc.navigationItem.leftBarButtonItem = closeItem
            vc.navigationItem.rightBarButtonItems = [menuItem]
            vc.additionalSafeAreaInsets = .zero
        }

        private func buildActionMenu() -> UIMenu {
            var actions: [UIAction] = [
                UIAction(
                    title: "保存图片",
                    image: UIImage(systemName: "square.and.arrow.down")
                ) { [weak self] _ in
                    self?.saveCurrentImage()
                }
            ]

            if payload.urls.count > 1 {
                actions.append(
                    UIAction(
                        title: "保存全部图片（\(Format.count(payload.urls.count)) 张）",
                        image: UIImage(systemName: "square.and.arrow.down.on.square")
                    ) { [weak self] _ in
                        self?.saveAllImages()
                    }
                )
            }

            actions.append(
                UIAction(
                    title: "系统分享",
                    image: UIImage(systemName: "square.and.arrow.up")
                ) { [weak self] _ in
                    self?.shareCurrentImage()
                }
            )

            return UIMenu(children: actions)
        }

        @objc private func handleClose() {
            loadTask?.cancel()
            onClose()
        }

        func startLoadingFiles() {
            guard !payload.urls.isEmpty else { return }
            showSpinnerIfNeeded()

            let initial = max(0, min(payload.initialIndex, payload.urls.count - 1))
            let urls = payload.urls
            let dir = tempDir

            loadTask = Task { [weak self] in
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

                // 先下载当前选中图，尽快呈现
                if let firstLocal = await Self.downloadToLocal(url: urls[initial], index: initial, dir: dir) {
                    guard !Task.isCancelled else { return }
                    self?.registerLoadedFile(index: initial, fileURL: firstLocal, selectIndex: initial)
                }

                // 并发加载其余图片
                await withTaskGroup(of: (Int, URL?).self) { group in
                    for idx in urls.indices where idx != initial {
                        group.addTask {
                            let file = await Self.downloadToLocal(url: urls[idx], index: idx, dir: dir)
                            return (idx, file)
                        }
                    }
                    for await (idx, file) in group {
                        guard !Task.isCancelled else { return }
                        if let file {
                            self?.registerLoadedFile(index: idx, fileURL: file, selectIndex: nil)
                        }
                    }
                }
                self?.hideSpinner()
            }
        }

        private func registerLoadedFile(index: Int, fileURL: URL, selectIndex: Int?) {
            let currentOriginalIndex = currentPayloadIndex()
            localFiles[index] = fileURL
            orderedReadyIndices = localFiles.keys.sorted()
            hideSpinner()

            guard let previewController else { return }
            previewController.reloadData()
            let targetOriginal = selectIndex ?? currentOriginalIndex ?? index
            if let pos = orderedReadyIndices.firstIndex(of: targetOriginal) {
                previewController.currentPreviewItemIndex = pos
            }
            previewController.refreshCurrentPreviewItem()
            installNavigationButtons(on: previewController)
        }

        private func currentPayloadIndex() -> Int? {
            guard let previewController else { return nil }
            let idx = previewController.currentPreviewItemIndex
            guard orderedReadyIndices.indices.contains(idx) else { return nil }
            return orderedReadyIndices[idx]
        }

        private func saveCurrentImage() {
            guard !isSaving else { return }
            let idx = currentPayloadIndex() ?? max(0, min(payload.initialIndex, payload.urls.count - 1))
            guard payload.urls.indices.contains(idx) else { return }
            let url = payload.urls[idx]
            isSaving = true
            onStatusMessage("正在保存到相册…")
            Task { [weak self] in
                let result = await PhotoLibrarySaver.saveImages(from: [url], singleSuccessMessage: "已保存到相册")
                self?.isSaving = false
                self?.onStatusMessage(result.message)
            }
        }

        private func saveAllImages() {
            guard !isSaving else { return }
            isSaving = true
            onStatusMessage("正在保存全部图片…")
            Task { [weak self] in
                guard let self else { return }
                let result = await PhotoLibrarySaver.saveImages(from: self.payload.urls)
                self.isSaving = false
                self.onStatusMessage(result.message)
            }
        }

        private func shareCurrentImage() {
            let idx = currentPayloadIndex() ?? max(0, min(payload.initialIndex, payload.urls.count - 1))
            guard payload.urls.indices.contains(idx) else { return }
            let item: Any = localFiles[idx] ?? payload.urls[idx]
            let activity = UIActivityViewController(activityItems: [item], applicationActivities: nil)
            if let popover = activity.popoverPresentationController,
               let barItem = previewController?.navigationItem.rightBarButtonItems?.first {
                popover.barButtonItem = barItem
            }
            (previewController ?? navigationController)?.present(activity, animated: true)
        }

        private func showSpinnerIfNeeded() {
            guard spinnerView == nil, let host = previewController?.view else { return }
            let indicator = UIActivityIndicatorView(style: .large)
            indicator.color = .white
            indicator.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(indicator)
            NSLayoutConstraint.activate([
                indicator.centerXAnchor.constraint(equalTo: host.centerXAnchor),
                indicator.centerYAnchor.constraint(equalTo: host.centerYAnchor),
            ])
            indicator.startAnimating()
            spinnerView = indicator
        }

        private func hideSpinner() {
            spinnerView?.stopAnimating()
            spinnerView?.removeFromSuperview()
            spinnerView = nil
        }

        // MARK: QLPreviewControllerDataSource & Delegate

        nonisolated func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            MainActor.assumeIsolated {
                orderedReadyIndices.count
            }
        }

        nonisolated func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            MainActor.assumeIsolated {
                let originalIdx = orderedReadyIndices[index]
                let fileURL = localFiles[originalIdx]!
                let title = payload.urls.count > 1 ? "\(Format.count(originalIdx + 1)) / \(Format.count(payload.urls.count))" : "图片预览"
                return PreviewFileItem(url: fileURL, title: title)
            }
        }

        nonisolated func previewControllerDidDismiss(_ controller: QLPreviewController) {
            Task { @MainActor [weak self] in
                self?.onClose()
            }
        }

        private nonisolated static func downloadToLocal(url: URL, index: Int, dir: URL) async -> URL? {
            guard let data = await ImageDownloader.downloadData(from: url) else { return nil }
            let rawExt = inferFileExtension(data: data, url: url)
            // QLPreviewController 在部分系统/模拟器下无法直接渲染 webp，统一转为 jpeg 保证 100% 稳定显示
            let finalData: Data
            let finalExt: String
            if rawExt == "webp" || rawExt == "heic" {
                if let image = UIImage(data: data), let jpeg = image.jpegData(compressionQuality: 0.94) {
                    finalData = jpeg
                    finalExt = "jpg"
                } else {
                    finalData = data
                    finalExt = rawExt
                }
            } else {
                finalData = data
                finalExt = rawExt
            }
            let dest = dir.appendingPathComponent("image_\(index).\(finalExt)")
            do {
                try finalData.write(to: dest, options: .atomic)
                return dest
            } catch {
                return nil
            }
        }

        private nonisolated static func inferFileExtension(data: Data, url: URL) -> String {
            let bytes = [UInt8](data.prefix(12))
            if bytes.count >= 3, bytes[0] == 0xFF, bytes[1] == 0xD8, bytes[2] == 0xFF { return "jpg" }
            if bytes.count >= 4, bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 { return "png" }
            if bytes.count >= 3, bytes[0] == 0x47, bytes[1] == 0x49, bytes[2] == 0x46 { return "gif" }
            if bytes.count >= 12,
               bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46,
               bytes[8] == 0x57, bytes[9] == 0x45, bytes[10] == 0x42, bytes[11] == 0x50 {
                return "webp"
            }
            let pathExt = url.pathExtension.lowercased()
            if ["jpg", "jpeg", "png", "gif", "webp", "heic"].contains(pathExt) {
                return pathExt
            }
            return "jpg"
        }
    }
}
#else
private struct MacFallbackLightboxView: View {
    let payload: ImageLightboxPayload
    let onClose: () -> Void
    @State private var currentIndex = 0

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if payload.urls.indices.contains(currentIndex) {
                BilibiliImage(source: payload.urls[currentIndex].absoluteString) {
                    ProgressView().tint(.white)
                }
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white)
                    .padding(16)
            }
            .buttonStyle(.plain)
        }
        .onAppear {
            currentIndex = max(0, min(payload.initialIndex, max(0, payload.urls.count - 1)))
        }
    }
}
#endif

// MARK: - 统一全屏灯箱修饰器（替代局部 overlay，避免被当前 UI 遮挡或挤占）

extension View {
    func imageLightboxSource(_ url: URL) -> some View {
        self
    }

    func imageLightbox(item: Binding<ImageLightboxPayload?>) -> some View {
        #if os(iOS)
        self.fullScreenCover(item: item) { payload in
            ImageLightboxView(payload: payload)
        }
        #else
        self.sheet(item: item) { payload in
            ImageLightboxView(payload: payload)
        }
        #endif
    }
}
