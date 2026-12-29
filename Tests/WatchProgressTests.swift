import Foundation
import Combine

@MainActor
final class ActivityStore {
    static let shared = ActivityStore()
    var episodes = 0
    func addEpisode() { episodes += 1 }
}

@main
struct WatchProgressTests {
    @MainActor static func main() async throws {
        let suite = "Yume.Test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ProgressStore(defaults: defaults)
        let sample = ProgressStore(defaults: defaults)
        sample.opened(9)
        var notifications = 0
        let observation = sample.objectWillChange.sink { _ in notifications += 1 }
        for tick in 1...12 { sample.update(9, position: Double(tick * 5), duration: 200) }
        precondition(notifications == 2 && sample.position(9) == 60)
        sample.update(9, position: 15, duration: 200)
        precondition(notifications == 3)
        observation.cancel()
        sample.clear()
        store.opened(10)
        store.update(10, position: 25, duration: 100)
        for _ in 0..<200 {
            if let data = defaults.data(forKey: "progress.v1"),
               let decoded = try? JSONDecoder().decode([String: WatchProgress].self, from: data),
               decoded["10"]?.position == 25 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        precondition(ProgressStore(defaults: defaults).position(10) == 25)
        let updated = store.get(10)?.updated
        store.update(10, position: 25, duration: .nan)
        precondition(store.get(10)?.updated == updated)
        store.update(10, position: 95, duration: 0)
        store.update(10, position: 95, duration: 100)
        store.flush()
        precondition(ActivityStore.shared.episodes == 1)
        precondition(ProgressStore(defaults: defaults).get(10)?.finished == true)
        store.update(10, position: 15, duration: 100)
        store.flush()
        precondition(ActivityStore.shared.episodes == 1)
        precondition(ProgressStore(defaults: defaults).get(10)?.finished == true)
        precondition(ProgressStore(defaults: defaults).position(10) == 15)
        store.clear()
        store.update(11, position: 35, duration: 80)
        await Task.yield()
        store.clear()
        store.update(12, position: 15, duration: 80)
        await Task.yield()
        store.update(12, position: 40, duration: 80)
        store.flush()
        try await Task.sleep(nanoseconds: 50_000_000)
        let reopened = ProgressStore(defaults: defaults)
        precondition(reopened.items.count == 1 && reopened.position(12) == 40)
        let corrupt = Data("invalid progress data".utf8)
        defaults.set(corrupt, forKey: "progress.v1")
        let protected = ProgressStore(defaults: defaults)
        protected.update(13, position: 10, duration: 100)
        protected.flush()
        precondition(defaults.data(forKey: "progress.v1") == corrupt)
        print("Watch progress persistence passed")
    }
}
