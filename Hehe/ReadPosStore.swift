import Foundation

@MainActor
final class ReadPosStore {
    static let shared = ReadPosStore()
    private var items: [String: ReadPos] = [:]
    private let key = "readpos.v1"
    private var writesBlocked = false
    var continuityWritable: Bool { !writesBlocked }

    private let defaults: UserDefaults
    private let interval: UInt64

    init(defaults: UserDefaults = .standard, interval: UInt64 = 1_000_000_000) {
        self.defaults = defaults
        self.interval = interval
        if let d = defaults.data(forKey: key) {
            do { items = try JSONDecoder().decode([String: ReadPos].self, from: d) }
            catch { writesBlocked = true }
        }
    }

    func get(_ k: Int) -> ReadPos? { items[String(k)] }

    func importContinuity(_ k: Int, _ pos: ReadPos) {
        guard !writesBlocked, items[String(k)].map({ $0.t <= pos.t }) ?? true else { return }
        items[String(k)] = pos
        dirty = true
        changedDuringEncode = true
    }

    private var saveTask: Task<Void, Never>?
    private var dirty = false
    private var changedDuringEncode = false

    func set(_ k: Int, _ pos: ReadPos) {
        // The reader can report the same position on inactive, background and dismissal.
        guard items[String(k)] != pos else { return }
        dirty = true
        changedDuringEncode = true
        items[String(k)] = pos
        schedule()
    }

    /// Keep a fixed checkpoint while scrolling. Repeated position reports
    /// replace the data, never the deadline. Only one encode is in flight.
    private func schedule() {
        guard !writesBlocked, saveTask == nil else { return }
        let delay = interval
        saveTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            let snapshot = self.items
            self.changedDuringEncode = false
            let data = await Task.detached(priority: .utility) {
                try? JSONEncoder().encode(snapshot)
            }.value
            guard !Task.isCancelled else { return }
            self.saveTask = nil
            if let data {
                self.defaults.set(data, forKey: self.key)
                self.dirty = self.changedDuringEncode
            }
            if self.changedDuringEncode { self.schedule() }
        }
    }

    func flush() {
        saveTask?.cancel()
        saveTask = nil
        guard dirty, !writesBlocked, let data = try? JSONEncoder().encode(items) else { return }
        defaults.set(data, forKey: key)
        dirty = false
    }

    func clear() {
        writesBlocked = false
        saveTask?.cancel()
        saveTask = nil
        dirty = false
        items = [:]
        defaults.removeObject(forKey: key)
    }
}
