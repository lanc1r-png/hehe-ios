import Foundation
import Combine

struct WatchProgress: Codable, Sendable {
    var position: Double
    var duration: Double
    var updated: Date
    var finished: Bool { duration > 0 && position / duration > 0.92 }
}

@MainActor
final class ProgressStore: ObservableObject {
    static let shared = ProgressStore()
    private(set) var items: [String: WatchProgress] = [:]
    private let key = "progress.v1"

    private var publishedPosition: [Int: Double] = [:]
    private let defaults: UserDefaults
    private var revision: UInt64 = 0
    private var encoding: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let d = defaults.data(forKey: key),
           let v = try? JSONDecoder().decode([String: WatchProgress].self, from: d) {
            items = v
        }
        prune()
    }

    /// Убирает брошенный прогресс: недосмотренные серии, которые не открывались больше года.
    /// Досмотренные остаются — по ним рисуются галочки «Просмотрено» и считается статистика.
    private func prune() {
        let cutoff = Date().addingTimeInterval(-365 * 24 * 3600)
        let before = items.count
        items = items.filter { $0.value.finished || $0.value.updated > cutoff }
        if items.count != before, let d = try? JSONEncoder().encode(items) {
            defaults.set(d, forKey: key)
        }
    }

    func clear() {
        invalidateEncoding()
        dirty = false
        lastSave = .distantPast
        objectWillChange.send()
        items = [:]
        publishedPosition.removeAll()
        defaults.removeObject(forKey: key)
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
        guard position.isFinite, position >= 0 else { return }
        let old = items[String(id)]
        let knownDuration = AnimePlaybackPolicy.normalizedDuration(duration, previous: old?.duration)
        guard old?.position != position || old?.duration != knownDuration else { return }
        let new = WatchProgress(position: position, duration: knownDuration, updated: Date())
        // перерисовываем экраны только при заметных изменениях, а не каждые 5 секунд
        let baseline = publishedPosition[id] ?? old?.position ?? 0
        if old == nil || old?.finished != new.finished || abs(baseline - position) >= 30 {
            publishedPosition[id] = position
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
        guard encoding == nil, Date().timeIntervalSince(lastSave) >= 20 else { return }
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
        guard dirty else { return }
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

func formatTime(_ t: Double) -> String {
    let s = Int(t)
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
}

