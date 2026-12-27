import Foundation
@main struct VisitLogTests {
    static func main() throws {
        var log = VisitLog()
        for i in 0...305 { log.record(1, i, at: Date()) }
        precondition(log.entries.count == 300)
        log.record(2, 305, at: Date())
        log.record(1, 305, at: Date())
        let restored = try JSONDecoder().decode(VisitLog.self, from: JSONEncoder().encode(log))
        precondition(restored.entries.prefix(2).map(\.id) == ["1/305","2/305"])
        precondition(Set(restored.entries.map(\.id)).count == restored.entries.count)
        print("Visit log passed")
    }
}
