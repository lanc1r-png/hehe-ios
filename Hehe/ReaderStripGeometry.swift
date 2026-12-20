import Foundation
import CoreGraphics

/// Layout is computed in source order, once per geometry change. A binary search
/// identifies the visible range even for a chapter with thousands of pages.
struct ReaderStripGeometry {
    enum Anchor: Equatable {
        case page(MangaStripPosition)
        case end(Double)
    }

    let frames: [CGRect] // includes the chapter-end card
    let size: CGSize
    let pageCount: Int

    init(ratios: [CGFloat], viewport: CGSize, widthFactor: CGFloat, gap: CGFloat, zoom: CGFloat = 1) {
        let full = max(1, viewport.width)
        let scale = zoom.isFinite ? min(max(zoom, 1), 4) : 1
        let width = max(1, floor(full * min(max(widthFactor, 0.5), 1) * scale))
        let contentWidth = max(full, width)
        let spacing = max(0, gap)
        let x = (contentWidth - width) / 2
        var y: CGFloat = 0
        var items: [CGRect] = []
        items.reserveCapacity(ratios.count + 1)
        for ratio in ratios {
            let valid = ratio.isFinite && ratio > 0 ? ratio : 1.5
            let h = max(1, width * valid)
            items.append(CGRect(x: x, y: y, width: width, height: h))
            y += h + spacing
        }
        let endHeight = max(360, viewport.height)
        let cardWidth = min(full, width)
        items.append(CGRect(x: (contentWidth - cardWidth) / 2, y: y, width: cardWidth, height: endHeight))
        frames = items
        size = CGSize(width: contentWidth, height: y + endHeight)
        pageCount = ratios.count
    }

    private func firstEnding(after y: CGFloat) -> Int {
        var low = 0
        var high = frames.count
        while low < high {
            let mid = low + (high - low) / 2
            if frames[mid].maxY <= y { low = mid + 1 } else { high = mid }
        }
        return low
    }

    func visible(in rect: CGRect) -> Range<Int> {
        let start = firstEnding(after: rect.minY)
        var end = start
        while end < frames.count && frames[end].minY < rect.maxY { end += 1 }
        return start..<end
    }

    func anchor(at offset: CGFloat) -> Anchor {
        let y = max(0, offset)
        let index = min(firstEnding(after: y), frames.count - 1)
        let frame = frames[index]
        let fraction = MangaStripPosition.measure(page: index, offset: y, start: frame.minY, height: frame.height).fraction
        return index == pageCount ? .end(fraction) : .page(.init(page: index, fraction: fraction))
    }

    func position(_ anchor: Anchor) -> MangaStripPosition {
        switch anchor {
        case .page(let pos): return pos
        case .end: return .init(page: max(0, pageCount - 1), fraction: 1)
        }
    }

    func offset(for anchor: Anchor, viewportHeight: CGFloat) -> CGFloat {
        let frame: CGRect
        let fraction: Double
        switch anchor {
        case .page(let pos):
            frame = frames[min(max(0, pos.page), max(0, pageCount - 1))]
            fraction = pos.fraction
        case .end(let f):
            frame = frames[pageCount]
            fraction = f
        }
        let y = MangaStripPosition(page: 0, fraction: fraction).offset(start: frame.minY, height: frame.height)
        return min(max(0, y), max(0, size.height - viewportHeight))
    }

    /// Anchor the image-relative point under a pinch/double tap.
    func zoomOffset(for anchor: Anchor, horizontalFraction: CGFloat, focal: CGPoint, viewport: CGSize) -> CGPoint {
        let index: Int
        let fraction: Double
        switch anchor {
        case .page(let pos): index = min(max(pos.page, 0), max(0, pageCount - 1)); fraction = pos.fraction
        case .end(let f): index = pageCount; fraction = f
        }
        let frame = frames[index]
        let x = frame.minX + frame.width * min(max(horizontalFraction, 0), 1) - focal.x
        let y = MangaStripPosition(page: index, fraction: fraction).offset(start: frame.minY, height: frame.height) - focal.y
        return CGPoint(x: min(max(0, x), max(0, size.width - viewport.width)),
                       y: min(max(0, y), max(0, size.height - viewport.height)))
    }

    /// Ignore sub-pixel rounding of decoded dimensions; correct real metadata mismatches.
    static func shouldLearn(old: CGFloat, new: CGFloat) -> Bool {
        guard new.isFinite, new > 0 else { return false }
        return !old.isFinite || old <= 0 || abs(new - old) / old > 0.005
    }
}
