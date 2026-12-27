import Foundation

private actor Probe {
    private var starts: [String] = []
    private var gates: [String: CheckedContinuation<Void, Never>] = [:]

    func work(_ name: String, result: Int) async throws -> Int {
        starts.append(name)
        await withCheckedContinuation { gates[name] = $0 }
        try Task.checkCancellation()
        return result
    }
    func started(_ name: String) -> Bool { starts.contains(name) }
    func order() -> [String] { starts }
    func release(_ name: String) { gates.removeValue(forKey: name)?.resume() }
}

@main
struct ReaderWorkPoolTests {
    private static func eventually(_ condition: () async -> Bool) async {
        for _ in 0..<500 {
            if await condition() { return }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        fatalError("Timed out waiting for reader work pool state")
    }

    private static func cancelled(_ task: Task<Int, Error>) async {
        do { _ = try await task.value; fatalError("Expected cancellation") }
        catch is CancellationError {}
        catch { fatalError("Unexpected error: \(error)") }
    }

    static func main() async throws {
        // Same key: one operation, independently cancellable subscribers.
        do {
            let pool = ReaderWorkPool<String, Int>(limit: 2, backgroundLimit: 1)
            let probe = Probe()
            let a = Task { try await pool.value(for: "page", priority: .near) { try await probe.work("first", result: 42) } }
            await eventually { await probe.started("first") }
            let b = Task { try await pool.value(for: "page", priority: .visible) { try await probe.work("duplicate", result: 0) } }
            await eventually { await pool.counts().waiters == 2 }
            a.cancel()
            await cancelled(a)
            let active = await pool.counts()
            precondition(active.jobs == 1 && active.running == 1 && active.waiters == 1)
            await probe.release("first")
            let actual = try await b.value
            precondition(actual == 42)
            let order = await probe.order()
            precondition(order == ["first"])
        }
        // Last subscriber cancellation: no concurrent replacement until the
        // cancelled generation actually exits; no stale completion erases it.
        do {
            let pool = ReaderWorkPool<String, Int>(limit: 2, backgroundLimit: 1)
            let probe = Probe()
            let a = Task { try await pool.value(for: "same", priority: .visible) { try await probe.work("old", result: 1) } }
            await eventually { await probe.started("old") }
            a.cancel()
            await cancelled(a)
            let b = Task { try await pool.value(for: "same", priority: .visible) { try await probe.work("new", result: 2) } }
            await eventually { await pool.counts().waiters == 1 }
            let running = await pool.counts().running
            precondition(running == 1)
            await probe.release("old")
            await eventually { await probe.started("new") }
            await probe.release("new")
            let result = try await b.value
            precondition(result == 2)
            await eventually { let counts = await pool.counts(); return counts.jobs == 0 && counts.running == 0 }
        }
        // Background reservation and queued promotion; cancel a queued waiter.
        do {
            let pool = ReaderWorkPool<String, Int>(limit: 2, backgroundLimit: 1)
            let probe = Probe()
            let warm = Task { try await pool.value(for: "warm", priority: .warm) { try await probe.work("warm", result: 1) } }
            await eventually { await probe.started("warm") }
            let queued = Task {
                try await pool.valueWithPriority(for: "queued", priority: .warm) { priority in
                    // A promoted waiter must affect the nested operation, not
                    // merely the order of this pool's admission.
                    try await probe.work("queued", result: priority.rawValue + 10)
                }
            }
            await eventually { await pool.counts().waiters == 2 }
            let near = Task { try await pool.value(for: "near", priority: .near) { try await probe.work("near", result: 3) } }
            await eventually { await pool.counts().waiters == 3 }
            let foreground = Task { try await pool.value(for: "current", priority: .visible) { try await probe.work("current", result: 4) } }
            await eventually { await probe.started("current") }
            let order = await probe.order()
            precondition(order == ["warm", "current"])
            let promoted = Task { try await pool.value(for: "queued", priority: .visible) { try await probe.work("duplicate", result: 99) } }
            await eventually { await pool.counts().waiters == 5 }
            near.cancel()
            await cancelled(near)
            await probe.release("current")
            await eventually { await probe.started("queued") }
            await probe.release("queued")
            await probe.release("warm")
            let w = try await warm.value
            let q = try await queued.value
            let f = try await foreground.value
            let p = try await promoted.value
            let results = [w, q, f, p]
            precondition(results == [1, 12, 4, 12])
            let finalOrder = await probe.order()
            precondition(finalOrder == ["warm", "current", "queued"])
        }
        // Navigator dismissal cancels queued/active thumbnail subscriptions
        // without blocking the independent foreground page on a shared pool.
        do {
            let pool = ReaderWorkPool<String, Int>(limit: 2, backgroundLimit: 1)
            let probe = Probe()
            let preview = Task { try await pool.value(for: "thumb1", priority: .warm) { try await probe.work("thumb1", result: 1) } }
            await eventually { await probe.started("thumb1") }
            let queued = Task { try await pool.value(for: "thumb2", priority: .warm) { try await probe.work("thumb2", result: 2) } }
            await eventually { await pool.counts().waiters == 2 }
            let active = Task { try await pool.value(for: "visible", priority: .visible) { try await probe.work("visible", result: 3) } }
            await eventually { await probe.started("visible") }
            queued.cancel()
            await cancelled(queued)
            preview.cancel()
            await cancelled(preview)
            await probe.release("thumb1")
            await probe.release("visible")
            let actual = try await active.value
            precondition(actual == 3)
            await eventually { let counts = await pool.counts(); return counts.jobs == 0 && counts.running == 0 }
            let order = await probe.order()
            precondition(order == ["thumb1", "visible"])
        }
        // Failure doesn't poison a key, different keys stay independent.
        do {
            let pool = ReaderWorkPool<String, Int>(limit: 1, backgroundLimit: 1)
            enum Failure: Error { case expected }
            do {
                _ = try await pool.value(for: "retry", priority: .visible) { throw Failure.expected }
                fatalError("Expected failure")
            } catch Failure.expected {}
            let result = try await pool.value(for: "retry", priority: .visible) { 7 }
            precondition(result == 7)
        }
        // Legacy normal-page sizing is retained; exceptional strips have an area budget.
        precondition(ReaderDecodePolicy.targetWidth(screenPixels: 1206) == 1300)
        precondition(ReaderDecodePolicy.targetWidth(screenPixels: 1500) == 1500)
        precondition(ReaderDecodePolicy.targetWidth(screenPixels: 2000) == 1600)
        precondition(ReaderDecodePolicy.targetWidth(screenPixels: .nan) == 1300)
        for width in [CGFloat(600), 1080, 2048, 3200] {
            for ratio in [CGFloat(1.0), 1.7, 2.2, 2.3, 10, 30] {
                let height = width * ratio
                let old = max(min(max(width, height) * min(1, (ratio <= 2.2 ? 2210 : 1300) / width), 16000), 64)
                let actual = ReaderDecodePolicy.maxPixel(width: width, height: height, targetWidth: 1300)
                // Use the same height/width calculation as the production policy at its boundary.
                let preciseOld = max(min(max(width, height) * min(1, (height / width <= 2.2 ? 2210 : 1300) / width), 16000), 64)
                let aspect = height / width
                if aspect <= 2.2 || preciseOld * preciseOld / aspect <= ReaderDecodePolicy.stripPixelBudget {
                    precondition(abs(actual - preciseOld) < 0.00001)
                } else {
                    precondition(actual < preciseOld)
                    precondition(actual * actual / aspect <= ReaderDecodePolicy.stripPixelBudget)
                }
                precondition(old > 0)
                precondition(ReaderDecodePolicy.maxPixel(width: width, height: height, targetWidth: 1600) >= actual)
            }
        }
        let long = ReaderDecodePolicy.maxPixel(width: 1600, height: 16000, targetWidth: 1600)
        precondition(long < 16000 && long * long / 10 <= ReaderDecodePolicy.stripPixelBudget)
        precondition(ReaderDecodePolicy.maxPixel(width: 1600, height: 1600, targetWidth: 1600) == 1600)
        precondition(ReaderDecodePolicy.maxPixel(width: 0, height: 20, targetWidth: 1300) == 4096)
        print("Reader work pool: sharing, cancellation, generation safety, priority promotion, reservation, retry and strip pixel budget passed")
    }
}
