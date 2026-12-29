import SwiftUI

/// The entry point is independent of the catalog, account and active platform.
/// Prepare the two manifests off the main queue before observing their contents.
struct OfflineLibraryShortcut: View {
    var showWhenEmpty = false
    @State private var ready = false

    var body: some View {
        Group {
            if ready {
                OfflineShortcutContent(manga: .manga, ranobe: .shared, showWhenEmpty: showWhenEmpty)
            } else if showWhenEmpty {
                NavigationLink { SavedDownloadsView(scope: .all) } label: {
                    Label("Офлайн-библиотека", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 12).yumePanel()
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, YumeDesign.gutter)
        .task {
            await LocalBooks.shared.load()
            await OfflineStore.prepare(manga: true)
            await OfflineStore.prepare(manga: false)
            guard !Task.isCancelled else { return }
            ready = true
        }
    }
}

private struct OfflineShortcutContent: View {
    @ObservedObject private var library = LocalBooks.shared
    @ObservedObject var manga: OfflineStore
    @ObservedObject var ranobe: OfflineStore
    @ObservedObject private var privacy = PrivacyStore.shared
    let showWhenEmpty: Bool

    var body: some View {
        let local = manga.entries.values.filter { entry in
            let keys = manga.source(for: entry.novel.id).map { [$0.key] } ?? ["manga", "hentai"]
            return !keys.contains { privacy.rules.hidden(entry.novel.id, site: $0) }
        } + ranobe.entries.values.filter { !privacy.rules.hidden($0.novel.id, site: "ranobe") }
        let chapters = local.reduce(0) { $0 + $1.files.count }
        let imports = privacy.rules.enabled ? 0 : library.volumes.count
        let chapterInfo = local.isEmpty ? "Скачанные" : "\(local.count) тайтлов · \(chapters) глав"
        let fileInfo = imports == 0 ? "Мои файлы" : "Мои файлы (\(imports))"
        if showWhenEmpty || imports > 0 || !local.isEmpty || manga.writeBlocked || ranobe.writeBlocked {
            NavigationLink {
                SavedDownloadsView(scope: .all)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "books.vertical.fill")
                        .font(.title2).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Офлайн-библиотека").font(.headline).foregroundStyle(.primary)
                        Text(chapterInfo + " · " + fileInfo)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12).frame(minHeight: 56).yumePanel()
            }.buttonStyle(.plain)
        }
    }
}
