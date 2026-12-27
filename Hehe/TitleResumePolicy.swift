/// The visible action and the player must resolve to the same entry.
enum TitleResumePolicy {
    static func target(previous: Int?, finished: Bool, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let previous, (0..<count).contains(previous) else { return 0 }
        return finished && previous + 1 < count ? previous + 1 : previous
    }
}
