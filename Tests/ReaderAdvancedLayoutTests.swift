import Foundation
import CoreGraphics

@main
struct ReaderAdvancedLayoutTests {
    static func main() throws {
        let ratios: [CGFloat] = [1.5, 1.5, 1.7, 0.7, 1.5, 0, 1.6, 1.8, 1.5]
        for sample: [CGFloat] in [[], [0, -1], [1.9], [1.9, 2], [1, 2, 1], [2, 1, 3], ratios] {
            let sorted = sample.filter { $0 > 0 }.sorted()
            let expected = !sorted.isEmpty && sorted[sorted.count / 2] > 1.9
            let layout = ReaderChapterLayout(sample)
            precondition(layout.tall == expected)
            for paired in [true, false, true] {
                precondition(layout.plan(enabled: paired).slots == ReaderSpreadPlan(ratios: sample, enabled: paired).slots)
            }
        }
        let projection = ReaderStripProjection<Int>()
        let chapters = [ReaderStripProjection<Int>.Chapter(id: 12, pages: Array(0..<300))]
        let first = projection.resolve(chapters)
        for _ in 0..<100 { precondition(projection.resolve(chapters) === first) }
        let key = ReaderStripKey(chapterID: 12, sourceIndex: 100)
        let extended = projection.resolve([.init(id: 11, pages: [4,5])] + chapters)
        precondition(extended.offsets[key] == 102 && extended.pages[102] == 100)
        precondition(extended.keys[102] == key && extended.keys.count == 302)
        let replaced = projection.resolve([.init(id: 12, pages: [1,2])])
        let updated = projection.resolve([.init(id: 12, pages: [1,3])])
        precondition(replaced !== updated && updated.pages == [1,3])
        projection.clear()
        precondition(projection.resolve([.init(id: 12, pages: [1,3])]) !== updated)
        let normal = ReaderSpreadPlan(ratios: ratios, enabled: false)
        precondition(normal.slots == ratios.indices.map { [$0] })
        let spread = ReaderSpreadPlan(ratios: ratios, enabled: true)
        precondition(spread.slots == [[0], [1,2], [3], [4], [5], [6,7], [8]])
        precondition(spread.slot(for: 2) == 1 && spread.source(for: 1) == 1)
        precondition(spread.sources(at: 7) == [6,7])
        precondition(spread.slot(for: ratios.count) == spread.terminal)
        precondition(spread.source(for: spread.terminal) == ratios.count)
        precondition(ReaderSpreadPlan(ratios: [], enabled: true).source(for: 0) == 0)
        precondition(ReaderChapterWindow.indices(active: 2, available: [0,1,2,3,4], count: 5) == [1,2,3])
        precondition(ReaderChapterWindow.indices(active: 2, available: [0,1,2,3,4], count: 5, includeNext: false) == [1,2])
        precondition(ReaderChapterWindow.indices(active: 0, available: [2], count: 3) == [0])
        let a = ReaderStripKey(chapterID: 10, sourceIndex: 0)
        let b = ReaderStripKey(chapterID: 20, sourceIndex: 0)
        let c = ReaderStripKey(chapterID: 30, sourceIndex: 0)
        let fallback = MangaStripPosition(page: 0)
        precondition(ReaderChapterWindow.rebase(.page(.init(page: 0, fraction: 0.42)), old: [b,c], new: [a,b,c], fallback: fallback) == .page(.init(page: 1, fraction: 0.42)))
        precondition(ReaderChapterWindow.rebase(.page(.init(page: 1, fraction: 0.7)), old: [a,b,c], new: [b,c], fallback: fallback) == .page(.init(page: 0, fraction: 0.7)))
        precondition(ReaderChapterWindow.rebase(.end(0.5), old: [b], new: [b,c], fallback: fallback) == .page(.init(page: 0, fraction: 0.999)))
        precondition(ReaderChapterWindow.rebase(.end(0.5), old: [b,c], new: [a,b,c], fallback: fallback) == .end(0.5))
        let viewport = CGSize(width: 400, height: 800)
        let zoom = ReaderStripGeometry(ratios: [4,2], viewport: viewport, widthFactor: 1, gap: 0, zoom: 2)
        precondition(zoom.frames[0].width == 800 && zoom.size.width == 800)
        let focal = CGPoint(x: 200, y: 300)
        let offset = zoom.zoomOffset(for: .page(.init(page: 0, fraction: 0.5)), horizontalFraction: 0.5, focal: focal, viewport: viewport)
        precondition(offset == CGPoint(x: 200,y: 1300))
        let json = try JSONEncoder().encode(MangaReaderOptions())
        var old = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        for key in ["seamlessChapters","inlineStripZoom","doublePages"] { old.removeValue(forKey: key) }
        let decoded = try JSONDecoder().decode(MangaReaderOptions.self, from: JSONSerialization.data(withJSONObject: old))
        precondition(!decoded.seamlessEnabled && !decoded.inlineZoomEnabled && !decoded.spreadsEnabled)
        var enabled = decoded
        enabled.doublePages = true; enabled.inlineStripZoom = true; enabled.seamlessChapters = true
        let restored = try JSONDecoder().decode(MangaReaderOptions.self, from: JSONEncoder().encode(enabled))
        precondition(restored.seamlessEnabled && restored.inlineZoomEnabled && restored.spreadsEnabled)
        print("ReaderAdvancedLayoutTests passed")
    }
}
