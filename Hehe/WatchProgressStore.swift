import Foundation
import Combine

#if canImport(YumeCore)
import YumeCore
typealias WatchProgress = YumeCore.WatchProgress
#endif

@MainActor
final class ProgressStore: ObservableObject {
    static let shared = ProgressStore()
    private(set) var items: [String: WatchProgress] = [:]
    private let key = "progress.v1"
    private var writesBlocked = false

    private var publishedPosition: [Int: Double] = [:]
    private let defaults: UserDefaults
    private var revision: UInt64 = 0
    private var encoding: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let d = defaults.data(forKey: key) {
            do {
                items = try JSONDecoder().decode([String: WatchProgress].self, from: d)
            } catch {
                writesBlocked = true
            }
        }
        // Keep old resume positions for future opt-in synchronization.
    }

    func clear() {
        invalidateEncoding()
        writesBlocked = false
        dirty = false
        lastSave = .distantPast
        objectWillChange.send()
        items = [:]
        publishedPosition.removeAll()
        defaults.removeObject(forKey: key)
    }

    var continuityWritable: Bool { !writesBlocked }

    func importContinuity(_ id: Int, _ incoming: WatchProgress) {
        guard !writesBlocked else { return }
        let old = items[String(id)]
        var next = old.map { $0.updated > incoming.updated ? $0 : incoming } ?? incoming
        next.everFinished = old?.finished == true || incoming.finished
        guard old != next else { return }
        objectWillChange.send()
        items[String(id)] = next
        publishedPosition[id] = next.position
        save()
    }

    func get(_ id: Int) -> WatchProgress? { items[String(id)] }
    func position(_ id: Int) -> Double { items[String(id)]?.position ?? 0 }

    func opened(_ id: Int) {
        if items[String(id)] == nil {
            objectWillChange.send()
            items[String(id)] = WatchProgress(position: 0, duration: 0, updated: Date())
            save()
        }
    }

    func update(_ id: Int, position: Double, duration: Double) {
        let old = items[String(id)]
        guard let new = WatchProgress.updating(old, position: position, duration: duration),
              old?.position != new.position || old?.duration != new.duration || old?.finished != new.finished else { return }
        // перерисовываем экраны только при заметных изменениях, а не каждые 5 секунд
        let baseline = publishedPosition[id] ?? old?.position ?? 0
        if old == nil || old?.finished != new.finished || abs(baseline - new.position) >= 30 {
            publishedPosition[id] = new.position
            objectWillChange.send()
        } else if publishedPosition[id] == nil {
            publishedPosition[id] = baseline
        }
        items[String(id)] = new
        if new.finished && !(old?.finished ?? false) { ActivityStore.shared.addEpisode() }
        save()
    }

    private var dirty = false
    private var lastSave = Date.distantPast

    private func save() {
        dirty = true
        revision &+= 1
        scheduleEncoding()
    }

    private func scheduleEncoding() {
        guard !writesBlocked, encoding == nil, Date().timeIntervalSince(lastSave) >= 20 else { return }
        let snapshot = items
        let expected = revision
        encoding = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let data = await Task.detached(priority: .utility) {
                try? JSONEncoder().encode(snapshot)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.encoding = nil
            guard self.revision == expected else {
                self.scheduleEncoding()
                return
            }
            guard let data else { return }
            self.commit(data)
        }
    }

    private func invalidateEncoding() {
        revision &+= 1
        encoding?.cancel()
        encoding = nil
    }

    /// Записывает накопленное на диск (вызывается при сворачивании и выходе из плеера).
    func flush() {
        guard dirty, !writesBlocked else { return }
        // Termination/background boundaries must commit the newest snapshot
        // synchronously. An older encode must never undo a flush or clear.
        invalidateEncoding()
        guard let data = try? JSONEncoder().encode(items) else { return }
        commit(data)
    }

    private func commit(_ data: Data) {
        defaults.set(data, forKey: key)
        dirty = false
        lastSave = Date()
    }
}

func formatTime(_ t: Double) -> String { WatchProgress.timeLabel(t) }

