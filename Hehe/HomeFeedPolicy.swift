/// Reserve a title once across the visible shelves of a single platform.
struct HomeFeedPolicy {
    private(set) var used: Set<Int>

    mutating func take<T>(_ candidates: [T], limit: Int, id: (T) -> Int) -> [T] {
        var result: [T] = []
        for candidate in candidates {
            if result.count >= limit { break }
            if used.insert(id(candidate)).inserted { result.append(candidate) }
        }
        return result
    }

    static func offerNext(savedID: Int?, currentID: Int, percent: Int,
                          hasNext: Bool, offline: Bool) -> Bool {
        !offline && hasNext && savedID == currentID && percent == 100
    }
}
