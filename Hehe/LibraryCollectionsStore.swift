import SwiftUI
import YumeCore

@MainActor
final class LibraryCollectionsStore: ObservableObject {
    static let shared = LibraryCollectionsStore()
    @Published private(set) var snapshot = LibrarySnapshot()
    @Published private(set) var error: String?
    private let key = "fav.library.v2"

    init() {
        if let data = UserDefaults.standard.data(forKey: key) {
            do { snapshot = try JSONDecoder().decode(LibrarySnapshot.self, from: data) }
            catch { self.error = "Не удалось прочитать локальные коллекции. Данные не перезаписаны." }
        }
    }

    private func persist(_ value: LibrarySnapshot) {
        guard error == nil else { return }
        do {
            let data = try JSONEncoder().encode(value)
            UserDefaults.standard.set(data, forKey: key)
            snapshot = value
            EcosystemSync.shared.libraryChanged()
        } catch { self.error = "Не удалось сохранить коллекции." }
    }

    func collections(site: LibSite) -> [LibraryCollection] {
        snapshot.collections.filter { $0.site == site.key }
    }

    func upsert(_ value: LibraryCollection) {
        var updated = snapshot
        if let i = updated.collections.firstIndex(where: { $0.id == value.id }) { updated.collections[i] = value }
        else { updated.collections.append(value) }
        persist(updated)
    }

    func remove(_ id: UUID) {
        var updated = snapshot
        updated.collections.removeAll { $0.id == id }
        persist(updated)
    }

    func membership(_ id: UUID, titles: Set<Int>, add: Bool, site: LibSite) {
        guard var collection = collections(site: site).first(where: { $0.id == id && $0.rule == nil }) else { return }
        if add { collection.members.formUnion(titles) }
        else { collection.members.subtract(titles) }
        upsert(collection)
    }

    func personal(_ id: Int, site: LibSite) -> LibraryPersonal {
        snapshot.personal[LibrarySnapshot.key(site: site.key, title: id)] ?? LibraryPersonal()
    }

    func setPersonal(_ value: LibraryPersonal, title: Int, site: LibSite) {
        var updated = snapshot
        updated.personal[LibrarySnapshot.key(site: site.key, title: title)] = value
        persist(updated)
    }

    func addTag(_ tag: String, titles: Set<Int>, site: LibSite) {
        var updated = snapshot
        for id in titles {
            let key = LibrarySnapshot.key(site: site.key, title: id)
            var p = updated.personal[key] ?? LibraryPersonal()
            p.tags = LibraryCollectionPolicy.normalizedTags((p.tags + [tag]).joined(separator: ","))
            updated.personal[key] = p
        }
        persist(updated)
    }

    func facts(_ anime: Anime, site: LibSite, history: HistoryItem?, meta: FavMetaStore, read: ReadStore,
               downloaded: Bool, allowUpdates: Bool) -> LibraryFacts {
        let p = personal(anime.id, site: site)
        let m = meta.items[FavMetaStore.key(anime, site: site)]
        var lastOpened = history?.updated
        var progress: Double?
        if site.isBook {
            let key = DownloadQueuePolicy.readKey(title: anime.id, site: site.key)
            if let pos = ReadPosStore.shared.get(key) {
                lastOpened = max(lastOpened ?? .distantPast, Date(timeIntervalSince1970: Double(pos.t)))
                progress = m?.releases?.position(part: pos.c, fraction: Double(pos.pct) / 100)
            } else {
                progress = m?.releases?.position(part: read.lastChapter(key) ?? history?.episodeID, fraction: 0)
            }
        } else {
            // Recover older positions even after the 30-title history window expires.
            let index = m?.releases
            let last = index?.order.compactMap { id -> (Int, WatchProgress)? in
                ProgressStore.shared.get(id).map { (id, $0) }
            }.max { $0.1.updated < $1.1.updated }
            if let last {
                lastOpened = max(lastOpened ?? .distantPast, last.1.updated)
                if last.1.duration > 0 {
                    progress = index?.position(part: last.0, fraction: last.1.finished ? 1 : last.1.position / last.1.duration)
                }
            } else {
                progress = index?.position(part: history?.episodeID, fraction: 0)
            }
        }
        let enriched = DiscoveryCache.cachedAnime(anime.id, site: site)
        return LibraryFacts(title: ([anime.displayTitle, anime.name, anime.engName].compactMap { $0 } + (anime.otherNames ?? [])).joined(separator: " "),
                            genres: enriched?.genres?.map(\.title) ?? anime.genres?.map(\.title) ?? [], tags: enriched?.tags?.map(\.title) ?? anime.tags?.map(\.title) ?? [],
                            personalTags: p.tags, status: m?.status, year: CatalogFilterPolicy.releaseYear(anime.releaseDateString),
                            rating: p.rating, offline: downloaded,
                            hasNew: allowUpdates && meta.newCount(anime, site: site) > 0,
                            rereading: p.rereading, lastOpened: lastOpened, readingProgress: progress)
    }
    func importEcosystem(_ next: LibrarySnapshot) throws {
        guard error == nil, Set(next.collections.map(\.id)).count == next.collections.count else {
            throw ContinuityError.storageUnavailable
        }
        guard next != snapshot else { return }
        let bytes = try JSONEncoder().encode(next)
        UserDefaults.standard.set(bytes, forKey: key)
        snapshot = next
    }

}
