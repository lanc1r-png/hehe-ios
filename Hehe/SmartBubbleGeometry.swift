import Foundation
import CoreGraphics

enum SmartBubbleGeometry {
    static func aspectFit(_ size: CGSize, in bounds: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
    }

    static func normalizedPoint(_ point: CGPoint, in rect: CGRect) -> CGPoint? {
        guard rect.width > 0, rect.height > 0, rect.contains(point) else { return nil }
        return CGPoint(x: (point.x - rect.minX) / rect.width, y: (point.y - rect.minY) / rect.height)
    }

    // All pixel coordinates use top-left origin, including CGImage cropping.
    static func region(size: CGSize, point: CGPoint) -> CGRect {
        let w = min(size.width, 2000), h = min(size.height, min(size.width * 1.15, 2000))
        return CGRect(x: min(max(0, point.x * size.width - w / 2), size.width - w),
                      y: min(max(0, point.y * size.height - h / 2), size.height - h),
                      width: w, height: h).integral.intersection(CGRect(origin: .zero, size: size))
    }

    /// Immediate original-pixel crop centered on the user's actual tap.
    static func previewRegion(size: CGSize, point: CGPoint) -> CGRect {
        let w = min(size.width, max(1, size.width * 0.30))
        let h = min(size.height, max(1, size.width * 0.31))
        return centeredRegion(size: size, point: point, width: w, height: h)
    }

    static func outlineRegion(size: CGSize, point: CGPoint) -> CGRect {
        centeredRegion(size: size, point: point, width: min(size.width, 2000, size.width * 0.65),
                       height: min(size.height, 2000, size.width * 0.72))
    }

    private static func centeredRegion(size: CGSize, point: CGPoint, width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: min(max(0, point.x * size.width - width / 2), size.width - width),
               y: min(max(0, point.y * size.height - height / 2), size.height - height),
               width: width, height: height).integral.intersection(CGRect(origin: .zero, size: size))
    }

    static func allowsRefinement(elapsed: TimeInterval) -> Bool {
        elapsed.isFinite && elapsed >= 0 && elapsed <= 1.5
    }

    static func pixelRect(_ vision: CGRect, size: CGSize) -> CGRect {
        CGRect(x: vision.minX * size.width, y: (1 - vision.maxY) * size.height,
               width: vision.width * size.width, height: vision.height * size.height)
    }

    static func distance(_ point: CGPoint, to rect: CGRect) -> CGFloat {
        let dx = max(0, max(rect.minX - point.x, point.x - rect.maxX))
        let dy = max(0, max(rect.minY - point.y, point.y - rect.maxY))
        return hypot(dx, dy)
    }

    /// Conservative nearest-line selection; never jump across a page to unrelated text.
    static func textGroup(_ lines: [CGRect], tap: CGPoint, size: CGSize) -> CGRect? {
        let valid = lines.filter { !$0.isNull && $0.width > 2 && $0.height > 2 }
        guard let seed = valid.min(by: { distance(tap, to: $0) < distance(tap, to: $1) }),
              distance(tap, to: seed) <= min(size.width * 0.09, max(20, seed.height * 2)) else { return nil }
        var group = seed
        let lineHeight = min(seed.height, max(seed.width, 10))
        // Grow only a short cluster of adjacent, aligned text lines.
        for _ in 0..<4 {
            let previous = group
            for line in valid {
                let xOverlap = min(group.maxX, line.maxX) - max(group.minX, line.minX)
                let yGap = max(0, max(group.minY - line.maxY, line.minY - group.maxY))
                if xOverlap > min(group.width, line.width) * 0.25 &&
                    yGap <= max(5, lineHeight * 0.8) &&
                    abs(line.height - seed.height) <= max(seed.height, 8) &&
                    group.union(line).height <= max(seed.height * 8, size.height * 0.25) {
                    group = group.union(line)
                }
            }
            if group == previous { break }
        }
        let pad = max(12, min(size.width * 0.045, lineHeight * 1.3))
        return group.insetBy(dx: -pad, dy: -pad).intersection(CGRect(origin: .zero, size: size))
    }
}
