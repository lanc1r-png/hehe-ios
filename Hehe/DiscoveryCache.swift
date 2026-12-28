import SwiftUI

struct DiscoveryRecord: Codable {
    let anime: Anime
    var minutes: Int? = nil
    let updated: Date
}

/// Small, source-scoped cache shared by the home projection and expanded
/// recommendations. No personal history or ratings are sent to a service.
@MainActor
final class DiscoveryCache: ObservableObject {
    private static var instances: [String: DiscoveryCache] = [:]
    static func store(for site: LibSite) -> DiscoveryCache {
        if let existing = instances[site.key] { return existing }
        let value = DiscoveryCache(site: site)
        instances[site.key] = value
        return value
    }

    static func cachedAnime(_ id: Int, site: LibSite) -> Anime? { instances[site.key]?.records[id]?.anime }

    @Published private(set) var records: [Int: DiscoveryRecord] = [:]
    @Published private(set) var hiddenNames: [Int: String] = [:]
    @Published private(set) var pool: [Anime] = []
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    @Published private(set) var lastSuccess: Date?
    private var lastAttempt: Date?
    private var detailAttempts: [Int: Date] = [:]
    private let site: LibSite
    private var key: String { "discovery.metadata." + site.key }
    private var namesKey: String { "fav.discovery.hidden." + site.key }
    private var poolKey: String { "discovery.pool." + site.key }

    private struct SavedPool: Codable {
        let titles: [Anime]
        let date: Date
    }

    private init(site: LibSite) {
        self.site = site
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Int: DiscoveryRecord].self, from: data) { records = saved }
        if let data = UserDefaults.standard.data(forKey: namesKey),
           let saved = try? JSONDecoder().decode([Int: String].self, from: data) { hiddenNames = saved }
        if let data = UserDefaults.standard.data(forKey: poolKey),
           let saved = try? JSONDecoder().decode(SavedPool.self, from: data) {
            pool = saved.titles
            lastSuccess = saved.date
        }
    }

    func unique(_ values: [Anime]) -> [Anime] {
        var seen = Set<Int>()
        return values.filter { seen.insert($0.id).inserted }
    }

    func candidates(_ base: [Anime]) -> [Anime] { unique(pool + base) }

    func remember(_ anime: Anime) {
        hiddenNames[anime.id] = anime.displayTitle
        if let data = try? JSONEncoder().encode(hiddenNames) { UserDefaults.standard.set(data, forKey: namesKey) }
    }

    private func detail(_ a: Anime) -> Anime { records[a.id]?.anime ?? a }

    func traits(_ a: Anime) -> DiscoveryTraits {
        let d = detail(a)
        func names(_ enriched: [NamedItem]?, _ original: [NamedItem]?) -> [String] {
            let selected = enriched?.isEmpty == false ? enriched : original
            return selected?.map(\.title) ?? []
        }
        // Personal tags are useful for collections, but are not actual source genres.
        return DiscoveryTraits(genres: names(d.genres, a.genres), tags: names(d.tags, a.tags), authors: names(d.authors, a.authors))
    }

    private func seed(_ a: Anime, historyIDs: Set<Int>, favoriteIDs: Set<Int>, collected: Set<Int>) -> DiscoverySeed {
        let p = LibraryCollectionsStore.shared.personal(a.id, site: site)
        return DiscoverySeed(traits: traits(a), status: FavMetaStore.shared.status(a, site: site)?.rawValue,
                             rating: p.rating, heardOf: historyIDs.contains(a.id), favorite: favoriteIDs.contains(a.id),
                             rereading: p.rereading, collected: collected.contains(a.id),
                             hidden: p.hiddenFromRecommendations || PrivacyStore.shared.rules.hidden(a.id, site: site.key))
    }

    func known() -> [Anime] {
        let history = HistoryStore.store(for: site)
        let historyItems = PrivacyStore.shared.rules.hides("history") ? [] : history.items.map(\.anime)
        return PrivacyStore.shared.visible(unique(historyItems + FavoritesStore.store(for: site).items), site: site)
    }

    func hiddenIDs() -> Set<Int> {
        let prefix = site.key + ":"
        return Set(LibraryCollectionsStore.shared.snapshot.personal.compactMap { key, value in
            guard value.hiddenFromRecommendations, key.hasPrefix(prefix) else { return nil }
            return Int(key.dropFirst(prefix.count))
        }).union(PrivacyStore.shared.rules.hiddenIDs(site: site.key))
    }

    func matches(_ base: [Anime]) -> [DiscoveryMatch] {
        let favorites = FavoritesStore.store(for: site)
        let history = HistoryStore.store(for: site)
        let favoriteIDs = favorites.membership.value
        let historyIDs = Set(history.items.map { $0.anime.id })
        let collected = LibraryCollectionsStore.shared.collections(site: site).reduce(into: Set<Int>()) { $0.formUnion($1.members) }
        let seeds = known().map { seed($0, historyIDs: historyIDs, favoriteIDs: favoriteIDs, collected: collected) }
        let all = candidates(base)
        let excluded = favoriteIDs.union(historyIDs).union(hiddenIDs()).union(collected)
            .union(all.filter { FavMetaStore.shared.status($0, site: site) != nil }.map(\.id))
        let pool = all.map { DiscoveryCandidate(id: $0.id, traits: traits($0), minutes: records[$0.id]?.minutes) }
        return DiscoveryPolicy.rank(pool, seeds: seeds, excluded: excluded).filter { $0.score >= 0 }
    }

    private func valid(_ session: AccountSessionStamp) -> Bool {
        !Task.isCancelled && site == LibSite.current && AuthStore.shared.matches(session) &&
            !PrivacyStore.shared.rules.hides("recommendations")
    }

    private func enrichBatch(_ titles: [Anime], limit: Int, session: AccountSessionStamp, force: Bool) async -> Int {
        let cutoff = Date().addingTimeInterval(-7 * 86400)
        let pending = unique(titles).filter { anime in
            guard anime.slugUrl?.isEmpty == false, (records[anime.id]?.updated ?? .distantPast) < cutoff else { return false }
            return force || (detailAttempts[anime.id].map { Date().timeIntervalSince($0) > 1800 } ?? true)
        }.prefix(limit)
        var added = 0
        for anime in pending {
            guard valid(session), let slug = anime.slugUrl else { break }
            detailAttempts[anime.id] = Date()
            do {
                let record: DiscoveryRecord
                if site.isBook {
                    let result = try await RequestGate.inBackground {
                        try await AnimelibAPI.shared.details(slug: slug, site: self.site, authSnapshot: .captured(session.token))
                    }
                    record = DiscoveryRecord(anime: result, updated: Date())
                } else {
                    let result = try await RequestGate.inBackground {
                        try await AnimelibAPI.shared.animeTitleDetails(slug: slug, authSnapshot: .captured(session.token))
                    }
                    record = DiscoveryRecord(anime: result.anime, minutes: DiscoveryPolicy.minutes(result.metadata.duration), updated: Date())
                }
                guard valid(session) else { break }
                guard record.anime.id == anime.id else { continue }
                records[anime.id] = record
                added += 1
            } catch {
                if Task.isCancelled { break }
            }
        }
        return added
    }

    private func persistRecords() async {
        let newest = records.sorted { $0.value.updated > $1.value.updated }.prefix(180)
        records = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        let snapshot = records
        let data = await StorageIO.run { try? JSONEncoder().encode(snapshot) }
        if let data { UserDefaults.standard.set(data, forKey: key) }
    }

    func enrich(_ titles: [Anime]) async {
        guard !loading, !Task.isCancelled else { return }
        let session = AuthStore.shared.sessionStamp
        guard valid(session) else { return }
        loading = true
        defer { loading = false }
        let n = await enrichBatch(titles, limit: 12, session: session, force: true)
        await persistRecords()
        if valid(session) { message = "Уточнено карточек: \(n)." }
    }

    /// One daily refresh; bounded metadata work and a few real catalog queries.
    /// No dependence on the shelves already shown on Home.
    func refresh(base: [Anime], force: Bool = false) async {
        guard !loading, !Task.isCancelled else { return }
        let session = AuthStore.shared.sessionStamp
        guard valid(session) else { return }
        let now = Date()
        if !force {
            if let lastSuccess, Calendar.current.isDate(lastSuccess, inSameDayAs: now) { return }
            if let lastAttempt, now.timeIntervalSince(lastAttempt) < 900 { return }
        }
        lastAttempt = now
        loading = true
        message = nil
        defer { loading = false }

        let favorites = FavoritesStore.store(for: site).membership.value
        let history = Set(HistoryStore.store(for: site).items.map { $0.anime.id })
        let collected = LibraryCollectionsStore.shared.collections(site: site).reduce(into: Set<Int>()) { $0.formUnion($1.members) }
        var weighted: [(anime: Anime, weight: Int)] = []
        for anime in known() {
            let value = seed(anime, historyIDs: history, favoriteIDs: favorites, collected: collected)
            weighted.append((anime: anime, weight: value.weight))
        }
        weighted.sort { lhs, rhs in
            if lhs.weight == rhs.weight { return lhs.anime.id < rhs.anime.id }
            return lhs.weight > rhs.weight
        }
        let seeds: [Anime] = weighted.map { $0.anime }
        _ = await enrichBatch(Array(seeds.prefix(18)), limit: 6, session: session, force: force)
        guard valid(session) else { await persistRecords(); return }
        var genres: [(id: Int, weight: Int)] = []
        var authors: [(id: Int, weight: Int)] = []
        var authorSlugs: [Int: String] = [:]
        for a in seeds {
            let weight = seed(a, historyIDs: history, favoriteIDs: favorites, collected: collected).weight
            let d = detail(a)
            for genre in (d.genres ?? a.genres ?? []) {
                if let id = genre.id { genres.append((id, weight)) }
            }
            for author in (d.authors ?? a.authors ?? []) {
                if let id = author.id {
                    authors.append((id, weight))
                    if let slug = author.slug { authorSlugs[id] = slug }
                }
            }
        }
        var found: [Anime] = []
        let genreIDs = DiscoveryPolicy.preferredIDs(genres, limit: 2)
        for id in genreIDs {
            guard valid(session) else { break }
            var filter = CatalogFilter()
            filter.genres = [id]
            filter.sortBy = .views
            if let response = try? await RequestGate.inBackground({
                try await AnimelibAPI.shared.catalog(filter: filter, page: 1, site: self.site, authSnapshot: .captured(session.token))
            }), valid(session) { found += response.items }
        }
        if valid(session), let author = DiscoveryPolicy.preferredIDs(authors, limit: 1).first,
           let response = try? await RequestGate.inBackground({
               try await AnimelibAPI.shared.byAuthor(author, slug: authorSlugs[author], page: 1, site: self.site, session: session)
           }), valid(session) { found += response.items }
        // Broaden the pool even when the source has not provided genre IDs.
        if valid(session) {
            var filter = CatalogFilter()
            filter.sortBy = .views
            let page = 2 + (Calendar.current.ordinality(of: .day, in: .year, for: now) ?? 0) % 3
            if let response = try? await RequestGate.inBackground({
                try await AnimelibAPI.shared.catalog(filter: filter, page: page, site: self.site, authSnapshot: .captured(session.token))
            }), valid(session) { found += response.items }
        }
        guard valid(session) else { await persistRecords(); return }
        if !found.isEmpty {
            pool = Array(unique(found + pool).prefix(160))
            lastSuccess = Date()
            let snapshot = SavedPool(titles: pool, date: lastSuccess ?? now)
            let data = await StorageIO.run { try? JSONEncoder().encode(snapshot) }
            if let data, valid(session) { UserDefaults.standard.set(data, forKey: poolKey) }
        }
        let lookup = Dictionary(uniqueKeysWithValues: candidates(base).map { ($0.id, $0) })
        let next = matches(base).compactMap { lookup[$0.id] }
        _ = await enrichBatch(Array(next.prefix(24)), limit: 8, session: session, force: force)
        await persistRecords()
        if valid(session) {
            message = found.isEmpty ? "Не удалось расширить подборку. Сохранённые варианты доступны." : "Подборка обновлена по каталогу."
        }
    }
}
