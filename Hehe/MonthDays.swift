import Foundation

enum MonthDays {
    static func cells(_ date: Date, calendar: Calendar) -> [Date?] {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start,
              let range = calendar.range(of: .day, in: .month, for: start) else { return [] }
        let offset = (calendar.component(.weekday, from: start) + 5) % 7
        return Array<Date?>(repeating: nil, count: offset) +
            range.map { calendar.date(byAdding: .day, value: $0 - 1, to: start) }
    }
}
