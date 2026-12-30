import Foundation
import CoreGraphics

enum LocalPDFCropPolicy {
    /// Symmetric crop, with a protective padding and a maximum 18% per edge.
    static func fractions(width w: Int, height h: Int, left: Int, right: Int, top: Int, bottom: Int) -> CGRect {
        guard w > 0, h > 0, left >= 0, top >= 0, right < w, bottom < h,
              left <= right, top <= bottom else { return .zero }
        let dx = max(0, min(left, w - 1 - right) - max(4, w / 50))
        let dy = max(0, min(top, h - 1 - bottom) - max(4, h / 50))
        return CGRect(x: 0, y: 0, width: min(0.18, CGFloat(dx) / CGFloat(w)), height: min(0.18, CGFloat(dy) / CGFloat(h)))
    }
}
