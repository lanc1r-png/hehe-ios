import SwiftUI

enum UniversalSearchMode: String, CaseIterable {
    case titles = "Тайтлы", authors = "Авторы", library = "Моя библиотека", notes = "Заметки"
    var remote: Bool { self == .titles || self == .authors }
}

enum UniversalScope: String, CaseIterable, Identifiable {
    case all = "Все", anime = "Аниме", manga = "Манга", ranobe = "Ранобэ", hentai = "Хентай"
    var id: String { rawValue }
    var sites: [LibSite] {
        switch self {
        case .all: return [.anime, .manga, .ranobe]
        case .anime: return [.anime]
        case .manga: return [.manga]
        case .ranobe: return [.ranobe]
        case .hentai: return [.hentai]
        }
    }
}

struct UniversalPerson: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String
    let aliases: [String]
    let slug: String?
    init(id: Int, name: String, aliases: [String] = [], slug: String?) {
        self.id = id; self.name = name; self.aliases = aliases; self.slug = slug
    }
    private enum CodingKeys: String, CodingKey { case id, name, rusName = "rus_name", engName = "eng_name", slug = "slug_url" }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let n = try? c.decode(Int.self, forKey: .id) { id = n }
        else { id = Int(try c.decode(String.self, forKey: .id)) ?? 0 }
        let names = [try? c.decode(String.self, forKey: .rusName), try? c.decode(String.self, forKey: .name),
                     try? c.decode(String.self, forKey: .engName)].compactMap { $0 }.filter { !$0.isEmpty }
        name = names.first ?? ""
        aliases = names
        slug = try? c.decode(String.self, forKey: .slug)
    }
}

struct UniversalTitle: Identifiable {
    let site: LibSite
    let anime: Anime
    var local = false
    var downloaded = false
    var tags: [String] = []
    var match = 0
    var id: String { UniversalSearchPolicy.key(site: site.key, id: anime.id) }
    var names: [String] { [anime.displayTitle, anime.name, anime.rusName, anime.engName].compactMap { $0 } + (anime.otherNames ?? []) }
    var metadata: [String] { (anime.authors ?? []).map(\.title) + (anime.genres ?? []).map(\.title) + (anime.tags ?? []).map(\.title) + tags }
}

struct UniversalNote: Identifiable {
    let id: UUID
    let site: LibSite
    let titleID: Int
    let title: UniversalTitle?
    let chapter: String
    let snippet: String
    let note: String
    var displayTitle: String { title?.anime.displayTitle ?? "Тайтл №\(titleID)" }
}

private struct UniversalPage {
    var titles: [UniversalTitle] = []
    var query = ""
    var page = 1
    var more = false
    var loading = false
    var error: String?
}

@MainActor
final class UniversalSearchModel: ObservableObject {
    @Published private var pages: [String: UniversalPage] = [:]
    @Published private(set) var localTitles: [UniversalTitle] = []
    @Published private(set) var people: [UniversalPerson] = []
    @Published private(set) var notes: [UniversalNote] = []
    @Published private(set) var peopleError: String?
    @Published private(set) var peopleLoading = false
    @Published private(set) var peopleMore = false
    @Published private(set) var refining = false
    private var peoplePage = 1
    private var peopleQuery = ""
    private var generation = UUID()
    private var index: [String: UniversalTitle] = [:]
    private var cached: [String: [Anime]] = [:]
    private let cacheKey = "search.universal.index.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let value = try? JSONDecoder().decode([String: [Anime]].self, from: data) { cached = value }
    }

    private func localIndex(sites: [LibSite]) -> [UniversalTitle] {
        var out: [String: UniversalTitle] = [:]
        for site in sites {
            let history: HistoryStore = site.isHentai ? .hentai : site.isManga ? .manga : site.isRanobe ? .novels : .shared
            let favorites = FavoritesStore.store(for: site).items
            let jobs = DownloadManager.shared.jobs.filter { $0.siteKey == site.key }.map(\.novel)
            let known = history.items.map(\.anime) + favorites + jobs
            let offline = site.isRanobe ? OfflineStore.shared.entries : site.isManga ? OfflineStore.manga.entries : [:]
            let knownRecords = known + (cached[site.key] ?? [])
            let knownSlugs = Dictionary(grouping: knownRecords, by: \.id)
                .mapValues { Set($0.compactMap(\.slugUrl)) }
            // The older manga/Hentai manifests share a directory: never guess which site owns an unknown entry.
            let saved = offline.values.filter { entry in
                site.isRanobe || (entry.novel.slugUrl.map { knownSlugs[entry.novel.id]?.contains($0) == true } ?? false)
            }
            let personal = LibraryCollectionsStore.shared
            func insert(_ a: Anime, local: Bool, downloaded: Bool) {
                let key = UniversalSearchPolicy.key(site: site.key, id: a.id)
                if var old = out[key] {
                    old.local = old.local || local
                    old.downloaded = old.downloaded || downloaded
                    // Prefer a record with richer real metadata, never attach fields from another source.
                    if (a.authors?.count ?? 0) > (old.anime.authors?.count ?? 0),
                       a.slugUrl == old.anime.slugUrl {
                        old = UniversalTitle(site: site, anime: a, local: old.local, downloaded: old.downloaded, tags: old.tags)
                    }
                    out[key] = old
                } else {
                    out[key] = UniversalTitle(site: site, anime: a, local: local, downloaded: downloaded,
                                              tags: personal.personal(a.id, site: site).tags)
                }
            }
            for a in known { insert(a, local: true, downloaded: false) }
            for entry in saved { insert(entry.novel, local: true, downloaded: !entry.files.isEmpty) }
            for a in cached[site.key] ?? [] { insert(a, local: false, downloaded: false) }
        }
        return Array(out.values)
    }

    private func remember(site: LibSite, items: [Anime]) {
        var seen = Set<Int>()
        cached[site.key] = Array((items + (cached[site.key] ?? [])).filter { seen.insert($0.id).inserted }.prefix(250))
        if let data = try? JSONEncoder().encode(cached) { UserDefaults.standard.set(data, forKey: cacheKey) }
    }

    static nonisolated func rank(_ values: [UniversalTitle], query: String, onlyLocal: Bool, author: UniversalPerson?) -> [UniversalTitle] {
        values.compactMap { value -> UniversalTitle? in
            guard !onlyLocal || value.local else { return nil }
            var v = value
            if let author {
                v.match = (value.anime.authors ?? []).contains(where: { $0.id == author.id }) ? 100 : 0
            } else {
                let titleScore = UniversalSearchPolicy.best(query: query, texts: value.names)
                let metaScore = UniversalSearchPolicy.best(query: query, texts: value.metadata)
                v.match = max(titleScore, max(0, metaScore - 14))
            }
            return v.match > 0 ? v : nil
        }.sorted { $0.match == $1.match ? $0.id < $1.id : $0.match > $1.match }
    }

    func results(site: LibSite) -> [UniversalTitle] {
        var byID: [String: UniversalTitle] = [:]
        for title in localTitles where title.site == site { byID[title.id] = title }
        for var title in pages[site.key]?.titles ?? [] {
            if let old = byID[title.id] {
                title.local = old.local; title.downloaded = old.downloaded
                title.match = max(title.match, old.match)
            } else if let old = index[title.id] {
                title.local = old.local; title.downloaded = old.downloaded
            }
            byID[title.id] = title
        }
        return byID.values.sorted { $0.match == $1.match ? $0.id < $1.id : $0.match > $1.match }
    }
    func isLoading(_ site: LibSite) -> Bool { pages[site.key]?.loading == true }
    func error(_ site: LibSite) -> String? { pages[site.key]?.error }
    func hasMore(_ site: LibSite) -> Bool { pages[site.key]?.more == true }
    func queryUsed(_ site: LibSite) -> String? { pages[site.key]?.query }

    func invalidate() {
        generation = UUID()
        pages = [:]; localTitles = []; notes = []; people = []
        peopleError = nil; peopleMore = false; peopleLoading = false
        refining = true
    }

    func search(_ raw: String, scope: UniversalScope, mode: UniversalSearchMode, author: UniversalPerson?) async {
        let ticket = UUID()
        generation = ticket
        pages = [:]; localTitles = []; notes = []; people = []; peopleError = nil; peopleMore = false; peopleLoading = false
        refining = false
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty || author != nil else { return }
        let local = localIndex(sites: scope.sites)
        index = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        if mode == .notes {
            let sites = Set(scope.sites.map(\.key))
            let marks = BookmarkStore.shared.items.map { ($0.id, $0.titleKey, $0.chapterLabel, $0.snippet, $0.note) }
                + HighlightStore.shared.items.map { ($0.id, $0.titleKey, $0.chapterLabel, $0.snippet, $0.note) }
            let candidates = marks.compactMap { mark -> UniversalNote? in
                guard let identity = UniversalSearchPolicy.noteIdentity(mark.1), sites.contains(identity.site),
                      let site = scope.sites.first(where: { $0.key == identity.site }) else { return nil }
                return UniversalNote(id: mark.0, site: site, titleID: identity.id,
                    title: index[UniversalSearchPolicy.key(site: identity.site, id: identity.id)], chapter: mark.2, snippet: mark.3, note: mark.4)
            }
            let result = await Task.detached(priority: .userInitiated) {
                candidates.map { ($0, UniversalSearchPolicy.best(query: query, texts: [$0.displayTitle, $0.chapter, $0.snippet, $0.note])) }
                    .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map { $0.0 }
            }.value
            guard generation == ticket, !Task.isCancelled else { return }
            notes = result; return
        }
        if mode == .authors && author == nil {
            var known = [Int: UniversalPerson]()
            for value in local {
                for a in value.anime.authors ?? [] {
                    if let id = a.id, id > 0, !a.title.isEmpty,
                       UniversalSearchPolicy.best(query: query, texts: [a.title]) > 0 {
                        known[id] = UniversalPerson(id: id, name: a.title, slug: a.slug)
                    }
                }
            }
            people = known.values.sorted { $0.name < $1.name }
            guard query.count >= 2 else { return }
            peoplePage = 1; peopleQuery = query
            await loadPeople(query: query, page: 1, ticket: ticket)
            return
        }
        let onlyLocal = mode == .library
        let ranked = await Task.detached(priority: .userInitiated) { Self.rank(local, query: query, onlyLocal: onlyLocal, author: author) }.value
        guard generation == ticket, !Task.isCancelled else { return }
        localTitles = ranked
        guard !onlyLocal, query.count >= 2 || author != nil else { return }
        // Each source publishes its own results as soon as it finishes.
        for site in scope.sites { pages[site.key] = UniversalPage(query: query, loading: true) }
        let suggestion = ranked.first(where: { $0.match >= 40 && $0.match < 80 })?.names.first
        await withTaskGroup(of: (LibSite, UniversalPage).self) { group in
            for site in scope.sites {
                group.addTask { (site, await Self.fetch(site: site, query: query, page: 1, author: author, suggestion: suggestion, allowRetry: true)) }
            }
            for await (site, result) in group {
                guard generation == ticket, !Task.isCancelled else { group.cancelAll(); return }
                pages[site.key] = result
                remember(site: site, items: result.titles.map(\.anime))
            }
        }
    }

    private static nonisolated func fetch(site: LibSite, query: String, page: Int, author: UniversalPerson?, suggestion: String?, allowRetry: Bool) async -> UniversalPage {
        do {
            var used = query
            var response = try await AnimelibAPI.shared.universalTitles(site: site, query: query, page: page, authorID: author?.id)
            if allowRetry, author == nil, response.items.isEmpty {
                var variants: [String] = []
                if let candidate = UniversalSearchPolicy.fallback(query, localSuggestion: suggestion) { variants.append(candidate) }
                let normalized = UniversalSearchPolicy.normalize(query)
                if normalized.count >= 5 { variants.append(String(normalized.dropLast(2))) }
                var seen = Set([normalized])
                for candidate in variants.prefix(2) where seen.insert(UniversalSearchPolicy.normalize(candidate)).inserted {
                    try Task.checkCancellation()
                    let retry = try await AnimelibAPI.shared.universalTitles(site: site, query: candidate, page: 1, authorID: nil)
                    if !retry.items.isEmpty { response = retry; used = candidate; break }
                }
            }
            let hits = response.items.map { a -> UniversalTitle in
                var value = UniversalTitle(site: site, anime: a)
                value.match = author != nil ? 100 : UniversalSearchPolicy.best(query: query, texts: value.names + value.metadata)
                return value
            }
            return UniversalPage(titles: hits, query: used, page: page, more: response.hasNext && !hits.isEmpty)
        } catch {
            return UniversalPage(query: query, page: page, error: "Не удалось получить результаты.")
        }
    }

    func loadMore(_ site: LibSite, author: UniversalPerson?) async {
        guard var current = pages[site.key], !current.loading, current.more || current.error != nil else { return }
        let ticket = generation
        current.loading = true; pages[site.key] = current
        let next = current.error != nil ? current.page : current.page + 1
        let result = await Self.fetch(site: site, query: current.query, page: next, author: author, suggestion: nil, allowRetry: next == 1)
        guard generation == ticket, !Task.isCancelled else { return }
        var seen = Set(current.titles.map(\.id))
        let new = result.titles.filter { seen.insert($0.id).inserted }
        pages[site.key] = UniversalPage(titles: current.titles + new, query: result.query, page: next,
            more: result.more && !new.isEmpty, error: result.error)
        remember(site: site, items: new.map(\.anime))
    }

    private func loadPeople(query: String, page: Int, ticket: UUID) async {
        peopleLoading = true; peopleError = nil
        do {
            var used = query
            var response = try await AnimelibAPI.shared.universalPeople(query: query, page: page)
            if page == 1, response.items.isEmpty, let variant = UniversalSearchPolicy.fallback(query) {
                let alternative = try await AnimelibAPI.shared.universalPeople(query: variant, page: 1)
                if !alternative.items.isEmpty { response = alternative; used = variant }
            }
            guard generation == ticket, !Task.isCancelled else { return }
            let merged = (people + response.items).reduce(into: [Int: UniversalPerson]()) { $0[$1.id] = $1 }
            people = merged.values.sorted {
                let a = UniversalSearchPolicy.best(query: query, texts: [$0.name] + $0.aliases)
                let b = UniversalSearchPolicy.best(query: query, texts: [$1.name] + $1.aliases)
                return a == b ? $0.name < $1.name : a > b
            }
            peopleQuery = used; peoplePage = page; peopleMore = response.hasNext
        } catch {
            guard generation == ticket, !Task.isCancelled else { return }
            peopleError = "Поиск людей на сайте недоступен. Локальные совпадения сохранены."
        }
        if generation == ticket { peopleLoading = false }
    }

    func morePeople() async {
        guard !peopleLoading, peopleMore || peopleError != nil else { return }
        await loadPeople(query: peopleQuery, page: peopleError != nil ? peoplePage : peoplePage + 1, ticket: generation)
    }
}

struct UniversalSearchLauncher: View {
    var compact = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.accent)
                Text(compact ? "Поиск везде" : "Поиск по всем платформам").foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Image(systemName: "globe").foregroundStyle(.secondary)
            }
            .font(.subheadline)
            .padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: compact ? YumeDesign.control : YumeDesign.search)
            .glassShape(Capsule())
        }.buttonStyle(.pressable)
        .accessibilityLabel("Открыть универсальный поиск")
    }
}

struct UniversalSearchView: View {
    @ObservedObject private var privacy = PrivacyStore.shared
    let select: (UniversalTitle) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = UniversalSearchModel()
    @ObservedObject private var history = SearchHistory.shared
    @State private var query = ""
    @State private var scope: UniversalScope = .all
    @State private var mode: UniversalSearchMode = .titles
    @State private var author: UniversalPerson?
    @State private var note: UniversalNote?
    @State private var pendingNoteTitle: UniversalTitle?
    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    private var request: String { "\(scope.id)|\(mode.rawValue)|\(author?.id ?? 0)|\(query)" }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && author == nil {
                        if !privacy.rules.enabled, mode.remote, scope != .hentai, !history.items.isEmpty {
                            HStack {
                                Text("Недавние").font(.headline)
                                Spacer()
                                Button("Очистить") { history.clear() }.font(.subheadline)
                            }
                            ForEach(history.items, id: \.self) { item in
                                Button { query = item } label: {
                                    Label(item, systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                }.foregroundStyle(.primary)
                            }
                        } else {
                            Text(mode == .notes ? "Поиск по тексту личных заметок и закладок." :
                                 mode == .authors ? "Введите имя автора." : "Введите название или альтернативное название тайтла.")
                                .foregroundStyle(.secondary).font(.subheadline)
                        }
                    } else if vm.refining {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if mode == .notes {
                        let notes = vm.notes.filter { !privacy.rules.hidden($0.titleID, site: $0.site.key) }
                        if notes.isEmpty { empty("Заметки не найдены") }
                        ForEach(notes) { item in
                            Button { note = item } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.displayTitle).font(.headline).foregroundStyle(.primary)
                                    Text(item.site.title + " · " + item.chapter).font(.caption).foregroundStyle(.secondary)
                                    Text(item.note.isEmpty ? item.snippet : item.note).font(.subheadline).lineLimit(3).foregroundStyle(.primary)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
                            }.buttonStyle(.plain)
                        }
                    } else if mode == .authors && author == nil {
                        Text("Люди · общий каталог источников").font(.footnote).foregroundStyle(.secondary)
                        ForEach(vm.people) { person in
                            Button {
                                author = person; focused = false
                            } label: {
                                HStack {
                                    Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(Theme.accent)
                                    VStack(alignment: .leading) {
                                        Text(person.name).font(.headline)
                                        if let alias = person.aliases.first(where: { $0 != person.name }) { Text(alias).font(.caption).foregroundStyle(.secondary) }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }.frame(minHeight: 44)
                            }.buttonStyle(.plain)
                        }
                        if vm.peopleLoading { ProgressView() }
                        if let error = vm.peopleError { Text(error).font(.caption).foregroundStyle(.secondary) }
                        if vm.peopleMore || vm.peopleError != nil {
                            Button(vm.peopleError != nil ? "Повторить" : "Ещё авторы") { Task { await vm.morePeople() } }
                                .disabled(vm.peopleLoading).frame(minHeight: 44)
                        }
                        if vm.people.isEmpty && !vm.peopleLoading && vm.peopleError == nil { empty("Авторы не найдены") }
                    } else {
                        if let author {
                            HStack {
                                Label(author.name, systemImage: "person.fill").font(.headline)
                                Spacer()
                                Button("К авторам") { self.author = nil }.font(.subheadline)
                            }
                        }
                        ForEach(scope.sites, id: \.key) { site in
                            let results = vm.results(site: site).filter { !privacy.rules.hidden($0.anime.id, site: site.key) }
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(site.title).font(.title3.bold())
                                    Spacer()
                                    if vm.isLoading(site) { ProgressView() }
                                    else { Text("\(results.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                                }
                                if let used = vm.queryUsed(site), UniversalSearchPolicy.normalize(used) != UniversalSearchPolicy.normalize(query), author == nil {
                                    Button("Поиск по варианту: \(used)") { query = used }.font(.caption)
                                }
                                ForEach(results) { hit in
                                    Button { focused = false; if !privacy.rules.enabled && mode.remote && scope != .hentai { history.add(query) }; select(hit) } label: { titleRow(hit) }
                                        .buttonStyle(.plain)
                                }
                                if let error = vm.error(site) {
                                    Text(error).font(.footnote).foregroundStyle(.secondary)
                                } else if results.isEmpty && !vm.isLoading(site) { empty("Ничего не найдено") }
                                if vm.hasMore(site) || vm.error(site) != nil {
                                    Button(vm.error(site) != nil ? "Повторить" : "Ещё результаты") { Task { await vm.loadMore(site, author: author) } }
                                        .frame(maxWidth: .infinity, minHeight: 44).buttonStyle(.bordered)
                                        .disabled(vm.isLoading(site))
                                }
                            }.padding(14).background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
                        }
                    }
                }.padding(14)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .safeAreaInset(edge: .top, spacing: 0) { controls }
            .navigationTitle("Поиск")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() } } }
            .task(id: request) {
                vm.invalidate()
                try? await Task.sleep(nanoseconds: 420_000_000)
                guard !Task.isCancelled else { return }
                await vm.search(query, scope: scope, mode: mode, author: author)
            }
            .sheet(item: $note, onDismiss: {
                if let title = pendingNoteTitle { pendingNoteTitle = nil; select(title) }
            }) { item in
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            Text(item.displayTitle).font(.title2.bold())
                            Text(item.chapter).foregroundStyle(.secondary)
                            if !item.snippet.isEmpty { Text(item.snippet).textSelection(.enabled) }
                            if !item.note.isEmpty { Text(item.note).textSelection(.enabled) }
                            if let title = item.title {
                                Button("Открыть произведение") { pendingNoteTitle = title; note = nil }.buttonStyle(.bordered)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding()
                    }.navigationTitle("Заметка")
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { note = nil } } }
                }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.accent)
                TextField(mode == .authors ? "Имя автора" : mode == .notes ? "Текст заметки" : "Название, автор, тег", text: $query)
                    .focused($focused).autocorrectionDisabled().textInputAutocapitalization(.never).submitLabel(.search)
                    .onSubmit { focused = false; if !privacy.rules.enabled && mode.remote && scope != .hentai { history.add(query) } }
                    .onChange(of: query) { _ in if author != nil { author = nil } }
                if !query.isEmpty { Button { query = ""; author = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44) }.accessibilityLabel("Очистить запрос") }
            }.padding(.horizontal, 14).frame(minHeight: YumeDesign.search).glassShape(Capsule())
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(UniversalScope.allCases) { item in
                        Button { scope = item } label: {
                            Text(item.rawValue).font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .foregroundStyle(scope == item ? Color.white : Color.primary)
                                .background(scope == item ? Theme.accent : Theme.chip, in: Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(scope == item ? .isSelected : [])
                    }
                }
            }
            Group {
                if typeSize.isAccessibilitySize { modePicker.pickerStyle(.menu) }
                else { modePicker.pickerStyle(.segmented) }
            }.onChange(of: mode) { _ in author = nil }
            if mode == .notes || mode == .library {
                Label("Только на устройстве", systemImage: "lock.shield").font(.caption).foregroundStyle(.secondary)
            } else if scope == .all {
                Text("Аниме, манга и ранобэ. HentaiLib — отдельно.").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.horizontal, 14).padding(.vertical, 8).background(.ultraThinMaterial)
    }

    private var modePicker: some View {
        Picker("Тип поиска", selection: $mode) {
            ForEach(UniversalSearchMode.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
        }
    }

    private func empty(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func titleRow(_ hit: UniversalTitle) -> some View {
        HStack(spacing: 12) {
            RemoteImage(url: hit.anime.posterURL, maxPixel: 180, sourceReferer: hit.site.referer)
                .frame(width: 52, height: 76).clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(hit.anime.displayTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                Text([hit.anime.type?.title, hit.anime.releaseDateString.map { String($0.prefix(4)) }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if hit.downloaded { Label("Скачано", systemImage: "arrow.down.circle.fill").font(.caption2).foregroundStyle(Theme.accent) }
                else if hit.local { Label("В библиотеке", systemImage: "books.vertical").font(.caption2).foregroundStyle(.secondary) }
                if hit.match > 0 && hit.match < 65 { Text("Похожее совпадение").font(.caption2).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }.contentShape(Rectangle())
    }
}
