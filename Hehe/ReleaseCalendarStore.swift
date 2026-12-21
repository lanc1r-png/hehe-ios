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
    @Published private(set) var notificationError: String?
    private var followTitles: [String: ReleaseTitle] = [:]
    private var lastAttempt: [String: Date] = [:]
    private var worker: Task<Void, Never>?
    private var pendingCandidates: [ReleaseTitle] = []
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

    var followed: [ReleaseTitle] { Array(followTitles.values) }
    var events: [ReleaseEvent] { ReleaseCalendarPolicy.ordered(snapshots.values.flatMap(\.events)) }
    func title(for event: ReleaseEvent) -> ReleaseTitle? { snapshots[event.titleKey]?.title }

    /// Keep a bounded on-device cache; the source supplies real dates.
    func requestRefresh(_ candidates: [ReleaseTitle], force: Bool = false) {
        guard worker == nil else { pendingCandidates = candidates; return }
        var seen = Set<String>()
        let list = (Array(followTitles.values) + candidates).filter { seen.insert($0.id).inserted && !$0.libSite.isHentai }
        let now = Date()
        let due = list.filter {
            if let attempt = lastAttempt[$0.id], now.timeIntervalSince(attempt) < (force ? 30 : 900) { return false }
            return force || now.timeIntervalSince(snapshots[$0.id]?.checked ?? .distantPast) >= 6 * 3600
        }
        guard !due.isEmpty else { return }
        let batch = Array(due.prefix(force ? 24 : 12))
        remaining = max(0, due.count - batch.count)
        worker = Task { [weak self] in await self?.refresh(batch) }
    }

    private func refresh(_ batch: [ReleaseTitle]) async {
        loading = true
        failed = 0
        defer {
            loading = false; worker = nil; syncReminders()
            let pending = pendingCandidates
            pendingCandidates = []
            if !pending.isEmpty { requestRefresh(pending) }
        }
        for title in batch {
            guard !Task.isCancelled else { break }
            lastAttempt[title.id] = Date()
            do {
                let snapshot = try await RequestGate.inBackground { try await self.fetch(title) }
                let previous = snapshots[title.id]
                snapshots[title.id] = snapshot
                if tracked.contains(title.id), let previous {
                    let newlySeen = ReleaseCalendarPolicy.recentChapters(snapshot.events, previous: previous.events, now: Date())
                    if let newest = newlySeen.max(by: { $0.date < $1.date }),
                       newest.date > (previous.events.filter { $0.kind == .chapter }.map(\.date).max() ?? .distantFuture) {
                        await notifyChapter(title, event: newest)
                    }
                }
            } catch {
                if Task.isCancelled { break }
                failed += 1
            }
        }
        if snapshots.count > 160 {
            let priority = snapshots.values.sorted {
                let a = tracked.contains($0.title.id), b = tracked.contains($1.title.id)
                return a == b ? $0.checked > $1.checked : a && !b
            }.prefix(160)
            snapshots = Dictionary(uniqueKeysWithValues: priority.map { ($0.title.id, $0) })
        }
        if let data = try? JSONEncoder().encode(snapshots) { defaults.set(data, forKey: cacheKey) }
        WidgetBridge.shared.refresh()
    }

    private func fetch(_ title: ReleaseTitle) async throws -> ReleaseSnapshot {
        guard let slug = title.anime.slugUrl, !slug.isEmpty else { throw APIError.badURL }
        let now = Date()
        var followed: [ReleaseTitle] { Array(followTitles.values) }
    var events: [ReleaseEvent] = []
        if title.libSite.isBook {
            let chapters = try await NovelService.chapters(slug: slug, site: title.libSite)
            events = chapters.compactMap { chapter in
                guard let date = chapter.date, date <= now, now.timeIntervalSince(date) < 30 * 86400 else { return nil }
                return ReleaseEvent(sourceID: String(chapter.id), site: title.site, titleID: title.anime.id,
                                    kind: .chapter, label: chapter.title, date: date, exactTime: false)
            }.sorted { $0.date > $1.date }
            events = Array(events.prefix(40))
        } else {
            let detail = try await AnimelibAPI.shared.animeTitleDetails(slug: slug)
            let meta = detail.metadata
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
