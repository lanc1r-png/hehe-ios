import SwiftUI

private extension LibraryPreset {
    func title(book: Bool) -> String {
        switch self {
        case .new: return book ? "Новые главы" : "Новые серии"
        case .resume: return "Пора продолжить"
        case .planned: return "В планах"
        case .nearEnd: return "Почти закончено"
        case .offline: return "Доступно офлайн"
        case .finished: return book ? "Прочитано" : "Просмотрено"
        case .reread: return book ? "Перечитываю" : "Пересматриваю"
        }
    }

    var icon: String {
        switch self {
        case .new: return "sparkles"
        case .resume: return "clock"
        case .planned: return "calendar"
        case .nearEnd: return "checkmark.circle"
        case .offline: return "arrow.down.circle"
        case .finished: return "checkmark.seal"
        case .reread: return "repeat"
        }
    }

    var detail: String {
        switch self {
        case .new: return "Обновления библиотеки"
        case .resume: return "Начатые произведения"
        case .planned: return "Отложенное на потом"
        case .nearEnd: return "Последние 20% глав или серий"
        case .offline: return "Скачанные главы из избранного"
        case .finished: return "По статусу в библиотеке"
        case .reread: return "Личная отметка повтора"
        }
    }

    var color: Color {
        switch self {
        case .new, .offline: return Theme.accent
        case .resume: return .indigo
        case .planned: return .orange
        case .nearEnd, .finished: return .green
        case .reread: return .purple
        }
    }
}

struct LibraryCollectionsPanel: View {
    let site: LibSite
    let favorites: [Anime]
    let history: [HistoryItem]
    @ObservedObject var meta: FavMetaStore
    @ObservedObject var read: ReadStore
    @ObservedObject private var store = LibraryCollectionsStore.shared
    @ObservedObject private var manga = OfflineStore.manga
    @ObservedObject private var ranobe = OfflineStore.shared
    @ObservedObject private var watch = ProgressStore.shared
    @ObservedObject private var privacy = PrivacyStore.shared
    @ObservedObject private var updater = FavUpdater.shared
    @Environment(\.dynamicTypeSize) private var type
    @State private var selectedCollection: UUID?
    @State private var selectedPreset: LibraryPreset?
    @State private var editor: LibraryCollection?
    @State private var personal: Anime?
    @State private var remove: LibraryCollection?
    @State private var query = ""
    @State private var bulk = false

    private var collection: LibraryCollection? {
        store.collections(site: site).first { $0.id == selectedCollection }
    }

    private var offlineStore: OfflineStore { site.isManga ? manga : ranobe }

    private func factsMap() -> [Int: LibraryFacts] {
        let historyByID = ScreenProjections.firstByID(history) { $0.anime.id }
        var result: [Int: LibraryFacts] = [:]
        for a in favorites {
            result[a.id] = store.facts(a, site: site, history: historyByID[a.id], meta: meta, read: read,
                                       downloaded: site.isBook && offlineStore.accepts(a, site: site) && offlineStore.downloadedCount(a.id) > 0,
                                       allowUpdates: !privacy.rules.hides("updates"))
        }
        return result
    }

    private func titles(for c: LibraryCollection, facts: [Int: LibraryFacts]) -> [Anime] {
        favorites.filter { a in
            if let rule = c.rule { return facts[a.id].map(rule.matches) ?? false }
            return c.members.contains(a.id)
        }
    }

    private func titles(for p: LibraryPreset, facts: [Int: LibraryFacts]) -> [Anime] {
        let now = Date()
        return favorites.filter { a in facts[a.id].map { p.matches($0, now: now) } ?? false }
            .sorted {
                if p == .resume {
                    return (facts[$0.id]?.lastOpened ?? .distantPast) > (facts[$1.id]?.lastOpened ?? .distantPast)
                }
                return $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
    }

    var body: some View {
        let facts = factsMap()
        let current: [Anime] = collection.map { titles(for: $0, facts: facts) }
            ?? selectedPreset.map { titles(for: $0, facts: facts) } ?? []
        let selectedTitles = current.filter { query.isEmpty || (facts[$0.id]?.title.localizedStandardContains(query) ?? false) }
        return VStack(alignment: .leading, spacing: 16) {
            if let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.orange)
            }
            if collection != nil || selectedPreset != nil {
                HStack {
                    Button {
                        selectedCollection = nil; selectedPreset = nil; query = ""
                    } label: { Label("Коллекции", systemImage: "chevron.left").frame(minHeight: 44) }
                    Spacer()
                    if let collection {
                        Button { editor = collection } label: { Image(systemName: "pencil").frame(minWidth: 44, minHeight: 44) }
                            .accessibilityLabel("Изменить коллекцию")
                    }
                    Button { bulk = true } label: { Image(systemName: "checklist").frame(minWidth: 44, minHeight: 44) }
                        .accessibilityLabel("Выбрать произведения")
                        .disabled(selectedTitles.isEmpty)
                }
                Text(collection?.name ?? selectedPreset?.title(book: site.isBook) ?? "").font(.title2.bold())
                if let preset = selectedPreset { Text(preset.detail).font(.footnote).foregroundStyle(.secondary) }
                SearchBar(text: $query) {}
                if selectedTitles.isEmpty {
                    Text(query.isEmpty ? "Пока нет подходящих произведений." : "Ничего не найдено.")
                        .foregroundStyle(.secondary).padding(.vertical, 16)
                }
                LazyVStack(spacing: 12) {
                    ForEach(selectedTitles) { anime in
                        Group {
                            if selectedPreset == .offline {
                                NavigationLink {
                                    OfflineTitleView(store: offlineStore, novelID: anime.id)
                                } label: {
                                    LibraryTitleContent(anime: anime, personal: store.personal(anime.id, site: site),
                                                        facts: facts[anime.id], localCover: offlineStore.coverURL(anime.id), localOnly: true)
                                }.buttonStyle(.plain)
                            } else {
                                TitleLink(anime: anime) {
                                    LibraryTitleContent(anime: anime, personal: store.personal(anime.id, site: site), facts: facts[anime.id])
                                }.buttonStyle(.plain)
                            }
                        }
                        .contextMenu {
                            Button { personal = anime } label: { Label("Личные данные", systemImage: "tag") }
                            if let c = collection, c.rule == nil {
                                Button(role: .destructive) {
                                    store.membership(c.id, titles: [anime.id], add: false, site: site)
                                } label: { Label("Убрать из коллекции", systemImage: "minus.circle") }
                            }
                        }
                    }
                }
            } else {
                Text("Умные коллекции").font(.title2.bold())
                Text("Обновляются сами на основе вашей библиотеки.").font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: type.isAccessibilitySize ? 1 : 2), spacing: 10) {
                    ForEach(LibraryPreset.allCases.filter { p in
                        (site.isBook || p != .offline) && (p != .new || !privacy.rules.hides("updates"))
                    }) { p in
                        let count = titles(for: p, facts: facts).count
                        if p == .new {
                            NavigationLink { NewInFavoritesView() } label: {
                                presetCard(p, count: count)
                            }.buttonStyle(.plain)
                        } else {
                            Button { selectedPreset = p; query = "" } label: {
                                presetCard(p, count: count)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                HStack {
                    Text("Мои коллекции").font(.title2.bold())
                    Spacer()
                    Button {
                        editor = LibraryCollection(site: site.key, name: "")
                    } label: {
                        Image(systemName: "plus").font(.title3.weight(.semibold))
                            .frame(width: 44, height: 44).glassShape(Circle())
                    }.accessibilityLabel("Создать коллекцию")
                }
                if store.collections(site: site).isEmpty {
                    Button {
                        editor = LibraryCollection(site: site.key, name: "")
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "folder.badge.plus").font(.title2).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Создать коллекцию").font(.headline).foregroundStyle(.primary)
                                Text("Папка с выбранными тайтлами или подборка по правилам.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(14).modifier(SettingsSurface())
                    }.buttonStyle(.plain)
                }
                ForEach(store.collections(site: site)) { c in
                    Button { selectedCollection = c.id; query = "" } label: {
                        collectionRow(c.name, icon: c.rule == nil ? "folder.fill" : "slider.horizontal.3", count: titles(for: c, facts: facts).count)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button { editor = c } label: { Label("Изменить", systemImage: "pencil") }
                        Button(role: .destructive) { remove = c } label: { Label("Удалить коллекцию", systemImage: "trash") }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .sheet(item: $editor) { value in
            LibraryCollectionEditor(collection: value, favorites: favorites, site: site)
        }
        .sheet(item: $personal) { anime in LibraryPersonalEditor(anime: anime, site: site) }
        .sheet(isPresented: $bulk) { LibraryBulkView(items: selectedTitles, site: site) }
        .confirmationDialog("Удалить коллекцию?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
                            titleVisibility: .visible, presenting: remove) { value in
            Button("Удалить", role: .destructive) { store.remove(value.id); remove = nil }
        } message: { _ in Text("Тайтлы останутся в избранном.") }
    }

    private func presetCard(_ preset: LibraryPreset, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Image(systemName: preset.icon).font(.title2.weight(.medium)).foregroundStyle(preset.color)
                Spacer()
                if preset == .new && updater.status(site).running { ProgressView().controlSize(.small) }
                else { Text(count.formatted()).font(.title3.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary) }
            }
            Text(preset.title(book: site.isBook)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            Text(preset.detail).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .padding(12).modifier(SettingsSurface())
        .accessibilityElement(children: .combine)
    }

    private func collectionRow(_ name: String, icon: String, count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44).background(Theme.chip, in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Text(icon == "folder.fill" ? "Обычная" : "По правилам").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(count.formatted()).foregroundStyle(.secondary).monospacedDigit()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(10).modifier(SettingsSurface())
        .accessibilityElement(children: .combine)
    }
}

private struct LibraryTitleContent: View {
    let anime: Anime
    let personal: LibraryPersonal
    let facts: LibraryFacts?
    var localCover: URL? = nil
    var localOnly = false

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: localOnly ? localCover : anime.posterURL, maxPixel: 180)
                .frame(width: 48, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 5) {
                Text(anime.displayTitle).font(.subheadline.weight(.semibold))
                if let rating = personal.rating { Label("\(rating)/10", systemImage: "star.fill").font(.caption).foregroundStyle(Theme.accent) }
                if !personal.tags.isEmpty {
                    Text(personal.tags.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
                if let fraction = facts?.readingProgress {
                    ProgressView(value: fraction).tint(Theme.accent)
                    Text("Позиция в произведении: \(Int(fraction * 100))%").font(.caption2).foregroundStyle(.secondary)
                }
                if localOnly {
                    Label("Открыть скачанные главы", systemImage: "arrow.down.circle").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }.foregroundStyle(.primary)
    }
}

struct LibraryCollectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = LibraryCollectionsStore.shared
    @State private var value: LibraryCollection
    @State private var smart: Bool
    @State private var rule: LibraryRule
    @State private var from: String
    @State private var to: String
    @State private var search = ""
    let favorites: [Anime]
    let site: LibSite

    init(collection: LibraryCollection, favorites: [Anime], site: LibSite) {
        _value = State(initialValue: collection)
        _smart = State(initialValue: collection.rule != nil)
        _rule = State(initialValue: collection.rule ?? LibraryRule())
        _from = State(initialValue: (collection.rule?.yearFrom).map(String.init) ?? "")
        _to = State(initialValue: (collection.rule?.yearTo).map(String.init) ?? "")
        self.favorites = favorites; self.site = site
    }
    private var valid: Bool {
        !value.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (!smart || CatalogFilterPolicy.validInput(from: from, to: to))
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Название") {
                    TextField("Название коллекции", text: $value.name)
                    Picker("Тип", selection: $smart) {
                        Text("Обычная").tag(false); Text("Умная").tag(true)
                    }.pickerStyle(.segmented)
                    Text(smart ? "Yume сама добавляет подходящие тайтлы при изменении библиотеки." : "Выбирайте произведения вручную. Один тайтл может входить в несколько коллекций.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if smart {
                    Section("Условия · все одновременно") {
                        TextField("Название произведения", text: $rule.query)
                        TextField("Жанр", text: $rule.genre)
                        TextField("Тег каталога", text: $rule.tag)
                        TextField("Личный тег", text: $rule.personalTag)
                        Picker("Статус", selection: $rule.status) {
                            Text("Любой").tag("")
                            ForEach(ListStatus.allCases, id: \.rawValue) { s in Text(s.title(book: site.isBook)).tag(s.rawValue) }
                        }
                        TextField("Год от", text: $from).keyboardType(.numberPad)
                        TextField("Год до", text: $to).keyboardType(.numberPad)
                        Picker("Личная оценка от", selection: $rule.minimumRating) {
                            Text("Любая").tag(0)
                            ForEach(1...10, id: \.self) { Text(String($0)).tag($0) }
                        }
                        if site.isBook { Toggle("Доступно офлайн", isOn: $rule.offlineOnly) }
                        Toggle("Есть обновления", isOn: $rule.newOnly)
                        Toggle("Повторное чтение / просмотр", isOn: $rule.rereadOnly)
                    }
                    if !CatalogFilterPolicy.validInput(from: from, to: to) {
                        Text("Проверьте диапазон годов.").foregroundStyle(.red)
                    }
                } else {
                    Section("Произведения · \(value.members.count)") {
                        TextField("Поиск", text: $search)
                        ForEach(favorites.filter { search.isEmpty || $0.displayTitle.localizedStandardContains(search) }) { a in
                            Button {
                                if !value.members.insert(a.id).inserted { value.members.remove(a.id) }
                            } label: {
                                HStack {
                                    Text(a.displayTitle).foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: value.members.contains(a.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(Theme.accent)
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Коллекция")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        value.name = String(value.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
                        rule.query = rule.query.trimmingCharacters(in: .whitespacesAndNewlines)
                        rule.genre = rule.genre.trimmingCharacters(in: .whitespacesAndNewlines)
                        rule.tag = rule.tag.trimmingCharacters(in: .whitespacesAndNewlines)
                        rule.personalTag = rule.personalTag.trimmingCharacters(in: .whitespacesAndNewlines)
                        rule.yearFrom = CatalogFilterPolicy.parseInput(from)
                        rule.yearTo = CatalogFilterPolicy.parseInput(to)
                        value.rule = smart ? rule : nil
                        store.upsert(value)
                        dismiss()
                    }.disabled(!valid || store.error != nil)
                }
            }
        }.tint(Theme.accent)
    }
}

struct LibraryPersonalEditor: View {
    let anime: Anime
    let site: LibSite
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = LibraryCollectionsStore.shared
    @State private var tags = ""
    @State private var rating = 0
    @State private var repeatReading = false
    @State private var hidden = false
    @State private var membership: Set<UUID> = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Личные данные") {
                    TextField("Теги через запятую", text: $tags)
                    Picker("Моя оценка", selection: $rating) {
                        Text("Без оценки").tag(0)
                        ForEach(1...10, id: \.self) { Text("\($0)/10").tag($0) }
                    }
                    Toggle(site.isBook ? "Перечитываю" : "Пересматриваю", isOn: $repeatReading)
                    Toggle("Не рекомендовать этот тайтл", isOn: $hidden)
                }
                Section("Обычные коллекции") {
                    ForEach(store.collections(site: site).filter { $0.rule == nil }) { c in
                        Button {
                            if !membership.insert(c.id).inserted { membership.remove(c.id) }
                        } label: {
                            HStack {
                                Text(c.name).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: membership.contains(c.id) ? "checkmark.circle.fill" : "circle")
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle(anime.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        store.setPersonal(LibraryPersonal(tags: LibraryCollectionPolicy.normalizedTags(tags), rating: rating == 0 ? nil : rating,
                                                         rereading: repeatReading, hiddenFromRecommendations: hidden), title: anime.id, site: site)
                        for c in store.collections(site: site).filter({ $0.rule == nil }) {
                            store.membership(c.id, titles: [anime.id], add: membership.contains(c.id), site: site)
                        }
                        dismiss()
                    }.disabled(store.error != nil)
                }
            }
            .onAppear {
                guard !loaded else { return }; loaded = true
                let p = store.personal(anime.id, site: site)
                tags = p.tags.joined(separator: ", "); rating = p.rating ?? 0
                repeatReading = p.rereading; hidden = p.hiddenFromRecommendations
                membership = Set(store.collections(site: site).filter { $0.rule == nil && $0.members.contains(anime.id) }.map(\.id))
            }
        }.tint(Theme.accent)
    }
}

struct LibraryBulkView: View {
    let items: [Anime]
    let site: LibSite
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = LibraryCollectionsStore.shared
    @State private var selected: Set<Int> = []
    @State private var query = ""
    @State private var tag = ""
    @State private var showTag = false
    @State private var downloadCount = 0
    @State private var downloading = false
    @State private var report: String?

    private var filtered: [Anime] {
        items.filter { query.isEmpty || $0.displayTitle.localizedStandardContains(query) }
    }
    private var selectedItems: [Anime] { items.filter { selected.contains($0.id) } }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button("Выбрать найденные") { selected.formUnion(filtered.map(\.id)) }
                        Spacer()
                        Button("Снять") { selected.removeAll() }
                    }.buttonStyle(.borderless)
                    Text("Выбрано: \(selected.count)").font(.caption).foregroundStyle(.secondary)
                }
                Section("Действия") {
                    Menu {
                        ForEach(ListStatus.allCases, id: \.self) { s in
                            Button(s.title(book: site.isBook)) {
                                FavMetaStore.shared.setStatuses(selectedItems, s, site: site)
                                report = "Статус изменён для \(selected.count) тайтлов в Yume."
                            }
                        }
                        Button("Без статуса") {
                            FavMetaStore.shared.setStatuses(selectedItems, nil, site: site)
                            report = "Локальный статус сброшен."
                        }
                    } label: { Label("Изменить статус", systemImage: "tag") }
                    Menu {
                        ForEach(store.collections(site: site).filter { $0.rule == nil }) { c in
                            Button(c.name) {
                                store.membership(c.id, titles: selected, add: true, site: site)
                                report = "Добавлено в «\(c.name)»."
                            }
                        }
                        if store.collections(site: site).allSatisfy({ $0.rule != nil }) {
                            Text("Сначала создайте обычную коллекцию.")
                        }
                    } label: { Label("Добавить в коллекцию", systemImage: "folder.badge.plus") }
                    Button { showTag = true } label: { Label("Добавить личный тег", systemImage: "tag.circle") }
                    if site.isBook {
                        Menu {
                            ForEach([5, 10, 25], id: \.self) { n in
                                Button("До \(n) глав на тайтл") { downloadCount = n }
                            }
                        } label: { Label("Скачать непрочитанные", systemImage: "arrow.down.circle") }
                    }
                }.disabled(selected.isEmpty || downloading)
                if downloading { ProgressView("Получаем списки глав…") }
                if let report { Text(report).font(.footnote).foregroundStyle(.secondary) }
                Section("Произведения") {
                    ForEach(filtered) { anime in
                        Button {
                            if !selected.insert(anime.id).inserted { selected.remove(anime.id) }
                        } label: {
                            HStack {
                                Text(anime.displayTitle).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: selected.contains(anime.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Theme.accent)
                            }
                        }.buttonStyle(.plain)
                    }
                }.disabled(downloading)
            }
            .searchable(text: $query, prompt: "Поиск")
            .navigationTitle("Выбор тайтлов")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() }.disabled(downloading) } }
            .interactiveDismissDisabled(downloading)
            .alert("Личный тег", isPresented: $showTag) {
                TextField("Тег", text: $tag)
                Button("Добавить") {
                    store.addTag(tag, titles: selected, site: site); tag = ""
                }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog("Поставить главы в очередь?", isPresented: Binding(get: { downloadCount > 0 }, set: { if !$0 && !downloading { downloadCount = 0 } }),
                                titleVisibility: .visible) {
                let count = downloadCount
                Button("Скачать до \(count) глав на тайтл") {
                    let titles = selectedItems
                    downloading = true
                    downloadCount = 0
                    Task { await enqueue(titles, count: count) }
                }
            } message: { Text("До \(selected.count * downloadCount) глав. Действуют настройки сети и хранилища.") }
        }.tint(Theme.accent)
    }

    @MainActor private func enqueue(_ titles: [Anime], count: Int) async {
        var queued = 0
        var failed = 0
        let offline = site.isManga ? OfflineStore.manga : OfflineStore.shared
        for anime in titles {
            guard let slug = anime.slugUrl else { failed += 1; continue }
            do {
                let chapters = try await NovelService.chapters(slug: slug, site: site, wifiOnly: Settings.bool("off.wifi", false))
                let key = site.isManga ? -anime.id : anime.id
                let targets = Array(chapters.filter {
                    !ReadStore.shared.isRead(key, $0.id) && !offline.isDownloaded(anime.id, $0.id)
                }.prefix(count))
                DownloadManager.shared.enqueue(novel: anime, all: chapters, targets: targets, site: site)
                queued += targets.count
            } catch { failed += 1 }
        }
        downloading = false
        report = "Передано в очередь: \(queued) глав. Не удалось получить список у \(failed) тайтлов."
    }
}
