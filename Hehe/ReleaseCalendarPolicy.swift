import Foundation

enum ReleaseKind: String, Codable, Hashable {
    case episode, premiere, chapter
}

struct ReleaseEvent: Codable, Hashable, Identifiable {
    let sourceID: String
    let site: String
    let titleID: Int
    let kind: ReleaseKind
    let label: String
    let date: Date
    let exactTime: Bool
    var finalEpisode = false
    var id: String { "\(site):\(titleID):\(kind.rawValue):\(sourceID)" }

    var titleKey: String { "\(site):\(titleID)" }

    /// Precision-less dates are Japanese calendar labels from TitleMetadata,
    /// not midnight airing times. Keep the date label on timezone changes.
    func displayDate(in calendar: Calendar = .current) -> Date {
        guard !exactTime, kind != .chapter else { return date }
        var source = Calendar(identifier: .gregorian)
        source.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 32400)!
        let day = source.dateComponents([.year, .month, .day], from: date)
        return calendar.date(from: day) ?? date
    }

    func reminderDate(now: Date, calendar: Calendar = .current) -> Date? {
        guard kind != .chapter else { return nil }
        let result = exactTime ? date : calendar.date(bySettingHour: 9, minute: 0, second: 0, of: displayDate(in: calendar))
        guard let result, result > now, result.timeIntervalSince(now) <= 30 * 86400 else { return nil }
        return result
    }
}

enum ReleaseCalendarPolicy {
    static func ordered(_ events: [ReleaseEvent]) -> [ReleaseEvent] {
        var seen = Set<String>()
        return events.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.id < $1.id
        }.filter { seen.insert($0.id).inserted }
    }

    static func onDay(_ events: [ReleaseEvent], day: Date, calendar: Calendar = .current) -> [ReleaseEvent] {
        ordered(events).filter { calendar.isDate($0.displayDate(in: calendar), inSameDayAs: day) }
    }

    static func recentChapters(_ events: [ReleaseEvent], previous: [ReleaseEvent], now: Date) -> [ReleaseEvent] {
        let known = Set(previous.map(\.id))
        return events.filter { $0.kind == .chapter && !known.contains($0.id) && $0.date <= now && $0.date > now.addingTimeInterval(-7 * 86400) }
    }

    static func due(checked: Date?, attempted: Date?, now: Date, force: Bool) -> Bool {
        if let attempted, now.timeIntervalSince(attempted) < (force ? 30 : 900) { return false }
        return force || now.timeIntervalSince(checked ?? .distantPast) >= 6 * 3600
    }

    static func weekStart(now: Date, past: Bool, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: now)
        return past ? calendar.date(byAdding: .day, value: -6, to: start) ?? start : start
    }

    static func days(from day: Date, calendar: Calendar = .current) -> [Date] {
        (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: day)) }
    }
}
