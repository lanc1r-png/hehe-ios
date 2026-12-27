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

/// This cache never participates in page or export lookups. Memory-only,
/// bounded independently from the decoded reading cache. NSCache's limits
/// are eviction hints, not a guarantee of total process memory.
private enum ReaderThumbnailCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = ReaderThumbnailPolicy.cacheBytes
        c.countLimit = ReaderThumbnailPolicy.cacheCount
        return c
    }()

    static func image(_ key: ReaderPageKey) -> UIImage? {
        cache.object(forKey: key.memoryKey)
    }

    static func store(_ image: UIImage, key: ReaderPageKey) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? ReaderThumbnailPolicy.maxPixel * ReaderThumbnailPolicy.maxPixel * 4
        cache.setObject(image, forKey: key.memoryKey, cost: cost)
    }

    static func clear() { cache.removeAllObjects() }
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

    @MainActor fileprivate static func key(for page: MangaPage, referer explicit: String? = nil) -> ReaderPageKey {
        let bounds = UIScreen.main.nativeBounds
        let width = ReaderDecodePolicy.targetWidth(screenPixels: min(bounds.width, bounds.height))
        let referer = page.urls.allSatisfy(\.isFileURL) ? "" : (explicit ?? (LibSite.current.isManga ? LibSite.current.referer : LibSite.manga.referer))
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

    static func clear() {
        cache.removeAllObjects()
        ReaderThumbnailCache.clear()
    }
}

private struct ReaderImageError: LocalizedError {
    let message: String
    var retryable = true
    var rateLimited = false
    var errorDescription: String? { message }
}

/// Separate scheduling for page-level work, encoded bytes and actual decoding.
/// Only overlapping *identical* work is coalesced; independent mirrors still
/// follow the owner's ordered fallback and retry policy.
actor MangaImageStore {
    static let shared = MangaImageStore()
    private static let pages = ReaderWorkPool<ReaderPageKey, ReaderImageResult>(limit: 3, backgroundLimit: 1, onJoin: { ReaderDiagnostics.event("JoinedRequest") })
    private static let bytes = ReaderWorkPool<ReaderRawKey, Data>(limit: 4, backgroundLimit: 1, onJoin: { ReaderDiagnostics.event("JoinedRawRequest") })
    private static let decodes = ReaderWorkPool<ReaderPageKey, UIImage?>(limit: 2, backgroundLimit: 1)
    // Only one navigator thumbnail may fetch/decode at a time; it remains
    // background work in the shared byte and decode registries.
    private static let thumbnails = ReaderWorkPool<ReaderPageKey, UIImage?>(limit: ReaderThumbnailPolicy.concurrency, backgroundLimit: ReaderThumbnailPolicy.concurrency)

    /// Retains the existing HTTP cache policy and downloaded chapter layout.
    nonisolated static let diskCache = URLCache(memoryCapacity: 30_000_000, diskCapacity: 400_000_000)
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = ReaderImageFetchPolicy.idleTimeout
        cfg.timeoutIntervalForResource = ReaderImageFetchPolicy.attemptTimeout
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.urlCache = diskCache
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()
    private var preferredHosts: [String: String] = [:]

    private func orderedURLs(_ key: ReaderPageKey) -> [URL] {
        ReaderImageFetchPolicy.ordered(key.urls, preferredHost: preferredHosts[key.referer])
    }

    private func remember(_ url: URL, referer: String) {
        if let host = url.host { preferredHosts[referer] = host }
    }

    private static let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private nonisolated static func data(for url: URL, referer: String,
                                         priority: ReaderWorkPriority) async throws -> Data {
        // Local file requests do not depend on site headers.
        let key = ReaderRawKey(url: url, referer: url.isFileURL ? "" : referer)
        return try await bytes.valueWithPriority(for: key, priority: priority) { admittedPriority in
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
            let span = ReaderDiagnostics.begin("ReaderHTTPAttempt")
            defer { ReaderDiagnostics.end("ReaderHTTPAttempt", span) }
            let (data, response) = try await RequestGate.engine.data(for: req, session: session, background: admittedPriority != .visible, retries: 0)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 429 { throw ReaderImageError(message: "Сайт ограничил загрузку страниц. Повторите позже.", retryable: false, rateLimited: true) }
            guard (200..<300).contains(code) else {
                throw ReaderImageError(message: "HTTP \(code) · \(url.host ?? "")", retryable: ReaderImageFetchPolicy.retryHTTP(code))
            }
            guard !data.isEmpty else { throw ReaderImageError(message: "Пустой ответ сервера", retryable: false) }
            return data
        }
    }

    /// Race the subscriber (not the shared transport) against its remaining budget.
    /// Cancellation removes only that subscriber; other visible pages can keep the request.
    private nonisolated static func boundedData(for url: URL, referer: String,
                                                 priority: ReaderWorkPriority, seconds: TimeInterval) async throws -> Data {
        if url.isFileURL { return try await data(for: url, referer: referer, priority: priority) }
        guard seconds > 0 else { throw ReaderImageError(message: "Истекло время загрузки", retryable: false) }
        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask { try await data(for: url, referer: referer, priority: priority) }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw ReaderImageError(message: "Истекло время ожидания сервера")
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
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
            return try await Self.pages.valueWithPriority(for: key, priority: priority) { admittedPriority in
                if let cached = ReaderPageCache.image(key) {
                    return ReaderImageResult(image: cached, note: "")
                }
                let work = ReaderDiagnostics.begin("ImageWork")
                defer { ReaderDiagnostics.end("ImageWork", work) }
                var note = ""
                let urls = await self.orderedURLs(key)
                let start = ProcessInfo.processInfo.systemUptime
                var retry = Set<URL>()
                for round in 0..<2 {
                    for url in urls where round == 0 || retry.contains(url) {
                        if !url.isFileURL && ReaderImageFetchPolicy.remaining(start: start, now: ProcessInfo.processInfo.systemUptime) <= 0 { break }
                        try Task.checkCancellation()
                        do {
                            // Keep real visible work ahead of speculative pages
                            // and navigator thumbnails in each shared registry.
                            let remaining = ReaderImageFetchPolicy.remaining(start: start, now: ProcessInfo.processInfo.systemUptime)
                            let data = try await Self.boundedData(for: url, referer: key.referer, priority: admittedPriority,
                                                                  seconds: min(remaining, ReaderImageFetchPolicy.attemptTimeout))
                            let candidate = ReaderPageKey(urls: [url], referer: key.referer, width: key.width)
                            let decoded = try await Self.decodes.value(for: candidate, priority: admittedPriority) {
                                try Task.checkCancellation()
                                return autoreleasepool { Self.decodePage(data, width: key.width) }
                            }
                            try Task.checkCancellation()
                            if let decoded {
                                ReaderPageCache.store(decoded, key: key)
                                if !url.isFileURL { await self.remember(url, referer: key.referer) }
                                return ReaderImageResult(image: decoded, note: "")
                            }
                            note = "не удалось разобрать картинку (\(data.count) байт)"
                        } catch is CancellationError {
                            throw CancellationError()
                        } catch {
                            try Task.checkCancellation()
                            note = url.isFileURL ? "файл страницы не читается" : error.localizedDescription
                            if (error as? ReaderImageError)?.rateLimited == true { return ReaderImageResult(image: nil, note: note) }
                            if !url.isFileURL, (error as? ReaderImageError)?.retryable != false { retry.insert(url) }
                        }
                    }
                    if round == 0 {
                        guard !retry.isEmpty, ReaderImageFetchPolicy.remaining(start: start, now: ProcessInfo.processInfo.systemUptime) > 0.7 else { break }
                        try await Task.sleep(nanoseconds: 700_000_000)
                    }
                }
                ReaderDiagnostics.event("ImageFailure")
                return ReaderImageResult(image: nil, note: note.isEmpty ? "Не удалось загрузить страницу" : note)
            }
        } catch {
            if Task.isCancelled || error is CancellationError {
                ReaderDiagnostics.event("ImageRequestCancelled")
                return ReaderImageResult(image: nil, note: "")
            }
            return ReaderImageResult(image: nil, note: error.localizedDescription)
        }
    }

    /// Downsample a decoded reader image rather than fetching it again.
    private nonisolated static func thumbnail(from image: UIImage) -> UIImage? {
        guard let cg = image.cgImage,
              let size = ReaderThumbnailPolicy.dimensions(width: cg.width, height: cg.height),
              let ctx = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: CGFloat(size.width), height: CGFloat(size.height)))
        guard let result = ctx.makeImage() else { return nil }
        return UIImage(cgImage: result)
    }

    private nonisolated static func thumbnail(from data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: ReaderThumbnailPolicy.maxPixel
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// The provider currently supplies source-image URLs, not a distinct
    /// thumbnail endpoint. A cold cache may require source bytes once; reuse
    /// decoded reading images, existing URLCache and shared in-flight bytes.
    /// No original-image export validation or visible-priority request here.
    func thumbnail(for page: MangaPage, referer: String) async -> UIImage? {
        let pageKey = await ReaderPageCache.key(for: page, referer: referer)
        let key = ReaderPageKey(urls: pageKey.urls, referer: pageKey.referer,
                                width: CGFloat(ReaderThumbnailPolicy.maxPixel))
        guard !Task.isCancelled else { return nil }
        if let cached = ReaderThumbnailCache.image(key) {
            ReaderDiagnostics.event("ThumbnailCacheHit")
            return cached
        }
        do {
            return try await Self.thumbnails.value(for: key, priority: .warm) {
                try Task.checkCancellation()
                if let cached = ReaderThumbnailCache.image(key) { return cached }
                if let image = ReaderPageCache.image(pageKey) {
                    let mini = try await Self.decodes.value(for: key, priority: .warm) {
                        try Task.checkCancellation()
                        return autoreleasepool { Self.thumbnail(from: image) }
                    }
                    try Task.checkCancellation()
                    if let mini {
                        ReaderThumbnailCache.store(mini, key: key)
                        ReaderDiagnostics.event("ThumbnailFromPageCache")
                        return mini
                    }
                }
                let span = ReaderDiagnostics.begin("ThumbnailWork")
                defer { ReaderDiagnostics.end("ThumbnailWork", span) }
                let urls = await self.orderedURLs(key)
                let start = ProcessInfo.processInfo.systemUptime
                // One ordered mirror pass, with existing timeouts, never a
                // speculative retry loop or another mirror after HTTP 429.
                for url in urls {
                    try Task.checkCancellation()
                    let remaining = ReaderImageFetchPolicy.remaining(start: start, now: ProcessInfo.processInfo.systemUptime)
                    if !url.isFileURL && remaining <= 0 { break }
                    do {
                        let data = try await Self.boundedData(for: url, referer: key.referer, priority: .warm,
                                                              seconds: min(remaining, ReaderImageFetchPolicy.attemptTimeout))
                        let mini = try await Self.decodes.value(for: key, priority: .warm) {
                            try Task.checkCancellation()
                            return autoreleasepool { Self.thumbnail(from: data) }
                        }
                        try Task.checkCancellation()
                        if let mini {
                            ReaderThumbnailCache.store(mini, key: key)
                            return mini
                        }
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        try Task.checkCancellation()
                        if (error as? ReaderImageError)?.rateLimited == true { return nil }
                    }
                }
                return nil
            }
        } catch { return nil }
    }

    /// Export the encoded source bytes (not the cached/downsized UIImage).
    /// Mirrors represent alternate transports for the same source, not quality presets.
    func originalImage(for page: MangaPage, referer: String) async throws -> MangaOriginalImage {
        let key = ReaderPageKey(urls: page.urls, referer: referer, width: 0)
        let urls = orderedURLs(key)
        let start = ProcessInfo.processInfo.systemUptime
        var lastError: Error = ReaderImageError(message: "Исходная страница недоступна")
        var retry = Set<URL>()
        for round in 0..<2 {
            for url in urls where round == 0 || retry.contains(url) {
                try Task.checkCancellation()
                let remaining = ReaderImageFetchPolicy.remaining(start: start, now: ProcessInfo.processInfo.systemUptime)
                if !url.isFileURL && remaining <= 0 { break }
                do {
                    let bytes = try await Self.boundedData(for: url, referer: referer, priority: .visible,
                                                          seconds: min(remaining, ReaderImageFetchPolicy.attemptTimeout))
                    try Task.checkCancellation()
                    guard let image = MangaOriginalImage(data: bytes) else {
                        lastError = ReaderImageError(message: "Источник вернул некорректное изображение", retryable: false)
                        continue
                    }
                    if !url.isFileURL { remember(url, referer: referer) }
                    return image
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    try Task.checkCancellation()
                    lastError = error
                    if (error as? ReaderImageError)?.rateLimited == true { throw error }
                    if !url.isFileURL, (error as? ReaderImageError)?.retryable != false { retry.insert(url) }
                }
            }
            if round == 0 {
                guard !retry.isEmpty, ReaderImageFetchPolicy.remaining(start: start, now: ProcessInfo.processInfo.systemUptime) > 0.7 else { break }
                try await Task.sleep(nanoseconds: 700_000_000)
            }
        }
        throw lastError
    }

    /// Shares the byte registry with visible pages, never creates a decoded
    /// image, and respects HTTP caching rules (no forced persistence of no-store).
    nonisolated func warm(_ page: MangaPage) async {
        let span = ReaderDiagnostics.begin("DiskWarm")
        defer { ReaderDiagnostics.end("DiskWarm", span) }
        let key = await ReaderPageCache.key(for: page)
        guard !Task.isCancelled, ReaderPageCache.image(key) == nil else { return }
        let start = ProcessInfo.processInfo.systemUptime
        let urls = await orderedURLs(key)
        for url in urls {
            if Task.isCancelled || url.isFileURL { return }
            let remaining = ReaderImageFetchPolicy.remaining(start: start, now: ProcessInfo.processInfo.systemUptime)
            guard remaining > 0 else { return }
            do {
                _ = try await Self.boundedData(for: url, referer: key.referer, priority: .warm,
                                               seconds: min(remaining, ReaderImageFetchPolicy.attemptTimeout))
                return
            } catch {
                if Task.isCancelled || error is CancellationError || (error as? ReaderImageError)?.rateLimited == true { return }
            }
        }
    }
}
