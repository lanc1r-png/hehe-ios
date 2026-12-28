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
    @State private var chosenSite: LibSite?
    @State private var showSource = false
    @State private var sourceError: String?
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

    var body: some View {
        List {
            if hidden {
                Text("Тайтл скрыт настройками приватности.").foregroundStyle(.secondary)
            } else if let entry = store.entries[novelID] {
                let chapters = saved.filter { entry.files[$0.id] != nil }
                let key = source.map(readKey)
                let position = key.flatMap { ReadPosStore.shared.get($0) }
                let last = key.flatMap { read.lastChapter($0) }
                let resume = OfflineChapterPolicy.continueIndex(ids: chapters.map(\.id), metadata: entry.chapters.map(\.id),
                    position: position?.c, percent: position?.pct, last: last)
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
                                }
                                if let site = source, store.source(for: novelID) != nil {
                                    Button {
                                        downloads.enqueue(novel: entry.novel, all: chapters, targets: [chapter], site: site, repair: true)
                                    } label: { Label("Проверить и восстановить файлы", systemImage: "wrench.and.screwdriver") }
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
        .task(id: store.revision) {
            let revision = store.revision
            let chapters = await store.savedChapters(novelID)
            guard !Task.isCancelled, revision == store.revision else { return }
            saved = chapters
            loadedRevision = revision
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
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
