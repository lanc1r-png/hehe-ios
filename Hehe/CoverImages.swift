import UIKit
import ImageIO

// MARK: - Images (с заголовком Referer)
final class ImageCache {
    static let shared: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 260 * 1024 * 1024
        c.countLimit = 500
        return c
    }()

    static func key(_ url: URL, _ px: CGFloat, referer: String = "") -> NSString {
        CoverKey(url, px, referer).cacheKey
    }

    static func store(_ img: UIImage, _ key: NSString) {
        let cost = Int(img.size.width * img.scale * img.size.height * img.scale * 4)
        shared.setObject(img, forKey: key, cost: cost)
    }
}

/// Загрузка картинок: общий дисковый кэш, один запрос на один адрес,
/// декодирование и уменьшение вне главного потока.
actor ImageLoader {
    static let shared = ImageLoader()
    private let session: URLSession
    private static let decodes = ReaderWorkPool<CoverDecodeKey, UIImage?>(limit: 3, backgroundLimit: 1)

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = ImageLoader.diskCache
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.timeoutIntervalForRequest = 20
        session = URLSession(configuration: cfg)
    }

    func clearDisk() { session.configuration.urlCache?.removeAllCachedResponses() }

    /// Дисковый кэш обложек (до 500 МБ).
    nonisolated static let diskCache = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 500 * 1024 * 1024, diskPath: "hehe-images")

    /// Сколько занимают оба временных кэша картинок: обложки и просмотренные страницы манги (не скачанные главы).
    nonisolated static var cachesBytes: Int { diskCache.currentDiskUsage + MangaImageStore.diskCache.currentDiskUsage }

    /// Очищает оба кэша картинок: в памяти и на диске. Скачанные главы не трогаются.
    nonisolated static func clearAllCaches() {
        ImageCache.shared.removeAllObjects()
        AnimatedLoader.clear()
        ReaderPageCache.clear()
        diskCache.removeAllCachedResponses()
        MangaImageStore.diskCache.removeAllCachedResponses()
    }

    func image(_ url: URL, referer: String, maxPixel: CGFloat, background: Bool = false) async -> UIImage? {
        let key = CoverKey(url, maxPixel, referer)
        if let cached = ImageCache.shared.object(forKey: key.cacheKey) { return cached }
        let session = self.session
        var req = URLRequest(url: url)
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue("image/*", forHTTPHeaderField: "Accept")
        // Each consumer registers with the scheduler. A visible subscriber
        // promotes queued prefetch and survives cancellation of that prefetch.
        guard let data = try? await CoverRequestPolicy.bytes(background: background, fetch: {
            let (bytes, response) = try await RequestGate.engine.data(for: req, session: session,
                                                                       background: background, coalesce: true, speculative: background)
            return (bytes, (response as? HTTPURLResponse)?.statusCode ?? 200)
        }), !Task.isCancelled else { return nil }
        return try? await Self.decodes.value(for: CoverDecodeKey(image: key, data: data),
                                             priority: background ? .warm : .visible) {
            if let cached = ImageCache.shared.object(forKey: key.cacheKey) { return cached }
            try Task.checkCancellation()
            return ImageLoader.downsample(data, maxPixel: maxPixel)
        }
    }

    nonisolated static func downsampleWidth(_ data: Data, width: CGFloat, maxSide: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let pw = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let ph = props[kCGImagePropertyPixelHeight] as? CGFloat, pw > 0, ph > 0 else {
            return downsample(data, maxPixel: 4096)
        }
        // Обычные страницы держим крупнее, чтобы при зуме не мылились; длинные ленты — как было.
        let target = ph / pw <= 2.2 ? width * 1.7 : width
        let scale = min(1, target / pw)
        let side = min(max(pw, ph) * scale, maxSide)
        return downsample(data, maxPixel: max(side, 64))
    }

    nonisolated static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        let opts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private struct CoverDecodeKey: Hashable, Sendable {
    let image: CoverKey
    let data: Data
}

@MainActor
final class CoverPrefetch {
    private var jobs: [String: Task<Void, Never>] = [:]

    deinit { for job in jobs.values { job.cancel() } }

    func cancel() {
        for job in jobs.values { job.cancel() }
        jobs.removeAll()
    }

    func start(_ urls: [URL], maxPixel: CGFloat, site: LibSite, lane: String = "page") {
        jobs.removeValue(forKey: lane)?.cancel()
        let list = CoverRequestPolicy.candidates(urls)
        guard !list.isEmpty, !Task.isCancelled, site == LibSite.current else { return }
        jobs[lane] = Task(priority: .utility) {
            // Let visible cards register before speculative requests.
            do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            for url in list {
                guard !Task.isCancelled, site == LibSite.current else { return }
                let key = ImageCache.key(url, maxPixel, referer: site.referer)
                guard ImageCache.shared.object(forKey: key) == nil else { continue }
                if let image = await ImageLoader.shared.image(url, referer: site.referer,
                                                              maxPixel: maxPixel, background: true),
                   !Task.isCancelled {
                    ImageCache.store(image, key)
                }
            }
        }
    }
}

// MARK: - Анимированные картинки (GIF, WebP, APNG)
enum AnimatedLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 60_000_000
        return c
    }()

    private static let decodes = ReaderWorkPool<CoverDecodeKey, UIImage?>(limit: 2, backgroundLimit: 1)

    static func cached(_ url: URL, _ px: CGFloat, referer: String) -> UIImage? {
        cache.object(forKey: CoverKey(url, px, referer).cacheKey)
    }

    static func clear() { cache.removeAllObjects() }

    static func load(_ url: URL, maxPixel: CGFloat, referer: String) async -> UIImage? {
        let key = CoverKey(url, maxPixel, referer)
        if let c = cache.object(forKey: key.cacheKey) { return c }
        var req = URLRequest(url: url)
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await RequestGate.engine.data(for: req, session: .shared, coalesce: true),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              !Task.isCancelled else { return nil }
        return try? await decodes.value(for: CoverDecodeKey(image: key, data: data), priority: .visible) {
            if let c = cache.object(forKey: key.cacheKey) { return c }
            guard let img = AnimatedLoader.decode(data, maxPixel: maxPixel), !Task.isCancelled else { return nil }
            let frames = max(1, img.images?.count ?? 1)
            cache.setObject(img, forKey: key.cacheKey, cost: Int(img.size.width * img.size.height * 4) * frames)
            return img
        }
    }

    nonisolated static func decode(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let n = CGImageSourceGetCount(src)
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        if n <= 1 {
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
        // Ключи ImageIO для GIF, WebP и APNG записаны строками: так они есть во всех версиях SDK.
        let dicts = ["{GIF}", "{WebP}", "{PNG}"]
        func delay(_ i: Int) -> Double {
            guard let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [String: Any] else { return 0.1 }
            for name in dicts {
                if let d = props[name] as? [String: Any] {
                    let v = (d["UnclampedDelayTime"] as? Double) ?? (d["DelayTime"] as? Double) ?? 0
                    if v > 0 || d["DelayTime"] != nil || d["UnclampedDelayTime"] != nil {
                        return v < 0.02 ? 0.1 : v
                    }
                }
            }
            return 0.1
        }
        // Слишком длинные анимации прореживаем, чтобы не съесть память.
        let step = Int((Double(n) / 90).rounded(.up))
        var frames: [UIImage] = []
        var total = 0.0
        var i = 0
        while i < n {
            guard !Task.isCancelled else { return nil }
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, i, opts as CFDictionary) {
                frames.append(UIImage(cgImage: cg))
            }
            for j in i..<min(i + step, n) { total += delay(j) }
            i += step
        }
        if frames.isEmpty { return nil }
        if frames.count == 1 { return frames[0] }
        return UIImage.animatedImage(with: frames, duration: max(total, 0.4))
    }
}
