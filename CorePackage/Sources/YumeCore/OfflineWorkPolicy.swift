import Foundation

public struct OfflineWorkKey: Hashable, Codable {
    public let site: String
    public let title: Int
    public let chapter: Int
    public init(site: String, title: Int, chapter: Int) {
        self.site = site; self.title = title; self.chapter = chapter
    }
    public var valid: Bool { ["manga", "hentai", "ranobe"].contains(site) && title > 0 && chapter > 0 }
}

public enum OfflineWorkState: String, Codable, Hashable {
    case queued, running, paused, failed
    public var restored: Self { self == .running ? .queued : self }
}

public enum OfflineWorkPolicy {
    // A small physical-disk reserve is independent of the optional in-app quota.
    public static let minimumFreeBytes: Int64 = 64 * 1024 * 1024
    public static func hasRoom(used: Int, limit: Int, available: Int64?) -> Bool {
        (limit <= 0 || used < limit) && (available.map { $0 >= minimumFreeBytes } ?? true)
    }
    public static func availableBytes(at url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity).map { Int64($0) }
    }
    public static func retryHTTP(_ status: Int) -> Bool { (500...599).contains(status) }
    public static func retryNetwork(_ error: URLError) -> Bool {
        [.timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed].contains(error.code)
    }
    public static func delay(attempt: Int) -> UInt64 {
        UInt64(max(1, min(attempt + 1, 2))) * 3_000_000_000
    }
    public static func trip(ids: [Int], start: Int, count: Int, completed: Set<Int>,
                            saved: Set<Int>, queued: Set<Int>) -> (coverage: [Int], targets: [Int]) {
        guard count > 0 else { return ([], []) }
        var seen = Set<Int>()
        let coverage = Array(ids.dropFirst(max(0, min(start, ids.count))).filter {
            !completed.contains($0) && seen.insert($0).inserted
        }.prefix(count))
        return (coverage, coverage.filter { !saved.contains($0) && !queued.contains($0) })
    }
}
