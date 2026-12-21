import Foundation

struct DownloadKey: Codable, Hashable {
    let site: String
    let title: Int
    let chapter: Int
}

enum DownloadQueueState: String, Codable, Hashable {
    case queued, running, paused, failed
    var restored: Self { self == .running ? .queued : self }
}

enum DownloadQueuePolicy {
    static func nextIndices(after index: Int, count: Int, total: Int) -> [Int] {
        guard index >= 0, index < total, count > 0 else { return [] }
        let start = index + 1
        return Array(start..<(start + min(count, total - start)))
    }
}
