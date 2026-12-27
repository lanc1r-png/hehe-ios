import Foundation

struct VisitLog: Codable {
    struct Entry: Codable, Identifiable {
        let title: Int
        let part: Int
        let date: Date
        var id: String { "\(title)/\(part)" }
    }
    var entries: [Entry] = []

    mutating func record(_ title: Int, _ part: Int, at date: Date) {
        entries.removeAll { $0.title == title && $0.part == part }
        entries.insert(Entry(title: title, part: part, date: date), at: 0)
        if entries.count > 300 { entries.removeLast(entries.count - 300) }
    }
}
