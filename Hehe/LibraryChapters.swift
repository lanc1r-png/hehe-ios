import SwiftUI

struct LibraryChapterStart: Identifiable {
    let id = UUID()
    let anime: Anime
    let chapters: [NovelChapter]
    let index: Int
}

/// A deliberate tap loads one index. Keep full ordering for the reader, even when the preview is filtered.
struct LibraryChapters: View {
    let anime: Anime
    let site: LibSite
    let pendingIDs: Set<Int>?
    let total: Int?
    let delta: Int
    @ObservedObject private var read = ReadStore.shared
    @ObservedObject private var auth = AuthStore.shared
    @State private var requested = false
    @State private var loadFailed = false
    @State private var chapters: [NovelChapter]?
    @Binding var reader: LibraryChapterStart?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let chapters {
                let indices: [Int]? = pendingIDs.map { ids in chapters.indices.filter { ids.contains(chapters[$0].id) } }
                    ?? LibraryPosition.unopened(ids: chapters.map(\.id),
                    opened: read.read[String(anime.readKey)] ?? [],
                    previous: read.lastChapter(anime.readKey), total: total, delta: delta)
                if let indices, !indices.isEmpty {
                    Text("Ещё не открывали · \(indices.count)").font(.caption.bold()).foregroundStyle(.secondary)
                    ForEach(indices.prefix(5), id: \.self) { i in
                        Button { reader = LibraryChapterStart(anime: anime, chapters: chapters, index: i) } label: {
                            Label(chapters[i].title, systemImage: "book").lineLimit(2)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }.buttonStyle(.plain)
                    }
                    if indices.count > 5 {
                        TitleLink(anime: anime) { Text("Все главы").frame(minHeight: 44) }
                    }
                } else {
                    Text(indices == nil ? "Недостаточно данных для сверки глав" : "Нет подтверждённых новых глав в полученном списке")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else if requested && !loadFailed {
                ProgressView().frame(minHeight: 44)
            } else {
                Button { loadFailed = false; requested = true } label: {
                    Label(loadFailed ? "Повторить проверку глав" : "Проверить новые главы", systemImage: "book")
                        .font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
            }
        }
        .task(id: requested) {
            guard requested, chapters == nil else { return }
            let session = auth.sessionStamp
            guard let slug = anime.slugUrl, site == LibSite.current else { loadFailed = true; requested = false; return }
            do {
                let list = try await NovelService.chapters(slug: slug, site: site, authSnapshot: .captured(session.token))
                guard !Task.isCancelled, auth.matches(session), site == LibSite.current else { return }
                chapters = list
            } catch {
                guard !Task.isCancelled, auth.matches(session) else { return }
                loadFailed = true
                requested = false
            }
        }
    }
}
