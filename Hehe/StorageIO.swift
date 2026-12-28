import Foundation

/// Blocking reads and atomic replacements use dedicated queues, outside Swift's
/// cooperative executor. Do not abandon a write once it has been dispatched.
enum StorageIO {
    static let offline = DispatchQueue(label: "yume.offline.files", qos: .userInitiated)
    static let verification = DispatchQueue(label: "yume.offline.verification", qos: .utility)
    static let downloads = DispatchQueue(label: "yume.download.queue", qos: .utility)
    static let backups = DispatchQueue(label: "yume.backup.files", qos: .utility)

    static func run<T>(on queue: DispatchQueue = offline, _ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    static func perform<T>(on queue: DispatchQueue = offline, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { continuation.resume(with: Result { try work() }) }
        }
    }
}

/// A serial disk queue alone cannot prevent two callers preparing snapshots
/// from the same manifest while its first commit is suspended.
@MainActor
final class StorageGate {
    private var held = false
    private var pending: [CheckedContinuation<Void, Never>] = []

    func enter() async {
        if !held { held = true; return }
        await withCheckedContinuation { pending.append($0) }
    }

    func leave() {
        precondition(held)
        if pending.isEmpty { held = false }
        else { pending.removeFirst().resume() }
    }
}

enum QueueFile {
    static func read<Job: Codable>(_ type: Job.Type, at url: URL) throws -> [Job] {
        let data: Data
        do { data = try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return [] }
        return try JSONDecoder().decode([Job].self, from: data)
    }

    static func save<Job: Codable>(_ jobs: [Job], at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(jobs).write(to: url, options: .atomic)
    }
}

/// Only one snapshot can be writing. While busy retain the newest complete
/// replacement, never a sequence of potentially stale partial mutations.
@MainActor
final class SnapshotWriter<Value> {
    private var pending: Value?
    private var worker: Task<Void, Never>?
    private(set) var failure: Error?

    func submit(_ value: Value, save: @escaping @MainActor (Value) async throws -> Void,
                completion: @escaping @MainActor (Error?) -> Void) {
        pending = value
        guard worker == nil else { return }
        worker = Task {
            while let snapshot = pending {
                pending = nil
                do { try await save(snapshot); failure = nil }
                catch { failure = error }
            }
            worker = nil
            completion(failure)
        }
    }

    func drain() async throws {
        while let worker { await worker.value }
        if let failure { throw failure }
    }
}
