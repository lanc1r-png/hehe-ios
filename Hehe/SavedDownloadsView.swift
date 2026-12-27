import SwiftUI

/// The two physical collections are intentionally separate: manga/Hentai use the
/// same legacy manifest and ranobe has a separate manifest. ID collisions between
/// stores must not affect a selection.
struct SavedDownloadsView: View {
    enum Scope: Equatable { case all, manga, ranobe }
    let scope: Scope
    @ObservedObject private var manga = OfflineStore.manga
    @ObservedObject private var ranobe = OfflineStore.shared
    @ObservedObject private var manager = DownloadManager.shared
    @State private var editing = false
    @State private var selection: Set<OfflineTitleKey> = []
    @State private var pending: Set<OfflineTitleKey> = []
    @State private var confirm = false
    @State private var errors: [String] = []
    @State private var showError = false

    private struct Row: Identifiable {
        let id: OfflineTitleKey
        let entry: OfflineEntry
        var bytes: Int { entry.files.values.reduce(0, +) }
    }
    private var rows: [Row] {
        let m = scope == .ranobe ? [] : manga.allEntries.map { Row(id: .init(storage: .manga, title: $0.novel.id), entry: $0) }
        let r = scope == .manga ? [] : ranobe.allEntries.map { Row(id: .init(storage: .ranobe, title: $0.novel.id), entry: $0) }
        return m + r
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

    var body: some View {
        List {
            if scope != .ranobe, let issue = manga.storageIssue {
                Label(issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if scope != .manga, let issue = ranobe.storageIssue {
                Label(issue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if rows.isEmpty {
                Text((scope != .ranobe && manga.writeBlocked) || (scope != .manga && ranobe.writeBlocked)
                     ? "Часть индекса недоступна. Не удаляйте приложение или файлы для исправления."
                     : "Пока ничего не скачано. Откройте тайтл и нажмите «Скачать» над списком глав.")
                    .foregroundStyle(.secondary)
            } else {
                Section {
                    HStack {
                        Text("На устройстве: \(rows.count)")
                        Spacer()
                        Text(fmtBytes(bytes(all))).monospacedDigit().foregroundStyle(.secondary)
                    }.font(.subheadline)
                    if editing {
                        Button(selected == all ? "Снять выбор" : "Выбрать всё") {
                            selection = selected == all ? [] : all
                        }
                    }
                }
                if scope != .ranobe { titleSection("Манга", storage: .manga) }
                if scope != .manga { titleSection("Ранобэ", storage: .ranobe) }
                Section {
                    Button("Удалить всё", role: .destructive) { ask(all) }.disabled(busy)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Скачанное")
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
                        if editing || scope == .all {
                            Button {
                                if !editing { editing = true }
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
                            NavigationLink(value: OfflineRoute.title(row.id.title)) { rowLabel(row) }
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
                Text("\(row.entry.files.count) гл. · \(fmtBytes(row.bytes))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }.frame(minHeight: 74)
    }
}
