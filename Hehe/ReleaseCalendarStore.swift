import Foundation
import SwiftUI
import UserNotifications

struct ReleaseTitle: Codable, Hashable, Identifiable {
    let site: String
    let anime: Anime
    var id: String { "\(site):\(anime.id)" }
    var libSite: LibSite {
        switch site {
        case "manga": return .manga
        case "ranobe": return .ranobe
        case "hentai": return .hentai
        default: return .anime
        }
    }
}

struct ReleaseSnapshot: Codable {
    let title: ReleaseTitle
    let events: [ReleaseEvent]
    let checked: Date
}

@MainActor
final class ReleaseCalendarStore: ObservableObject {
    static let shared = ReleaseCalendarStore()
    @Published private(set) var snapshots: [String: ReleaseSnapshot] = [:]
    @Published private(set) var tracked: Set<String> = []
    @Published private(set) var loading = false
    @Published private(set) var failed = 0
    @Published private(set) var remaining = 0
    @Published private(set) var processed = 0
    @Published private(set) var total = 0
    @Published private(set) var notificationError: String?
    private var followTitles: [String: ReleaseTitle] = [:]
    private var lastAttempt: [String: Date] = [:]
    private var worker: Task<Void, Never>?
    private var queue: [ReleaseTitle] = []
    private var queued = Set<String>()
    private var workerID: UUID?
    private var workerSession: AccountSessionStamp?
    private var saveTask: Task<Void, Never>?
    private var reminderWorker: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private let cacheKey = "calendar.cache.v1"
    private let followsKey = "set.calendar.follows.v1"

    init() {
        if let data = defaults.data(forKey: cacheKey),
           let saved = try? JSONDecoder().decode([String: ReleaseSnapshot].self, from: data) {
            snapshots = saved.filter { Date().timeIntervalSince($0.value.checked) < 30 * 86400 }
        }
        if let data = defaults.data(forKey: followsKey),
           let saved = try? JSONDecoder().decode([String: ReleaseTitle].self, from: data) {
            followTitles = saved
            tracked = Set(saved.keys)
        }
    }

    func visible(_ title: ReleaseTitle) -> Bool {
        !title.libSite.isHentai && !PrivacyStore.shared.rules.hidden(title.anime.id, site: title.site)
    }
    var followed: [ReleaseTitle] { followTitles.values.filter { visible($0) } }
    var events: [ReleaseEvent] {
        let now = Date()
        return ReleaseCalendarPolicy.ordered(snapshots.values.filter { visible($0.title) }.flatMap(\.events).filter {
            $0.date >= now.addingTimeInterval(($0.kind == .chapter ? -30 : -14) * 86400)
        })
    }
    func title(for event: ReleaseEvent) -> ReleaseTitle? { snapshots[event.titleKey]?.title }

    private func librarySnapshot(_ title: ReleaseTitle, now: Date) -> ReleaseSnapshot? {
        guard title.libSite.isBook,
              let meta = FavMetaStore.shared.items[FavMetaStore.key(title.anime, site: title.libSite)],
              let checked = meta.checked, now.timeIntervalSince(checked) < 6 * 3600,
              let recent = meta.releases?.recent else { return nil }
        return ReleaseSnapshot(title: title, events: chapterEvents(recent, title: title, now: now), checked: checked)
    }

    /// The entire due set drains through one worker. New callers join its queue.
    func requestRefresh(_ candidates: [ReleaseTitle], force: Bool = false, sites: Set<String>? = nil) {
        let session = AuthStore.shared.sessionStamp
        if let workerSession, !workerSession.matches(session) { pause() }
        let scope = sites ?? Set(candidates.map(\.site))
        var seen = Set<String>()
        let list = (followed + candidates).filter { scope.contains($0.site) && visible($0) && seen.insert($0.id).inserted }
        let now = Date()
        let due = list.filter { title in
            guard !queued.contains(title.id) else { return false }
            if let shared = librarySnapshot(title, now: now), shared.checked > (snapshots[title.id]?.checked ?? .distantPast) { return true }
            return ReleaseCalendarPolicy.due(checked: snapshots[title.id]?.checked, attempted: lastAttempt[title.id], now: now, force: force)
        }
        guard !due.isEmpty else { return }
        if worker == nil {
            processed = 0; failed = 0; total = 0
            queued.removeAll()
        }
        queue.append(contentsOf: due)
        queued.formUnion(due.map(\.id))
        total += due.count
        remaining = total - processed
        guard worker == nil else { return }
        let id = UUID()
        workerID = id
        workerSession = session
        loading = true
        worker = Task { [weak self] in await self?.refresh(id: id, session: session) }
    }

    func pause() {
        guard worker != nil else { return }
        workerID = nil
        workerSession = nil
        worker?.cancel()
        worker = nil
        queue.removeAll()
        queued.removeAll()
        loading = false
        remaining = 0
        persistSnapshots()
    }

    private func persistSnapshots() {
        let library = Set([LibSite.anime, .manga, .ranobe].flatMap { site in
            FavoritesStore.store(for: site).items.map { ReleaseTitle(site: site.key, anime: $0).id }
        }).union(tracked)
        let extras = snapshots.values.filter { !library.contains($0.title.id) }.sorted { $0.checked > $1.checked }.prefix(160)
        let keep = library.union(extras.map { $0.title.id })
        if snapshots.keys.contains(where: { !keep.contains($0) }) { snapshots = snapshots.filter { keep.contains($0.key) } }
        let snapshot = snapshots
        saveTask?.cancel()
        saveTask = Task {
            let data = await StorageIO.run { try? JSONEncoder().encode(snapshot) }
            guard !Task.isCancelled, let data else { return }
            defaults.set(data, forKey: cacheKey)
        }
    }

    private func refresh(id: UUID, session: AccountSessionStamp) async {
        while workerID == id, !Task.isCancelled, AuthStore.shared.matches(session), !queue.isEmpty {
            let title = queue.removeFirst()
            let now = Date()
            do {
                let snapshot: ReleaseSnapshot
                if let shared = librarySnapshot(title, now: now),
                   shared.checked > (snapshots[title.id]?.checked ?? .distantPast) || now.timeIntervalSince(shared.checked) < 300 {
                    snapshot = shared
                } else {
                    snapshot = try await RequestGate.inBackground { try await self.fetch(title, session: session) }
                }
                guard workerID == id, !Task.isCancelled, AuthStore.shared.matches(session) else { break }
                let previous = snapshots[title.id]
                snapshots[title.id] = snapshot
                lastAttempt[title.id] = Date()
                if tracked.contains(title.id), visible(title), let previous {
                    let newlySeen = ReleaseCalendarPolicy.recentChapters(snapshot.events, previous: previous.events, now: Date())
                    if let newest = newlySeen.max(by: { $0.date < $1.date }),
                       newest.date > (previous.events.filter { $0.kind == .chapter }.map(\.date).max() ?? previous.checked) {
                        await notifyChapter(title, event: newest)
                    }
                }
            } catch {
                guard workerID == id, !Task.isCancelled, AuthStore.shared.matches(session) else { break }
                lastAttempt[title.id] = Date()
                failed += 1
            }
            guard workerID == id, !Task.isCancelled, AuthStore.shared.matches(session) else { break }
            processed += 1
            remaining = total - processed
            if processed % 8 == 0 { persistSnapshots() }
        }
        guard workerID == id else { return }
        queue.removeAll(); queued.removeAll()
        workerID = nil; workerSession = nil
        loading = false; worker = nil
        persistSnapshots()
        syncReminders()
        WidgetBridge.shared.refresh()
    }

    private func chapterEvents(_ releases: [LibraryRelease], title: ReleaseTitle, now: Date) -> [ReleaseEvent] {
        ReleaseCalendarPolicy.ordered(releases.compactMap { part in
            guard let date = part.date, date <= now, now.timeIntervalSince(date) < 30 * 86400 else { return nil }
            return ReleaseEvent(sourceID: String(part.id), site: title.site, titleID: title.anime.id,
                                kind: .chapter, label: part.label, date: date, exactTime: false)
        })
    }

    private func fetch(_ title: ReleaseTitle, session: AccountSessionStamp) async throws -> ReleaseSnapshot {
        guard let slug = title.anime.slugUrl, !slug.isEmpty else { throw APIError.badURL }
        let now = Date()
        var events: [ReleaseEvent] = []
        if title.libSite.isBook {
            let chapters = try await NovelService.chapters(slug: slug, site: title.libSite, authSnapshot: .captured(session.token))
            if chapters.isEmpty, snapshots[title.id]?.events.isEmpty == false { throw APIError.badURL }
            let previous = Dictionary((snapshots[title.id]?.events ?? []).filter { $0.kind == .chapter }.map { ($0.sourceID, $0.date) }, uniquingKeysWith: { first, _ in first })
            events = chapterEvents(chapters.map { LibraryRelease(id: $0.id, label: $0.title, date: $0.date ?? previous[String($0.id)]) }, title: title, now: now)
        } else {
            let detail = try await AnimelibAPI.shared.animeTitleDetails(slug: slug, authSnapshot: .captured(session.token))
            let meta = detail.metadata
            if !meta.hasScheduleField, snapshots[title.id]?.events.contains(where: { $0.kind == .episode }) == true {
                throw APIError.badURL
            }
            let before = now.addingTimeInterval(-14 * 86400)
            let after = now.addingTimeInterval(90 * 86400)
            events = meta.schedule.filter { $0.date >= before && $0.date < after }.map {
                ReleaseEvent(sourceID: String($0.episode), site: title.site, titleID: title.anime.id,
                             kind: .episode, label: "Серия \($0.episode)", date: $0.date,
                             exactTime: $0.hasExactTime, finalEpisode: meta.total == $0.episode)
            }
            if let date = meta.premiereDate, date >= before, date < after, !events.contains(where: { $0.kind == .episode && $0.sourceID == "1" }) {
                events.append(ReleaseEvent(sourceID: "premiere", site: title.site, titleID: title.anime.id, kind: .premiere,
                                           label: "Премьера", date: date, exactTime: meta.premiereHasExactTime))
            }
        }
        return ReleaseSnapshot(title: title, events: ReleaseCalendarPolicy.ordered(events), checked: now)
    }

    func toggleFollow(_ title: ReleaseTitle) async {
        notificationError = nil
        if tracked.contains(title.id) {
            tracked.remove(title.id)
            followTitles[title.id] = nil
            persistFollows()
            syncReminders()
            return
        }
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            guard allowed else {
                notificationError = "Уведомления выключены. Разрешите их в настройках iOS."
                return
            }
            followTitles[title.id] = title
            tracked.insert(title.id)
            persistFollows()
            syncReminders()
            requestRefresh([title])
        } catch { notificationError = error.localizedDescription }
    }

    private func persistFollows() {
        if let data = try? JSONEncoder().encode(followTitles) { defaults.set(data, forKey: followsKey) }
    }

    private let reminderPrefix = "yume.calendar.reminder."
    private func syncReminders() {
        let previous = reminderWorker
        previous?.cancel()
        reminderWorker = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            guard !Task.isCancelled else { return }
            let old = pending.filter { $0.identifier.hasPrefix(self.reminderPrefix) }.map(\.identifier)
            center.removePendingNotificationRequests(withIdentifiers: old)
            let now = Date()
            let upcoming = self.events.compactMap { event -> (ReleaseEvent, Date)? in
                guard self.tracked.contains(event.titleKey), let date = event.reminderDate(now: now),
                      let snapshot = self.snapshots[event.titleKey], now.timeIntervalSince(snapshot.checked) < 24 * 3600 else { return nil }
                return (event, date)
            }.sorted { $0.1 < $1.1 }.prefix(max(0, min(48, 64 - pending.count + old.count)))
            for (event, date) in upcoming {
                guard !Task.isCancelled, self.tracked.contains(event.titleKey), let title = self.title(for: event),
                      date.timeIntervalSinceNow > 1 else { continue }
                let content = UNMutableNotificationContent()
                content.title = title.anime.displayTitle
                content.body = event.label + (event.finalEpisode ? " · Финал по расписанию" : "") +
                    (event.exactTime ? " — время по расписанию." : " — напоминание на день релиза (точное время неизвестно).")
                content.sound = .default
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
                do { try await center.add(UNNotificationRequest(identifier: self.reminderPrefix + event.id, content: content, trigger: trigger)) }
                catch { self.notificationError = "Не удалось запланировать напоминание: \(error.localizedDescription)" }
            }
        }
    }

    private func notifyChapter(_ title: ReleaseTitle, event: ReleaseEvent) async {
        let content = UNMutableNotificationContent()
        content.title = title.anime.displayTitle
        content.body = "Обнаружена новая глава: \(event.label)"
        content.sound = .default
        let request = UNNotificationRequest(identifier: "yume.calendar.chapter." + event.id, content: content, trigger: nil)
        do { try await UNUserNotificationCenter.current().add(request) }
        catch { notificationError = error.localizedDescription }
    }
}
