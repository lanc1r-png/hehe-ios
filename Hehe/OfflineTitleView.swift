import SwiftUI

private struct OfflineReaderStart: Identifiable {
    let id = UUID()
    let novel: Anime
    let chapters: [NovelChapter]
    let start: Int
    let site: LibSite
}

/// Only the local manifest and local cover are used here. The catalog detail
/// and its network tasks/download menus are deliberately not part of this flow.
struct OfflineTitleView: View {
    @ObservedObject var store: OfflineStore
    let novelID: Int
    @ObservedObject private var read = ReadStore.shared
    @ObservedObject private var downloads = DownloadManager.shared
    @State private var reader: OfflineReaderStart?
    @State private var query = ""
    @State private var saved: [NovelChapter] = []
    @State private var loadedRevision: UInt64?
    @State private var chapterToRemove: NovelChapter?
    @State private var cleanup: Set<Int> = []
    @State private var confirmCleanup = false
    @State private var cleanupMessage: String?
    @State private var cleaning = false
    @State private var chosenSite: LibSite?
    @State private var showSource = false
    @State private var sourceError: String?
    @State private var verification: [Int: OfflineChapterPolicy.Integrity] = [:]
    @State private var verificationTask: Task<Void, Never>?
    @State private var verificationID = UUID()
    @State private var verifying = false
    @State private var checkedCount = 0
    @State private var checkTotal = 0
    @State private var verificationMessage: String?
    @ObservedObject private var privacy = PrivacyStore.shared

    private var isManga: Bool { store === OfflineStore.manga }
    private var source: LibSite? { store.source(for: novelID) ?? chosenSite }
    private var hidden: Bool {
        let keys = source.map { [$0.key] } ?? (isManga ? ["manga", "hentai"] : ["ranobe"])
        return keys.contains { privacy.rules.hidden(novelID, site: $0) }
    }
    private func readKey(_ site: LibSite) -> Int { DownloadQueuePolicy.readKey(title: novelID, site: site.key) }
    private func choose(_ site: LibSite) {
        chosenSite = site
        // Do not change the manifest during a conflicting queued transfer.
        if downloads.jobs.contains(where: { $0.novel.id == novelID && $0.site.isManga == isManga && $0.site != site }) {
            sourceError = "Источник выбран для этого сеанса. Есть загрузки другого источника."
            return
        }
        Task {
            if !(await store.assignSource(novelID, site: site)) {
                sourceError = "Источник выбран для этого сеанса, но индекс записать не удалось."
            }
        }
    }

    private var transferActive: Bool {
        guard let current = downloads.current else { return false }
        return current.title == novelID && OfflineTitleStorage.forSite(current.site) == (isManga ? .manga : .ranobe)
    }

    private func cancelVerification(clear: Bool = false) {
        verificationID = UUID()
        verificationTask?.cancel()
        verificationTask = nil
        verifying = false
        if clear { verification = [:]; verificationMessage = nil }
    }

    private func verify(_ chapters: [NovelChapter]) {
        guard !chapters.isEmpty, !transferActive else {
            verificationMessage = "Дождитесь завершения активной загрузки этого тайтла."
            return
        }
        cancelVerification()
        let token = verificationID
        let revision = store.revision
        checkTotal = chapters.count
        checkedCount = 0
        verifying = true
        verificationMessage = nil
        verificationTask = Task {
            for chapter in chapters {
                guard !Task.isCancelled, verificationID == token, store.revision == revision,
                      !transferActive else { break }
                let result = await store.verifyChapter(novel: novelID, chapter: chapter.id)
                guard !Task.isCancelled, verificationID == token, store.revision == revision,
                      !transferActive else { break }
                verification[chapter.id] = result
                checkedCount += 1
            }
            guard verificationID == token else { return }
            verifying = false
            verificationTask = nil
            let issues = chapters.filter { verification[$0.id]?.needsRepair == true }.count
            verificationMessage = checkedCount == checkTotal
                ? "Проверено: \(checkedCount). Требуют внимания: \(issues)."
                : "Проверка прервана. Файлы не изменены."
        }
    }

    private func fullIndex(_ entry: OfflineEntry, saved: [NovelChapter]) -> [NovelChapter] {
        let known = entry.chapters.map { NovelChapter(id: $0.id, volume: $0.volume, number: $0.number, name: $0.name, date: $0.date) }
        return OfflineChapterPolicy.mergeRepair(incoming: saved, previous: known, id: { $0.id })
    }

    private func repair(_ chapters: [NovelChapter], entry: OfflineEntry, all: [NovelChapter], site: LibSite) {
        guard !chapters.isEmpty, !store.writeBlocked else { return }
        cancelVerification()
        for chapter in chapters { verification[chapter.id] = nil }
        verificationMessage = "Запрос восстановления отправлен в очередь загрузок."
        downloads.enqueue(novel: entry.novel, all: fullIndex(entry, saved: all), targets: chapters, site: site, repair: true)
    }

    @ViewBuilder private func integrityLabel(_ integrity: OfflineChapterPolicy.Integrity) -> some View {
        switch integrity {
        case .ready(let total):
            Label(total == 0 ? "Текст доступен" : "Файлы проверены", systemImage: "checkmark.shield")
                .foregroundStyle(.green).font(.caption)
        case .incomplete(_, let missing, let damaged):
            Label("Нет: \(missing) · Повреждено: \(damaged)", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange).font(.caption)
        case .unreadable:
            Label("Не читается индекс или содержимое главы", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange).font(.caption)
        }
    }

    @ViewBuilder private func integritySection(entry: OfflineEntry, chapters: [NovelChapter]) -> some View {
    Section("Целостность файлов") {
        if verifying {
            ProgressView(value: Double(checkedCount), total: Double(max(1, checkTotal)))
            HStack {
                Text("Проверено \(checkedCount) из \(checkTotal)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Остановить") { cancelVerification() }
            }
        } else {
            Button { verify(chapters) } label: { Label("Проверить скачанные главы", systemImage: "checkmark.shield") }
                .disabled(chapters.isEmpty || transferActive)
        }
        if let verificationMessage {
            Text(verificationMessage).font(.caption).foregroundStyle(.secondary)
        }
        let issues = chapters.filter { verification[$0.id]?.needsRepair == true }
        if let site = source, store.source(for: novelID) != nil, !issues.isEmpty, !verifying {
            Button { repair(issues, entry: entry, all: chapters, site: site) } label: {
                Label("Восстановить проблемные главы (\(issues.count))", systemImage: "wrench.and.screwdriver")
            }.disabled(store.writeBlocked)
            Text("Восстановление требует интернет. Исправные страницы повторно не скачиваются, если список страниц не изменился.").font(.caption).foregroundStyle(.secondary)
        }
        if transferActive || downloads.jobs.contains(where: { $0.novel.id == novelID && $0.site.isManga == isManga }) {
            NavigationLink { DownloadCenterView() } label: { Label("Открыть очередь загрузок", systemImage: "arrow.down.circle") }
        }
    }
    }

    var body: some View {
        List {
            if hidden {
                Text("Тайтл скрыт настройками приватности.").foregroundStyle(.secondary)
            } else if let entry = store.entries[novelID] {
                let chapters = saved.filter { entry.files[$0.id] != nil }
                let key = source.map(readKey)
                let position = key.flatMap { ReadPosStore.shared.get($0) }
                let last = key.flatMap { read.lastChapter($0) }
                let completed: Bool = source.flatMap { site in
                    position.map { OfflineReadCompletion.contains(title: novelID, chapter: $0.c, site: site) }
                } ?? false
                let resume = OfflineChapterPolicy.continueIndex(ids: chapters.map(\.id), metadata: entry.chapters.map(\.id),
                    position: position?.c, percent: completed ? position?.pct : nil, last: last)
                Section {
                    if let issue = store.storageIssue { Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange) }
                    HStack(spacing: 14) {
                        RemoteImage(url: store.coverURL(novelID), maxPixel: 320)
                            .frame(width: 76, height: 110)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.novel.displayTitle).font(.headline)
                            Label(source.map { $0.title + " · На устройстве" } ?? "На устройстве", systemImage: "internaldrive.fill")
                                .font(.footnote).foregroundStyle(.secondary)
                            Text("\(chapters.count) гл. · \(fmtBytes(entry.files.values.reduce(0, +)))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if source == nil {
                        Button { showSource = true } label: { Label("Указать источник скачанных глав", systemImage: "book.closed") }
                        Text("В старом индексе не записан источник. Выберите его, чтобы история и закладки не смешивались.").font(.caption).foregroundStyle(.secondary)
                    }
                    if let sourceError { Text(sourceError).font(.caption).foregroundStyle(.orange) }
                    if let resume, let site = source {
                        Button {
                            reader = OfflineReaderStart(novel: entry.novel, chapters: chapters, start: resume, site: site)
                        } label: {
                            Label(last == nil && position == nil ? "Начать читать" : "Продолжить · \(chapters[resume].title)",
                                  systemImage: "book.fill")
                                .frame(minHeight: 44)
                        }
                    }
                }
                if let site = store.source(for: novelID) {
                    Section("Хранение") {
                        Toggle(isOn: Binding(get: { downloads.keepsTitle(novel: novelID, site: site) },
                                             set: { value in
                            if downloads.keepsTitle(novel: novelID, site: site) != value {
                                downloads.toggleKeepTitle(novel: novelID, site: site)
                            }
                        })) {
                            Label("Всегда хранить на устройстве", systemImage: "lock")
                        }
                        Text("Защита от автоматической и выборочной очистки. Удаление вручную остаётся доступным.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button(role: .destructive) {
                            cleanup = Set(downloads.completedCandidates(store: store, novel: novelID))
                            if cleanup.isEmpty { cleanupMessage = "Нет подтверждённо прочитанных глав, доступных для очистки." }
                            else { confirmCleanup = true }
                        } label: { Label("Освободить место: прочитанные главы", systemImage: "trash") }
                        .disabled(cleaning || transferActive)
                        if let cleanupMessage { Text(cleanupMessage).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                integritySection(entry: entry, chapters: chapters)
                Section("Скачанные главы") {
                    ForEach(chapters) { chapter in
                        if query.isEmpty || chapter.number.localizedStandardContains(query) ||
                            chapter.name.localizedStandardContains(query) {
                            Button {
                                guard let index = chapters.firstIndex(where: { $0.id == chapter.id }) else { return }
                                guard let site = source else { showSource = true; return }
                                reader = OfflineReaderStart(novel: entry.novel, chapters: chapters, start: index, site: site)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(chapter.title).foregroundStyle(.primary)
                                        Text("Том \(chapter.volume) · \(fmtBytes(entry.files[chapter.id] ?? 0))")
                                            .font(.caption).foregroundStyle(.secondary)
                                        if let result = verification[chapter.id] { integrityLabel(result) }
                                    }
                                    Spacer()
                                    Image(systemName: downloads.isProtected(store: store, novel: novelID, chapter: chapter.id) ? "lock.fill" : ((key.map { read.isRead($0, chapter.id) } ?? false) ? "checkmark.circle.fill" : "book"))
                                        .foregroundStyle(Theme.accent)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    downloads.toggleProtection(store: store, novel: novelID, chapter: chapter.id)
                                } label: {
                                    Label(downloads.isProtected(store: store, novel: novelID, chapter: chapter.id) ? "Снять защиту от автоочистки" : "Защитить от автоочистки", systemImage: "lock")
                                }.disabled(source.map { downloads.keepsTitle(novel: novelID, site: $0) } ?? false)
                                Button { verify([chapter]) } label: { Label("Проверить файлы", systemImage: "checkmark.shield") }
                                    .disabled(verifying || transferActive)
                                if let site = source, store.source(for: novelID) != nil {
                                    Button {
                                        repair([chapter], entry: entry, all: chapters, site: site)
                                    } label: { Label("Восстановить файлы", systemImage: "wrench.and.screwdriver") }
                                    .disabled(store.writeBlocked)
                                }
                            }
                            .swipeActions(allowsFullSwipe: false) {
                                Button(role: .destructive) { chapterToRemove = chapter } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                    }
                    if loadedRevision != store.revision && chapters.isEmpty { ProgressView() }
                    else if chapters.isEmpty {
                        Text("Скачанных глав нет.").foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Этот тайтл больше не хранится на устройстве.").foregroundStyle(.secondary)
            }
        }
        .disabled(cleaning)
        .onChange(of: store.revision) { _ in cancelVerification(clear: true) }
        .onDisappear { cancelVerification() }
        .task(id: store.revision) {
            let revision = store.revision
            let chapters = await store.savedChapters(novelID)
            guard !Task.isCancelled, revision == store.revision else { return }
            saved = chapters
            loadedRevision = revision
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .confirmationDialog("Удалить полностью прочитанные главы?", isPresented: $confirmCleanup, titleVisibility: .visible) {
            Button("Удалить \(cleanup.count) гл.", role: .destructive) {
                let requested = cleanup
                cleaning = true
                Task {
                    let removed = await downloads.deleteCompleted(store: store, novel: novelID, requested: requested)
                    cleanupMessage = "Удалено \(removed) из \(requested.count) выбранных глав."
                    cleaning = false
                    cleanup = []
                }
            }
            Button("Отмена", role: .cancel) { cleanup = [] }
        } message: {
            let bytes = cleanup.reduce(0) { $0 + (store.entries[novelID]?.files[$1] ?? 0) }
            Text("Освободится до \(fmtBytes(bytes)). Текущая глава, защищённые главы, история и закладки сохранятся.")
        }
        .navigationTitle("Офлайн-чтение")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .searchable(text: $query, prompt: "Поиск скачанных глав")
        .confirmationDialog("Удалить скачанную главу?", isPresented: Binding(
            get: { chapterToRemove != nil }, set: { if !$0 { chapterToRemove = nil } }),
            titleVisibility: .visible, presenting: chapterToRemove) { chapter in
            Button("Удалить", role: .destructive) { Task { await store.remove(novel: novelID, chapter: chapter.id) } }
            Button("Отмена", role: .cancel) {}
        }
        .confirmationDialog("Источник старых загрузок", isPresented: $showSource, titleVisibility: .visible) {
            Button("MangaLib") { choose(.manga) }
            Button("HentaiLib") { choose(.hentai) }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Выберите сайт, с которого скачивали этот тайтл. Файлы не изменятся.") }
        .fullScreenCover(item: $reader) { selection in
            if isManga {
                MangaReaderView(novel: selection.novel, chapters: selection.chapters, start: selection.start, offlineOnly: true, sourceSite: selection.site)
            } else {
                NovelReaderView(novel: selection.novel, chapters: selection.chapters, start: selection.start, offlineOnly: true)
            }
        }
    }
}
