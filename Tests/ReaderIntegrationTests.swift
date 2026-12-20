import Foundation
import CoreGraphics

/// Cross-stage deterministic regression matrix (not a UIKit/UI test).
@main
struct ReaderIntegrationTests {
    static func main() throws {
        var count = 0
        // Every source occurs exactly once, in source order, regardless of
        // page dimensions, pair option or number of pages in the chapter.
        let sample: [CGFloat] = [1.5, 0, 1.7, 0.6, 1.2, 1.9, 3.8, .nan]
        for n in 0...64 {
            for shift in sample.indices {
                let ratios = (0..<n).map { sample[($0 + shift) % sample.count] }
                for enabled in [false, true] {
                    let plan = ReaderSpreadPlan(ratios: ratios, enabled: enabled)
                    precondition(plan.slots.flatMap { $0 } == Array(0..<n))
                    for src in 0..<n {
                        precondition(plan.sources(at: src).contains(src))
                        let slot = plan.slot(for: src)
                        precondition(plan.slot(for: plan.source(for: slot)) == slot)
                    }
                    precondition(plan.source(for: plan.terminal) == n)
                    count += 1
                }
            }
        }

        // Rebase across prepended/dropped chapters with repeated local page
        // indices, preserving chapter identity and fraction through resize/zoom.
        func keys(_ chapter: Int, _ n: Int) -> [ReaderStripKey] {
            (0..<n).map { .init(chapterID: chapter, sourceIndex: $0) }
        }
        let prior = keys(101, 3) + keys(102, 5)
        let next = keys(100, 4) + keys(101, 3) + keys(102, 5)
        let after = keys(101, 3) + keys(102, 5) + keys(103, 2)
        let ratios = Array(repeating: CGFloat(4), count: next.count)
        for i in prior.indices {
            for f in [0.0, 0.2, 0.51, 0.9] {
                let a = ReaderStripGeometry.Anchor.page(.init(page: i, fraction: f))
                let b = ReaderChapterWindow.rebase(a, old: prior, new: next, fallback: .init())
                guard case .page(let pos) = b else { fatalError("page anchor lost") }
                precondition(next[pos.page] == prior[i] && pos.fraction == f)
                let c = ReaderChapterWindow.rebase(b, old: next, new: after, fallback: .init())
                guard case .page(let returned) = c else { fatalError("page anchor lost") }
                precondition(after[returned.page] == prior[i] && returned.fraction == f)
                for width in [CGFloat(320), 402, 844] {
                    for zoom in [CGFloat(1), 2.6, 4] {
                        for factor in [CGFloat(0.5), 0.75, 1] {
                            let geom = ReaderStripGeometry(ratios: ratios, viewport: .init(width: width, height: 800),
                                                           widthFactor: factor, gap: 12, zoom: zoom)
                            let y = geom.offset(for: b, viewportHeight: 800)
                            let measured = geom.position(geom.anchor(at: y))
                            precondition(measured.page == pos.page)
                            precondition(abs(measured.fraction - f) < 0.00001)
                            count += 1
                        }
                    }
                }
            }
        }

        // Same chapter retried, different chapter and late completion.
        let oldLoad = ReaderChapterLoadToken(epoch: 4, chapterID: 101)
        precondition(oldLoad.matches(epoch: 4, chapterID: 101))
        precondition(!oldLoad.matches(epoch: 5, chapterID: 101))
        precondition(!oldLoad.matches(epoch: 4, chapterID: 102))
        precondition(!oldLoad.matches(epoch: 4, chapterID: nil))
        let newLoad = ReaderChapterLoadToken(epoch: 5, chapterID: 101)
        precondition(newLoad.matches(epoch: 5, chapterID: 101))

        // User preferences survive runtime resource constraints unchanged.
        var opts = MangaReaderOptions()
        opts.direction = "rtl"; opts.seamlessChapters = true
        opts.inlineStripZoom = true; opts.doublePages = true; opts.prefetch = "extended"
        let original = opts
        for low in [false, true] {
            for thermal in [ReaderResourcePolicy.Thermal.nominal, .fair, .serious, .critical] {
                for warning in [false, true] {
                    let budget = ReaderResourcePolicy(lowPower: low, thermal: thermal, memoryWarning: warning)
                    for n in [1, 5, 7, 120] {
                        for index in 0..<n {
                            let w = budget.prefetchWindow(current: index, count: n,
                                requestedDecoded: opts.decodedAhead(strip: true),
                                requestedDisk: opts.diskAhead(cellular: false, count: n), backwardWarm: true)
                            let requested = w.near + w.disk
                            precondition(requested.allSatisfy { (0..<n).contains($0) && $0 != index })
                            precondition(Set(requested).count == requested.count)
                            if warning || thermal == .critical || thermal == .serious { precondition(requested.isEmpty) }
                            count += 1
                        }
                    }
                }
            }
        }
        precondition(opts == original)
        let restored = try JSONDecoder().decode(MangaReaderOptions.self, from: JSONEncoder().encode(opts))
        precondition(restored == original)
        // Old JSON uses the index fallback, new JSON uses original source ID.
        let saved = ReadPos(c: 101, p: 2, b: 0, pct: 42, t: 1, n: 5, mangaFraction: 0.51, mangaSourcePage: 17)
        let roundTrip = try JSONDecoder().decode(ReadPos.self, from: JSONEncoder().encode(saved))
        precondition(MangaStripPosition.restore(roundTrip, sourcePages: [11,17,13,16,19]) == .init(page: 1, fraction: 0.51))
        print("ReaderIntegrationTests passed: \(count) cross-stage cases")
    }
}
