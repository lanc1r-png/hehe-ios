import Foundation
import CoreGraphics

/// Lightweight connected-component search on a bounded grayscale image.
enum SmartBubbleRaster {
    struct Sample {
        let bytes: [UInt8]
        let width: Int
        let height: Int
    }

    static func sample(_ image: CGImage) -> Sample? {
        let scale = min(1, 512.0 / Double(max(image.width, image.height)))
        let w = max(1, Int((Double(image.width) * scale).rounded()))
        let h = max(1, Int((Double(image.height) * scale).rounded()))
        var bytes = [UInt8](repeating: 0, count: w * h)
        let success = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return success ? Sample(bytes: bytes, width: w, height: h) : nil
    }

    /// The tap can land on dark lettering, so examine nearby light pixels.
    /// Reject unbounded background, narrow glyphs and page-sized regions.
    static func outline(_ sample: Sample, tap: CGPoint) -> CGRect? {
        let w = sample.width, h = sample.height
        guard w >= 16, h >= 16, w <= 512, h <= 512, sample.bytes.count == w * h else { return nil }
        guard tap.x.isFinite, tap.y.isFinite, tap.x >= 0, tap.y >= 0, tap.x < CGFloat(w), tap.y < CGFloat(h) else { return nil }
        let tx = min(w - 1, max(0, Int(tap.x))), ty = min(h - 1, max(0, Int(tap.y)))
        let radius = max(8, min(30, min(w, h) / 10))
        let offsets = [0, 3, 6, 12, 20, radius].filter { $0 <= radius }
        var seen = [Bool](repeating: false, count: w * h)
        var best: CGRect?
        var bestScore = CGFloat.greatestFiniteMagnitude
        // Flood each connected component at most once.
        for r in offsets {
            for dy in [-r, 0, r] {
                for dx in [-r, 0, r] {
                    let x = tx + dx, y = ty + dy
                    guard x >= 0, y >= 0, x < w, y < h else { continue }
                    let start = y * w + x
                    guard !seen[start], sample.bytes[start] >= 205 else { continue }
                    seen[start] = true
                    var queue = [start]
                    var cursor = 0
                    var minX = x, maxX = x, minY = y, maxY = y
                    while cursor < queue.count {
                        let p = queue[cursor]; cursor += 1
                        let px = p % w, py = p / w
                        minX = min(minX, px); maxX = max(maxX, px)
                        minY = min(minY, py); maxY = max(maxY, py)
                        if px > 0 { enqueue(p - 1, sample: sample, seen: &seen, queue: &queue) }
                        if px + 1 < w { enqueue(p + 1, sample: sample, seen: &seen, queue: &queue) }
                        if py > 0 { enqueue(p - w, sample: sample, seen: &seen, queue: &queue) }
                        if py + 1 < h { enqueue(p + w, sample: sample, seen: &seen, queue: &queue) }
                    }
                    let bw = maxX - minX + 1, bh = maxY - minY + 1
                    guard minX > 0, minY > 0, maxX < w - 1, maxY < h - 1,
                          bw >= 12, bh >= 12, bw < w * 4 / 5, bh < h * 4 / 5,
                          queue.count >= 100, queue.count * 100 >= bw * bh * 35,
                          bw * bh < w * h / 2 else { continue }
                    let box = CGRect(x: minX, y: minY, width: bw, height: bh)
                    guard box.insetBy(dx: -3, dy: -3).contains(tap) else { continue }
                    // Nearest seed first; prefer the complete enclosing region over tiny islands.
                    let score = CGFloat(dx * dx + dy * dy) / CGFloat(max(1, radius * radius))
                        + 100 / CGFloat(max(1, queue.count))
                    if score < bestScore { bestScore = score; best = box }
                }
            }
        }
        return best?.insetBy(dx: -4, dy: -4).intersection(CGRect(x: 0, y: 0, width: w, height: h))
    }

    private static func enqueue(_ p: Int, sample: Sample, seen: inout [Bool], queue: inout [Int]) {
        guard !seen[p], sample.bytes[p] >= 205 else { return }
        seen[p] = true
        queue.append(p)
    }
}
