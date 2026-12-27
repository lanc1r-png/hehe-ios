@main
struct HomeFeedTests {
    static func main() {
        var feed = HomeFeedPolicy(used: [1, 2])
        precondition(feed.take([1, 3, 3, 4], limit: 1, id: { $0 }) == [3])
        precondition(feed.take([2, 3, 4, 4, 5], limit: 3, id: { $0 }) == [4, 5])
        precondition(feed.used == [1, 2, 3, 4, 5])
        precondition(feed.take([6], limit: 0, id: { $0 }).isEmpty && !feed.used.contains(6))
        for id: Int? in [nil, 1, 2] {
            for pct in [0, 99, 100] {
                for next in [false, true] {
                    for offline in [false, true] {
                        let offer = HomeFeedPolicy.offerNext(savedID: id, currentID: 1, percent: pct,
                                                             hasNext: next, offline: offline)
                        precondition(offer == (id == 1 && pct == 100 && next && !offline))
                    }
                }
            }
        }
        print("Home shelf uniqueness and resume decisions passed")
    }
}
