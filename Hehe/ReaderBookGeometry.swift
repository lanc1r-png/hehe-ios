import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Geometry of the native curling surface, not the surrounding reader.
enum ReaderBookGeometry {
    static func valid(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    private static func aspect(_ size: CGSize) -> CGFloat {
        guard valid(size) else { return 2.0 / 3.0 }
        let value = size.width / size.height
        return value.isFinite && value > 0 ? min(max(value, 0.0001), 10000) : 2.0 / 3.0
    }

    /// Screen-fit spreads have one common height and proportional columns.
    static func fractions(_ sizes: [CGSize]) -> [CGFloat] {
        let aspects = sizes.map(aspect)
        let total = aspects.reduce(0, +)
        guard total.isFinite, total > 0 else { return sizes.map { _ in 1 / CGFloat(max(1, sizes.count)) } }
        return aspects.map { $0 / total }
    }

    static func surface(viewport: CGSize, sizes: [CGSize], fit: String, scale: CGFloat) -> CGRect {
        guard valid(viewport) else { return .zero }
        guard !sizes.isEmpty else { return CGRect(origin: .zero, size: viewport) }
        let count = CGFloat(sizes.count)
        var visible: CGSize
        if fit == "screen" || !["width", "height", "original"].contains(fit) {
            let ratio = sizes.map(aspect).reduce(0, +)
            let height = min(viewport.height, viewport.width / max(ratio, 0.0001))
            visible = CGSize(width: min(viewport.width, height * ratio), height: height)
        } else {
            // Preserve each half's fit/pan behavior for non-screen spread modes.
            let column = CGSize(width: viewport.width / count, height: viewport.height)
            let pixelScale = scale.isFinite ? max(scale, 1) : 1
            let fitted = sizes.map { size -> CGSize in
                if fit == "original" {
                    guard valid(size) else { return column }
                    return CGSize(width: min(column.width, size.width / pixelScale),
                                  height: min(column.height, size.height / pixelScale))
                }
                let ratio = aspect(size)
                if fit == "width" {
                    return CGSize(width: column.width, height: min(column.height, column.width / ratio))
                }
                return CGSize(width: min(column.width, column.height * ratio), height: column.height)
            }
            visible = CGSize(width: min(viewport.width, (fitted.map(\.width).max() ?? column.width) * count),
                             height: fitted.map(\.height).max() ?? column.height)
        }
        visible.width = min(viewport.width, max(1, visible.width))
        visible.height = min(viewport.height, max(1, visible.height))
        return CGRect(x: (viewport.width - visible.width) / 2, y: (viewport.height - visible.height) / 2,
                      width: visible.width, height: visible.height)
    }
}

/// A native pageCurl must not change its bounds under the finger.
struct ReaderBookLayoutState {
    private(set) var frame: CGRect = .zero
    private var viewport: CGSize = .zero

    mutating func update(proposed: CGRect, viewport: CGSize, transitioning: Bool, blocked: Bool, force: Bool = false) -> CGRect {
        guard !transitioning, proposed.width > 0, proposed.height > 0 else { return frame }
        guard !blocked || force || frame.isEmpty || self.viewport != viewport else { return frame }
        self.viewport = viewport
        frame = proposed
        return frame
    }
}
