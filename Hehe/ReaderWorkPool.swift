import Foundation

/// A priority-aware, reference-counted registry. All state and continuation
/// ownership live in this actor; work itself runs off the caller's executor.
enum ReaderWorkPriority: Int, Comparable {
    case warm = 0, near = 1, visible = 2
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
    var taskPriority: TaskPriority { self == .visible ? .userInitiated : .utility }
}

actor ReaderWorkPool<Key: Hashable, Value> {
    private struct Waiter {
        let priority: ReaderWorkPriority
        let continuation: CheckedContinuation<Value, Error>
    }
    private struct Job {
        let id: UUID
        let sequence: UInt64
        let operation: @Sendable (ReaderWorkPriority) async throws -> Value
        var waiters: [UUID: Waiter]
        var priority: ReaderWorkPriority { waiters.values.map(\.priority).max() ?? .warm }
    }
    private struct Running {
        let key: Key
        let task: Task<Void, Never>
        let background: Bool
    }
    private var jobs: [Key: Job] = [:]
    private var running: [UUID: Running] = [:]
    private var sequence: UInt64 = 0
    private let limit: Int
    private let backgroundLimit: Int
    private let onJoin: @Sendable () -> Void

    init(limit: Int, backgroundLimit: Int, onJoin: @escaping @Sendable () -> Void = {}) {
        precondition(limit > 0 && backgroundLimit > 0 && backgroundLimit <= limit)
        self.limit = limit
        self.backgroundLimit = backgroundLimit
        self.onJoin = onJoin
    }

    func value(for key: Key, priority: ReaderWorkPriority,
               operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        try await valueWithPriority(for: key, priority: priority) { _ in try await operation() }
    }

    /// The queued job can be promoted by a visible subscriber. Pass the
    /// effective priority at admission down to the next work pool/transport.
    /// A transport already running is not restarted or duplicated.
    func valueWithPriority(for key: Key, priority: ReaderWorkPriority,
                           operation: @escaping @Sendable (ReaderWorkPriority) async throws -> Value) async throws -> Value {
        let waiterID = UUID()
        let result = try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, Error>) in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let waiter = Waiter(priority: priority, continuation: continuation)
                if var job = jobs[key] {
                    onJoin()
                    job.waiters[waiterID] = waiter
                    jobs[key] = job
                } else {
                    sequence &+= 1
                    jobs[key] = Job(id: UUID(), sequence: sequence, operation: operation, waiters: [waiterID: waiter])
                }
                schedule()
            }
        }, onCancel: {
            Task { await self.cancel(key: key, waiterID: waiterID) }
        })
        try Task.checkCancellation()
        return result
    }

    private func cancel(key: Key, waiterID: UUID) {
        guard var job = jobs[key], let waiter = job.waiters.removeValue(forKey: waiterID) else { return }
        waiter.continuation.resume(throwing: CancellationError())
        if job.waiters.isEmpty {
            jobs.removeValue(forKey: key)
            // Keep the worker's slot until it really exits. A new job with the
            // same key has a different generation and cannot be erased by it.
            running[job.id]?.task.cancel()
        } else {
            jobs[key] = job
        }
        schedule()
    }

    private func schedule() {
        while running.count < limit {
            let backgrounds = running.values.filter(\.background).count
            guard let next = jobs.filter({ entry in running[entry.value.id] == nil &&
                !running.values.contains(where: { $0.key == entry.key }) &&
                (entry.value.priority == .visible || backgrounds < backgroundLimit) })
                .min(by: { a, b in
                    if a.value.priority != b.value.priority { return a.value.priority > b.value.priority }
                    return a.value.sequence < b.value.sequence
                }) else { return }
            let key = next.key
            let job = next.value
            let priority = job.priority
            let task = Task.detached(priority: priority.taskPriority) {
                let result: Result<Value, Error>
                do {
                    try Task.checkCancellation()
                    result = .success(try await job.operation(priority))
                } catch { result = .failure(error) }
                await self.finish(key: key, id: job.id, result: result)
            }
            running[job.id] = Running(key: key, task: task, background: priority != .visible)
        }
    }

    private func finish(key: Key, id: UUID, result: Result<Value, Error>) {
        running.removeValue(forKey: id)
        if let job = jobs[key], job.id == id {
            jobs.removeValue(forKey: key)
            for waiter in job.waiters.values { waiter.continuation.resume(with: result) }
        }
        schedule()
    }

    // Test/diagnostic snapshot, no content or URLs.
    func counts() -> (jobs: Int, running: Int, waiters: Int) {
        (jobs.count, running.count, jobs.values.reduce(0) { $0 + $1.waiters.count })
    }
}

/// Pure ImageIO sizing policy. Preserve the existing short-edge target for
/// normal pages, and limit decoded area of very tall strip previews.
enum ReaderDecodePolicy {
    static func targetWidth(screenPixels: CGFloat) -> CGFloat {
        guard screenPixels.isFinite else { return 1300 }
        return max(1300, min(1600, screenPixels.rounded(.up)))
    }

    /// Approx. 46 MiB for a four-byte/pixel decoded strip, rather than
    /// nearly 100 MiB for a 1600 x 16000 preview. The original bytes, export
    /// path and high-resolution magnifier use their existing policies.
    static let stripPixelBudget: CGFloat = 12_000_000

    static func maxPixel(width: CGFloat, height: CGFloat, targetWidth: CGFloat) -> CGFloat {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return 4096 }
        let aspect = height / width
        let safeTarget = targetWidth.isFinite && targetWidth > 0 ? targetWidth : 1300
        let target = aspect <= 2.2 ? safeTarget * 1.7 : safeTarget
        let scale = min(1, target / width)
        let legacy = min(max(max(width, height) * scale, 64), 16000)
        // Apply only to long strips that would exceed the area budget.
        // height / width is the aspect, and output area is longEdge² / aspect.
        guard aspect > 2.2 else { return legacy }
        let budgetLongEdge = sqrt(stripPixelBudget * aspect)
        return min(legacy, max(1, budgetLongEdge.rounded(.down)))
    }
}

/// Separate thumbnail resource policy; thumbnail images are memory-only,
/// never a substitute for the full reading/export image.
enum ReaderThumbnailPolicy {
    static let maxPixel = 240
    static let cacheBytes = 12 * 1024 * 1024
    static let cacheCount = 128
    static let concurrency = 1

    static func dimensions(width: Int, height: Int) -> (width: Int, height: Int)? {
        guard width > 0, height > 0 else { return nil }
        let scale = min(1, Double(maxPixel) / Double(max(width, height)))
        return (max(1, Int((Double(width) * scale).rounded(.down))),
                max(1, Int((Double(height) * scale).rounded(.down))))
    }
}
