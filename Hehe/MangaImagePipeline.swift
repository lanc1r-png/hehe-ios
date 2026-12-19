import Foundation
import UIKit
import ImageIO

private struct ReaderRawKey: Hashable {
    let url: URL
    let referer: String
}

private struct ReaderPageKey: Hashable {
    let urls: [URL]
    let referer: String
    let width: CGFloat

    var memoryKey: NSString {
        // Length prefixes distinguish URLs containing separators.
        ([String(Int(width)), referer] + urls.map(\.absoluteString))
            .map { "\($0.utf8.count):\($0)" }.joined() as NSString
    }
}

struct ReaderImageResult {
    let image: UIImage?
    let note: String
}

/// Decoded pages no longer evict cover art from the shared image cache.
/// NSCache cost/count limits are eviction hints, not caps on all live UIImage references.
enum ReaderPageCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 160 * 1024 * 1024
        c.countLimit = 48
        return c
    }()
    private static let warning: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
    ) { _ in
        ReaderPageCache.clear()
        ReaderDiagnostics.event("ReaderMemoryWarning")
    }

    @MainActor fileprivate static func key(for page: MangaPage) -> ReaderPageKey {
        let bounds = UIScreen.main.nativeBounds
        let width = ReaderDecodePolicy.targetWidth(screenPixels: min(bounds.width, bounds.height))
        let referer = page.urls.allSatisfy(\.isFileURL) ? "" : (LibSite.current.isManga ? LibSite.current.referer : LibSite.manga.referer)
        return ReaderPageKey(urls: page.urls, referer: referer, width: width)
    }

    @MainActor static func contains(_ page: MangaPage) -> Bool { image(key(for: page)) != nil }

    @MainActor static func cachedImage(_ page: MangaPage) -> UIImage? { image(key(for: page)) }

    fileprivate static func image(_ key: ReaderPageKey) -> UIImage? {
        _ = warning
        return cache.object(forKey: key.memoryKey)
    }

    fileprivate static func store(_ image: UIImage, key: ReaderPageKey) {
        _ = warning
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height }
            ?? Int(image.size.width * image.scale * image.size.height * image.scale * 4)
        cache.setObject(image, forKey: key.memoryKey, cost: cost)
    }

    @MainActor static func apply(_ budget: ReaderResourcePolicy) {
        _ = warning
        cache.totalCostLimit = budget.cacheMiB * 1024 * 1024
        cache.countLimit = budget.cacheCount
    }

    static func clear() { cache.removeAllObjects() }
}

private struct ReaderImageError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Separate scheduling for page-level work, encoded bytes and actual decoding.
/// Only overlapping *identical* work is coalesced; independent mirrors still
/// follow the owner's ordered fallback and retry policy.
actor MangaImageStore {
    static let shared = MangaImageStore()
    private static let pages = ReaderWorkPool<ReaderPageKey, ReaderImageResult>(limit: 3, backgroundLimit: 1, onJoin: { ReaderDiagnostics.event("JoinedRequest") })
    private static let bytes = ReaderWorkPool<ReaderRawKey, Data>(limit: 4, backgroundLimit: 2, onJoin: { ReaderDiagnostics.event("JoinedRawRequest") })
    private static let decodes = ReaderWorkPool<ReaderPageKey, UIImage?>(limit: 2, backgroundLimit: 1)

    /// Retains the existing HTTP cache policy and downloaded chapter layout.
    nonisolated static let diskCache = URLCache(memoryCapacity: 30_000_000, diskCapacity: 400_000_000)
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 25
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.urlCache = diskCache
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()
    private static let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private nonisolated static func data(for url: URL, referer: String,
                                         priority: ReaderWorkPriority) async throws -> Data {
        // Local file requests do not depend on site headers.
        let key = ReaderRawKey(url: url, referer: url.isFileURL ? "" : referer)
        return try await bytes.value(for: key, priority: priority) {
            try Task.checkCancellation()
            if url.isFileURL {
                ReaderDiagnostics.event("LocalFileAttempt")
                return try Data(contentsOf: url)
            }
            var req = URLRequest(url: url)
            req.setValue(referer, forHTTPHeaderField: "Referer")
            req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
            req.setValue(agent, forHTTPHeaderField: "User-Agent")
            ReaderDiagnostics.event("URLSessionAttempt")
            let (data, response) = try await session.data(for: req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw ReaderImageError(message: "HTTP \(code) · \(url.host ?? "")")
            }
            return data
        }
    }

    private nonisolated static func decodePage(_ data: Data, width: CGFloat) -> UIImage? {
        let span = ReaderDiagnostics.begin("PageDecode")
        defer { ReaderDiagnostics.end("PageDecode", span) }
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, opts) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let maxPixel = ReaderDecodePolicy.maxPixel(
            width: props?[kCGImagePropertyPixelWidth] as? CGFloat ?? 0,
            height: props?[kCGImagePropertyPixelHeight] as? CGFloat ?? 0,
            targetWidth: width
        )
        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions) else { return nil }
        return UIImage(cgImage: cg)
    }

    func image(for page: MangaPage, priority: ReaderWorkPriority = .visible) async -> UIImage? {
        let loaded = await result(for: page, priority: priority)
        return loaded.image
    }

    func result(for page: MangaPage, priority: ReaderWorkPriority = .visible) async -> ReaderImageResult {
        let span = ReaderDiagnostics.begin("ImageRequest")
        defer { ReaderDiagnostics.end("ImageRequest", span) }
        let key = await ReaderPageCache.key(for: page)
        guard !Task.isCancelled else { return ReaderImageResult(image: nil, note: "") }
        if let cached = ReaderPageCache.image(key) {
            ReaderDiagnostics.event("MemoryCacheHit")
            return ReaderImageResult(image: cached, note: "")
        }
        do {
            return try await Self.pages.value(for: key, priority: priority) {
                if let cached = ReaderPageCache.image(key) {
                    return ReaderImageResult(image: cached, note: "")
                }
                let work = ReaderDiagnostics.begin("ImageWork")
                defer { ReaderDiagnostics.end("ImageWork", work) }
                var note = ""
                for round in 0..<2 {
                    for url in key.urls {
                        try Task.checkCancellation()
                        do {
                            // Even near page jobs need bytes for a decode. Page
                            // admission already reserves capacity for visible work;
                            // disk-only warmers cannot consume all transport slots.
                            let data = try await Self.data(for: url, referer: key.referer, priority: .visible)
                            let candidate = ReaderPageKey(urls: [url], referer: key.referer, width: key.width)
                            let decoded = try await Self.decodes.value(for: candidate, priority: .visible) {
                                try Task.checkCancellation()
                                return Self.decodePage(data, width: key.width)
                            }
                            try Task.checkCancellation()
                            if let decoded {
                                ReaderPageCache.store(decoded, key: key)
                                return ReaderImageResult(image: decoded, note: "")
                            }
                            note = "не удалось разобрать картинку (\(data.count) байт)"
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            try Task.checkCancellation()
                            note = url.isFileURL ? "файл страницы не читается" : error.localizedDescription
                        }
                    }
                    if round == 0 { try await Task.sleep(nanoseconds: 700_000_000) }
                }
                ReaderDiagnostics.event("ImageFailure")
                return ReaderImageResult(image: nil, note: note + "\n" + (key.urls.first?.absoluteString ?? ""))
            }
        } catch {
            if Task.isCancelled || error is CancellationError {
                ReaderDiagnostics.event("ImageRequestCancelled")
                return ReaderImageResult(image: nil, note: "")
            }
            return ReaderImageResult(image: nil, note: error.localizedDescription)
        }
    }

    /// Shares the byte registry with visible pages, never creates a decoded
    /// image, and respects HTTP caching rules (no forced persistence of no-store).
    nonisolated func warm(_ page: MangaPage) async {
        let span = ReaderDiagnostics.begin("DiskWarm")
        defer { ReaderDiagnostics.end("DiskWarm", span) }
        let key = await ReaderPageCache.key(for: page)
        guard !Task.isCancelled, ReaderPageCache.image(key) == nil else { return }
        for url in key.urls {
            if Task.isCancelled || url.isFileURL { return }
            do {
                _ = try await Self.data(for: url, referer: key.referer, priority: .warm)
                return
            } catch {
                if Task.isCancelled || error is CancellationError { return }
            }
        }
    }
}
