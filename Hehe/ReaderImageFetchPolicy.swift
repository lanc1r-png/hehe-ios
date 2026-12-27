import Foundation

/// Policy shared by foreground and speculative image requests.
enum ReaderImageFetchPolicy {
    static let idleTimeout: TimeInterval = 12
    static let attemptTimeout: TimeInterval = 30
    static let totalTimeout: TimeInterval = 60

    static func remaining(start: TimeInterval, now: TimeInterval) -> TimeInterval {
        max(0, totalTimeout - max(0, now - start))
    }

    // Keep the existing CDN interpretation of //manga/... as a path.
    static func needsBase(_ path: String) -> Bool { !path.hasPrefix("http") }

    static func retryHTTP(_ status: Int) -> Bool {
        status == 408 || status == 429 || (500...599).contains(status)
    }

    static func ordered(_ urls: [URL], preferredHost: String?) -> [URL] {
        var seen = Set<URL>()
        let unique = urls.filter { seen.insert($0).inserted }
        let local = unique.filter(\.isFileURL)
        let remote = unique.filter { !$0.isFileURL }
        guard let preferredHost else { return local + remote }
        return local + remote.filter { $0.host == preferredHost } + remote.filter { $0.host != preferredHost }
    }
}

/// Preserve in-flight near-page subscriptions across scroll ticks.
/// Completed entries remain in the window until they leave; explicit UI
/// loads are independent and can retry even if speculative work failed.
@MainActor
final class ReaderPrefetchWindow<Key: Hashable> {
    private var near: [Key: Task<Void, Never>] = [:]
    private var disk: [Key: Task<Void, Never>] = [:]
    private var doneDisk = Set<Key>()
    private var desiredDisk: [Key] = []
    private var diskLimit = 1
    private var cursor = 0
    private var warm: ((Key) async -> Void)?
    private var generations: [Key: UUID] = [:]

    func update(near desiredNear: [Key], disk desired: [Key], batch: Int,
                decode: @escaping (Key) async -> Void, warm: @escaping (Key) async -> Void) {
        let nearSet = Set(desiredNear)
        let diskSet = Set(desired).subtracting(nearSet)
        for key in Array(near.keys) where !nearSet.contains(key) {
            near.removeValue(forKey: key)?.cancel()
        }
        for key in Array(disk.keys) where !diskSet.contains(key) {
            disk.removeValue(forKey: key)?.cancel()
            generations.removeValue(forKey: key)
        }
        doneDisk.formIntersection(diskSet)
        // One ordered pass per window. Completions advance the cursor
        // instead of scanning the entire completed prefix on every page.
        var pending = diskSet.subtracting(doneDisk)
        self.desiredDisk = desired.filter { pending.remove($0) != nil }
        cursor = 0
        self.diskLimit = max(1, batch)
        self.warm = warm
        // New foreground-adjacent requests go through the bounded image pool.
        for key in desiredNear where near[key] == nil {
            near[key] = Task {
                guard !Task.isCancelled else { return }
                await decode(key)
            }
        }
        // A lower resource budget must also constrain outstanding warm work.
        if disk.count > diskLimit {
            for key in desiredDisk.reversed() where disk.count > diskLimit {
                disk.removeValue(forKey: key)?.cancel()
                generations.removeValue(forKey: key)
            }
        }
        pump()
    }

    private func pump() {
        guard let warm else { return }
        while disk.count < diskLimit && cursor < desiredDisk.count {
            let key = desiredDisk[cursor]
            cursor += 1
            guard disk[key] == nil, !doneDisk.contains(key) else { continue }
            let generation = UUID()
            generations[key] = generation
            disk[key] = Task { [weak self] in
                guard !Task.isCancelled else { return }
                await warm(key)
                guard let self, self.generations[key] == generation else { return }
                self.generations.removeValue(forKey: key)
                self.disk.removeValue(forKey: key)
                self.doneDisk.insert(key)
                self.pump()
            }
        }
    }

    func cancel() {
        for task in near.values { task.cancel() }
        for task in disk.values { task.cancel() }
        near.removeAll(); disk.removeAll(); generations.removeAll()
        doneDisk.removeAll(); desiredDisk.removeAll(); cursor = 0; warm = nil
    }
}

struct ReaderStripEdits {
    let removed: [Int]
    let inserted: [Int]

    /// The terminal card remains the last item in both lists.
    static func between<Key: Hashable>(old: [Key], new: [Key]) -> Self? {
        let oldSet = Set(old), newSet = Set(new)
        guard oldSet.count == old.count, newSet.count == new.count else { return nil }
        let retained = old.filter { newSet.contains($0) }
        guard !retained.isEmpty, retained == new.filter({ oldSet.contains($0) }) else { return nil }
        return .init(removed: old.indices.filter { !newSet.contains(old[$0]) },
                     inserted: new.indices.filter { !oldSet.contains(new[$0]) })
    }
}
