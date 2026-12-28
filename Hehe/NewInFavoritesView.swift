import SwiftUI

struct NewInFavoritesView: View {
    @ObservedObject private var privacy = PrivacyStore.shared
    @ObservedObject private var favorites: FavoritesStore = FavoritesStore.current
    @ObservedObject private var meta = FavMetaStore.shared
    @State private var syncing = false
    @State private var confirmSeen = false
    @ObservedObject private var updater = FavUpdater.shared
    @State private var reader: LibraryChapterStart?
    @ObservedObject private var auth = AuthStore.shared
    private let source = LibSite.current
    private let unit = LibSite.current.isBook ? "гл." : "сер."

    private var libraryItems: [Anime] { privacy.visible(favorites.items, site: source) }

    private var tracked: [Anime] {
        guard !privacy.rules.hides("updates") else { return [] }
        return libraryItems.filter { LibraryUpdatePolicy.follows(status: meta.status($0, site: source)?.rawValue) }
    }
    private var state: FavUpdater.Status { updater.status(source) }
    private var missing: Int { tracked.filter { meta.items[FavMetaStore.key($0, site: source)]?.releases == nil }.count }
    private var lastChecked: Date? {
        tracked.compactMap { a -> Date? in
            let m = meta.items[FavMetaStore.key(a, site: source)]
            return m?.releases == nil ? nil : m?.checked
        }.max()
    }
    private var checking: Bool { syncing || state.running }
    private var uncertain: Bool { state.failed > 0 || state.interrupted || missing > 0 || SiteListSync.lastError[source.key] != nil }
    private var headline: String {
        if !fresh.isEmpty {
            let count = fresh.reduce(0) { $0 + meta.newCount($1, site: source) }
            return "\(count) обновлений · \(fresh.count) тайтлов"
        }
        if checking { return "Проверяем библиотеку…" }
        if tracked.isEmpty { return "Нет отслеживаемых тайтлов" }
        if uncertain { return "Проверены не все тайтлы" }
        return "Новых обновлений нет"
    }

    private func refresh(force: Bool) async {
        syncing = true
        defer { syncing = false }
        let session = auth.sessionStamp
        await SiteListSync.syncIfDue(force: force, site: source)
        guard !Task.isCancelled, auth.matches(session), source == LibSite.current else { return }
        await FavUpdater.refresh(FavoritesStore.store(for: source).items, force: force, site: source, session: session)
    }

    private var fresh: [Anime] {
        tracked.filter { meta.newCount($0, site: source) > 0 }
            .sorted { (meta.updateDate($0) ?? .distantPast) > (meta.updateDate($1) ?? .distantPast) }
    }

    private var recent: [Anime] {
        tracked.filter { a in
            meta.newCount(a, site: source) == 0 && (meta.updateDate(a).map { Date().timeIntervalSince($0) < 14 * 86400 } ?? false)
        }
        .sorted { (meta.updateDate($0) ?? .distantPast) > (meta.updateDate($1) ?? .distantPast) }
    }

    private func row(_ a: Anime) -> some View {
        let n = meta.newCount(a, site: source)
        return TitleLink(anime: a) {
            HStack(spacing: 12) {
                RemoteImage(url: a.imageURL, maxPixel: 200)
                    .frame(width: 56, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Text(a.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let snapshot = meta.items[FavMetaStore.key(a, site: source)]?.releases,
                       !snapshot.pending.isEmpty {
                        Text(snapshot.pending.prefix(2).map(\.label).joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        if n > 0 {
                            Text("+\(n) \(unit)")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.accent, in: Capsule())
                                .foregroundStyle(Theme.onAccent)
                        }
                        if let d = meta.updateDate(a) {
                            Text(ChapterAge.ago(d)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .foregroundStyle(.primary)
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.chip))
        }
        .buttonStyle(.pressable)
    }

    @ViewBuilder private func updateRow(_ anime: Anime) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            row(anime)
            let snapshot = meta.items[FavMetaStore.key(anime, site: source)]?.releases
            if let snapshot, snapshot.legacyCount > snapshot.pending.count {
                Text("Часть старых обновлений ещё без номеров глав или серий.")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 10)
            }
            if source.isBook, meta.newCount(anime, site: source) > 0 {
                LibraryChapters(anime: anime, site: source,
                                pendingIDs: snapshot.map { Set($0.pending.map(\.id)) },
                                total: meta.items[FavMetaStore.key(anime, site: source)]?.count,
                                delta: meta.newCount(anime, site: source), reader: $reader)
                    .id(auth.sessionStamp.generation)
                    .padding(.horizontal, 10)
            }
        }
    }

    private func header(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.caption.weight(.bold)).tracking(1.1)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                let f = fresh
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Image(systemName: checking ? "arrow.triangle.2.circlepath" : uncertain ? "exclamationmark.circle" : f.isEmpty ? "checkmark.seal.fill" : "bell.badge.fill")
                            .font(.title2).foregroundStyle(Theme.accent)
                            .frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(headline).font(.headline)
                            if let date = lastChecked {
                                Text("Последние данные · " + ChapterAge.ago(date)).font(.caption).foregroundStyle(.secondary)
                            }
                            if checking {
                                Text(syncing && !state.running ? "Сверяем списки…" : "Проверено \(state.processed) из \(state.total)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 0)
                        Button { Task { await refresh(force: true) } } label: {
                            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).glassShape(Circle())
                        }.disabled(checking).accessibilityLabel("Обновить библиотеку")
                    }
                    if state.running, state.total > 0 {
                        ProgressView(value: Double(state.processed), total: Double(state.total)).tint(Theme.accent)
                    }
                    if !checking && uncertain {
                        Label("Не проверено: \(missing) · Ошибок последней проверки: \(state.failed). Сохранённые обновления доступны.", systemImage: "exclamationmark.triangle")
                            .font(.caption).foregroundStyle(.secondary)
                        if let error = SiteListSync.lastError[source.key] {
                            Text("Списки сайта: " + error).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("При первой проверке учитываем последнюю известную дату, а без неё — публикации за 14 дней.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(14).yumePanel()

                if !f.isEmpty {
                    Button {
                        confirmSeen = true
                    } label: {
                        Label("Отметить все обновления просмотренными", systemImage: "checkmark.circle")
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.chip, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                    header(source.isBook ? "Новые главы" : "Новые серии")
                    ForEach(f) { updateRow($0) }
                }
                let r = recent
                if !r.isEmpty {
                    header("Недавно обновлялись")
                    ForEach(r) { updateRow($0) }
                }
                if f.isEmpty && r.isEmpty && !checking {
                    Text(uncertain ? "Повтори проверку при наличии сети. Ранее найденные обновления не исчезнут." : "Потяни вниз, чтобы проверить сейчас.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .padding(.top, 30)
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle(source.isBook ? "Новые главы" : "Новые серии")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $reader) { start in
            if source.isManga {
                MangaReaderView(novel: start.anime, chapters: start.chapters, start: start.index)
            } else {
                NovelReaderView(novel: start.anime, chapters: start.chapters, start: start.index)
            }
        }
        .confirmationDialog("Отметить все обновления?", isPresented: $confirmSeen, titleVisibility: .visible) {
            Button("Отметить просмотренными") { meta.markAllSeen(fresh, site: source); Haptics.success() }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Позиция чтения, история и непрочитанные главы останутся без изменений.") }
        .refreshable { await refresh(force: true) }
        .task(id: auth.sessionStamp.generation) { await refresh(force: false) }
    }
}
