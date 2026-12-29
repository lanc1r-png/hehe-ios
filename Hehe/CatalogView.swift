import SwiftUI
import Combine

@MainActor
final class SearchHistory: ObservableObject {
    static let shared = SearchHistory()
    @Published private(set) var items: [String] = []

    init() { items = UserDefaults.standard.stringArray(forKey: "search.history") ?? [] }

    func add(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        items.removeAll { $0.lowercased() == t.lowercased() }
        items.insert(t, at: 0)
        items = Array(items.prefix(8))
        UserDefaults.standard.set(items, forKey: "search.history")
    }

    func clear() {
        items = []
        UserDefaults.standard.removeObject(forKey: "search.history")
    }
}

// MARK: - Catalog
@MainActor
final class CatalogViewModel: ObservableObject {
    let covers = CoverPrefetch()
    @Published var items: [Anime] = []
    @Published var filter: CatalogFilter
    private let site = LibSite.current
    @Published var isLoading = false
    @Published var error: String?
    @Published var options = FilterOptions()
    @Published var optionsLoading = false

    private var page = 1
    private(set) var hasNext = true
    private var generation = 0
    private var displayedFilter: CatalogFilter?
    /// id недавно добавленных тайтлов: нужны только для пометок в списке «Последние обновления»
    @Published private(set) var newIDs: Set<Int> = []
    private var newIDsLoaded = false
    private var marksTicket: UUID?
    var marksLoadID: Int? { showsUpdateMarks && !items.isEmpty ? generation : nil }

    init() {
        let key = "catalog.filters.v1." + LibSite.current.key
        if let data = UserDefaults.standard.data(forKey: key),
           var saved = try? JSONDecoder().decode(CatalogFilter.self, from: data) {
            saved.query = ""
            if !CatalogFilterPolicy.valid(from: saved.yearFrom, to: saved.yearTo) {
                saved.yearFrom = nil; saved.yearTo = nil
            }
            filter = saved
        } else { filter = CatalogFilter() }
    }

    func persistFilters() {
        var saved = filter
        saved.query = ""
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: "catalog.filters.v1." + site.key)
        }
    }

    var showsUpdateMarks: Bool { site.isBook && filter.sortBy == .lastEpisode }

    func loadNewIDs() async {
        guard marksLoadID != nil, !newIDsLoaded else { return }
        let ticket = UUID()
        marksTicket = ticket
        defer { if marksTicket == ticket { marksTicket = nil } }
        var f = CatalogFilter()
        f.sortBy = .newest
        var ids = Set<Int>()
        for pg in 1...3 {
            guard !Task.isCancelled, marksTicket == ticket, showsUpdateMarks else { return }
            guard let r = try? await RequestGate.inBackground({
                try await AnimelibAPI.shared.catalog(filter: f, page: pg, site: site)
            }) else { return }
            guard !Task.isCancelled, marksTicket == ticket, showsUpdateMarks else { return }
            ids.formUnion(r.items.map { $0.id })
            newIDs = ids
            if !r.hasNext { break }
        }
        newIDsLoaded = true
    }

    func loadIfNeeded() async {
        guard !Task.isCancelled, displayedFilter != filter || items.isEmpty else { return }
        await reload()
    }

    func reload() async {
        covers.cancel()
        generation += 1
        page = 1; hasNext = true; error = nil
        if displayedFilter != filter { displayedFilter = nil; items = [] }
        isLoading = false
        await loadMore()
    }

    func loadMore() async {
        guard hasNext, !isLoading else { return }
        isLoading = true
        error = nil
        let gen = generation
        let requestedFilter = filter
        defer { if gen == generation { isLoading = false } }
        do {
            let r: (items: [Anime], hasNext: Bool, next: Int)
            if filter.sortBy == .rating {
                r = try await AnimelibAPI.shared.catalogRated(filter: requestedFilter, startPage: page, site: site)
            } else {
                let x = try await AnimelibAPI.shared.catalog(filter: requestedFilter, page: page, site: site)
                r = (x.items, x.hasNext, page + 1)
            }
            guard gen == generation, requestedFilter == filter, !Task.isCancelled else { return }
            if page == 1 { items = []; displayedFilter = requestedFilter }
            let fresh = CatalogFilterPolicy.uniquePage(r.items, existing: Set(items.map(\.id)), id: \.id)
            items += fresh
            covers.start(fresh.compactMap { $0.posterURL ?? $0.imageURL }, maxPixel: 520, site: site)
            hasNext = r.hasNext
            page = r.next
        } catch {
            guard gen == generation, requestedFilter == filter, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    func toggle(_ kp: WritableKeyPath<CatalogFilter, Set<Int>>, _ id: Int) {
        if filter[keyPath: kp].contains(id) {
            filter[keyPath: kp].remove(id)
        } else {
            filter[keyPath: kp].insert(id)
        }
    }

    func resetFilters() {
        filter.genres = []; filter.tags = []; filter.types = []; filter.statuses = []
        filter.yearFrom = nil; filter.yearTo = nil
    }

    func loadOptionsIfNeeded(force: Bool = false) async {
        guard !optionsLoading, force || options.isEmpty else { return }
        optionsLoading = true
        let loaded = await AnimelibAPI.shared.filterOptions(for: site)
        // Keep a previously loaded category if a retry temporarily fails.
        if !loaded.genres.isEmpty { options.genres = loaded.genres }
        if !loaded.tags.isEmpty { options.tags = loaded.tags }
        if !loaded.types.isEmpty { options.types = loaded.types }
        if !loaded.statuses.isEmpty { options.statuses = loaded.statuses }
        optionsLoading = false
    }
}

struct SearchBar: View {
    @Binding var text: String
    var placeholder = "Поиск по названию"
    var onFocusChange: ((Bool) -> Void)? = nil
    var onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(placeholder, text: $text)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { onSubmit(); focused = false }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                    onSubmit()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: YumeDesign.control, height: YumeDesign.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, text.isEmpty ? 16 : 4)
        .frame(minHeight: YumeDesign.search)
        .glassShape(Capsule())
        .onChange(of: focused) { onFocusChange?($0) }
    }
}

/// Searchable, alphabetized options; selections remain visible independently of search.
private struct CatalogOptionPicker: View {
    let title: String
    let items: [NamedItem]
    @Binding var selected: Set<Int>
    @State private var search = ""

    private var chosen: [NamedItem] { items.filter { $0.id.map(selected.contains) ?? false } }
    private var available: [NamedItem] {
        items.filter { item in
            !(item.id.map(selected.contains) ?? false) &&
            (search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
             item.title.localizedStandardContains(search.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
    }

    private func option(_ item: NamedItem) -> some View {
        let checked = item.id.map(selected.contains) ?? false
        return Button {
            guard let id = item.id else { return }
            if checked { selected.remove(id) } else { selected.insert(id) }
            Haptics.select()
        } label: {
            HStack(spacing: 12) {
                Text(item.title).foregroundStyle(.primary)
                Spacer(minLength: 4)
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? Theme.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    var body: some View {
        List {
            if !selected.isEmpty {
                Section("Выбрано · \(selected.count)") {
                    ForEach(chosen, id: \.id) { option($0) }
                    if chosen.count < selected.count {
                        Text("Часть выбранных параметров недоступна в справочнике.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Очистить выбор") { selected.removeAll() }
                }
            }
            Section("Все параметры") {
                if available.isEmpty {
                    Text(search.isEmpty ? "Нет доступных параметров" : "Ничего не найдено")
                        .foregroundStyle(.secondary)
                }
                ForEach(available, id: \.id) { option($0) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск")
    }
}

private struct CatalogYearPicker: View {
    @Binding var from: String
    @Binding var to: String

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    private var valid: Bool { CatalogFilterPolicy.validInput(from: from, to: to) }

    private func set(_ lower: Int?, _ upper: Int?) {
        from = lower.map(String.init) ?? ""
        to = upper.map(String.init) ?? ""
    }

    var body: some View {
        Form {
            Section("Период") {
                HStack {
                    Text("От")
                    TextField("Любой год", text: $from)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Год выпуска от")
                }
                HStack {
                    Text("До")
                    TextField("Любой год", text: $to)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Год выпуска до")
                }
                if !valid {
                    Text("Введите годы от 1800 до \(currentYear + 10). Начало не может быть позже конца.")
                        .font(.footnote).foregroundStyle(.red)
                }
            }
            Section("Быстрый выбор") {
                Button(String(currentYear)) { set(currentYear, currentYear) }
                Button(String(currentYear - 1)) { set(currentYear - 1, currentYear - 1) }
                ForEach([2020, 2010, 2000, 1990, 1980], id: \.self) { decade in
                    Button("\(decade)-е") { set(decade, decade + 9) }
                }
                Button("Любой год") { set(nil, nil) }
            }
        }
        .navigationTitle("Год выпуска")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
    }
}

struct FilterSheet: View {
    @ObservedObject var vm: CatalogViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CatalogFilter
    @State private var fromYear: String
    @State private var toYear: String

    init(vm: CatalogViewModel) {
        self.vm = vm
        _draft = State(initialValue: vm.filter)
        _fromYear = State(initialValue: vm.filter.yearFrom.map(String.init) ?? "")
        _toYear = State(initialValue: vm.filter.yearTo.map(String.init) ?? "")
    }

    private var validYears: Bool { CatalogFilterPolicy.validInput(from: fromYear, to: toYear) }
    private var yearSummary: String {
        validYears ? CatalogFilterPolicy.yearLabel(from: CatalogFilterPolicy.parseInput(fromYear), to: CatalogFilterPolicy.parseInput(toYear)) : "Проверьте период"
    }

    private func category(_ title: String, icon: String, items: [NamedItem],
                          key: WritableKeyPath<CatalogFilter, Set<Int>>) -> some View {
        let value = draft[keyPath: key]
        let names = items.filter { $0.id.map(value.contains) ?? false }.map(\.title)
        let summary = value.isEmpty ? "Любые" : (names.count == value.count && names.count <= 2 ? names.joined(separator: ", ") : "Выбрано: \(value.count)")
        let selection = Binding<Set<Int>>(get: { draft[keyPath: key] }, set: { draft[keyPath: key] = $0 })
        return NavigationLink {
            CatalogOptionPicker(title: title, items: items, selected: selection)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(title, systemImage: icon)
                    .foregroundStyle(.primary)
                Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private func apply() {
        guard validYears else { return }
        draft.yearFrom = CatalogFilterPolicy.parseInput(fromYear)
        draft.yearTo = CatalogFilterPolicy.parseInput(toYear)
        draft.query = draft.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if vm.filter != draft { vm.filter = draft }
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Поиск в текущем каталоге") {
                    TextField("Название тайтла", text: $draft.query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.done)
                }
                Section("Основные") {
                    Picker("Сортировка", selection: $draft.sortBy) {
                        ForEach(CatalogFilter.SortOption.allCases) { opt in
                            Text(opt.label(LibSite.current.isBook)).tag(opt)
                        }
                    }
                    category(LibSite.current.isRanobe ? "Тип / происхождение" : "Тип произведения",
                             icon: "square.grid.2x2", items: vm.options.types, key: \.types)
                    category("Статус", icon: "circle.dotted", items: vm.options.statuses, key: \.statuses)
                    NavigationLink {
                        CatalogYearPicker(from: $fromYear, to: $toYear)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("Год выпуска", systemImage: "calendar").foregroundStyle(.primary)
                            Text(yearSummary).font(.subheadline).foregroundStyle(validYears ? Color.secondary : Color.red)
                        }
                        .padding(.vertical, 4)
                        .frame(minHeight: 44, alignment: .leading)
                    }
                }
                Section("Содержание") {
                    category("Жанры", icon: "square.stack", items: vm.options.genres, key: \.genres)
                    category("Темы и теги", icon: "tag", items: vm.options.tags, key: \.tags)
                }
                if vm.optionsLoading {
                    Section {
                        HStack { ProgressView(); Text("Загружаю параметры…").foregroundStyle(.secondary) }
                    }
                } else if vm.options.genres.isEmpty || vm.options.tags.isEmpty || vm.options.types.isEmpty || vm.options.statuses.isEmpty {
                    Section {
                        Text("Некоторые параметры недоступны у источника.").foregroundStyle(.secondary)
                        Button("Обновить справочники") { Task { await vm.loadOptionsIfNeeded(force: true) } }
                    }
                }
            }
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Сбросить") {
                        draft = CatalogFilter()
                        fromYear = ""; toYear = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Закрыть без применения")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: apply) {
                    Text("Показать результаты").foregroundStyle(Theme.onAccent)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Theme.accent)
                .disabled(!validYears)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.regularMaterial)
            }
        }
        .task { await vm.loadOptionsIfNeeded() }
    }
}

struct CatalogView: View {
    @ObservedObject private var privacy = PrivacyStore.shared

    @StateObject private var vm = CatalogViewModel()
    @ObservedObject private var router = AppRouter.shared
    @State private var showFilters = false
    @State private var randomTarget: Anime?
    @State private var showRandom = false
    @State private var rolling = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: YumeDesign.catalogMinimum(accessibility: dynamicTypeSize.isAccessibilitySize)), spacing: YumeDesign.gridGap, alignment: .top)]
    }

    private func roll() {
        guard !rolling else { return }
        rolling = true
        Haptics.tap()
        let filter = vm.filter
        Task { @MainActor in
            var pick: Anime?
            for _ in 0..<3 where pick == nil {
                if let r = try? await AnimelibAPI.shared.catalog(filter: filter, page: Int.random(in: 1...25)) {
                    pick = r.items.randomElement()
                }
            }
            if pick == nil, let r = try? await AnimelibAPI.shared.catalog(filter: filter, page: 1) {
                pick = r.items.randomElement()
            }
            rolling = false
            if let a = pick {
                randomTarget = a
                showRandom = true
                Haptics.success()
            }
        }
    }

    @ViewBuilder
    private var randomDestination: some View {
        if let a = randomTarget {
            if LibSite.current.isBook { NovelDetailView(novel: Novel(a)) } else { DetailView(anime: a) }
        }
    }

    private var randomButton: some View {
        Button { roll() } label: {
            Group {
                if rolling { ProgressView() } else { Image(systemName: "dice.fill").font(.headline) }
            }
            .yumeCircleControl()
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Случайный тайтл")
    }

    private var filterButton: some View {
        Button { showFilters = true } label: {
            Group {
                if vm.filter.activeCount > 0 {
                    Image(systemName: "slider.horizontal.3").font(.headline)
                        .frame(width: YumeDesign.control, height: YumeDesign.control)
                        .foregroundStyle(Theme.onAccent)
                        .background(Theme.accent, in: Circle())
                } else {
                    Image(systemName: "slider.horizontal.3").font(.headline)
                        .yumeCircleControl()
                }
            }
                .overlay(alignment: .topTrailing) {
                    if vm.filter.activeCount > 0 {
                        Text("\(vm.filter.activeCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Color.pink, in: Circle())
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Фильтры: \(vm.filter.activeCount)")
    }

    private struct ActiveItem: Identifiable {
        let id: String
        let title: String
        let remove: () -> Void
    }

    /// Что сейчас выбрано в фильтрах — чипами с крестиком
    private var activeItems: [ActiveItem] {
        func name(_ list: [NamedItem], _ id: Int, _ fallback: String) -> String {
            let t = list.first { $0.id == id }?.title ?? ""
            return t.isEmpty ? fallback : t
        }
        var out: [ActiveItem] = []
        let f = vm.filter, o = vm.options
        if !f.query.isEmpty {
            out.append(.init(id: "query", title: "«\(f.query)»") { vm.filter.query = "" })
        }
        for id in f.types.sorted() { out.append(.init(id: "t\(id)", title: name(o.types, id, "Тип")) { vm.filter.types.remove(id) }) }
        for id in f.statuses.sorted() { out.append(.init(id: "s\(id)", title: name(o.statuses, id, "Статус")) { vm.filter.statuses.remove(id) }) }
        for id in f.genres.sorted() { out.append(.init(id: "g\(id)", title: name(o.genres, id, "Жанр")) { vm.filter.genres.remove(id) }) }
        for id in f.tags.sorted() { out.append(.init(id: "k\(id)", title: name(o.tags, id, "Тег")) { vm.filter.tags.remove(id) }) }
        if f.hasYear { out.append(.init(id: "year", title: f.yearLabel) { vm.filter.yearFrom = nil; vm.filter.yearTo = nil }) }
        return out
    }

    private var sortMenu: some View {
        let book = LibSite.current.isBook
        return Menu {
            ForEach(CatalogFilter.SortOption.allCases) { option in
                Button {
                    if vm.filter.sortBy != option { vm.filter.sortBy = option }
                } label: {
                    if option == vm.filter.sortBy {
                        Label(option.label(book), systemImage: "checkmark")
                    } else { Text(option.label(book)) }
                }
            }
        } label: {
            Label(vm.filter.sortBy.label(book), systemImage: "arrow.up.arrow.down")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: YumeDesign.control, minHeight: YumeDesign.control)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Сортировка")
        .accessibilityValue(vm.filter.sortBy.label(book))
    }

    private func activeRow(_ items: [ActiveItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button("Сбросить") {
                    Haptics.select()
                    vm.resetFilters()
                    vm.filter.query = ""
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: YumeDesign.control)
                .accessibilityLabel("Сбросить поиск и фильтры, сохранив сортировку")
                ForEach(items) { item in
                    Button {
                        Haptics.select()
                        item.remove()
                    } label: {
                        HStack(spacing: 5) {
                            Text(item.title).lineLimit(1).frame(maxWidth: 240)
                            Image(systemName: "xmark").font(.caption2.weight(.bold))
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Theme.accent, in: Capsule())
                        .frame(minHeight: YumeDesign.control)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Убрать фильтр: " + item.title)
                }
            }
        }
        .task(id: vm.filter.activeCount) { if vm.filter.activeCount > 0 { await vm.loadOptionsIfNeeded() } }
    }

    private var catalogHeader: some View {
        let items = activeItems
        let title = Text(LibSite.current.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
        return VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                if !dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 8) {
                        title.fixedSize()
                        Spacer(minLength: 0)
                        sortMenu.fixedSize()
                        randomButton
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    title
                    HStack(spacing: 8) {
                        sortMenu
                        Spacer(minLength: 0)
                        randomButton
                    }
                }
            }
            HStack(spacing: 8) {
                UniversalSearchLauncher(compact: true) { router.openUniversalSearch() }
                filterButton
            }
            if !items.isEmpty { activeRow(items) }
        }
        .padding(.horizontal, YumeDesign.gutter)
        .padding(.top, YumeDesign.tabTopGap)
        .padding(.bottom, 8)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                catalogHeader
                let visibleTitles = privacy.visible(vm.items, site: .current)
                if visibleTitles.isEmpty, !vm.items.isEmpty, !vm.isLoading, vm.hasNext, vm.error == nil {
                    Button("Загрузить ещё") { Task { await vm.loadMore() } }
                }
                if let e = vm.error, vm.items.isEmpty {
                    VStack(spacing: 12) {
                        Text(e).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("Повторить") { Task { await vm.reload() } }
                    }
                    .padding(.top, 60).padding(.horizontal)
                } else if visibleTitles.isEmpty && !vm.isLoading && (vm.items.isEmpty || !vm.hasNext) {
                    VStack(spacing: 8) {
                        Text("Ничего не найдено").foregroundStyle(.secondary)
                        if !activeItems.isEmpty {
                            Button("Изменить фильтры") { showFilters = true }
                                .frame(minHeight: YumeDesign.control)
                        }
                    }.padding(.top, 32)
                }
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(visibleTitles) { anime in
                        let mark = vm.showsUpdateMarks ? (vm.newIDs.contains(anime.id) ? "НОВОЕ" : "НОВАЯ ГЛАВА") : nil
                        TitleLink(anime: anime) {
                            FavoriteStatusContent(anime) { AnimeCard(anime: anime, status: $0, mark: mark) }
                        }
                            .buttonStyle(.pressable)
                            .onAppear {
                                if visibleTitles.suffix(8).contains(where: { $0.id == anime.id }) { Task { await vm.loadMore() } }
                            }
                    }
                }
                .padding(.horizontal, 14)
                if vm.isLoading { ProgressView().padding() }
                else if let error = vm.error, !vm.items.isEmpty {
                    VStack(spacing: 8) {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("Повторить") { Task { await vm.loadMore() } }
                    }
                    .padding()
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await RequestGate.$refreshMetadata.withValue(true) { await vm.reload() } }
            .yumeTabEdges()
            .background(AppBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
            .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            .navigationDestination(isPresented: $showRandom) { randomDestination }
            .sheet(isPresented: $showFilters) { FilterSheet(vm: vm) }
            .onChange(of: vm.filter) { _ in vm.persistFilters() }
            .task(id: vm.marksLoadID) { await vm.loadNewIDs() }
            .onDisappear { vm.covers.cancel() }
            .task { await SiteListSync.syncIfDue() }

            // The sheet edits a draft. Only the committed filter starts a request.
            .task(id: vm.filter) {
                let initial = vm.filter
                var next = initial
                if let query = router.pendingQuery { next.query = query; router.pendingQuery = nil }
                if let sort = router.pendingSort { next.sortBy = sort; router.pendingSort = nil }
                if let genres = router.pendingGenres, let tags = router.pendingTags {
                    next.types = []; next.statuses = []; next.yearFrom = nil; next.yearTo = nil
                    next.genres = genres; next.tags = tags
                    router.pendingGenres = nil; router.pendingTags = nil
                }
                if next != initial { vm.filter = next; return }
                await vm.loadIfNeeded()
            }
        }
    }
}

struct AnimeCard: View {
    let anime: Anime
    @Environment(\.dynamicTypeSize) private var type
    /// Статус, если тайтл есть в твоих списках (значок слева сверху)
    var status: ListStatus? = nil
    /// Пометка в правом верхнем углу («НОВОЕ» / «НОВАЯ ГЛАВА») — только в списке по последним обновлениям
    var mark: String? = nil
    /// В «Избранном» рейтинг не нужен — вместо него прогресс и где остановился
    var showRating = true
    var subtitle: String? = nil
    var progress: Double? = nil
    var libraryStatus: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RemoteImage(url: anime.posterURL ?? anime.imageURL, maxPixel: 520)
                .aspectRatio(2/3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: YumeDesign.posterRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5))
                .overlay(alignment: .topTrailing) {
                    if let mark { UpdateMark(text: mark) }
                }
                .overlay(alignment: .topLeading) {
                    if let status { StatusBadge(status: status, book: LibSite.current.isBook) }
                }
                .overlay(alignment: .bottomLeading) {
                    if showRating, let r = anime.rateAvg { RatingBadge(text: r, compact: true).padding(7) }
                }
            if let progress = YumeDesign.progress(progress) {
                // тонкая полоска прогресса под обложкой
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.12))
                        Capsule().fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * min(max(progress, 0), 1))
                    }
                }
                .frame(height: 3)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Позиция")
                .accessibilityValue("\(Int(progress * 100))%")
                .padding(.horizontal, 4)
                .padding(.top, -2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(anime.cardTitle)
                    .font(.footnote.weight(.semibold))
                    .yumeCardTitleLimit()
                    .multilineTextAlignment(.leading)
                if let libraryStatus {
                    Text(libraryStatus).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(type.isAccessibilitySize ? nil : 2)
                }
            }
        }
    }
}
