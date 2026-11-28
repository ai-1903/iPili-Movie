//
//  MemberThemePalette.swift
//  iPili
//
//  用户主页动态封面取色与染色系统（参考 Apple Music / 图 1 浅色染色 / 图 2 深色染色 / Sketch Oklch 渐变），
//  以及封面与头像跨 App 原图拖拽（Transferable）。
//

import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

#if canImport(UIKit)
import UIKit
#endif

// MARK: - 封面主色分析结果（纯值类型，支持单元测试）

nonisolated struct CoverColorSample: Equatable, Sendable {
    /// 主色相 [0, 1]
    let hue: Double
    /// 原始主色饱和度 [0, 1]
    let saturation: Double
    /// 封面中下过渡区相对亮度 [0, 1]（>= 0.52 判定为浅色封面，否则为深色封面）
    let luminance: Double

    var isLightCover: Bool { luminance >= 0.52 }
}

/// 基于封面自身明暗与主色相生成的低饱和度整页染色方案。
struct MemberThemePalette: Equatable {
    let colorScheme: ColorScheme
    let backgroundColor: Color
    let primaryButtonBackground: Color
    let primaryButtonForeground: Color
    let secondaryButtonBackground: Color
    let secondaryButtonForeground: Color
    let cardSurface: Color
    let chipBackground: Color
    let activeChipBackground: Color
    let activeChipForeground: Color
    let primaryText: Color
    let secondaryText: Color
    let tertiaryText: Color
    let dividerColor: Color

    var isLight: Bool { colorScheme == .light }

    /// 封面底部向上平滑过渡到背景色的渐变停靠点（对齐 Sketch Oklch alpha 0 -> 1）。
    var coverFadeGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: backgroundColor.opacity(0.0), location: 0.0),
                .init(color: backgroundColor.opacity(0.18), location: 0.25),
                .init(color: backgroundColor.opacity(0.62), location: 0.58),
                .init(color: backgroundColor.opacity(0.92), location: 0.82),
                .init(color: backgroundColor, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static func fallback(for systemScheme: ColorScheme) -> MemberThemePalette {
        if systemScheme == .dark {
            return fromSample(CoverColorSample(hue: 0.62, saturation: 0.06, luminance: 0.14))
        }
        return fromSample(CoverColorSample(hue: 0.72, saturation: 0.06, luminance: 0.94))
    }

    /// 根据封面主色采样生成符合高对比度与低饱和度美学的完整色板。
    static func fromSample(_ sample: CoverColorSample) -> MemberThemePalette {
        if sample.isLightCover {
            // 图 1 浅色染色：高明度低饱和柔色底（如 #F4E9FF）+ 纯黑主按钮 + 柔灰半透明辅按钮
            let bgSat = sample.saturation < 0.06 ? 0.02 : min(max(sample.saturation * 0.24, 0.05), 0.12)
            let bg = Color(hue: sample.hue, saturation: bgSat, brightness: 0.965)
            let secondaryTint = Color(hue: sample.hue, saturation: min(bgSat * 1.4, 0.16), brightness: 0.18)
            return MemberThemePalette(
                colorScheme: .light,
                backgroundColor: bg,
                primaryButtonBackground: Color.black,
                primaryButtonForeground: Color.white,
                secondaryButtonBackground: secondaryTint.opacity(0.10),
                secondaryButtonForeground: Color.black,
                cardSurface: secondaryTint.opacity(0.055),
                chipBackground: secondaryTint.opacity(0.075),
                activeChipBackground: Color.black,
                activeChipForeground: Color.white,
                primaryText: Color.black.opacity(0.92),
                secondaryText: Color.black.opacity(0.58),
                tertiaryText: Color.black.opacity(0.42),
                dividerColor: Color.black.opacity(0.08)
            )
        } else {
            // 图 2 深色染色：低明度低饱和暗调底 + 纯白主按钮 + 深半透明辅按钮
            let bgSat = sample.saturation < 0.06 ? 0.03 : min(max(sample.saturation * 0.34, 0.07), 0.22)
            let bg = Color(hue: sample.hue, saturation: bgSat, brightness: 0.14)
            let secondaryTint = Color(hue: sample.hue, saturation: min(bgSat * 0.6, 0.14), brightness: 0.92)
            return MemberThemePalette(
                colorScheme: .dark,
                backgroundColor: bg,
                primaryButtonBackground: Color.white,
                primaryButtonForeground: Color.black,
                secondaryButtonBackground: secondaryTint.opacity(0.16),
                secondaryButtonForeground: Color.white,
                cardSurface: secondaryTint.opacity(0.085),
                chipBackground: secondaryTint.opacity(0.11),
                activeChipBackground: Color.white,
                activeChipForeground: Color.black,
                primaryText: Color.white.opacity(0.95),
                secondaryText: Color.white.opacity(0.68),
                tertiaryText: Color.white.opacity(0.48),
                dividerColor: Color.white.opacity(0.12)
            )
        }
    }
}

// MARK: - 后台封面像素取色器

actor CoverColorExtractor {
    static let shared = CoverColorExtractor()

    private var cache: [URL: CoverColorSample] = [:]

    func extract(from url: URL) async -> CoverColorSample? {
        if let cached = cache[url] { return cached }
        #if canImport(UIKit)
        guard let image = await RemoteImageLoader.shared.loadImage(from: url),
              let cgImage = image.cgImage else { return nil }
        let sample = Self.analyze(cgImage: cgImage)
        if let sample {
            cache[url] = sample
        }
        return sample
        #else
        return nil
        #endif
    }

    nonisolated static func analyze(cgImage: CGImage) -> CoverColorSample? {
        let size = 36
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return nil }

        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        // 重点加权封面中下 65%（衔接背景的视觉核心区），同时统计整体明暗
        var totalLumWeight = 0.0
        var weightedLum = 0.0

        // 36 个色相桶，用于找出视觉最具代表性的主色相
        let bucketCount = 36
        var hueWeight = [Double](repeating: 0, count: bucketCount)
        var hueSatSum = [Double](repeating: 0, count: bucketCount)
        var hueValSum = [Double](repeating: 0, count: bucketCount)

        for y in 0..<size {
            // y 越大越靠图像底部（CGContext 翻转后 y=0 是底部，此处统一赋予底部更高权重）
            let verticalFactor = Double(y) / Double(size - 1)
            let regionWeight = (verticalFactor < 0.65) ? 1.6 : 0.9

            for x in 0..<size {
                let offset = (y * size + x) * 4
                let a = Double(pixels[offset + 3]) / 255.0
                if a < 0.25 { continue }

                let r = Double(pixels[offset]) / 255.0
                let g = Double(pixels[offset + 1]) / 255.0
                let b = Double(pixels[offset + 2]) / 255.0

                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                weightedLum += lum * regionWeight
                totalLumWeight += regionWeight

                let (h, s, v) = rgbToHSB(r: r, g: g, b: b)
                if s > 0.08 && v > 0.10 {
                    let bucket = min(bucketCount - 1, max(0, Int(h * Double(bucketCount))))
                    let chromaWeight = s * s * regionWeight * (0.4 + 0.6 * v)
                    hueWeight[bucket] += chromaWeight
                    hueSatSum[bucket] += s * chromaWeight
                    hueValSum[bucket] += h * chromaWeight
                }
            }
        }

        guard totalLumWeight > 0 else { return nil }
        let avgLum = min(max(weightedLum / totalLumWeight, 0), 1)

        if let bestBucket = hueWeight.indices.max(by: { hueWeight[$0] < hueWeight[$1] }),
           hueWeight[bestBucket] > 0.01 {
            let bestHue = hueValSum[bestBucket] / hueWeight[bestBucket]
            let bestSat = hueSatSum[bestBucket] / hueWeight[bestBucket]
            return CoverColorSample(hue: bestHue, saturation: bestSat, luminance: avgLum)
        }
        return CoverColorSample(hue: 0.65, saturation: 0.02, luminance: avgLum)
    }

    nonisolated static func rgbToHSB(r: Double, g: Double, b: Double) -> (h: Double, s: Double, v: Double) {
        let maxV = max(r, max(g, b))
        let minV = min(r, min(g, b))
        let delta = maxV - minV
        let v = maxV
        let s = maxV > 0.0001 ? delta / maxV : 0
        var h = 0.0
        if delta > 0.0001 {
            if maxV == r {
                h = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxV == g {
                h = ((b - r) / delta) + 2
            } else {
                h = ((r - g) / delta) + 4
            }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, s, v)
    }
}

// MARK: - 跨 App 原图拖拽（Transferable）

/// 支持将封面/头像原图直接长按拖拽到相册、备忘录、文件或其他 App。
nonisolated struct OriginalImageDragItem: Transferable, Sendable {
    let url: URL
    let filename: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .jpeg) { item in
            #if canImport(UIKit)
            if let cached = await RemoteImageLoader.shared.cachedImage(for: item.url),
               let data = cached.jpegData(compressionQuality: 0.95) {
                return data
            }
            #endif
            if let raw = await ImageDownloader.downloadData(from: item.url) {
                return raw
            }
            throw CocoaError(.fileReadUnknown)
        }
        .suggestedFileName { $0.filename }

        ProxyRepresentation(exporting: \.url)
    }
}
