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

    static func hasLocalFile(_ url: URL) -> Bool {
        guard url.isFileURL,
              let values = try? FileManager.default.attributesOfItem(atPath: url.path)
        else { return false }
        // URL resource values may cache a previous zero-byte size after a write.
        return (values[.type] as? FileAttributeType) == .typeRegular &&
            ((values[.size] as? NSNumber)?.int64Value ?? 0) > 0
    }
}
