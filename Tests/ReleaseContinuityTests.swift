import Foundation

@main
struct ReleaseContinuityTests {
    @MainActor static func main() async throws {
        let suite = "Yume.Continuity." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy = Data(#"{"17":{"c":99,"p":23,"b":0,"pct":40,"t":42}}"#.utf8)
        defaults.set(legacy, forKey: "readpos.v1")
        let store = ReadPosStore(defaults: defaults, interval: 50_000_000)
        precondition(store.get(17)?.p == 23)
        var observed = false
        for n in 1...150 {
            store.set(-42, ReadPos(c: 5, p: n, b: 0, pct: 25, t: 50, mangaFraction: 0.65, mangaSourcePage: n + 3))
            try await Task.sleep(nanoseconds: 5_000_000)
            if let pos = ReadPosStore(defaults: defaults).get(-42) {
                precondition(pos.p <= n && pos.mangaFraction == 0.65 && pos.mangaSourcePage == pos.p + 3)
                observed = true
                break
            }
        }
        precondition(observed, "Continuous reports must not postpone every checkpoint")
        store.set(-42, ReadPos(c: 6, p: 8, b: 0, pct: 80, t: 60))
        store.flush()
        // Duplicate lifecycle callbacks must not discard a real fractional move.
        let same = store.get(-42)!
        store.set(-42, same)
        var moved = same
        moved.mangaFraction = 0.125
        store.set(-42, moved)
        store.flush()
        precondition(ReadPosStore(defaults: defaults).get(-42) == moved)
        try await Task.sleep(nanoseconds: 80_000_000)
        let reopened = ReadPosStore(defaults: defaults)
        precondition(reopened.get(-42)?.c == 6 && reopened.get(17)?.p == 23)
        store.set(17, ReadPos(c: 7, p: 2, b: 0, pct: 12, t: 61))
        store.clear()
        try await Task.sleep(nanoseconds: 80_000_000)
        precondition(defaults.data(forKey: "readpos.v1") == nil)

        var registry = ChapterViewRegistry()
        let first = AccountSessionStamp(generation: UUID(), token: "fixture")
        let second = AccountSessionStamp(generation: UUID(), token: "fixture")
        func start(_ session: AccountSessionStamp, _ site: String = "manga") -> ChapterViewRegistry.Receipt? {
            registry.begin(session: session, site: site, title: 22, chapter: 100)
        }
        precondition(start(.init(generation: UUID(), token: nil)) == nil)
        let a = start(first)!
        precondition(start(first) == nil && start(first, "ranobe") != nil)
        let b = start(second)!
        registry.retry(a)
        precondition(start(second) == nil)
        registry.retry(b)
        precondition(start(second) != nil)
        print("Release continuity tests passed")
    }
}
