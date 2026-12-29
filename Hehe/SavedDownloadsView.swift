import SwiftUI

/// The two physical collections are intentionally separate: manga/Hentai use the
/// same legacy manifest and ranobe has a separate manifest. ID collisions between
/// stores must not affect a selection.
struct SavedDownloadsView: View {
    enum Scope: String, CaseIterable { case all = "Все", manga = "Манга", ranobe = "Ранобэ" }
    private enum Sort: String, CaseIterable { case recent = "Недавно скачанные", opened = "Недавно открытые", title = "По названию", size = "По размеру" }
    let scope: Scope
    var showsQueue = true
    @ObservedObject private var manga = OfflineStore.manga
    @ObservedObject private var ranobe = OfflineStore.shared
    @ObservedObject private var manager = DownloadManager.shared
    @ObservedObject private var read = ReadStore.shared
    @ObservedObject private var privacy = PrivacyStore.shared
    @State private var filter: Scope = .all
    @State private var sort: Sort = .recent
    @State private var query = ""
    @State private var editing = false
    @State private var selection: Set<OfflineTitleKey> = []
    @State private var pending: Set<OfflineTitleKey> = []
    @State private var confirm = false
    @State private var errors: [String] = []
    @State private var showError = false

    private struct Row: Identifiable {
        let id: OfflineTitleKey
        let entry: OfflineEntry
        let site: LibSite?
        var bytes: Int { entry.files.values.reduce(0, +) }
    }
    private var activeScope: Scope { scope == .all ? filter : scope }
    private var rows: [Row] {
        let m = activeScope == .ranobe ? [] : manga.allEntries.map {
            Row(id: .init(storage: .manga, title: $0.novel.id), entry: $0, site: manga.source(for: $0.novel.id))
        }
        let r = activeScope == .manga ? [] : ranobe.allEntries.map {
            Row(id: .init(storage: .ranobe, title: $0.novel.id), entry: $0, site: .ranobe)
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return (m + r).filter { row in
            let sites = row.site.map { [$0.key] } ?? row.id.sites
            return !sites.contains { privacy.rules.hidden(row.id.title, site: $0) } &&
                (term.isEmpty || ([row.entry.novel.displayTitle, row.entry.novel.name, row.entry.novel.engName].compactMap { $0 } + (row.entry.novel.otherNames ?? [])).contains { $0.localizedStandardContains(term) })
        }.sorted { lhs, rhs in
            switch sort {
            case .recent: break
            case .opened:
                let a = position(lhs)?.t ?? 0, b = position(rhs)?.t ?? 0
                if a != b { return a > b }
            case .title:
                let order = lhs.entry.novel.displayTitle.localizedStandardCompare(rhs.entry.novel.displayTitle)
                if order != .orderedSame { return order == .orderedAscending }
            case .size:
                if lhs.bytes != rhs.bytes { return lhs.bytes > rhs.bytes }
            }
            if lhs.entry.updated != rhs.entry.updated { return lhs.entry.updated > rhs.entry.updated }
            if lhs.id.storage != rhs.id.storage { return lhs.id.storage.rawValue < rhs.id.storage.rawValue }
            return lhs.id.title < rhs.id.title
        }
    }
    private func position(_ row: Row) -> ReadPos? {
        guard let site = row.site else { return nil }
        return ReadPosStore.shared.get(DownloadQueuePolicy.readKey(title: row.id.title, site: site.key))
    }
    private var all: Set<OfflineTitleKey> { Set(rows.map(\.id)) }
    private var selected: Set<OfflineTitleKey> { OfflineTitleSelection.existing(selection, available: all) }
    private var busy: Bool { !manager.deletingTitles.isEmpty }
    private func bytes(_ keys: Set<OfflineTitleKey>) -> Int {
        rows.filter { keys.contains($0.id) }.reduce(0) { $0 + $1.bytes }
    }
    private func toggle(_ key: OfflineTitleKey) {
        if !selection.insert(key).inserted { selection.remove(key) }
    }
    private func ask(_ keys: Set<OfflineTitleKey>) {
        pending = OfflineTitleSelection.existing(keys, available: all)
        confirm = !pending.isEmpty
    }

    @State private var mine = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Библиотека", selection: $mine) {
                Text("Скачанные").tag(false)
                Text("Мои файлы").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, YumeDesign.gutter).padding(.vertical, 8)
            .onChange(of: mine) { _ in
                Haptics.select()
                editing = false
                selection = []
            }
            if mine { LocalShelf() }
            else { downloads }
        }
        .background(AppBackground())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private var downloads: some View {
        List {
            Section {
                if scope == .all {
                    Picker("Источник", selection: $filter) {
                        ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                }
                HStack {
                    Label("На устройстве", systemImage: "internaldrive.fill")
                    Spacer()
                    Text("\(rows.count) · \(fmtBytes(bytes(all)))").foregroundStyle(.secondary).monospacedDigit()
                }
                Picker("Сортировка", selection: $sort) {
                    ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if editing {
                    Button(selected == all ? "Снять выбор" : "Выбрать всё") { selection = selected == all ? [] : all }
                }
                if showsQueue { NavigationLink { DownloadCenterView() } label: { Label("Очередь загрузок", systemImage: "arrow.down.circle") } }
            }
            if scope != .ranobe, let issue = manga.storageIssue {
                Label(issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if scope != .manga, let issue = ranobe.storageIssue {
                Label(issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if rows.isEmpty {
                Text((scope != .ranobe && manga.writeBlocked) || (scope != .manga && ranobe.writeBlocked)
                     ? "Часть индекса недоступна. Не удаляйте приложение или файлы для исправления."
                     : !query.isEmpty ? "Ничего не найдено."
                     : "Здесь появятся главы, скачанные в Yume. Чтобы добавить свою книгу или архив, открой «Мои файлы».")
                    .foregroundStyle(.secondary)
            } else {
                if activeScope != .ranobe { titleSection("Манга", storage: .manga) }
                if activeScope != .manga { titleSection("Ранобэ", storage: .ranobe) }
                Section {
                    Button("Удалить показанные", role: .destructive) { ask(all) }.disabled(busy)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Офлайн-библиотека")
        .searchable(text: $query, prompt: "Поиск скачанных тайтлов")
        .onChange(of: filter) { _ in selection = [] }
        .onChange(of: query) { _ in selection = [] }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if !rows.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(editing ? "Готово" : "Выбрать") {
                        editing.toggle()
                        selection = []
                    }.disabled(busy)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if editing {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Выбрано: \(selected.count)").font(.headline)
                        Text(fmtBytes(bytes(selected))).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(role: .destructive) { ask(selected) } label: {
                        Label("Удалить", systemImage: "trash")
                    }.buttonStyle(.borderedProminent).tint(.red).disabled(selected.isEmpty || busy)
                }
                .padding().background(.regularMaterial)
            }
        }
        .confirmationDialog("Удалить загрузки?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Удалить (\(pending.count))", role: .destructive) {
                let target = pending
                pending = []
                Task {
                    errors = await manager.deleteSavedTitles(target)
                    selection.formIntersection(all)
                    if selection.isEmpty { editing = false }
                    showError = !errors.isEmpty
                }
            }
            Button("Отмена", role: .cancel) { pending = [] }
        } message: {
            Text("Тайтлов: \(pending.count) · \(fmtBytes(bytes(pending))). Скачанные файлы, задания и автозагрузка этих тайтлов будут удалены. История, избранное и закладки сохранятся.")
        }
        .alert("Не удалось удалить часть загрузок", isPresented: $showError) {
            Button("ОК", role: .cancel) {}
        } message: { Text(errors.joined(separator: "\n")) }
        .overlay {
            if busy { ProgressView("Удаление…").padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)) }
        }
        .disabled(busy)
    }

    @ViewBuilder private func titleSection(_ title: String, storage: OfflineTitleStorage) -> some View {
        let section = rows.filter { $0.id.storage == storage }
        if !section.isEmpty {
            Section(title) {
                ForEach(section) { row in
                    HStack(spacing: 8) {
                        if editing {
                            Button {
                                toggle(row.id)
                            } label: {
                                HStack(spacing: 12) {
                                    if editing {
                                        Image(systemName: selected.contains(row.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(selected.contains(row.id) ? Theme.accent : Color.secondary)
                                    }
                                    rowLabel(row)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            .accessibilityAddTraits(selected.contains(row.id) ? .isSelected : [])
                        } else {
                            NavigationLink { OfflineTitleView(store: storage == .manga ? manga : ranobe, novelID: row.id.title) } label: { rowLabel(row) }
                        }
                        if !editing {
                            Menu {
                                Button(role: .destructive) { ask([row.id]) } label: {
                                    Label("Удалить загрузки тайтла", systemImage: "trash")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                            }.buttonStyle(.borderless)
                            .accessibilityLabel("Действия: " + row.entry.novel.displayTitle)
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        if !editing {
                            Button(role: .destructive) { ask([row.id]) } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
    }

    private func rowLabel(_ row: Row) -> some View {
        let store = row.id.storage == .manga ? manga : ranobe
        return HStack(spacing: 12) {
            RemoteImage(url: store.coverURL(row.id.title), maxPixel: 160)
                .frame(width: 50, height: 74).clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(row.entry.novel.displayTitle).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary).lineLimit(2)
                Text("\(row.site?.title ?? "Источник не указан") · \(row.entry.files.count) гл. · \(fmtBytes(row.bytes))")
                    .font(.caption).foregroundStyle(.secondary)
                if let site = row.site {
                    let key = DownloadQueuePolicy.readKey(title: row.id.title, site: site.key)
                    let opened = row.entry.files.keys.filter { read.isRead(key, $0) }.count
                    if opened > 0 {
                        ProgressView(value: Double(opened), total: Double(max(1, row.entry.files.count)))
                            .tint(Theme.accent)
                        Text("Открыто \(opened) из \(row.entry.files.count)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }.frame(minHeight: 74)
    }
}
