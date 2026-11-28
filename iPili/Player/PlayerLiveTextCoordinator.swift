#if os(iOS)
import AVFoundation
import UIKit
import VisionKit

@MainActor
final class PlayerLiveTextCoordinator: NSObject, ImageAnalysisInteractionDelegate {
    let view = UIView()
    private let interaction = ImageAnalysisInteraction()
    private let analyzer = ImageAnalyzer()
    private weak var controller: PlayerController?
    private weak var layer: AVPlayerLayer?
    private weak var item: AVPlayerItem?
    private var output: AVPlayerItemVideoOutput?
    private var readyObservation: NSKeyValueObservation?
    private var rectObservation: NSKeyValueObservation?
    private var task: Task<Void, Never>?
    private var attempted = false
    private var imageRect = CGRect.zero
    private var visibleRect = CGRect.zero

    override init() {
        super.init()
        interaction.delegate = self
        interaction.allowLongPressForDataDetectorsInTextMode = true
        view.clipsToBounds = true
    }

    func bind(controller: PlayerController, layer: AVPlayerLayer) {
        if self.controller !== controller || self.layer !== layer {
            detach()
            self.controller = controller
            self.layer = layer
            controller.onLiveTextStateChanged = { [weak self] in self?.refresh() }
            readyObservation = layer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] _, _ in
                guard let self else { return }
                Task { @MainActor [weak self] in self?.refresh() }
            }
            rectObservation = layer.observe(\.videoRect, options: [.new]) { [weak self] _, _ in
                guard let self else { return }
                Task { @MainActor [weak self] in self?.refresh() }
            }
        }
        refresh()
    }

    func detach() {
        clear()
        stopOutput()
        readyObservation = nil
        rectObservation = nil
        controller = nil
        layer = nil
    }

    func refresh() {
        updateGeometry()
        let currentItem = controller?.isPiPActive == false ? controller?.player.currentItem : nil
        if item !== currentItem {
            clear()
            stopOutput()
            if let currentItem {
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
                currentItem.add(output)
                self.item = currentItem
                self.output = output
            }
        }

        guard canAnalyze, let layer, let item, let output else {
            clear()
            return
        }
        guard task == nil, !attempted else { return }
        let time = item.currentTime()
        guard time.isNumeric else { return }
        attempted = true
        let analyzer = self.analyzer
        task = Task { [weak self] in
            let analysis = await Self.analyzeFrame(
                analyzer: analyzer, layer: layer, item: item, output: output, time: time
            )
            let cancelled = Task.isCancelled
            guard let self else { return }
            self.task = nil
            if cancelled {
                self.refresh()
                return
            }
            guard self.canAnalyze, self.item === item else { return }
            guard CMTimeCompare(item.currentTime(), time) == 0 else {
                self.attempted = false
                self.refresh()
                return
            }
            guard let analysis else { return }
            self.view.addInteraction(self.interaction)
            self.interaction.analysis = analysis
            self.interaction.preferredInteractionTypes = .automatic
            self.interaction.setContentsRectNeedsUpdate()
        }
    }

    private var canAnalyze: Bool {
        controller?.canAnalyzePausedFrame == true && layer?.isReadyForDisplay == true
            && view.window != nil && !visibleRect.isEmpty
    }

    private func stopOutput() {
        if let output { item?.remove(output) }
        output = nil
        item = nil
    }

    private func clear() {
        task?.cancel()
        attempted = false
        guard interaction.analysis != nil else { return }
        interaction.resetTextSelection()
        interaction.selectableItemsHighlighted = false
        interaction.preferredInteractionTypes = []
        interaction.analysis = nil
        view.removeInteraction(interaction)
    }

    private func updateGeometry() {
        let rect: CGRect
        if let layer, layer.superlayer != nil, view.superview != nil {
            rect = layer.convert(layer.videoRect, to: view.layer)
        } else {
            rect = .zero
        }
        visibleRect = rect.intersection(view.bounds)
        let normalized = Self.normalizedContentRect(rect, in: view.bounds)
        if normalized != imageRect {
            imageRect = normalized
            interaction.setContentsRectNeedsUpdate()
        }
    }

    nonisolated static func normalizedContentRect(_ rect: CGRect, in bounds: CGRect) -> CGRect {
        guard !rect.isEmpty, !bounds.isEmpty else { return .zero }
        return CGRect(
            x: (rect.minX - bounds.minX) / bounds.width,
            y: (rect.minY - bounds.minY) / bounds.height,
            width: rect.width / bounds.width,
            height: rect.height / bounds.height
        )
    }

    func contentsRect(for interaction: ImageAnalysisInteraction) -> CGRect { imageRect }

    func setSupplementaryInsets(_ insets: UIEdgeInsets) {
        if interaction.supplementaryInterfaceContentInsets != insets {
            interaction.supplementaryInterfaceContentInsets = insets
        }
    }

    func ownsTouch(at point: CGPoint) -> Bool {
        guard interaction.analysis != nil, canAnalyze else { return false }
        if interaction.hasSupplementaryInterface(at: point) { return true }
        guard visibleRect.contains(point) else { return false }
        return interaction.hasActiveTextSelection || interaction.hasInteractiveItem(at: point)
            || interaction.hasText(at: point) || interaction.hasDataDetector(at: point)
    }

    func interaction(_ interaction: ImageAnalysisInteraction, shouldBeginAt point: CGPoint,
                     for interactionType: ImageAnalysisInteraction.InteractionTypes) -> Bool {
        canAnalyze && (visibleRect.contains(point) || interaction.hasSupplementaryInterface(at: point))
    }

    private static func analyzeFrame(analyzer: ImageAnalyzer, layer: AVPlayerLayer, item: AVPlayerItem,
                                     output: AVPlayerItemVideoOutput, time: CMTime) async -> ImageAnalysis? {
        do {
            let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
            // Give the layer a display update after a seek or pause before sampling it.
            try await Task.sleep(for: .milliseconds(40))
            var displayedBuffer: CVPixelBuffer?
            for _ in 0..<12 {
                try Task.checkCancellation()
                displayedBuffer = layer.displayedPixelBuffer()
                if displayedBuffer != nil { break }
                try await Task.sleep(for: .milliseconds(40))
            }

            // Some items only expose their frame through the item output.
            try Task.checkCancellation()
            guard let buffer = displayedBuffer ?? output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
            else { return nil }
            let orientation = await frameOrientation(for: item)
            try Task.checkCancellation()
            return try await analyzer.analyze(buffer, orientation: orientation, configuration: configuration)
        } catch {
            return nil
        }
    }

    private static func frameOrientation(for item: AVPlayerItem) async -> CGImagePropertyOrientation {
        guard let track = item.tracks.first(where: { $0.isEnabled && $0.assetTrack?.mediaType == .video })?.assetTrack,
              let transform = try? await track.load(.preferredTransform) else { return .up }
        // Convert the track’s display transform to the orientation expected by VisionKit.
        if abs(transform.b) > abs(transform.a) {
            if transform.b > 0 { return transform.c < 0 ? .right : .leftMirrored }
            return transform.c > 0 ? .left : .rightMirrored
        }
        if transform.a < 0 { return transform.d < 0 ? .down : .upMirrored }
        return transform.d < 0 ? .downMirrored : .up
    }
}
#endif
