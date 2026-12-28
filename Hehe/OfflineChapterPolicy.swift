import Foundation

enum OfflineChapterPolicy {
    enum LocalError: LocalizedError {
        case unavailable
        var errorDescription: String? {
            "Не удалось открыть сохранённую главу: отсутствуют или повреждены локальные файлы. Другие загрузки не удалены. Попробуйте другую скачанную главу или повторно скачайте эту главу при наличии интернета."
        }
    }

    /// The manifest's file keys are authoritative for enumeration, not an
    /// online chapter list that may no longer include a downloaded chapter.
    static func orderedIDs(metadata: [Int], downloaded: Set<Int>) -> [Int] {
        var seen = Set<Int>()
        let known = metadata.filter { downloaded.contains($0) && seen.insert($0).inserted }
        return known + downloaded.subtracting(seen).sorted()
    }

    static func mergeMetadata<T>(incoming: [T], previous: [T], downloaded: Set<Int>,
                                 id: (T) -> Int) -> [T] {
        var seen = Set<Int>()
        let fresh = incoming.filter { seen.insert(id($0)).inserted }
        return fresh + previous.filter { downloaded.contains(id($0)) && seen.insert(id($0)).inserted }
    }

    static func resumeIndex(ids: [Int], position: Int?, last: Int?) -> Int? {
        if let position, let index = ids.firstIndex(of: position) { return index }
        if let last, let index = ids.firstIndex(of: last) { return index }
        return ids.isEmpty ? nil : 0
    }

    /// Unknown legacy manga manifests cannot safely identify their provider.
    static func sourceKey(storage: String, saved: String?) -> String? {
        if storage == "ranobe" { return "ranobe" }
        guard storage == "manga", let saved, ["manga", "hentai"].contains(saved) else { return nil }
        return saved
    }

    /// Advance only when the immediate next chapter in the saved full index
    /// is available. A missing intermediate chapter must not be skipped.
    static func continueIndex(ids: [Int], metadata: [Int], position: Int?, percent: Int?, last: Int?) -> Int? {
        if let position, percent == 100, let index = metadata.firstIndex(of: position),
           index + 1 < metadata.count, let next = ids.firstIndex(of: metadata[index + 1]) { return next }
        return resumeIndex(ids: ids, position: position, last: last)
    }

    /// Unknown or non-adjacent links never trigger automatic chapter changes.
    static func adjacent(from: Int, to: Int, order: [Int]) -> Bool {
        guard from != to, let lhs = order.firstIndex(of: from), let rhs = order.firstIndex(of: to),
              order.filter({ $0 == from }).count == 1, order.filter({ $0 == to }).count == 1 else { return false }
        return abs(lhs - rhs) == 1
    }

    /// Keep a full cached index during a repair using only saved chapters.
    static func mergeRepair<T>(incoming: [T], previous: [T], id: (T) -> Int) -> [T] {
        let fresh = Dictionary(incoming.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<Int>()
        var result = previous.filter { seen.insert(id($0)).inserted }.map { fresh[id($0)] ?? $0 }
        result += incoming.filter { seen.insert(id($0)).inserted }
        return result
    }

    enum Integrity: Equatable {
        case ready(total: Int)
        case incomplete(total: Int, missing: Int, damaged: Int)
        case unreadable
        var needsRepair: Bool {
            if case .ready = self { return false }
            return true
        }
        static func checked(total: Int, missing: Int, damaged: Int) -> Self {
            guard total >= 0, missing >= 0, damaged >= 0, missing <= total, damaged <= total - missing else { return .unreadable }
            return missing + damaged == 0 ? .ready(total: total) : .incomplete(total: total, missing: missing, damaged: damaged)
        }
    }

    static func canPurge(confirmedEnd: Bool, protected: Bool, current: Bool, knownSource: Bool) -> Bool {
        confirmedEnd && !protected && !current && knownSource
    }

    static func hasLocalFile(_ url: URL) -> Bool {
        guard url.isFileURL,
              let values = try? FileManager.default.attributesOfItem(atPath: url.path)
        else { return false }
        // URL resource values may cache a previous zero-byte size after a write.
        return (values[.type] as? FileAttributeType) == .typeRegular &&
            ((values[.size] as? NSNumber)?.int64Value ?? 0) > 0
    }
}
