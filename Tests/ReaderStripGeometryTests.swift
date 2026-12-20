import Foundation
import CoreGraphics

@main
struct ReaderStripGeometryTests {
    static func near(_ a: CGFloat, _ b: CGFloat) { precondition(abs(a - b) < 0.01, "\(a) != \(b)") }

    static func main() {
        let ratios: [CGFloat] = [12, 0, 20, 1.3, 5]
        let size = CGSize(width: 400, height: 800)
        let g = ReaderStripGeometry(ratios: ratios, viewport: size, widthFactor: 0.75, gap: 12)
        precondition(g.frames.count == 6)
        near(g.frames[0].minX, 50)
        near(g.frames[0].width, 300)
        near(g.frames[0].height, 3600)
        near(g.frames[1].height, 450)
        near(g.frames[1].minY, 3612)
        near(g.size.height, g.frames.last!.maxY)
        precondition(Array(g.visible(in: CGRect(x: 0, y: 1200, width: 400, height: 800))) == [0])
        precondition(Array(g.visible(in: CGRect(x: 0, y: 3500, width: 400, height: 800))) == [0, 1, 2])
        precondition(g.position(g.anchor(at: 3606)) == .init(page: 1, fraction: 0))
        precondition(g.position(g.anchor(at: -40)) == .init(page: 0, fraction: 0))

        for page in 0..<ratios.count {
            for fraction in [0.0, 0.12, 0.51, 0.95] {
                let position = MangaStripPosition(page: page, fraction: fraction)
                let anchor = ReaderStripGeometry.Anchor.page(position)
                let oldOffset = g.offset(for: anchor, viewportHeight: size.height)
                let saved = g.anchor(at: oldOffset)
                let rotated = ReaderStripGeometry(ratios: [12, 8, 20, 1.3, 5], viewport: .init(width: 850, height: 400),
                                                  widthFactor: 1, gap: 0)
                let restored = rotated.position(rotated.anchor(at: rotated.offset(for: saved, viewportHeight: 400)))
                precondition(restored.page == page)
                near(CGFloat(restored.fraction), CGFloat(fraction))
            }
        }
        let terminal = g.anchor(at: g.frames[5].minY)
        precondition(terminal == .end(0))
        precondition(g.position(terminal) == .init(page: 4, fraction: 1))
        let endRotated = ReaderStripGeometry(ratios: ratios, viewport: .init(width: 850, height: 400), widthFactor: 1, gap: 0)
        near(endRotated.offset(for: terminal, viewportHeight: 400), endRotated.frames[5].minY)
        precondition(ReaderStripGeometry.shouldLearn(old: 0, new: 30))
        precondition(ReaderStripGeometry.shouldLearn(old: 1.5, new: 10))
        precondition(!ReaderStripGeometry.shouldLearn(old: 10, new: 10.001))
        precondition(!ReaderStripGeometry.shouldLearn(old: 10, new: .nan))
        let huge = ReaderStripGeometry(ratios: Array(repeating: 25, count: 10_000), viewport: size, widthFactor: 1, gap: 0)
        let target = huge.frames[9321].minY + 100
        precondition(Array(huge.visible(in: CGRect(x: 0, y: target, width: 400, height: 800))) == [9321])
        precondition(huge.anchor(at: target) == .page(.init(page: 9321, fraction: 0.01)))
        let empty = ReaderStripGeometry(ratios: [], viewport: size, widthFactor: 1, gap: 0)
        precondition(empty.frames.count == 1 && empty.position(empty.anchor(at: 0)).page == 0)
        print("Reader strip geometry tests passed")
    }
}
