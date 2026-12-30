import Foundation

enum LocalSearchRanges {
    static func find(query: String, in text: String, limit: Int) -> [NSRange] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count >= 2, limit > 0 else { return [] }
        let source = text as NSString
        var results = [NSRange]()
        var cursor = 0
        while cursor < source.length && results.count < limit {
            let r = source.range(of: value, options: [.caseInsensitive, .diacriticInsensitive],
                                 range: NSRange(location: cursor, length: source.length - cursor))
            guard r.location != NSNotFound, r.length > 0 else { break }
            results.append(r)
            cursor = NSMaxRange(r)
        }
        return results
    }
    static func context(_ hit: NSRange, in text: String) -> String {
        let source = text as NSString
        guard hit.location >= 0, hit.length >= 0, hit.location <= source.length,
              hit.length <= source.length - hit.location else { return "" }
        let first = max(0, hit.location - 40)
        let end = min(source.length, NSMaxRange(hit) + 70)
        let safe = source.rangeOfComposedCharacterSequences(for: NSRange(location: first, length: end - first))
        return (safe.location > 0 ? "…" : "") +
            source.substring(with: safe).replacingOccurrences(of: "\n", with: " ") +
            (NSMaxRange(safe) < source.length ? "…" : "")
    }
}
