import Foundation

/// Source identities, independent of title count or the current tab.
struct LibraryRelease: Codable, Equatable, Identifiable, Sendable {
    let id: Int
    let label: String
    let date: Date?
}

struct LibraryReleaseSnapshot: Codable, Equatable, Sendable {
    var order: [Int] = []
    var retired: Set<Int> = []
    var pending: [LibraryRelease] = []
    // Keep an old count when the previous format cannot identify its individual parts.
    var legacyCount = 0
    var recent: [LibraryRelease]? = nil

    var newCount: Int { max(legacyCount, pending.count) }

    static func reconcile(previous: Self?, releases: [LibraryRelease], opened: Set<Int>,
                          cutoff: Date?, legacyCount: Int, now: Date) -> Self {
        var unique = Set<Int>()
        let list = releases.filter { ($0.date.map { $0 <= now } ?? true) && unique.insert($0.id).inserted }
        // A transient empty response cannot erase an established index.
        if list.isEmpty, let previous, !previous.order.isEmpty { return previous }
        let current = Set(list.map(\.id))
        let known = previous.map { Set($0.order).union($0.retired) } ?? []
        let baseline = cutoff ?? now.addingTimeInterval(-14 * 86400)
        var pending = Dictionary((previous?.pending ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in list where !opened.contains(item.id) && !known.contains(item.id) {
            if let date = item.date, date > now { continue }
            // Existing snapshots also detect undated new parts; the first scan
            // only backfills publications with a confirmed date.
            if previous != nil || (item.date.map { $0 > baseline } ?? false) { pending[item.id] = item }
        }
        let oldEstimate = previous?.legacyCount ?? max(0, legacyCount)
        let removed = pending.keys.filter { opened.contains($0) }
        for id in removed { pending[id] = nil }
        let values = pending.values.sorted {
            let lhs = $0.date ?? .distantPast, rhs = $1.date ?? .distantPast
            if lhs != rhs { return lhs > rhs }
            return $0.id > $1.id
        }
        let estimate = max(0, oldEstimate - removed.count)
        let dates = Dictionary((previous?.recent ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = list.compactMap { part -> LibraryRelease? in
            guard let date = part.date ?? dates[part.id]?.date, date <= now, now.timeIntervalSince(date) < 30 * 86400 else { return nil }
            return LibraryRelease(id: part.id, label: part.label, date: date)
        }
        return Self(order: list.map(\.id), retired: known.subtracting(current), pending: values,
                    legacyCount: values.count >= estimate ? 0 : estimate,
                    recent: recent)
    }

    mutating func opened(_ id: Int) {
        let before = pending.count
        pending.removeAll { $0.id == id }
        if pending.count != before { legacyCount = max(0, legacyCount - 1) }
    }

    mutating func acknowledge() {
        pending.removeAll()
        legacyCount = 0
    }

    func position(part: Int?, fraction: Double) -> Double? {
        guard let part, let index = order.firstIndex(of: part), !order.isEmpty,
              fraction.isFinite else { return nil }
        return (Double(index) + max(0, min(1, fraction))) / Double(order.count)
    }
}

enum LibraryUpdatePolicy {
    static func follows(status: String?) -> Bool { status != "dropped" }

    static func due(checked: Date?, attempted: Date?, now: Date, force: Bool) -> Bool {
        if force { return true }
        if let attempted, now.timeIntervalSince(attempted) < 120 { return false }
        return checked.map { now.timeIntervalSince($0) >= 1800 } ?? true
    }
}
