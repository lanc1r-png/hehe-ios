import Foundation

private actor PrefetchProbe {
    var started: [Int] = []
    var cancelled: [Int] = []
    func work(_ id: Int) async {
        started.append(id)
        do { try await Task.sleep(nanoseconds: 5_000_000_000) }
        catch { cancelled.append(id) }
    }
    func snapshot() -> ([Int], [Int]) { (started, cancelled) }
}

@main
struct ReaderImageFetchTests {
    static func eventually(_ condition: () async -> Bool) async {
        for _ in 0..<300 {
            if await condition() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Timed out waiting for prefetch")
    }

    @MainActor static func main() async {
        precondition(!ReaderImageFetchPolicy.needsBase("https://cdn.example/1.jpg"))
        precondition(ReaderImageFetchPolicy.needsBase("//manga/title/1.jpg"))
        precondition(ReaderImageFetchPolicy.needsBase("manga/1.png"))
        let a = URL(string: "https://a.example/page")!
        let b = URL(string: "https://b.example/page")!
        let c = URL(fileURLWithPath: "/tmp/page.jpg")
        precondition(ReaderImageFetchPolicy.ordered([a, b, a, c], preferredHost: "b.example") == [c, b, a])
        precondition(ReaderImageFetchPolicy.ordered([a, b], preferredHost: "missing") == [a, b])
        precondition(ReaderImageFetchPolicy.ordered([c], preferredHost: "b.example") == [c])
        for status in [400, 401, 403, 404, 410] { precondition(!ReaderImageFetchPolicy.retryHTTP(status)) }
        for status in [408, 429, 500, 503, 599] { precondition(ReaderImageFetchPolicy.retryHTTP(status)) }
        precondition(ReaderImageFetchPolicy.remaining(start: 10, now: 35) == 35)
        precondition(ReaderImageFetchPolicy.remaining(start: 10, now: 100) == 0)
        let edits = ReaderStripEdits.between(old: [1, 2, 3], new: [0, 1, 2, 3, 4])!
        precondition(edits.removed.isEmpty && edits.inserted == [0, 4])
        let shift = ReaderStripEdits.between(old: [0, 1, 2, 3], new: [1, 2, 3, 4])!
        precondition(shift.removed == [0] && shift.inserted == [3])
        precondition(ReaderStripEdits.between(old: [1, 2], new: [2, 1]) == nil)
        precondition(ReaderStripEdits.between(old: [1, 2], new: [3, 4]) == nil)

        let pool = ReaderPrefetchWindow<Int>(), probe = PrefetchProbe()
        func update(_ near: [Int], _ disk: [Int], _ batch: Int) {
            pool.update(near: near, disk: disk, batch: batch,
                        decode: { await probe.work($0) }, warm: { await probe.work($0) })
        }
        update([1, 2], [3, 4], 1)
        await eventually { let s = await probe.snapshot(); return Set(s.0) == [1, 2, 3] }
        update([2, 5], [3, 4], 1)
        await eventually { let s = await probe.snapshot(); return s.0.contains(5) && s.1.contains(1) }
        let state = await probe.snapshot()
        precondition(state.0.filter { $0 == 2 }.count == 1 && state.0.filter { $0 == 3 }.count == 1)
        precondition(!state.0.contains(4) && !state.1.contains(2) && !state.1.contains(3))
        pool.cancel()
        await eventually { let s = await probe.snapshot(); return Set(s.1) == [1, 2, 3, 5] }
        var warmed: [Int] = []
        func enqueue(_ ids: [Int]) {
            pool.update(near: [], disk: ids, batch: 1, decode: { _ in },
                        warm: { id in warmed.append(id) })
        }
        let long = Array(0..<500)
        enqueue(long + long)
        await eventually { warmed.count == 500 }
        precondition(warmed == long)
        enqueue(Array(200..<502))
        await eventually { warmed.count == 502 }
        precondition(warmed == Array(0..<502))
        pool.cancel()
        enqueue([0,1])
        await eventually { warmed.count == 504 }
        precondition(Array(warmed.suffix(2)) == [0,1])
        pool.cancel()
        print("Reader image fetch: mirror ordering, retry budget, stable strip edits, overlapping prefetch and cancellation passed")
    }
}
