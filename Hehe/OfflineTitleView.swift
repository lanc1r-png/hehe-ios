import SwiftUI

private struct OfflineReaderStart: Identifiable {
    let id = UUID()
    let novel: Anime
    let chapters: [NovelChapter]
    let start: Int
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

    private var isManga: Bool { store === OfflineStore.manga }

    var body: some View {
        List {
            if let entry = store.entries[novelID] {
                let chapters = saved.filter { entry.files[$0.id] != nil }
                let resume = OfflineChapterPolicy.resumeIndex(ids: chapters.map(\.id),
                    position: ReadPosStore.shared.get(entry.novel.readKey)?.c,
                    last: read.lastChapter(entry.novel.readKey))
                Section {
                    HStack(spacing: 14) {
                        RemoteImage(url: store.coverURL(novelID), maxPixel: 320)
                            .frame(width: 76, height: 110)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(entry.novel.displayTitle).font(.headline)
                            Label("Сохранено на устройстве", systemImage: "internaldrive.fill")
                                .font(.footnote).foregroundStyle(.secondary)
                            Text("\(chapters.count) гл. · \(fmtBytes(entry.files.values.reduce(0, +)))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let resume {
                        Button {
                            reader = OfflineReaderStart(novel: entry.novel, chapters: chapters, start: resume)
                        } label: {
                            Label(read.lastChapter(entry.novel.readKey) == nil ? "Начать читать" : "Продолжить · \(chapters[resume].title)",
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
                                reader = OfflineReaderStart(novel: entry.novel, chapters: chapters, start: index)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(chapter.title).foregroundStyle(.primary)
                                        Text("Том \(chapter.volume) · \(fmtBytes(entry.files[chapter.id] ?? 0))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: downloads.isProtected(store: store, novel: novelID, chapter: chapter.id) ? "lock.fill" : (read.isRead(entry.novel.readKey, chapter.id) ? "checkmark.circle.fill" : "book"))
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
                                if LibSite.current.isBook, (LibSite.current.isManga == isManga) {
                                    Button {
                                        downloads.enqueue(novel: entry.novel, all: chapters, targets: [chapter], repair: true)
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
        .fullScreenCover(item: $reader) { selection in
            if isManga {
                MangaReaderView(novel: selection.novel, chapters: selection.chapters, start: selection.start, offlineOnly: true)
            } else {
                NovelReaderView(novel: selection.novel, chapters: selection.chapters, start: selection.start, offlineOnly: true)
            }
        }
    }
}
