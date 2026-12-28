import Foundation

@main
struct ReleaseCalendarPolicyTests {
    static func main() throws {
        let iso = ISO8601DateFormatter()
        func date(_ string: String) -> Date { iso.date(from: string)! }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let now = date("2026-12-20T12:00:00Z")
        // Midnight Japan date-only stays December 21 in every local calendar.
        let dayOnly = ReleaseEvent(sourceID: "1", site: "anime", titleID: 1, kind: .episode,
                                   label: "Episode 1", date: date("2026-12-20T15:00:00Z"), exactTime: false)
        precondition(local.component(.day, from: dayOnly.displayDate(in: local)) == 21)
        precondition(dayOnly.reminderDate(now: now, calendar: local) == date("2026-12-21T17:00:00Z"))
        let timed = ReleaseEvent(sourceID: "1", site: "anime", titleID: 2, kind: .episode,
                                 label: "Episode 1", date: date("2026-12-20T15:00:00Z"), exactTime: true)
        precondition(local.component(.day, from: timed.displayDate(in: local)) == 20)
        precondition(timed.reminderDate(now: now, calendar: local) == timed.date)
        precondition(timed.reminderDate(now: timed.date, calendar: local) == nil)
        let chapter = ReleaseEvent(sourceID: "1", site: "manga", titleID: 1, kind: .chapter,
                                   label: "Chapter 1", date: now, exactTime: false)
        precondition(chapter.reminderDate(now: now) == nil)
        precondition(ReleaseCalendarPolicy.recentChapters([chapter], previous: [chapter], now: now).isEmpty)
        precondition(ReleaseCalendarPolicy.recentChapters([chapter], previous: [], now: now) == [chapter])
        precondition(ReleaseCalendarPolicy.ordered([timed, chapter, timed]).count == 2)
        precondition(ReleaseCalendarPolicy.onDay([dayOnly, timed], day: dayOnly.displayDate(in: local), calendar: local) == [dayOnly])
        precondition(ReleaseCalendarPolicy.days(from: now, calendar: local).count == 7)
        let parsed = try JSONDecoder().decode(AnimeTitleMetadata.self, from: Data("""
        {"releaseDate":"2026-01-02","episodesSchedule":[{"episode":1,"date":"2026-01-02"},{"episode":2,"date":"2026-01-09T14:00:00+09:00"},{"episode":3,"date":"2026-01-16 21:00:00"}]}
        """.utf8))
        precondition(parsed.premiereDate != nil && !parsed.premiereHasExactTime)
        precondition(parsed.schedule.map(\.hasExactTime) == [false, true, false])
        let unknown = try JSONDecoder().decode(AnimeTitleMetadata.self, from: Data("{\"releaseDate\":2026}".utf8))
        precondition(unknown.premiereDate == nil)
        precondition(parsed.hasScheduleField && !unknown.hasScheduleField)
        precondition(ReleaseCalendarPolicy.days(from: ReleaseCalendarPolicy.weekStart(now: now, past: true, calendar: local), calendar: local).last == local.startOfDay(for: now))
        precondition(!ReleaseCalendarPolicy.due(checked: now, attempted: nil, now: now, force: false))
        precondition(ReleaseCalendarPolicy.due(checked: now, attempted: nil, now: now, force: true))
        precondition(!ReleaseCalendarPolicy.due(checked: nil, attempted: now, now: now, force: true))
        precondition((0..<250).filter { _ in ReleaseCalendarPolicy.due(checked: nil, attempted: nil, now: now, force: false) }.count == 250)
        print("Release calendar policy tests passed")
    }
}
