//
//  RemoteImageView.swift
//  iPili
//
//  带 Referer / User-Agent 请求头与内存缓存的异步图片加载器。
//  解决系统 AsyncImage 无法自定义 Referer 导致 B 站 CDN 图片防盗链 403 的问题。
//

import SwiftUI
#if os(macOS)
import AppKit
typealias RemotePlatformImage = NSImage
#else
import UIKit
typealias RemotePlatformImage = UIImage
#endif

actor RemoteImageLoader {
    static let shared = RemoteImageLoader()

    private let cache: NSCache<NSURL, RemotePlatformImage> = {
        let c = NSCache<NSURL, RemotePlatformImage>()
        c.countLimit = 200
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 12
        return URLSession(configuration: config)
    }()

    private var inFlight: [URL: Task<RemotePlatformImage?, Never>] = [:]

    func cachedImage(for url: URL) -> RemotePlatformImage? {
        cache.object(forKey: url as NSURL)
    }

    func loadImage(from url: URL) async -> RemotePlatformImage? {
        if let cached = cache.object(forKey: url as NSURL) {
            return cached
        }
        if let task = inFlight[url] {
            return await task.value
        }

        let task = Task<RemotePlatformImage?, Never> {
            var request = URLRequest(url: url)
            for (k, v) in BilibiliConstants.mediaHeaders {
                request.setValue(v, forHTTPHeaderField: k)
            }
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let image = RemotePlatformImage(data: data) else {
                return nil
            }
            return image
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image {
            #if os(macOS)
            let pixelCount = image.representations.map { $0.pixelsWide * $0.pixelsHigh }.max() ?? 0
            let cost = pixelCount * 4
            #else
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            #endif
            cache.setObject(image, forKey: url as NSURL, cost: cost)
        }
        return image
    }
}

/// 统一渲染网络图片（`https://`）或本地 Asset 图片；加载失败或缺失时显示占位内容。
struct BilibiliImage<Placeholder: View>: View {
    let source: String?
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var loadedImage: RemotePlatformImage?
    @State private var loadedURL: URL?

    private func platformImage(_ image: RemotePlatformImage) -> Image {
        #if os(macOS)
        Image(nsImage: image)
        #else
        Image(uiImage: image)
        #endif
    }

    var body: some View {
        if let url = BilibiliConstants.normalizedHTTPSURL(from: source) {
            Group {
                if let loadedImage, loadedURL == url {
                    platformImage(loadedImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    placeholder()
                }
            }
            .task(id: url) {
                if let cached = await RemoteImageLoader.shared.cachedImage(for: url) {
                    loadedImage = cached
                    loadedURL = url
                    return
                }
                let image = await RemoteImageLoader.shared.loadImage(from: url)
                if !Task.isCancelled {
                    loadedImage = image
                    loadedURL = url
                }
            }
        } else if let source, !source.isEmpty {
            Image(source)
                .resizable()
                .scaledToFill()
        } else {
            placeholder()
        }
    }
}
