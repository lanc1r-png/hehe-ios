import Foundation

/// Public media URLs first: AirPlay receivers do not necessarily receive
/// application-supplied request headers. Legacy header options remain a local
/// compatibility fallback, never an attempt to override a provider's access rules.
enum AnimePlaybackPolicy {
    struct Attempt: Equatable {
        let url: URL
        let headers: [String: String]
    }

    static func uniqueURLs(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        return urls.filter { seen.insert($0).inserted }
    }

    static func attempts(urls: [URL], fallbackHeaders: [[String: String]]) -> [Attempt] {
        let urls = uniqueURLs(urls)
        var result = urls.map { Attempt(url: $0, headers: [:]) }
        for url in urls {
            for headers in fallbackHeaders where !headers.isEmpty {
                let attempt = Attempt(url: url, headers: headers)
                if !result.contains(attempt) { result.append(attempt) }
            }
        }
        return result
    }
}
