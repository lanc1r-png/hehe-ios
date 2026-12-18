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
        let legacyTitle = Data(#"{"enabled":true,"anim":"book","autoBG":true,"autoNext":false,"speed":70,"dim":0.1,"warm":0.2,"gray":true}"#.utf8)
        let oldPrefs = try JSONDecoder().decode(MangaTitlePrefs.self, from: legacyTitle)
        precondition(oldPrefs.enabled && oldPrefs.anim == "book" && oldPrefs.advanced == nil)
        var options = MangaReaderOptions()
        precondition(options.tapDelta(0.1) == -1 && options.tapDelta(0.9) == 1 && options.tapDelta(0.5) == 0)
        options.direction = "rtl"
        precondition(options.tapDelta(0.1) == 1 && options.tapDelta(0.9) == -1)
        options.tapMode = "wide"
        precondition(options.tapDelta(0.35) == 1)
        options.tapMode = "center"
        precondition(options.tapDelta(0.01) == 0 && options.tapDelta(0.99) == 0)
        options.stripWidth = 75
        options.stripGap = 12
        precondition(options.widthFactor == 0.75 && options.gap == 12)
        options.prefetch = "off"
        precondition(options.decodedAhead(strip: true) == 0 && options.diskAhead(cellular: false, count: 100) == 0)
        options.prefetch = "extended"
        precondition(options.decodedAhead(strip: true) == 1 && options.diskAhead(cellular: false, count: 100) == 100)
        let restoredOptions = try JSONDecoder().decode(MangaReaderOptions.self, from: JSONEncoder().encode(options))
        precondition(restoredOptions == options)
        let legacyBookmark = Data(#"{"id":"00000000-0000-0000-0000-000000000001","titleKey":-2,"chapterID":11,"chapterLabel":"1","position":2,"isText":false,"snippet":"","note":"","created":0}"#.utf8)
        var mark = try JSONDecoder().decode(Bookmark.self, from: legacyBookmark)
        precondition(mark.position == 2 && mark.mangaFraction == nil && mark.mangaSourcePage == nil)
        mark.mangaFraction = 0.45
        mark.mangaSourcePage = 4
        let restoredMark = try JSONDecoder().decode(Bookmark.self, from: JSONEncoder().encode(mark))
        precondition(restoredMark.mangaFraction == 0.45 && restoredMark.mangaSourcePage == 4)
        print("Reader position, preferences, reading direction, prefetch and legacy bookmarks: passed")
    }
}
