import SwiftUI

@MainActor
struct DiscoveryPanel: View {
    let site: LibSite
    let candidates: [Anime]
    @ObservedObject private var favorites: FavoritesStore
    @ObservedObject private var history: HistoryStore
    @ObservedObject private var meta = FavMetaStore.shared
    @ObservedObject private var library = LibraryCollectionsStore.shared
    @ObservedObject private var cache: DiscoveryCache
    @ObservedObject private var auth = AuthStore.shared
    @State private var expanded = false
    @State private var initialMode = 0

    let selection: [Int]

    init(site: LibSite, candidates: [Anime], selection: [Int]) {
        self.selection = selection
        self.site = site
        self.candidates = candidates
        _favorites = ObservedObject(wrappedValue: FavoritesStore.store(for: site))
        _history = ObservedObject(wrappedValue: HistoryStore.store(for: site))
        _cache = ObservedObject(wrappedValue: DiscoveryCache.store(for: site))
    }

    private var known: [Anime] { cache.known() }
    private var candidateMap: [Int: Anime] {
        Dictionary(uniqueKeysWithValues: cache.candidates(candidates).map { ($0.id, $0) })
    }

    private func status(_ id: Int) -> String? { meta.items["\(site.key)-\(id)"]?.status }
    private var hiddenIDs: Set<Int> { cache.hiddenIDs() }
    private var matches: [DiscoveryMatch] { cache.matches(candidates) }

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
        row(anime, reason: match.reasons.isEmpty ? "Из каталога · знакомство с новым" : match.reasons.joined(separator: " · "),
            minutes: match.candidate.minutes)
    }

    var body: some View {
        let byID = Dictionary(uniqueKeysWithValues: matches.map { ($0.id, $0) })
        let ranked = selection.compactMap { byID[$0] }
        let lookup = candidateMap
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Для вас", action: { initialMode = 0; expanded = true }, actionTitle: "Все")
            VStack(alignment: .leading, spacing: 12) {
                Text(ranked.contains(where: { $0.score > 0 }) ?
                     "По вашим жанрам и предпочтениям" : !ranked.isEmpty ?
                     "Пока изучаем вкусы · варианты из каталога" :
                     cache.loading ? "Уточняем предпочтения и ищем новые тайтлы…" :
                     "Подборка требует обновления. Откройте «Все» или повторите поиск.")
                    .font(.subheadline).foregroundStyle(.secondary)
                ForEach(ranked) { match in
                    if let anime = lookup[match.id] { recommendation(match, anime: anime) }
                }
                HStack {
                    if cache.loading { ProgressView().controlSize(.small) }
                    if let date = cache.lastSuccess {
                        Text("Обновлено " + ChapterAge.ago(date)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { Task { await cache.refresh(base: candidates, force: true) } } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).glassShape(Circle())
                    }.disabled(cache.loading).accessibilityLabel("Обновить рекомендации")
                }
                Button { initialMode = planned.isEmpty ? 0 : 1; expanded = true } label: {
                    Label(site.isBook ? "Что почитать сегодня" : "Что посмотреть сегодня", systemImage: "sparkles")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered).tint(Theme.accent)
            }
            .padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
            .padding(.horizontal, 14)
        }
        .task(id: auth.sessionStamp.generation) {
            do { try await Task.sleep(nanoseconds: 1_200_000_000) } catch { return }
            await cache.refresh(base: candidates)
        }
        .sheet(isPresented: $expanded) {
            NavigationStack {
                DiscoveryFullView(site: site, cache: cache, favorites: favorites, history: history,
                                  matches: { matches }, planned: { planned },
                                  candidates: { candidateMap }, base: { candidates }, known: { known }, hidden: { hiddenIDs.subtracting(PrivacyStore.shared.rules.hiddenIDs(site: site.key)) }, initialMode: initialMode,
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
    let candidates: () -> [Int: Anime]
    let base: () -> [Anime]
    let known: () -> [Anime]
    let hidden: () -> Set<Int>
    let initialMode: Int
    let row: (Anime, String, Int?) -> AnyView
    let restore: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @State private var budget = 0
    @AppStorage("discovery.mode.v3") private var discoveryMode: DiscoveryMode = .balanced
    @State private var request = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Подборка", selection: $mode) {
                    Text("Новое").tag(0)
                    Text("В планах").tag(1)
                    Text("Скрытые").tag(2)
                }.pickerStyle(.segmented)
                if mode == 0 {
                    Picker("Характер подборки", selection: $discoveryMode) {
                        Text("Баланс").tag(DiscoveryMode.balanced)
                        Text("По вкусу").tag(DiscoveryMode.familiar)
                        Text("Новое").tag(DiscoveryMode.explore)
                    }.pickerStyle(.segmented)
                }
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
                        Label(cache.loading ? "Уточняем данные…" : "Обновить подборку", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.bordered).disabled(cache.loading)
                    Text("Подборка из всего каталога обновляется ежедневно. История, оценки и расчёт остаются на устройстве.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let message = cache.message { Text(message).font(.caption).foregroundStyle(.secondary) }
                }
                if mode == 0 {
                    let list = DiscoveryPolicy.arrange(matches().filter { DiscoveryPolicy.fits($0.candidate.minutes, budget: budget == 0 ? nil : budget) }, mode: discoveryMode, limit: 100)
                    if list.isEmpty { Text("Нет подходящих новых тайтлов с этими условиями.").foregroundStyle(.secondary) }
                    ForEach(list) { match in
                        if let anime = candidates()[match.id] {
                            row(anime, match.reasons.isEmpty ? "Из каталога · знакомство с новым" : match.reasons.joined(separator: " · "), match.candidate.minutes)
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
                            Text(cache.hiddenNames[id] ?? known().first(where: { $0.id == id })?.displayTitle ?? candidates()[id]?.displayTitle ?? "Тайтл №\(id)")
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
                await cache.refresh(base: base(), force: true)
            }
        }
        .onAppear { mode = initialMode }
        .onChange(of: mode) { _ in budget = 0 }
    }
}
