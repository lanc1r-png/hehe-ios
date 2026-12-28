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
    // Preserve the established ReadStore keys even if another tab is active.
    static func readKey(title: Int, site: String) -> Int {
        switch site {
        case "hentai": return -(title + 500_000_000)
        case "manga": return -title
        default: return title
        }
    }

    static func nextIndices(after index: Int, count: Int, total: Int) -> [Int] {
        guard index >= 0, index < total, count > 0 else { return [] }
        let start = index + 1
        return Array(start..<(start + min(count, total - start)))
    }
}

/// Identity of a physical offline folder, not a catalog title ID alone.
enum OfflineTitleStorage: String, CaseIterable, Hashable {
    case manga, ranobe
    static func forSite(_ site: String) -> Self? {
        switch site {
        case "manga", "hentai": return .manga
        case "ranobe": return .ranobe
        default: return nil
        }
    }
}

struct OfflineTitleKey: Hashable {
    let storage: OfflineTitleStorage
    let title: Int

    func matches(_ job: DownloadKey) -> Bool {
        OfflineTitleStorage.forSite(job.site) == storage && job.title == title
    }
    var sites: [String] { storage == .manga ? ["manga", "hentai"] : ["ranobe"] }
    var protectionPrefix: String { "\(storage.rawValue):\(title):" }
}

enum OfflineTitleSelection {
    static func existing(_ selected: Set<OfflineTitleKey>, available: Set<OfflineTitleKey>) -> Set<OfflineTitleKey> {
        selected.intersection(available)
    }
}

/// Select a finite reading reserve, not simply the next N missing files.
enum SmartDownloadPolicy {
    static func trip(ids: [Int], start: Int, count: Int, completed: Set<Int>,
                     saved: Set<Int>, queued: Set<Int>) -> (coverage: [Int], targets: [Int]) {
        guard count > 0 else { return ([], []) }
        var seen = Set<Int>()
        let coverage = Array(ids.dropFirst(max(0, min(start, ids.count))).filter {
            !completed.contains($0) && seen.insert($0).inserted
        }.prefix(count))
        return (coverage, coverage.filter { !saved.contains($0) && !queued.contains($0) })
    }

    static func estimate(average: Int?, count: Int) -> Int? {
        guard let average, average > 0, count >= 0 else { return nil }
        let (bytes, overflow) = average.multipliedReportingOverflow(by: count)
        return overflow ? nil : bytes
    }
}
