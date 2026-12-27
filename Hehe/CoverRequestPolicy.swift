import Foundation

/// Decoded images depend on the source context as well as output size.
struct CoverKey: Hashable, Sendable {
    let url: URL
    let referer: String
    let pixels: Int

    init(_ url: URL, _ pixels: CGFloat, _ referer: String) {
        self.url = url
        self.pixels = Int(pixels)
        self.referer = url.isFileURL ? "" : referer
    }

    var cacheKey: NSString {
        "\(pixels):\(referer.utf8.count):\(referer):\(url.absoluteString)" as NSString
    }
}

enum CoverRequestPolicy {
    static func candidates(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        var result: [URL] = []
        for url in urls where !url.isFileURL && seen.insert(url).inserted {
            result.append(url)
            if result.count == 8 { break }
        }
        return result
    }

    /// The network scheduler owns Retry-After. Only transient transport failures
    /// and selected server errors consume this additional foreground budget.
    static func bytes(background: Bool,
                      wait: (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) },
                      fetch: () async throws -> (Data, Int)) async throws -> Data? {
        let retries = background ? 0 : 2
        for attempt in 0...retries {
            try Task.checkCancellation()
            do {
                let (data, status) = try await fetch()
                try Task.checkCancellation()
                if (200..<300).contains(status) { return data.isEmpty ? nil : data }
                guard [408, 500, 502, 503, 504].contains(status) else { return nil }
            } catch let error as URLError {
                guard [.timedOut, .networkConnectionLost, .cannotConnectToHost,
                       .cannotFindHost, .dnsLookupFailed].contains(error.code) else { throw error }
            }
            guard attempt < retries else { return nil }
            try Task.checkCancellation()
            try await wait(UInt64(attempt + 1) * 500_000_000)
        }
        return nil
    }
}
