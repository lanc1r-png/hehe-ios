import Foundation

struct DiscoveryTraits {
    var genres: [String] = []
    var tags: [String] = []
    var authors: [String] = []

    var features: [String: String] {
        var result: [String: String] = [:]
        for (prefix, values) in [("g", genres), ("t", tags), ("a", authors)] {
            for value in values {
                let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { result[prefix + ":" + name.lowercased()] = name }
            }
        }
        return result
    }
}

struct DiscoverySeed {
    let traits: DiscoveryTraits
    var status: String? = nil
    var rating: Int? = nil
    var heardOf = false
    var favorite = false
    var rereading = false
    var collected = false
    var hidden = false

    var weight: Int {
        if hidden { return 0 }
        if status == "dropped" || (rating ?? 10) <= 4 { return -4 }
        if let rating, rating >= 8 { return 6 + (rereading ? 2 : 0) }
        if let rating, rating <= 5 { return 0 }
        let base = status == "done" ? 4 : (status == "active" || heardOf ? 3 : (favorite ? 1 : 0))
        return base + (collected ? 1 : 0) + (rereading ? 2 : 0)
    }
}

struct DiscoveryCandidate {
    let id: Int
    let traits: DiscoveryTraits
    var minutes: Int? = nil
}

struct DiscoveryMatch: Identifiable {
    let candidate: DiscoveryCandidate
    let score: Int
    let reasons: [String]
    var id: Int { candidate.id }
}

enum DiscoveryPolicy {
    static func rank(_ candidates: [DiscoveryCandidate], seeds: [DiscoverySeed], excluded: Set<Int>) -> [DiscoveryMatch] {
        var weights: [String: Int] = [:]
        for seed in seeds where seed.weight != 0 {
            for feature in seed.traits.features.keys {
                weights[feature, default: 0] += seed.weight
            }
        }
        var seen = excluded
        let matches = candidates.compactMap { candidate -> DiscoveryMatch? in
            guard seen.insert(candidate.id).inserted else { return nil }
            let features = candidate.traits.features
            let ranked = features.keys.sorted {
                let lhs = contribution($0, weights), rhs = contribution($1, weights)
                return lhs == rhs ? $0 < $1 : lhs > rhs
            }
            // Only a few strongest features contribute, avoiding bias toward heavily tagged titles.
            let positives = ranked.filter { contribution($0, weights) > 0 }.prefix(4)
            let negatives = ranked.filter { contribution($0, weights) < 0 }.suffix(4)
            let score = positives.reduce(0) { $0 + contribution($1, weights) }
                + negatives.reduce(0) { $0 + contribution($1, weights) }
            let reasons = positives.prefix(2).compactMap { key -> String? in
                guard let name = features[key] else { return nil }
                return (key.hasPrefix("a:") ? "Автор: " : key.hasPrefix("g:") ? "Жанр: " : "Тег: ") + name
            }
            return DiscoveryMatch(candidate: candidate, score: score, reasons: score > 0 ? reasons : [])
        }
        // Preserve the supplied popular/fresh order for equal evidence (including cold start).
        return matches.enumerated().sorted {
            $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score > $1.element.score
        }.map(\.element)
    }

    /// Prefer positive evidence; neutral candidates are an honest catalog fallback.
    static func shelf(_ ranked: [DiscoveryMatch], reserved: Set<Int>, limit: Int) -> [DiscoveryMatch] {
        Array(ranked.filter { $0.score >= 0 && !reserved.contains($0.id) }.prefix(max(0, limit)))
    }

    /// Aggregate provider IDs with the same positive/negative weights as ranking.
    static func preferredIDs(_ signals: [(id: Int, weight: Int)], limit: Int) -> [Int] {
        var weights: [Int: Int] = [:]
        for signal in signals { weights[signal.id, default: 0] += signal.weight }
        return Array(weights.filter { $0.value > 0 }.sorted {
            $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value
        }.prefix(max(0, limit)).map(\.key))
    }

    private static func contribution(_ key: String, _ weights: [String: Int]) -> Int {
        let factor = key.hasPrefix("a:") ? 3 : key.hasPrefix("g:") ? 2 : 1
        return max(-12, min(12, weights[key, default: 0])) * factor
    }

    static func fits(_ minutes: Int?, budget: Int?) -> Bool {
        guard let budget else { return true }
        guard let minutes, minutes > 0 else { return false }
        return minutes <= budget
    }

    /// Accept only an explicitly labelled minute value; ranges, hours and bare numbers are ambiguous.
    static func minutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let range = value.range(of: #"^[0-9]{1,3}\s*(мин\.?|минут[аы]?|min\.?|minutes?)$"#, options: .regularExpression),
              range.lowerBound == value.startIndex, range.upperBound == value.endIndex,
              let n = Int(value.prefix(while: { $0.isNumber })), n > 0 else { return nil }
        return n
    }
}
