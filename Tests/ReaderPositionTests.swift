import Foundation

@main
struct ReaderPositionTests {
    static func main() throws {
        let old = Data(#"{"c":11,"p":2,"b":0,"pct":40,"t":100,"n":5}"#.utf8)
        let previous = try JSONDecoder().decode(ReadPos.self, from: old)
        precondition(previous.mangaFraction == nil && previous.mangaSourcePage == nil)
        precondition(MangaStripPosition.restore(previous, sourcePages: [1, 2, 3, 4, 5]) == .init(page: 2, fraction: 0))
        var saved = previous
        saved.mangaSourcePage = 4
        saved.mangaFraction = 0.63
        let roundTrip = try JSONDecoder().decode(ReadPos.self, from: JSONEncoder().encode(saved))
        let restored = MangaStripPosition.restore(roundTrip, sourcePages: [1, 4, 5])
        precondition(restored == .init(page: 1, fraction: 0.63))
        let y = restored.offset(start: 1800, height: 5000)
        precondition(abs(y - 4950) < 0.01)
        let newWidthPosition = restored.offset(start: 2700, height: 7500)
        precondition(abs(newWidthPosition - 7425) < 0.01)
        let measured = MangaStripPosition.measure(page: 1, offset: y, start: 1800, height: 5000)
        precondition(abs(measured.fraction - restored.fraction) < 0.00001)
        saved.mangaFraction = -1
        precondition(MangaStripPosition.restore(saved, sourcePages: [4]).fraction == 0)
        saved.mangaFraction = 4
        precondition(MangaStripPosition.restore(saved, sourcePages: [4]).fraction == 1)
        precondition(MangaStripPosition.restore(saved, sourcePages: []) == .init())
        print("Reader position: legacy schema, source ordinal, resize and offset checks passed")
    }
}
