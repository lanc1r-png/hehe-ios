import Foundation

@main
struct DiscoveryPolicyTests {
    static func main() {
        let fantasy = DiscoveryTraits(genres: ["Фэнтези"], tags: ["Магия"])
        let horror = DiscoveryTraits(genres: ["Ужасы"])
        let seeds = [
            DiscoverySeed(traits: fantasy, status: "done", rating: 9),
            DiscoverySeed(traits: horror, status: "dropped"),
            DiscoverySeed(traits: horror, rating: 10, hidden: true)
        ]
        let candidates = [
            DiscoveryCandidate(id: 1, traits: horror),
            DiscoveryCandidate(id: 2, traits: fantasy, minutes: 25),
            DiscoveryCandidate(id: 3, traits: fantasy),
            DiscoveryCandidate(id: 4, traits: .init()),
            DiscoveryCandidate(id: 2, traits: fantasy)
        ]
        let ranked = DiscoveryPolicy.rank(candidates, seeds: seeds, excluded: [3])
        precondition(ranked.map(\.id) == [2, 4, 1])
        precondition(ranked[0].reasons.contains("Жанр: Фэнтези"))
        precondition(ranked[1].reasons.isEmpty && ranked[2].score < 0)
        precondition(DiscoveryPolicy.rank(candidates, seeds: [], excluded: []).map(\.id) == [1, 2, 3, 4])
        precondition(DiscoveryPolicy.fits(25, budget: 30))
        precondition(!DiscoveryPolicy.fits(nil, budget: 30))
        precondition(!DiscoveryPolicy.fits(45, budget: 30))
        precondition(DiscoveryPolicy.minutes("24 мин.") == 24)
        precondition(DiscoveryPolicy.minutes("90 minutes") == 90)
        precondition(DiscoveryPolicy.minutes("24–26 мин") == nil)
        precondition(DiscoveryPolicy.minutes("1 ч 20 мин") == nil)
        precondition(DiscoveryPolicy.minutes("24") == nil)
        precondition(DiscoveryPolicy.shelf(ranked, reserved: [2], limit: 3).map(\.id) == [4])
        precondition(DiscoveryPolicy.shelf(ranked, reserved: [], limit: 2).map(\.id) == [2, 4])
        precondition(DiscoveryPolicy.preferredIDs([(1, 4), (2, 6), (1, 4), (3, -1), (2, -3)], limit: 3) == [1, 2])
        print("Discovery policy tests passed")
    }
}
