import SwiftUI
import WidgetKit

/// Only a small, opt-in snapshot is shared. No auth, paths, downloaded images or HentaiLib data.
@MainActor
final class WidgetBridge: ObservableObject {
    static let shared = WidgetBridge()
    static let enabledKey = "widgets.enabled"
    static let lockKey = "widgets.showLockTitles"
    @Published private(set) var warning: String?
    @Published private(set) var snapshotReady = false
    private var lastReload = Date.distantPast
    private var pendingReload: Task<Void, Never>?

    func refresh(force: Bool = false) {
        snapshotReady = false
        guard let url = YumeWidgetStorage.fileURL else {
            warning = "Общий контейнер недоступен. Проверьте подпись App Groups приложения и виджетов."
            return
        }
        let enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        do {
            if !enabled {
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url); reload(force: true) }
                else if force { reload(force: true) }
                warning = nil
                return
            }
            let snapshot = makeSnapshot()
            if YumeWidgetStorage.read() != snapshot {
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                reload(force: force)
            } else if force { reload(force: true) }
            guard YumeWidgetStorage.read() == snapshot else {
                warning = "Снимок не удалось прочитать из общего контейнера."
                return
            }
            snapshotReady = true
            warning = nil
        } catch { warning = "Не удалось обновить виджеты: \(error.localizedDescription)" }
    }

    private func reload(force: Bool) {
        pendingReload?.cancel()
        if force || Date().timeIntervalSince(lastReload) >= 30 {
            lastReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        } else {
            pendingReload = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.lastReload = Date()
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    private func makeSnapshot() -> YumeWidgetSnapshot {
        func history(_ store: HistoryStore, site: String) -> [YumeWidgetTitle] {
            store.items.prefix(3).map { item in
                var progress: Int?
                var subtitle = item.episodeTitle
                if site == "anime", let p = ProgressStore.shared.get(item.episodeID), p.duration > 0,
                   p.position.isFinite, p.duration.isFinite {
                    progress = Int(min(1, max(0, p.position / p.duration)) * 100)
                    if p.finished { subtitle += " · Просмотрено" }
                } else if site != "anime", let p = ReadPosStore.shared.get(site == "manga" ? -item.anime.id : item.anime.id),
                          p.c == item.episodeID, (0...100).contains(p.pct) {
                    progress = p.pct
                    if site == "manga", let count = p.n, count > 0, (0..<count).contains(p.p) {
                        subtitle += " · \(p.p + 1)/\(count)"
                    }
                }
                return YumeWidgetTitle(site: site, titleID: item.anime.id, title: item.anime.displayTitle,
                                       subtitle: subtitle, updated: item.updated, percent: progress)
            }
        }
        let now = Date()
        let calendar = ReleaseCalendarStore.shared
        let events = calendar.events.compactMap { event -> YumeWidgetRelease? in
            guard YumeWidgetRoute.sites.contains(event.site),
                  let cached = calendar.snapshots[event.titleKey] else { return nil }
            let row = YumeWidgetRelease(site: event.site, titleID: event.titleID, title: cached.title.anime.displayTitle,
                                       label: event.label, date: event.displayDate(), exactTime: event.exactTime,
                                       chapter: event.kind == .chapter, checked: cached.checked)
            return row.relevant(at: now) ? row : nil
        }
        let upcoming = events.filter { !$0.chapter }.sorted { $0.date < $1.date }.prefix(8)
        let chapters = events.filter(\.chapter).sorted { $0.date > $1.date }.prefix(8)
        return YumeWidgetSnapshot(reading: history(.manga, site: "manga") + history(.novels, site: "ranobe"),
                                  watching: history(.shared, site: "anime"),
                                  releases: Array(upcoming) + Array(chapters),
                                  showLockTitles: UserDefaults.standard.bool(forKey: Self.lockKey))
    }
}

struct WidgetSettingsPanel: View {
    @ObservedObject private var bridge = WidgetBridge.shared
    @AppStorage("widgets.enabled") private var enabled = false
    @AppStorage("widgets.showLockTitles") private var lockTitles = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Виджеты iOS", systemImage: "square.grid.2x2").font(.headline)
            Toggle("Показывать мои тайтлы в виджетах", isOn: $enabled)
                .onChange(of: enabled) { _ in bridge.refresh(force: true) }
            if enabled {
                Toggle("Названия на экране блокировки", isOn: $lockTitles)
                    .onChange(of: lockTitles) { _ in bridge.refresh(force: true) }
                Text("На домашнем экране видны последние тайтлы и известные релизы. На экране блокировки названия по умолчанию скрыты. Расписание обновляется, когда работает Yume.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Обновить виджеты") { bridge.refresh(force: true) }
                    .frame(minHeight: 44)
            }
            if let warning = bridge.warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(YumeWidgetStorage.group).font(.caption.monospaced()).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } else if enabled && bridge.snapshotReady {
                Label("Данные записаны. iOS обновит виджет.", systemImage: "checkmark.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(16).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
        .onAppear { bridge.refresh() }
    }
}

struct WidgetDestination: Identifiable {
    enum Target {
        case downloads
        case offline(UniversalTitle)
        case title(Anime, resume: Bool)
    }
    let id = UUID()
    let target: Target
}

struct WidgetDestinationView: View {
    let destination: WidgetDestination
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch destination.target {
                case .downloads: DownloadCenterView()
                case .offline(let hit):
                    OfflineTitleView(store: hit.site.isManga ? .manga : .shared, novelID: hit.anime.id)
                case .title(let anime, let resume):
                    if LibSite.current.isBook { NovelDetailView(novel: Novel(anime), autoContinue: resume) }
                    else { DetailView(anime: anime, autoContinue: resume) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
    }
}
