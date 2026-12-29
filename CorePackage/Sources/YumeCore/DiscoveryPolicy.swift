import Foundation

public struct DiscoveryTraits {
    public var genres: [String] = []
    public var tags: [String] = []
    public var authors: [String] = []

    public init(genres: [String] = [], tags: [String] = [], authors: [String] = []) {
        self.genres = genres; self.tags = tags; self.authors = authors
    }
    public var features: [String: String] {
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

public struct DiscoverySeed {
    public let traits: DiscoveryTraits
    public var status: String? = nil
    public var rating: Int? = nil
    public var heardOf = false
    public var favorite = false
    public var rereading = false
    public var collected = false
    public var hidden = false

    public init(traits: DiscoveryTraits, status: String? = nil, rating: Int? = nil,
                heardOf: Bool = false, favorite: Bool = false, rereading: Bool = false,
                collected: Bool = false, hidden: Bool = false) {
        self.traits = traits; self.status = status; self.rating = rating; self.heardOf = heardOf
        self.favorite = favorite; self.rereading = rereading; self.collected = collected; self.hidden = hidden
    }
    public var weight: Int {
        if hidden { return 0 }
        if status == "dropped" || (rating ?? 10) <= 4 { return -4 }
        if let rating, rating >= 8 { return 6 + (rereading ? 2 : 0) }
        if let rating, rating <= 5 { return 0 }
        let base = status == "done" ? 4 : (status == "active" || heardOf ? 3 : (favorite ? 1 : 0))
        return base + (collected ? 1 : 0) + (rereading ? 2 : 0)
    }
}

public struct DiscoveryCandidate {
    public let id: Int
    public let traits: DiscoveryTraits
    public var minutes: Int? = nil
    public init(id: Int, traits: DiscoveryTraits, minutes: Int? = nil) {
        self.id = id; self.traits = traits; self.minutes = minutes
    }
}

public struct DiscoveryMatch: Identifiable {
    public let candidate: DiscoveryCandidate
    public let score: Int
    public let reasons: [String]
    public var id: Int { candidate.id }
    public init(candidate: DiscoveryCandidate, score: Int, reasons: [String]) {
        self.candidate = candidate; self.score = score; self.reasons = reasons
    }
}

public enum DiscoveryMode: String, CaseIterable, Hashable {
    case balanced, familiar, explore
}

public enum DiscoveryPolicy {
    public static func rank(_ candidates: [DiscoveryCandidate], seeds: [DiscoverySeed], excluded: Set<Int>) -> [DiscoveryMatch] {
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
    public static func shelf(_ ranked: [DiscoveryMatch], reserved: Set<Int>, limit: Int) -> [DiscoveryMatch] {
        arrange(ranked, reserved: reserved, mode: .balanced, limit: limit)
    }

    /// Keep disinterest/negative evidence out of all modes. Diversify the
    /// balanced shelf within each evidence group without inventing match reasons.
    public static func arrange(_ ranked: [DiscoveryMatch], reserved: Set<Int> = [],
                               mode: DiscoveryMode, limit: Int) -> [DiscoveryMatch] {
        guard limit > 0 else { return [] }
        var seen = reserved
        let eligible = ranked.filter { $0.score >= 0 && seen.insert($0.id).inserted }
        let positive = eligible.filter { $0.score > 0 }
        let neutral = eligible.filter { $0.score == 0 }
        if mode == .familiar { return Array((positive + neutral).prefix(limit)) }
        if mode == .explore { return Array((neutral + positive).prefix(limit)) }
        var genreUse: [String: Int] = [:]
        var result: [DiscoveryMatch] = []
        for group in [positive, neutral] {
            var remaining = group
            while !remaining.isEmpty && result.count < limit {
                func genres(_ match: DiscoveryMatch) -> [String] {
                    match.candidate.traits.features.keys.filter { $0.hasPrefix("g:") }
                }
                func adjusted(_ match: DiscoveryMatch) -> Int {
                    match.score - 8 * (genres(match).map { genreUse[$0, default: 0] }.max() ?? 0)
                }
                var best = 0
                for index in remaining.indices where adjusted(remaining[index]) > adjusted(remaining[best]) { best = index }
                let match = remaining.remove(at: best)
                result.append(match)
                for genre in genres(match) { genreUse[genre, default: 0] += 1 }
            }
        }
        return result
    }

    /// Aggregate provider IDs with the same positive/negative weights as ranking.
    public static func preferredIDs(_ signals: [(id: Int, weight: Int)], limit: Int) -> [Int] {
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

    public static func fits(_ minutes: Int?, budget: Int?) -> Bool {
        guard let budget else { return true }
        guard let minutes, minutes > 0 else { return false }
        return minutes <= budget
    }

    /// Accept only an explicitly labelled minute value; ranges, hours and bare numbers are ambiguous.
    public static func minutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let range = value.range(of: #"^[0-9]{1,3}\s*(мин\.?|минут[аы]?|min\.?|minutes?)$"#, options: .regularExpression),
              range.lowerBound == value.startIndex, range.upperBound == value.endIndex,
              let n = Int(value.prefix(while: { $0.isNumber })), n > 0 else { return nil }
        return n
    }
}
