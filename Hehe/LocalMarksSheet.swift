import SwiftUI

/// The native PDF's physical-page notes are intentionally kept distinct from
/// text-offset annotations, but both are visible in the same list.
struct LocalMarksSheet: View {
    let book: LocalVolume
    @ObservedObject var bms: BookmarkStore
    @ObservedObject var hls: HighlightStore
    let onBookmark: (Bookmark) -> Void
    let onHighlight: (Highlight) -> Void
    let onSourcePage: (Int) -> Void
    @ObservedObject private var library = LocalBooks.shared
    @Environment(\.dismiss) private var dismiss
    @State private var noteFor: NoteRequest?
    @State private var migrating = false
    @State private var migrationError = false

    private var legacy: [Int] {
        let saved = library.state(book)
        let all = saved.bookmarks.union(saved.notes.keys)
        return (book.kind == .pdf ? all : all.subtracting(saved.migratedLegacyMarks ?? [])).sorted()
    }

    var body: some View {
        NavigationStack {
            List {
                if migrating {
                    HStack { ProgressView(); Text("Перенос прежних отметок…").font(.caption) }
                }
                if migrationError {
                    Text("Часть старых отметок не перенесена. Они по-прежнему доступны ниже.")
                        .font(.caption).foregroundStyle(.orange)
                }
                Section("Закладки") {
                    let marks = bms.forTitle(0)
                    if marks.isEmpty { Text("Нет текстовых закладок").foregroundStyle(.secondary) }
                    ForEach(marks) { mark in
                        Button { onBookmark(mark); dismiss() } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(mark.chapterLabel).font(.caption).foregroundStyle(.secondary)
                                Text(mark.snippet.isEmpty ? "Иллюстрация" : mark.snippet).lineLimit(3)
                                if !mark.note.isEmpty { Text(mark.note).foregroundStyle(Theme.accent).font(.caption) }
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) { bms.remove(mark.id) } label: { Label("Удалить", systemImage: "trash") }
                            Button {
                                noteFor = NoteRequest(title: mark.snippet, initial: mark.note) { bms.setNote(mark.id, $0) }
                            } label: { Label("Заметка", systemImage: "note.text") }.tint(.orange)
                        }
                    }
                }
                Section("Выделения и заметки") {
                    let lights = hls.forTitle(0)
                    if lights.isEmpty { Text("Удерживай палец на тексте, чтобы выделить фрагмент.").foregroundStyle(.secondary) }
                    ForEach(lights) { mark in
                        Button { onHighlight(mark); dismiss() } label: {
                            HStack(alignment: .top) {
                                RoundedRectangle(cornerRadius: 2).fill(mark.swiftUIColor).frame(width: 4)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(mark.chapterLabel).font(.caption).foregroundStyle(.secondary)
                                    Text(mark.snippet).lineLimit(3)
                                    if !mark.note.isEmpty { Text(mark.note).foregroundStyle(Theme.accent).font(.caption) }
                                }
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) { hls.remove(mark.id) } label: { Label("Удалить", systemImage: "trash") }
                            Button {
                                noteFor = NoteRequest(title: mark.snippet, initial: mark.note) { hls.setNote(mark.id, $0) }
                            } label: { Label("Заметка", systemImage: "note.text") }.tint(.orange)
                        }
                    }
                }
                if !legacy.isEmpty {
                    Section(book.kind == .pdf ? "Отметки исходных страниц PDF" : "Прежние отметки") {
                        ForEach(legacy, id: \.self) { p in
                            Button { onSourcePage(p); dismiss() } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Страница \(p + 1)")
                                    if let note = library.state(book).notes[p] { Text(note).font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) {
                                    library.edit(book) { $0.bookmarks.remove(p); $0.notes[p] = nil }
                                } label: { Label("Удалить", systemImage: "trash") }
                                Button {
                                    noteFor = NoteRequest(title: "Страница \(p + 1)", initial: library.state(book).notes[p] ?? "") { text in
                                        library.edit(book) { $0.notes[p] = text.isEmpty ? nil : text }
                                    }
                                } label: { Label("Заметка", systemImage: "note.text") }.tint(.orange)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Закладки и заметки").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Готово") { dismiss() } }
            .sheet(item: $noteFor) { req in NoteSheet(title: req.title, initial: req.initial, onSave: req.save) }
            .task { await migrate() }
        }
    }

    private func migrate() async {
        guard book.kind == .text, !legacy.isEmpty else { return }
        migrating = true
        defer { migrating = false }
        let sections = LocalNovelSection.sections(for: book)
        for section in sections {
            guard !Task.isCancelled else { return }
            let candidates = legacy.filter { (section.start..<section.end).contains($0) }
            guard !candidates.isEmpty else { continue }
            do {
                let blocks = try await LocalNovelIndex.blocks(book: book, section: section)
                guard !Task.isCancelled else { return }
                let spans = LocalNovelIndex.spans(blocks)
                var migrated = [Bookmark]()
                var done = Set<Int>()
                let saved = library.state(book)
                for page in candidates {
                    guard saved.bookmarks.contains(page) || saved.notes[page] != nil else { continue }
                    guard let block = blocks.first(where: { $0.id == page }),
                          let span = spans.first(where: { $0.blockID == page }) else { continue }
                    let anchor: NovelReadingAnchor = span.illustration ? .illustration(page) : .block(page)
                    let snippet = LocalNovelIndex.text(block).map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) } ?? "Иллюстрация"
                    var mark = Bookmark(titleKey: 0, chapterID: section.start, chapterLabel: section.label,
                                        position: span.start, isText: !span.illustration,
                                        snippet: snippet, note: saved.notes[page] ?? "", created: saved.opened ?? Date())
                    mark.novelSourceAnchor = anchor
                    mark.legacySourcePage = page
                    migrated.append(mark); done.insert(page)
                }
                if !migrated.isEmpty, bms.importLegacy(migrated) {
                    library.edit(book) { $0.migratedLegacyMarks = ($0.migratedLegacyMarks ?? []).union(done) }
                } else if !candidates.isEmpty { migrationError = true }
            } catch {
                if !Task.isCancelled { migrationError = true }
            }
        }
    }
}
