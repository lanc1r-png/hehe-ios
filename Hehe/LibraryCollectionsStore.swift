import SwiftUI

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

    func facts(_ anime: Anime, site: LibSite, history: [HistoryItem], meta: FavMetaStore, read: ReadStore,
               downloaded: Bool) -> LibraryFacts {
        let p = personal(anime.id, site: site)
        let m = meta.items["\(site.key)-\(anime.id)"]
        let count = read.read[String(site.isManga ? -anime.id : anime.id)]?.count ?? 0
        let total = m?.count ?? 0
        let progress: Double? = total > 0 && site.isBook && count > 0 ? min(1, Double(count) / Double(total)) : nil
        return LibraryFacts(title: ([anime.displayTitle, anime.name, anime.engName].compactMap { $0 } + (anime.otherNames ?? [])).joined(separator: " "),
                            genres: anime.genres?.map(\.title) ?? [], tags: anime.tags?.map(\.title) ?? [],
                            personalTags: p.tags, status: m?.status, year: CatalogFilterPolicy.releaseYear(anime.releaseDateString),
                            rating: p.rating, offline: downloaded,
                            hasNew: (m?.count ?? 0) > (m?.seen ?? m?.count ?? 0),
                            rereading: p.rereading, lastOpened: history.first { $0.anime.id == anime.id }?.updated,
                            readingProgress: progress)
    }
}
