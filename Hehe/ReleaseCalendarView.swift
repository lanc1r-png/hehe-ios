import SwiftUI
import UIKit

private enum CalendarSourceFilter: String, CaseIterable {
    case all = "Все", anime = "Аниме", manga = "Манга", ranobe = "Ранобэ"
    var sites: Set<String> {
        switch self {
        case .all: return ["anime", "manga", "ranobe"]
        case .anime: return ["anime"]
        case .manga: return ["manga"]
        case .ranobe: return ["ranobe"]
        }
    }
    var showsPast: Bool { self == .manga || self == .ranobe }
    static func forSite(_ site: LibSite) -> Self {
        site == .manga ? .manga : site == .ranobe ? .ranobe : .anime
    }
    func includes(_ event: ReleaseEvent) -> Bool { sites.contains(event.site) }
}

struct ReleaseCalendarPanel: View {
    let site: LibSite
    let fresh: [Anime]
    let newest: [Anime]
    let popular: [Anime]
    @ObservedObject private var store = ReleaseCalendarStore.shared
    @ObservedObject private var animeFav = FavoritesStore.shared
    @ObservedObject private var mangaFav = FavoritesStore.manga
    @ObservedObject private var novelFav = FavoritesStore.novels
    @State private var date = Date()
    @State private var showAll = false
    @State private var expanded = false
    @State private var filter: CalendarSourceFilter
    @AppStorage("set.calendar.favoritesOnly") private var favoritesOnly = false

    init(site: LibSite, fresh: [Anime], newest: [Anime], popular: [Anime]) {
        self.site = site; self.fresh = fresh; self.newest = newest; self.popular = popular
        _filter = State(initialValue: .forSite(site))
    }

    private var favorites: [ReleaseTitle] {
        animeFav.items.map { ReleaseTitle(site: "anime", anime: $0) } +
        mangaFav.items.map { ReleaseTitle(site: "manga", anime: $0) } +
        novelFav.items.map { ReleaseTitle(site: "ranobe", anime: $0) }
    }
    private var candidates: [ReleaseTitle] {
        var seen = Set<String>()
        let discoveries = Array(fresh.prefix(12)) + (site.isBook ? [] : Array(newest.prefix(8)) + Array(popular.prefix(8)))
        // Fresh source items are sampled alongside favorites rather than starved by long libraries.
        let both = Array(favorites.prefix(8)) + discoveries.map { ReleaseTitle(site: site.key, anime: $0) } + favorites
        return both.filter { seen.insert($0.id).inserted }
    }
    private var scoped: [ReleaseTitle] { candidates.filter { filter.sites.contains($0.site) && (!favoritesOnly || favoriteKeys.contains($0.id)) } }
    private var sourceKey: String { filter.rawValue + "|" + scoped.map(\.id).joined(separator: ",") }
    private var favoriteKeys: Set<String> { Set(favorites.map(\.id)) }
    private var selectedEvents: [ReleaseEvent] {
        ReleaseCalendarPolicy.onDay(store.events.filter { filter.includes($0) && (!favoritesOnly || favoriteKeys.contains($0.titleKey)) }, day: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Календарь релизов", action: { showAll = true }, actionTitle: "Все")
            VStack(alignment: .leading, spacing: 12) {
                CalendarDayStrip(start: ReleaseCalendarPolicy.weekStart(now: Date(), past: filter.showsPast), selected: $date, events: store.events.filter {
                    filter.includes($0) && (!favoritesOnly || favoriteKeys.contains($0.titleKey))
                })
                CalendarFilters(filter: $filter, favoritesOnly: $favoritesOnly)
                let rows = selectedEvents
                if rows.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(store.loading ? "Проверяем расписание…" : "Нет подтверждённых релизов на этот день")
                            .font(.subheadline.weight(.semibold))
                        Text(filter.showsPast ? "Показываем только фактически опубликованные главы." : "Расписание и подтверждённые даты источников.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(Array(rows.prefix(expanded ? 4 : 2))) { event in
                        CalendarEventRow(event: event, site: site, store: store)
                        if event.id != rows.prefix(expanded ? 4 : 2).last?.id { Divider() }
                    }
                }
                if store.loading {
                    ProgressView(value: Double(store.processed), total: Double(max(1, store.total)))
                    Text("Проверено \(store.processed) из \(store.total)").font(.caption).foregroundStyle(.secondary)
                }
                if store.failed > 0 {
                    Label("Часть источников недоступна · показан кэш", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button { expanded.toggle() } label: {
                    Label(expanded ? "Свернуть" : "Ещё события · \(rows.count)",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44)
                }.buttonStyle(.plain)
            }
            .padding(.horizontal, YumeDesign.gutter)
            .yumePanel()
            .padding(.horizontal, 14)
        }
        .task(id: sourceKey) { store.requestRefresh(scoped, sites: filter.sites) }
        .onChange(of: filter) { _ in date = Date() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in store.requestRefresh(scoped, sites: filter.sites) }
        .sheet(isPresented: $showAll) {
            ReleaseCalendarScreen(site: site, candidates: candidates, favoriteKeys: favoriteKeys, initialFilter: filter, initialDay: date)
        }
    }
}

private struct CalendarDayStrip: View {
    let start: Date
    @Binding var selected: Date
    let events: [ReleaseEvent]

    var body: some View {
        let eventDays = Set(events.map { Calendar.current.startOfDay(for: $0.displayDate()) })
        VStack(alignment: .leading, spacing: 6) {
            Text(start.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "ru_RU"))))
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 4) {
            ForEach(ReleaseCalendarPolicy.days(from: start), id: \.self) { day in
                let active = Calendar.current.isDate(day, inSameDayAs: selected)
                let hasEvents = eventDays.contains(day)
                Button { selected = day } label: {
                    VStack(spacing: 6) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "ru_RU"))))
                            .font(.caption2.weight(.medium))
                        Text(day.formatted(.dateTime.day())).font(.subheadline.weight(.semibold)).monospacedDigit()
                        Circle().fill(hasEvents ? (active ? Color.white : Theme.accent) : .clear)
                            .frame(width: 5, height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .padding(.vertical, 4)
                    .foregroundStyle(active ? Color.white : Color.primary)
                    .background(active ? Theme.accent : Theme.chip, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct CalendarFilters: View {
    @Binding var filter: CalendarSourceFilter
    @Binding var favoritesOnly: Bool
    var body: some View {
        HStack {
            Menu {
                Picker("Источник", selection: $filter) {
                    ForEach(CalendarSourceFilter.allCases, id: \.self) { f in Text(f.rawValue).tag(f) }
                }
            } label: {
                Label(filter.rawValue, systemImage: "line.3.horizontal.decrease")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
            Spacer()
            Button { favoritesOnly.toggle() } label: {
                Label("Избранное", systemImage: favoritesOnly ? "heart.fill" : "heart")
                    .font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }.accessibilityAddTraits(favoritesOnly ? .isSelected : [])
        }.foregroundStyle(Theme.accent).buttonStyle(.plain)
    }
}

private struct CalendarEventRow: View {
    let event: ReleaseEvent
    let site: LibSite
    @ObservedObject var store: ReleaseCalendarStore
    @State private var busy = false

    private var subtitle: String {
        if event.kind == .chapter { return event.label + " · опубликовано" }
        var result = event.label
        if event.finalEpisode { result += " · Финал по плану" }
        if event.exactTime { result += " · " + event.date.formatted(date: .omitted, time: .shortened) }
        else { result += " · Время неизвестно" }
        return result
    }

    var body: some View {
        if let title = store.title(for: event) {
            HStack(spacing: 10) {
                if title.site == site.key {
                    TitleLink(anime: title.anime) { content(title) }.buttonStyle(.plain)
                } else if let url = sourceURL(title) {
                    Link(destination: url) { content(title) }.buttonStyle(.plain)
                } else { content(title) }
                Spacer(minLength: 0)
                Button {
                    busy = true
                    Task { await store.toggleFollow(title); busy = false }
                } label: {
                    Image(systemName: store.tracked.contains(title.id) ? "bell.fill" : "bell")
                        .foregroundStyle(Theme.accent)
                        .frame(minWidth: 44, minHeight: 44)
                }.buttonStyle(.plain).disabled(busy)
                    .accessibilityLabel(store.tracked.contains(title.id) ? "Отключить уведомления" : "Следить за релизами")
            }
        }
    }

    private func content(_ title: ReleaseTitle) -> some View {
        HStack(spacing: 10) {
            RemoteImage(url: title.anime.posterURL, maxPixel: 160)
                .frame(width: 40, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(title.anime.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2)
                Text(title.libSite.title + " · " + subtitle)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func sourceURL(_ title: ReleaseTitle) -> URL? {
        guard let slug = title.anime.slugUrl, let base = URL(string: title.libSite.referer) else { return nil }
        return base.appendingPathComponent(title.libSite.isBook ? "manga" : "anime").appendingPathComponent(slug)
    }
}

private struct ReleaseCalendarScreen: View {
    let site: LibSite
    let candidates: [ReleaseTitle]
    let favoriteKeys: Set<String>
    @ObservedObject private var store = ReleaseCalendarStore.shared
    @Environment(\.dismiss) private var dismiss
    @AppStorage("set.calendar.favoritesOnly") private var favoritesOnly = false
    @State private var filter: CalendarSourceFilter
    @State private var day: Date
    @State private var week: Date
    @State private var trackedOnly = false
    @State private var trackQuery = ""
    @State private var showTracking = false

    init(site: LibSite, candidates: [ReleaseTitle], favoriteKeys: Set<String>, initialFilter: CalendarSourceFilter, initialDay: Date) {
        self.site = site; self.candidates = candidates; self.favoriteKeys = favoriteKeys
        _filter = State(initialValue: initialFilter)
        _day = State(initialValue: initialDay)
        _week = State(initialValue: ReleaseCalendarPolicy.weekStart(now: Date(), past: initialFilter.showsPast))
    }
    private var scoped: [ReleaseTitle] { candidates.filter { filter.sites.contains($0.site) && (!favoritesOnly || favoriteKeys.contains($0.id)) } }
    private var sourceKey: String { filter.rawValue + "|" + scoped.map(\.id).joined(separator: ",") }
    private var filtered: [ReleaseEvent] {
        store.events.filter { filter.includes($0) && (!favoritesOnly || favoriteKeys.contains($0.titleKey)) &&
            (!trackedOnly || store.tracked.contains($0.titleKey)) }
    }
    private var upcoming: [ReleaseEvent] {
        filtered.filter { $0.kind != .chapter && $0.displayDate() >= Calendar.current.startOfDay(for: Date()) }
    }
    private var rows: [ReleaseEvent] { ReleaseCalendarPolicy.onDay(filtered, day: day) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button { move(-7) } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }.buttonStyle(.borderless)
                            .accessibilityLabel("Предыдущая неделя")
                        Spacer()
                        DatePicker("Дата", selection: $day, displayedComponents: .date).labelsHidden()
                            .onChange(of: day) { newValue in
                                if !ReleaseCalendarPolicy.days(from: week).contains(where: { Calendar.current.isDate($0, inSameDayAs: newValue) }) { week = newValue }
                            }
                        Spacer()
                        Button { move(7) } label: { Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44) }.buttonStyle(.borderless)
                            .accessibilityLabel("Следующая неделя")
                    }
                    CalendarDayStrip(start: week, selected: $day, events: filtered)
                    CalendarFilters(filter: $filter, favoritesOnly: $favoritesOnly)
                    Toggle("Только отслеживаемые", isOn: $trackedOnly)
                }
                Section(day.formatted(date: .complete, time: .omitted)) {
                    if rows.isEmpty { Text(store.loading ? "Проверяем релизы…" : "Нет подтверждённых событий.").foregroundStyle(.secondary) }
                    ForEach(rows) { CalendarEventRow(event: $0, site: site, store: store) }
                }
                if !filter.showsPast { Section("Ближайшие премьеры и серии") {
                    ForEach(Array(upcoming.prefix(20))) { event in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(event.displayDate().formatted(date: .abbreviated, time: .omitted))
                                .font(.caption).foregroundStyle(.secondary)
                            CalendarEventRow(event: event, site: site, store: store)
                            if event.exactTime && event.date > Date() {
                                TimelineView(.periodic(from: .now, by: 60)) { context in
                                    if event.date > context.date {
                                        Text(event.date, style: .relative).font(.caption).foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                        }
                    }
                    if upcoming.isEmpty { Text("Нет дат в полученных данных AnimeLib.").foregroundStyle(.secondary) }
                }
                }
                Section("Отслеживание") {
                    Button { showTracking = true } label: { Label("Управлять уведомлениями", systemImage: "bell") }
                    if let error = store.notificationError { Text(error).font(.footnote).foregroundStyle(.orange) }
                    Text("Точное время — по расписанию. Если известен только день, напомним в 09:00 по местному времени. Новые главы проверяются при обновлении приложения.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Данные") {
                    Text("Расписание AnimeLib и фактические публикации MangaLib / RanobeLib. Только проверенные тайтлы; время перевода может отличаться.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("В кэше тайтлов: \(store.snapshots.values.filter { filter.sites.contains($0.title.site) && store.visible($0.title) }.count)")
                        .font(.caption).foregroundStyle(.secondary)
                    if store.failed > 0 { Text("Ошибка у \(store.failed) тайтлов. Сохранённые данные не удалены.").foregroundStyle(.orange) }
                    if store.loading { ProgressView("Проверено \(store.processed) из \(store.total)", value: Double(store.processed), total: Double(max(1, store.total))) }
                    else {
                        Button("Обновить расписание") { store.requestRefresh(scoped, force: true, sites: filter.sites) }
                        if store.remaining > 0 { Button("Проверить ещё тайтлы") { store.requestRefresh(scoped, sites: filter.sites) } }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(AppBackground())
            .navigationTitle("Календарь релизов").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() } } }
            .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
            .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            .sheet(isPresented: $showTracking) { trackingSheet }
            .refreshable { store.requestRefresh(scoped, force: true, sites: filter.sites) }
            .task(id: sourceKey) { store.requestRefresh(scoped, sites: filter.sites) }
            .onChange(of: filter) { _ in day = Date(); week = ReleaseCalendarPolicy.weekStart(now: day, past: filter.showsPast) }
        }
        .tint(Theme.accent)
    }

    private func move(_ offset: Int) {
        if let next = Calendar.current.date(byAdding: .day, value: offset, to: week) {
            week = next; day = next
        }
    }

    private var trackingSheet: some View {
        NavigationStack {
            List {
                let all = store.followed + store.snapshots.values.map(\.title) + candidates
                let unique = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values.sorted {
                    if store.tracked.contains($0.id) != store.tracked.contains($1.id) { return store.tracked.contains($0.id) }
                    return $0.anime.displayTitle.localizedStandardCompare($1.anime.displayTitle) == .orderedAscending
                }
                ForEach(unique.filter { store.visible($0) && (trackQuery.isEmpty || $0.anime.displayTitle.localizedStandardContains(trackQuery)) }) { title in
                    Button { Task { await store.toggleFollow(title) } } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(title.anime.displayTitle).foregroundStyle(.primary)
                                Text(title.libSite.title).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: store.tracked.contains(title.id) ? "bell.fill" : "bell")
                        }
                    }
                }
            }
            .searchable(text: $trackQuery)
            .navigationTitle("Отслеживание")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { showTracking = false } } }
        }
    }
}
