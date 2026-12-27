import Foundation

struct LibraryPosition {
    let label: String?
    let fraction: Double?

    static func reading(_ saved: ReadPos?, chapter: Int?, title: String?) -> Self {
        guard let saved, chapter == saved.c, saved.p >= 0 else {
            return .init(label: title, fraction: nil)
        }
        let percent = min(100, max(0, saved.pct))
        let detail: String
        if let n = saved.n, n > 0, saved.p < n {
            detail = "стр. \(saved.p + 1)/\(n)"
        } else {
            detail = "\(percent)%"
        }
        let label = [title, detail].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return .init(label: label, fraction: Double(percent) / 100)
    }

    static func watching(title: String?, position: Double?, duration: Double?) -> Self {
        guard let p = position, let d = duration, d > 0, p >= 0, d.isFinite, p.isFinite else {
            return .init(label: title, fraction: nil)
        }
        let ratio = min(1, p / d)
        let label = [title, "\(Int(ratio * 100))%"].compactMap { $0 }.joined(separator: " · ")
        return .init(label: label, fraction: ratio)
    }

    // Only use a count delta when it matches the returned chapter list.
    static func unopened(ids: [Int], opened: Set<Int>, previous: Int?, total: Int?, delta: Int) -> [Int]? {
        let start: Int
        if let previous, let i = ids.firstIndex(of: previous) {
            start = i + 1
        } else if total == ids.count, delta > 0, delta <= ids.count {
            start = ids.count - delta
        } else {
            return nil
        }
        var seen = opened
        return ids.indices.dropFirst(start).filter { seen.insert(ids[$0]).inserted }
    }
}
