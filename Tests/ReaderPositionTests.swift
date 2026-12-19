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
        // Preserve the on-disk contract, including the original keys.
        let legacyRoundTrip = try JSONDecoder().decode(ReadPos.self, from: JSONEncoder().encode(previous))
        precondition(legacyRoundTrip.c == 11 && legacyRoundTrip.p == 2 && legacyRoundTrip.pct == 40)
        precondition(legacyRoundTrip.mangaFraction == nil && legacyRoundTrip.mangaSourcePage == nil)
        saved.mangaSourcePage = 99
        saved.mangaFraction = 0.25
        saved.p = 50
        precondition(MangaStripPosition.restore(saved, sourcePages: [3, 5, 9]) == .init(page: 2, fraction: 0.25))
        saved.p = -2
        precondition(MangaStripPosition.restore(saved, sourcePages: [3, 5, 9]) == .init(page: 0, fraction: 0.25))
        saved.mangaFraction = .nan
        precondition(MangaStripPosition.restore(saved, sourcePages: [3, 5, 9]).fraction == 0)
        // Simulate width/orientation changes across a chapter of long pages.
        for page in 0..<7 {
            for fraction in [0.0, 0.01, 0.25, 0.5, 0.99] {
                let anchor = MangaStripPosition(page: page, fraction: fraction)
                for height in [CGFloat(1), 1800, 5000, 16000] {
                    let start = CGFloat(page) * height
                    let measured = MangaStripPosition.measure(page: page,
                        offset: anchor.offset(start: start, height: height), start: start, height: height)
                    precondition(measured.page == page && abs(measured.fraction - fraction) < 0.000001)
                }
            }
        }
        let end = MangaStripPosition(page: 0, fraction: 1)
        precondition(end.offset(start: 0, height: 1000) < 1000)
        precondition(MangaStripPosition.measure(page: 0, offset: -50, start: 0, height: 1000).fraction == 0)
        precondition(MangaStripPosition.measure(page: 0, offset: 1200, start: 0, height: 1000).fraction == 1)

        let defaults = MangaReaderOptions()
        precondition(defaults.direction == "ltr" && defaults.fit == "screen" && defaults.doubleTap)
        precondition(!defaults.crop && defaults.keepAwake && defaults.immersive && defaults.showProgress)
        precondition(defaults.orientation == "auto" && defaults.prefetch == "balanced")
        for (policy, paged, strip, wifi, mobile) in [
            ("off", 0, 0, 0, 0), ("light", 1, 1, 3, 3),
            ("balanced", 3, 1, 20, 12), ("extended", 3, 1, 100, 12)
        ] {
            var setting = defaults
            setting.prefetch = policy
            precondition(setting.decodedAhead(strip: false) == paged)
            precondition(setting.decodedAhead(strip: true) == strip)
            precondition(setting.diskAhead(cellular: false, count: 100) == wifi)
            precondition(setting.diskAhead(cellular: true, count: 100) == mobile)
        }
        var bounds = defaults
        bounds.stripWidth = 0
        bounds.stripGap = 99
        bounds.doubleTapScale = 10
        precondition(bounds.widthFactor == 0.5 && bounds.gap == 24 && bounds.zoom == 4)
        bounds.stripWidth = .nan
        bounds.stripGap = -.infinity
        bounds.doubleTapScale = -1
        precondition(bounds.widthFactor == 1 && bounds.gap == 0 && bounds.zoom == 1.5)
        for direction in ["ltr", "rtl"] {
            for mode in ["edges", "wide", "center"] {
                var setting = defaults
                setting.direction = direction
                setting.tapMode = mode
                let sign = direction == "rtl" ? -1 : 1
                precondition(setting.tapDelta(0.01) == (mode == "center" ? 0 : -sign))
                precondition(setting.tapDelta(0.5) == 0)
                precondition(setting.tapDelta(0.99) == (mode == "center" ? 0 : sign))
            }
        }
        // Existing explicitly hidden preferences and backups stay hidden.
        var hiddenProgress = defaults
        hiddenProgress.showProgress = false
        let restoredHidden = try JSONDecoder().decode(MangaReaderOptions.self, from: JSONEncoder().encode(hiddenProgress))
        precondition(!restoredHidden.showProgress)

        // Persist every legacy animation and all advanced fields as a title override.
        var advanced = defaults
        advanced.direction = "rtl"
        advanced.crop = true
        advanced.fit = "original"
        advanced.doubleTap = false
        advanced.doubleTapScale = 3.2
        advanced.tapMode = "wide"
        advanced.orientation = "landscape"
        advanced.keepAwake = false
        advanced.stripWidth = 65
        advanced.stripGap = 20
        advanced.immersive = false
        advanced.showProgress = true
        advanced.prefetch = "light"
        for animation in ["slide", "fade", "book"] {
            var title = oldPrefs
            title.anim = animation
            title.advanced = advanced
            let data = try JSONEncoder().encode(title)
            let restored = try JSONDecoder().decode(MangaTitlePrefs.self, from: data)
            precondition(restored == title && restored.advanced == advanced)
        }
        let legacyDecoded = try JSONDecoder().decode(MangaTitlePrefs.self, from: JSONEncoder().encode(oldPrefs))
        precondition(legacyDecoded == oldPrefs && legacyDecoded.advanced == nil)
        mark.note = "Regression fixture"
        let annotated = try JSONDecoder().decode(Bookmark.self, from: JSONEncoder().encode(mark))
        precondition(annotated.id == mark.id && annotated.chapterID == 11 && annotated.titleKey == -2)
        precondition(annotated.note == mark.note && annotated.mangaSourcePage == 4 && annotated.mangaFraction == 0.45)
        // Two bookmarks on one source image must remain distinct.
        var other = mark
        other.id = UUID()
        other.mangaFraction = 0.8
        let marks = try JSONDecoder().decode([Bookmark].self, from: JSONEncoder().encode([mark, other]))
        precondition(marks[0].id != marks[1].id && marks[0].mangaSourcePage == marks[1].mangaSourcePage)
        precondition(marks[0].mangaFraction != marks[1].mangaFraction)
        print("Reader regression: legacy data, geometry (140 cases), direction, prefetch matrix, animation/settings and bookmarks passed")
    }
}
