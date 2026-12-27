import Foundation

/// Public media URLs first: AirPlay receivers do not necessarily receive
/// application-supplied request headers. Legacy header options remain a local
/// compatibility fallback, never an attempt to override a provider's access rules.
enum AnimePlaybackPolicy {
    static func matches(_ term: String, number: String?, title: String) -> Bool {
        guard !term.isEmpty else { return true }
        if let n = Int(term), let number, let candidate = Int(number) { return n == candidate }
        return title.localizedStandardContains(term)
    }

    struct Attempt: Equatable {
        let url: URL
        let headers: [String: String]
    }

    /// Unready items report zero or invalid time; do not overwrite a saved resume point.
    static func validProgress(position: Double, duration: Double) -> Bool {
        guard position.isFinite, position > 1 else { return false }
        // Streams may not advertise duration until they are playing.
        return !duration.isFinite || duration >= 0
    }

    static func normalizedDuration(_ duration: Double, previous: Double?) -> Double {
        if duration.isFinite && duration > 0 { return duration }
        if let previous, previous.isFinite && previous > 0 { return previous }
        return 0
    }

    static func realAdvancement(from previous: Double, to position: Double) -> Bool {
        previous.isFinite && position.isFinite && position - previous > 0.3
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

 
/// Three consecutive four-second samples without advancement while play is requested.
/// A paused player is not a failure; the sample cannot prove a frame was rendered on Mac.
struct AirPlayProgressWatch {
    private var previous: Double
    private var stalled = 0

    init(position: Double) { previous = position }

    mutating func sample(position: Double, paused: Bool) -> Bool {
        let progressed = position.isFinite && previous.isFinite && abs(position - previous) > 0.3
        if progressed || paused { stalled = 0 }
        else { stalled += 1 }
        if position.isFinite { previous = position }
        return stalled >= 3
    }
}

/// New selection and fullscreen identities invalidate callbacks even for A→B→A.
struct PlaybackCallbackGate {
    private(set) var ticket = UUID()
    mutating func invalidate() { ticket = UUID() }
    func matches(_ candidate: UUID) -> Bool { ticket == candidate }
}

extension AnimePlaybackPolicy {
    /// A presenting view may reappear while the same player is still live.
    static func canReuse(loaded: Int, requested: Int, stopped: Bool, sessionMatches: Bool,
                         selected: Bool, activeSource: Bool) -> Bool {
        loaded == requested && !stopped && sessionMatches && selected && activeSource
    }
}
