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
    @Published private(set) var hasWidgetContent = false
    private var lastReload = Date.distantPast
    private var pendingReload: Task<Void, Never>?

    func refresh(force: Bool = false) {
        snapshotReady = false
        hasWidgetContent = false
        let enabled = UserDefaults.standard.bool(forKey: Self.enabledKey) && !PrivacyStore.shared.rules.enabled
        let showLockTitles = UserDefaults.standard.bool(forKey: Self.lockKey)
        guard let url = YumeWidgetStorage.fileURL else {
            warning = enabled
                ? "Общий контейнер недоступен. Проверьте настройку и подпись App Groups приложения и виджетов."
                : "Общий контейнер недоступен; нельзя подтвердить очистку прежних данных. При необходимости уберите старые виджеты."
            return
        }
        let prior = YumeWidgetStorage.readState()
        do {
            if !enabled {
                if prior != .missing {
                    do { try FileManager.default.removeItem(at: url) }
                    catch {
                        // If removal fails but authorized write remains possible,
                        // replace the snapshot with a verified empty payload.
                        if YumeWidgetStorage.readState() != .missing {
                            let empty = YumeWidgetSnapshot()
                            if YumeWidgetStorage.readState() != .ready(empty) { try write(empty, to: url) }
                            guard YumeWidgetStorage.readState() == .ready(empty) else { throw error }
                        }
                    }
                    let cleaned = YumeWidgetStorage.readState()
                    guard cleaned == .missing || cleaned == .ready(YumeWidgetSnapshot()) else {
                        throw NSError(domain: "YumeWidgets", code: 2, userInfo: [NSLocalizedDescriptionKey: "Очистка снимка не подтверждена"])
                    }
                    reload(force: true)
                } else if force { reload(force: true) }
                warning = nil
                return
            }
            let snapshot = makeSnapshot()
            if prior != .ready(snapshot) {
                try write(snapshot, to: url)
                guard YumeWidgetStorage.readState() == .ready(snapshot) else {
                    throw NSError(domain: "YumeWidgets", code: 3, userInfo: [NSLocalizedDescriptionKey: "Снимок не удалось прочитать"])
                }
                // Privacy withdrawals must not wait behind ordinary debounce.
                let hidingTitles = prior.snapshot?.showLockTitles == true && !snapshot.showLockTitles
                reload(force: force || hidingTitles)
            } else if force { reload(force: true) }
            guard YumeWidgetStorage.readState() == .ready(snapshot) else {
                warning = "Снимок не удалось прочитать из общего контейнера."
                return
            }
            snapshotReady = true
            let now = Date()
            hasWidgetContent = !snapshot.titles(.reading).isEmpty || !snapshot.titles(.watching).isEmpty ||
                !snapshot.upcoming(at: now).isEmpty || !snapshot.recentChapters(at: now).isEmpty
            warning = nil
        } catch {
            if !enabled || (!showLockTitles && prior.snapshot?.showLockTitles == true) {
                warning = "Не удалось подтвердить очистку или скрытие данных виджета. Уберите старые виджеты до исправления подписи/хранилища."
            } else {
                warning = "Не удалось обновить виджеты: \(error.localizedDescription)"
            }
        }
    }

    private func write(_ snapshot: YumeWidgetSnapshot, to url: URL) throws {
        let data = try JSONEncoder().encode(snapshot)
        guard data.count <= YumeWidgetStorage.maxSnapshotBytes else {
            throw NSError(domain: "YumeWidgets", code: 1, userInfo: [NSLocalizedDescriptionKey: "Снимок виджетов слишком большой"])
        }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func reload(force: Bool) {
        pendingReload?.cancel()
        let delay = max(0, min(30, 30 - Date().timeIntervalSince(lastReload)))
        if force || delay == 0 {
            pendingReload = nil
            lastReload = Date()
            WidgetCenter.shared.reloadAllTimelines()
        } else {
            pendingReload = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                self.pendingReload = nil
                self.lastReload = Date()
                WidgetCenter.shared.reloadAllTimelines()
            }
        }
    }

    private func makeSnapshot() -> YumeWidgetSnapshot {
        func clipped(_ value: String) -> String { String(value.prefix(200)) }
        func history(_ store: HistoryStore, site: String) -> [YumeWidgetTitle] {
            store.items.filter { $0.anime.id > 0 }.prefix(3).map { item in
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
                return YumeWidgetTitle(site: site, titleID: item.anime.id, title: clipped(item.anime.displayTitle),
                                       subtitle: clipped(subtitle), updated: item.updated, percent: progress)
            }
        }
        let now = Date()
        let calendar = ReleaseCalendarStore.shared
        let events = calendar.events.compactMap { event -> YumeWidgetRelease? in
            guard YumeWidgetRoute.sites.contains(event.site), event.titleID > 0,
                  let cached = calendar.snapshots[event.titleKey] else { return nil }
            let row = YumeWidgetRelease(site: event.site, titleID: event.titleID, title: clipped(cached.title.anime.displayTitle),
                                       label: clipped(event.label), date: event.displayDate(), exactTime: event.exactTime,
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
    @ObservedObject private var privacy = PrivacyStore.shared
    @AppStorage("widgets.enabled") private var enabled = false
    @AppStorage("widgets.showLockTitles") private var lockTitles = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Виджеты iOS", systemImage: "square.grid.2x2").font(.headline)
            if privacy.rules.enabled { Text("Виджеты приостановлены в режиме приватности.").font(.footnote) }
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
                Text("App Group должен совпадать у приложения и расширения и быть разрешён их профилями подписи.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if enabled && bridge.snapshotReady {
                Label(bridge.hasWidgetContent
                      ? "Данные записаны. iOS обновит виджет."
                      : "Контейнер доступен. Пока нет истории или актуальных релизов.",
                      systemImage: "checkmark.circle")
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
