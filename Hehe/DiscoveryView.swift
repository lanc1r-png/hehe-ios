import SwiftUI

private struct DiscoveryRecord: Codable {
    let anime: Anime
    var minutes: Int? = nil
    let updated: Date
}

/// Local metadata cache, scoped by provider. It does not contain a taste profile.
@MainActor
private final class DiscoveryCache: ObservableObject {
    @Published private(set) var records: [Int: DiscoveryRecord] = [:]
    @Published private(set) var hiddenNames: [Int: String] = [:]
    @Published private(set) var loading = false
    @Published private(set) var message: String?
    private let site: LibSite
    private var key: String { "discovery.metadata." + site.key }
    private var namesKey: String { "fav.discovery.hidden." + site.key }

    init(site: LibSite) {
        self.site = site
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Int: DiscoveryRecord].self, from: data) { records = saved }
        if let data = UserDefaults.standard.data(forKey: namesKey),
           let saved = try? JSONDecoder().decode([Int: String].self, from: data) { hiddenNames = saved }
    }

    func remember(_ anime: Anime) {
        hiddenNames[anime.id] = anime.displayTitle
        if let data = try? JSONEncoder().encode(hiddenNames) { UserDefaults.standard.set(data, forKey: namesKey) }
    }

    func traits(_ anime: Anime) -> DiscoveryTraits {
        let detail = records[anime.id]?.anime
        return DiscoveryTraits(genres: detail?.genres?.map(\.title) ?? anime.genres?.map(\.title) ?? [],
                               tags: detail?.tags?.map(\.title) ?? anime.tags?.map(\.title) ?? [],
                               authors: detail?.authors?.map(\.title) ?? anime.authors?.map(\.title) ?? [])
    }

    func enrich(_ titles: [Anime]) async {
        guard !loading, site == LibSite.current else { return }
        loading = true
        message = nil
        defer { loading = false }
        let cutoff = Date().addingTimeInterval(-7 * 86400)
        var seen = Set<Int>()
        let pending = titles.filter { anime in
            seen.insert(anime.id).inserted && anime.slugUrl != nil && (records[anime.id]?.updated ?? .distantPast) < cutoff
        }.prefix(16)
        var updated = 0
        for anime in pending {
            guard !Task.isCancelled, site == LibSite.current else { break }
            guard let slug = anime.slugUrl, !slug.isEmpty else { continue }
            do {
                let record: DiscoveryRecord
                if site.isBook {
                    let detail = try await RequestGate.inBackground { try await AnimelibAPI.shared.details(slug: slug) }
                    record = DiscoveryRecord(anime: detail, updated: Date())
                } else {
                    let detail = try await RequestGate.inBackground { try await AnimelibAPI.shared.animeTitleDetails(slug: slug) }
                    record = DiscoveryRecord(anime: detail.anime, minutes: DiscoveryPolicy.minutes(detail.metadata.duration), updated: Date())
                }
                guard !Task.isCancelled, site == LibSite.current else { break }
                guard record.anime.id == anime.id else { continue }
                records[anime.id] = record
                updated += 1
            } catch {
                if Task.isCancelled { break }
            }
        }
        let newest = records.sorted { $0.value.updated > $1.value.updated }.prefix(160)
        records = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        if let data = try? JSONEncoder().encode(records) { UserDefaults.standard.set(data, forKey: key) }
        message = pending.isEmpty ? "Данные уже актуальны или источник не дал ссылок." :
            "Уточнено карточек: \(updated) из \(pending.count)."
    }
}

@MainActor
struct DiscoveryPanel: View {
    let site: LibSite
    let candidates: [Anime]
    @ObservedObject private var favorites: FavoritesStore
    @ObservedObject private var history: HistoryStore
    @ObservedObject private var meta = FavMetaStore.shared
    @ObservedObject private var library = LibraryCollectionsStore.shared
    @StateObject private var cache: DiscoveryCache
    @State private var expanded = false
    @State private var initialMode = 0

    let reserved: Set<Int>

    init(site: LibSite, candidates: [Anime], reserved: Set<Int>) {
        self.reserved = reserved
        self.site = site
        self.candidates = candidates
        _favorites = ObservedObject(wrappedValue: FavoritesStore.store(for: site))
        _history = ObservedObject(wrappedValue: HistoryStore.current)
        _cache = StateObject(wrappedValue: DiscoveryCache(site: site))
    }

    private func unique(_ list: [Anime]) -> [Anime] {
        var seen = Set<Int>()
        return list.filter { seen.insert($0.id).inserted }
    }

    private var known: [Anime] { unique(history.items.map(\.anime) + favorites.items) }
    private var candidateMap: [Int: Anime] {
        Dictionary(uniqueKeysWithValues: unique(candidates).map { ($0.id, $0) })
    }

    private func status(_ id: Int) -> String? { meta.items["\(site.key)-\(id)"]?.status }

    private var hiddenIDs: Set<Int> {
        let prefix = site.key + ":"
        return Set(library.snapshot.personal.compactMap { key, value in
            guard value.hiddenFromRecommendations, key.hasPrefix(prefix) else { return nil }
            return Int(key.dropFirst(prefix.count))
        })
    }

    private var matches: [DiscoveryMatch] {
        let favoriteIDs = Set(favorites.items.map(\.id))
        let historyIDs = Set(history.items.map { $0.anime.id })
        let collected = library.collections(site: site).reduce(into: Set<Int>()) { $0.formUnion($1.members) }
        let seeds = known.map { anime -> DiscoverySeed in
            let personal = library.personal(anime.id, site: site)
            var traits = cache.traits(anime)
            traits.tags += personal.tags
            return DiscoverySeed(traits: traits, status: status(anime.id), rating: personal.rating,
                                 heardOf: historyIDs.contains(anime.id), favorite: favoriteIDs.contains(anime.id),
                                 rereading: personal.rereading, collected: collected.contains(anime.id),
                                 hidden: personal.hiddenFromRecommendations)
        }
        let excluded = favoriteIDs.union(historyIDs).union(hiddenIDs).union(collected)
            .union(candidates.filter { status($0.id) != nil }.map(\.id))
        let pool = candidates.map {
            DiscoveryCandidate(id: $0.id, traits: cache.traits($0), minutes: cache.records[$0.id]?.minutes)
        }
        return DiscoveryPolicy.rank(pool, seeds: seeds, excluded: excluded).filter { $0.score >= 0 }
    }

    private var planned: [Anime] {
        let hidden = hiddenIDs
        return favorites.items.filter { status($0.id) == "planned" && !hidden.contains($0.id) }
    }

    private func hide(_ anime: Anime) {
        cache.remember(anime)
        var personal = library.personal(anime.id, site: site)
        personal.hiddenFromRecommendations = true
        library.setPersonal(personal, title: anime.id, site: site)
    }

    private func restore(_ id: Int) {
        var personal = library.personal(id, site: site)
        personal.hiddenFromRecommendations = false
        library.setPersonal(personal, title: id, site: site)
    }

    private func row(_ anime: Anime, reason: String, minutes: Int?) -> some View {
        HStack(spacing: 4) {
            TitleLink(anime: anime) {
                VStack(alignment: .leading, spacing: 4) {
                    AnimeRow(anime: anime, light: true)
                    Text(reason + (minutes.map { " · \($0) мин/серия" } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Menu {
                Button { hide(anime) } label: { Label("Не интересно", systemImage: "eye.slash") }
                Button { favorites.toggle(anime) } label: {
                    Label(favorites.contains(anime) ? "Убрать из избранного" : "В избранное", systemImage: "heart")
                }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold))
                    .foregroundStyle(Theme.accent).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Действия: " + anime.displayTitle)
        }
    }

    private func recommendation(_ match: DiscoveryMatch, anime: Anime) -> some View {
        row(anime, reason: match.reasons.isEmpty ? "Из главной и каталога" : match.reasons.joined(separator: " · "),
            minutes: match.candidate.minutes)
    }

    var body: some View {
        let ranked = matches.filter { $0.score > 0 && !reserved.contains($0.id) }
        let lookup = candidateMap
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Для вас", action: { initialMode = 0; expanded = true }, actionTitle: "Все")
            VStack(alignment: .leading, spacing: 12) {
                Text(!ranked.isEmpty ?
                     "Подборка по вашей истории и вкусам" :
                     "Новых совпадений пока нет. Откройте «Все», чтобы посмотреть другие варианты.")
                    .font(.subheadline).foregroundStyle(.secondary)
                ForEach(Array(ranked.prefix(3))) { match in
                    if let anime = lookup[match.id] { recommendation(match, anime: anime) }
                }
                Button { initialMode = 1; expanded = true } label: {
                    Label(site.isBook ? "Что почитать сегодня" : "Что посмотреть сегодня", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered).tint(Theme.accent)
            }
            .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
            .padding(.horizontal, 14)
        }
        .sheet(isPresented: $expanded) {
            NavigationStack {
                DiscoveryFullView(site: site, cache: cache, favorites: favorites, history: history,
                                  matches: { matches }, planned: { planned },
                                  candidates: candidateMap, known: { known }, hidden: { hiddenIDs }, initialMode: initialMode,
                                  row: { anime, reason, minutes in AnyView(row(anime, reason: reason, minutes: minutes)) },
                                  restore: restore)
                    .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
                    .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            }
        }
    }
}

@MainActor
private struct DiscoveryFullView: View {
    let site: LibSite
    @ObservedObject var cache: DiscoveryCache
    @ObservedObject var favorites: FavoritesStore
    @ObservedObject var history: HistoryStore
    @ObservedObject var library = LibraryCollectionsStore.shared
    @ObservedObject var meta = FavMetaStore.shared
    let matches: () -> [DiscoveryMatch]
    let planned: () -> [Anime]
    let candidates: [Int: Anime]
    let known: () -> [Anime]
    let hidden: () -> Set<Int>
    let initialMode: Int
    let row: (Anime, String, Int?) -> AnyView
    let restore: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var budget = 0
    @State private var request = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Подборка", selection: $mode) {
                    Text("Новое").tag(0)
                    Text("В планах").tag(1)
                    Text("Скрытые").tag(2)
                }.pickerStyle(.segmented)
                if mode != 2 {
                    if !site.isBook {
                        Picker("Время на одну серию", selection: $budget) {
                            Text("Любое время").tag(0)
                            Text("До 15 мин").tag(15)
                            Text("До 30 мин").tag(30)
                            Text("До 60 мин").tag(60)
                            Text("До 120 мин").tag(120)
                        }
                        .pickerStyle(.menu)
                        Text("Учитывается длительность одной серии по данным источника, не всего сезона.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Время чтения индивидуально. Выберите тайтл, чтобы начать с одной главы.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button { request += 1 } label: {
                        Label(cache.loading ? "Уточняем данные…" : "Уточнить подборку", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered).disabled(cache.loading)
                    Text("Загружает до 16 карточек из текущего источника. Оценки, история и расчёт остаются на устройстве.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let message = cache.message { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
                if mode == 0 {
                    let list = matches().filter { DiscoveryPolicy.fits($0.candidate.minutes, budget: budget == 0 ? nil : budget) }
                    if list.isEmpty { Text("Нет подходящих новых тайтлов с этими условиями.").foregroundStyle(.secondary) }
                    ForEach(list) { match in
                        if let anime = candidates[match.id] {
                            row(anime, match.reasons.isEmpty ? "Из главной и каталога" : match.reasons.joined(separator: " · "), match.candidate.minutes)
                        }
                    }
                } else if mode == 1 {
                    let list = planned().filter { DiscoveryPolicy.fits(cache.records[$0.id]?.minutes, budget: budget == 0 ? nil : budget) }
                    if list.isEmpty { Text("Нет подходящих тайтлов в планах.").foregroundStyle(.secondary) }
                    ForEach(list) { anime in row(anime, "Из ваших планов", cache.records[anime.id]?.minutes) }
                } else {
                    if hidden().isEmpty { Text("Вы пока ничего не скрыли.").foregroundStyle(.secondary) }
                    ForEach(hidden().sorted(), id: \.self) { id in
                        HStack {
                            Text(cache.hiddenNames[id] ?? known().first(where: { $0.id == id })?.displayTitle ?? candidates[id]?.displayTitle ?? "Тайтл №\(id)")
                            Spacer()
                            Button("Вернуть") { restore(id) }.frame(minHeight: 44)
                        }
                    }
                }
            }.padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Для вас")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() } }
        }
        .task(id: request) {
            guard request > 0 else { return }
            if mode == 1 {
                await cache.enrich(planned())
            } else {
                let upcoming = matches().compactMap { candidates[$0.id] }
                await cache.enrich(Array(known().prefix(6)) + Array(upcoming.prefix(40)))
            }
        }
        .onAppear { mode = initialMode }
        .onChange(of: mode) { _ in budget = 0 }
    }
}
