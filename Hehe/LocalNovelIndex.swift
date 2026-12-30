import Foundation
import SwiftUI

struct LocalNovelStart {
    let section: Int
    let anchor: NovelReadingAnchor
}

struct LocalBookHit: Identifiable {
    var id: String { "\(section):\(offset)" }
    let section: Int
    let offset: Int
    let label: String
    let sourcePage: Int
    let snippet: String
}

/// UTF-16 offsets match NovelPaginator's text stream, including its line breaks.
enum LocalNovelIndex {
    static func text(_ block: ReaderBlock) -> String? {
        switch block {
        case .paragraph(_, let value), .heading(_, let value), .quote(_, let value): return value + "\n"
        case .rich(_, let value): return String(value.characters) + "\n"
        case .rule: return "* * *\n"
        case .image: return nil
        }
    }

    static func spans(_ blocks: [ReaderBlock], title: String = "") -> [NovelSourceSpan] {
        var offset = title.isEmpty ? 0 : (title + "\n").utf16.count
        return blocks.map { block in
            let value = text(block)
            let length = value?.utf16.count ?? 0
            defer { offset += length }
            return NovelSourceSpan(blockID: block.id, start: offset, length: length, illustration: value == nil)
        }
    }

    static func blocks(book: LocalVolume, section: LocalNovelSection) async throws -> [ReaderBlock] {
        if book.kind == .pdf { return try await LocalPDFReflow.blocks(book: book, section: section) }
        return try await StorageIO.perform(on: LocalDecoder.renderQueue) {
            try LocalNovelContent.blocks(book: book, section: section)
        }
    }

    static func hits(blocks: [ReaderBlock], section: LocalNovelSection, query: String,
                     pdf: Bool, limit: Int) -> [LocalBookHit] {
        let spans = spans(blocks)
        let stream = blocks.compactMap(text).joined() as NSString
        let matches = LocalSearchRanges.find(query: query, in: stream as String, limit: limit)
        return matches.map { range in
            let ordinal = spans.last(where: { !$0.illustration && $0.start <= range.location })?.blockID ?? section.start
            let around = LocalSearchRanges.context(range, in: stream as String)
            return LocalBookHit(section: section.start, offset: range.location, label: section.label,
                                sourcePage: pdf ? LocalPDFBlockID.page(ordinal) : ordinal, snippet: around)
        }
    }
}

struct LocalBookSearchSheet: View {
    let book: LocalVolume
    let onPick: (LocalBookHit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var hits = [LocalBookHit]()
    @State private var done = 0
    @State private var total = 0
    @State private var failures = 0
    @State private var running = false
    @State private var truncated = false
    var body: some View {
        NavigationStack {
            List {
                if running {
                    Section {
                        ProgressView(value: Double(done), total: Double(max(1, total)))
                        Text(book.kind == .pdf ? "Поиск · обработано \(done) из \(total) разделов (при необходимости OCR)" : "Поиск · \(done) из \(total) разделов")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                    Text("Введи слово или фразу (от двух символов).").foregroundStyle(.secondary)
                } else if !running && hits.isEmpty {
                    Text("Совпадений нет.").foregroundStyle(.secondary)
                }
                ForEach(hits) { hit in
                    Button { onPick(hit); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(book.kind == .pdf ? "Страница PDF \(hit.sourcePage + 1)" : hit.label)
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                            Text(hit.snippet).lineLimit(4)
                        }
                    }
                }
                if truncated { Text("Показаны первые 250 совпадений. Уточни запрос.").foregroundStyle(.secondary) }
                if failures > 0 { Text("Не удалось обработать разделов: \(failures). Результаты неполные.").foregroundStyle(.orange) }
            }
            .searchable(text: $query, prompt: "По всей книге")
            .navigationTitle("Поиск по книге")
            .toolbar { Button("Закрыть") { dismiss() } }
            .task(id: query) { await search(query) }
        }
    }
    private func search(_ input: String) async {
        hits = []; done = 0; failures = 0; truncated = false
        let needle = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.count >= 2 else { running = false; return }
        let sections = LocalNovelSection.sections(for: book)
        total = sections.count; running = true
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        for section in sections {
            guard !Task.isCancelled else { return }
            if hits.count >= 250 { truncated = true; break }
            do {
                let blocks = try await LocalNovelIndex.blocks(book: book, section: section)
                guard !Task.isCancelled else { return }
                let found = LocalNovelIndex.hits(blocks: blocks, section: section, query: needle, pdf: book.kind == .pdf,
                                                 limit: 250 - hits.count)
                hits.append(contentsOf: found)
            } catch {
                guard !Task.isCancelled else { return }
                failures += 1
            }
            done += 1
        }
        running = false
    }
}
