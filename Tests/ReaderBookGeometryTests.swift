import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
struct ReaderBookGeometryTests {
    static func main() {
        let v = CGSize(width: 400, height: 800)
        let portrait = CGSize(width: 600, height: 900)
        let landscape = CGSize(width: 800, height: 400)
        func frame(_ sizes: [CGSize], _ fit: String = "screen", _ viewport: CGSize = v) -> CGRect {
            ReaderBookGeometry.surface(viewport: viewport, sizes: sizes, fit: fit, scale: 2)
        }
        precondition(frame([portrait]) == CGRect(x: 0, y: 100, width: 400, height: 600))
        precondition(frame([landscape]) == CGRect(x: 0, y: 300, width: 400, height: 200))
        precondition(frame([portrait], "width") == frame([portrait]))
        precondition(frame([portrait], "height") == CGRect(x: 0, y: 0, width: 400, height: 800))
        precondition(frame([portrait], "original") == CGRect(x: 50, y: 175, width: 300, height: 450))
        precondition(frame([.zero], "original") == CGRect(origin: .zero, size: v))
        precondition(frame([]) == CGRect(origin: .zero, size: v))
        let spread = frame([portrait, portrait])
        precondition(spread == CGRect(x: 0, y: 250, width: 400, height: 300))
        let fractions = ReaderBookGeometry.fractions([portrait, landscape])
        precondition(abs(fractions[0] - 0.25) < 0.00001 && abs(fractions[1] - 0.75) < 0.00001)
        precondition(frame([portrait, landscape]) == frame([landscape, portrait]))
        for viewport in [v, CGSize(width: 800, height: 400), CGSize(width: 393, height: 852)] {
            for fit in ["screen", "width", "height", "original"] {
                for sizes in [[portrait], [landscape], [.zero], [portrait, landscape], [CGSize(width: CGFloat.nan, height: 10)], [CGSize(width: 1, height: 16000)]] as [[CGSize]] {
                    let r = frame(sizes, fit, viewport)
                    precondition(r.width > 0 && r.height > 0 && r.width <= viewport.width && r.height <= viewport.height)
                    precondition(abs(r.midX - viewport.width / 2) < 0.00001 && abs(r.midY - viewport.height / 2) < 0.00001)
                }
            }
        }
        var state = ReaderBookLayoutState()
        let first = frame([portrait]), next = frame([landscape])
        precondition(state.update(proposed: first, viewport: v, transitioning: false, blocked: false) == first)
        precondition(state.update(proposed: next, viewport: v, transitioning: true, blocked: false, force: true) == first)
        precondition(state.update(proposed: next, viewport: v, transitioning: false, blocked: true) == first)
        precondition(state.update(proposed: first, viewport: v, transitioning: false, blocked: false) == first) // cancellation
        precondition(state.update(proposed: next, viewport: v, transitioning: false, blocked: false) == next) // commit
        let rotated = CGSize(width: 800, height: 400)
        let r = frame([portrait], "screen", rotated)
        precondition(state.update(proposed: r, viewport: rotated, transitioning: false, blocked: true) == r)
        print("Reader book geometry: fit modes, spreads, centering, invalid metadata, rotation and frozen transitions passed")
    }
}
