import Foundation
@main struct MonthDaysTests {
    static func main() {
        let c = Calendar(identifier: .gregorian)
        for (year, month, offset, days) in [(2024,2,3,29),(2025,2,5,28),(2026,6,0,30),(2026,11,6,30)] {
            let date = c.date(from: DateComponents(year: year, month: month, day: 14))!
            let cells = MonthDays.cells(date, calendar: c)
            precondition(cells.prefix(while: { $0 == nil }).count == offset)
            precondition(cells.compactMap { $0 }.map { c.component(.day, from: $0) } == Array(1...days))
        }
        print("Month cells passed")
    }
}
