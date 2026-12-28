import SwiftUI

/// The task belongs to the library, not the current screen. All entry points
/// join the same scan for a captured site and login. The old cache stays usable.
@MainActor
final class FavUpdater: ObservableObject {
    static let shared = FavUpdater()

    struct Status: Equatable {
        var running = false
        var processed = 0
        var total = 0
        var failed = 0
        var interrupted = false
    }

    @Published private(set) var states: [String: Status] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    private var scanIDs: [String: UUID] = [:]
    private var stateSessions: [String: UUID] = [:]
    private var subscriptionChecks: [String: [Int: Date]] = [:]
    private var attempts: [String: [Int: Date]] = [:]

    func status(_ site: LibSite) -> Status {
        guard stateSessions[site.key] == AuthStore.shared.sessionStamp.generation else { return Status() }
        return states[site.key] ?? Status()
    }

    static func refresh(_ list: [Anime], force: Bool, site: LibSite,
                        session supplied: AccountSessionStamp? = nil) async {
        await shared.run(list, force: force, site: site, session: supplied ?? AuthStore.shared.sessionStamp)
    }

    static func refreshIfDue() async {
        let site = LibSite.current
        let session = AuthStore.shared.sessionStamp
        await SiteListSync.syncIfDue(site: site)
        guard !Task.isCancelled, AuthStore.shared.matches(session), site == LibSite.current else { return }
        await refresh(FavoritesStore.store(for: site).items, force: false, site: site, session: session)
    }

    func pause() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        scanIDs.removeAll()
        attempts.removeAll()
        subscriptionChecks.removeAll()
        for key in Array(states.keys) where states[key]?.running == true {
            states[key]?.running = false
            states[key]?.interrupted = true
        }
    }

    private func run(_ list: [Anime], force: Bool, site: LibSite, session: AccountSessionStamp) async {
        guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
        let key = site.key + "." + session.generation.uuidString
        if let task = tasks[key] { await task.value; return }
        let id = UUID()
        scanIDs[key] = id
        attempts = attempts.filter { $0.key.hasSuffix(session.generation.uuidString) }
        subscriptionChecks = subscriptionChecks.filter { $0.key.hasSuffix(session.generation.uuidString) }
        let task = Task { @MainActor in
            await self.scan(list, force: force, site: site, session: session, key: key, id: id)
        }
        tasks[key] = task
        await task.value
        if scanIDs[key] == id { tasks[key] = nil; scanIDs[key] = nil }
    }

    private func scan(_ list: [Anime], force: Bool, site: LibSite, session: AccountSessionStamp, key: String, id: UUID) async {
        let meta = FavMetaStore.shared
        let now = Date()
        let manager = site.isBook ? DownloadManager.shared : nil
        let followed = list.filter { a in
            LibraryUpdatePolicy.follows(status: meta.items[FavMetaStore.key(a, site: site)]?.status)
        }
        let libraryIDs = Set(followed.map(\.id))
        let subscriptions = manager?.subscribedTitles(site: site) ?? []
        var seen = Set<Int>()
        let todo = (followed + subscriptions).filter { a in
            guard seen.insert(a.id).inserted else { return false }
            let m = meta.items[FavMetaStore.key(a, site: site)]
            guard !PrivacyStore.shared.rules.hidden(a.id, site: site.key) else { return false }
            let checked = libraryIDs.contains(a.id) ? (m?.releases == nil ? nil : m?.checked) : subscriptionChecks[key]?[a.id]
            return LibraryUpdatePolicy.due(checked: checked,
                                        attempted: attempts[key]?[a.id], now: now, force: force)
        }.sorted {
            let a = meta.items[FavMetaStore.key($0, site: site)]?.checked ?? .distantPast
            let b = meta.items[FavMetaStore.key($1, site: site)]?.checked ?? .distantPast
            return a == b ? $0.id < $1.id : a < b
        }
        guard !todo.isEmpty else { return }
        var state = Status(running: true, total: todo.count)
        stateSessions[site.key] = session.generation
        states[site.key] = state
        defer {
            if scanIDs[key] == id, AuthStore.shared.matches(session) {
                state.running = false
                state.interrupted = Task.isCancelled
                states[site.key] = state
            }
        }
        // The global scheduler already handles host spacing and rate limits.
        // A scan may cover the whole library, but only two requests are in flight.
        for start in stride(from: 0, to: todo.count, by: 2) {
            guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
            let chunk = Array(todo[start..<min(start + 2, todo.count)])
            let values = await withTaskGroup(of: (Anime, Fetched?).self) { group in
                for a in chunk {
                    group.addTask {
                        let releases = try? await RequestGate.inBackground {
                            try await RequestGate.$refreshMetadata.withValue(force) {
                                try await Self.fetch(a, site: site, session: session)
                            }
                        }
                        return (a, releases)
                    }
                }
                var results: [(Anime, Fetched?)] = []
                for await result in group { results.append(result) }
                return results
            }
            guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
            var successful: [(Anime, [LibraryRelease])] = []
            for (a, parts) in values {
                attempts[key, default: [:]][a.id] = Date()
                // An empty list after having known parts may be a temporary
                // source error; do not reset the last successful check.
                let known = meta.items[FavMetaStore.key(a, site: site)]
                if let parts, !parts.releases.isEmpty || (known?.releases?.order.count ?? known?.count ?? 0) == 0 {
                    if libraryIDs.contains(a.id) { successful.append((a, parts.releases)) }
                    if let chapters = parts.chapters, !chapters.isEmpty {
                        manager?.observedChapters(novel: a, chapters: chapters, site: site, session: session)
                        subscriptionChecks[key, default: [:]][a.id] = Date()
                    }
                } else { state.failed += 1 }
            }
            meta.applyReleases(successful, site: site)
            state.processed += values.count
            states[site.key] = state
        }
    }

    private struct Fetched {
        let releases: [LibraryRelease]
        var chapters: [NovelChapter]? = nil
    }

    private nonisolated static func fetch(_ anime: Anime, site: LibSite,
                                          session: AccountSessionStamp) async throws -> Fetched {
        try Task.checkCancellation()
        if site.isBook {
            guard let slug = anime.slugUrl, !slug.isEmpty else { throw APIError.badURL }
            let list = try await NovelService.chapters(slug: slug, site: site, authSnapshot: .captured(session.token))
            return Fetched(releases: list.map { LibraryRelease(id: $0.id, label: $0.title, date: $0.date) }, chapters: list)
        }
        let list = try await AnimelibAPI.shared.episodes(animeID: anime.id, authSnapshot: .captured(session.token))
        return Fetched(releases: list.map { LibraryRelease(id: $0.id, label: $0.title, date: FriendParser.date($0.date)) })
    }
}
