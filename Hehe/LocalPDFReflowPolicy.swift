import Foundation
import CoreGraphics

struct LocalPDFLine: Codable, Equatable, Sendable {
    let text: String
    /// Normalized PDF coordinates, origin bottom left.
    let rect: CGRect
}

struct LocalPDFParagraph: Equatable {
    let text: String
    let rect: CGRect
    let heading: Bool
}

enum LocalPDFBlockID {
    static let stride = 4096
    static func make(page: Int, ordinal: Int) -> Int { page * stride + ordinal }
    static func page(_ id: Int) -> Int { max(0, id / stride) }
}

/// Pure layout heuristics shared by text extraction, OCR and the paged splitter.
enum LocalPDFReflowPolicy {
    static func readingOrder(_ lines: [LocalPDFLine]) -> [LocalPDFLine] {
        let cleaned = lines.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            $0.rect.midY.isFinite && $0.rect.midX.isFinite && $0.rect.height.isFinite && !$0.rect.isEmpty
        }
        let sorted = cleaned.sorted {
            let a = Int(($0.rect.midY * 125).rounded()), b = Int(($1.rect.midY * 125).rounded())
            if a == b { return $0.rect.minX < $1.rect.minX }
            return a > b
        }
        let left = sorted.filter { $0.rect.maxX < 0.51 }
        let right = sorted.filter { $0.rect.minX > 0.49 }
        // Split only unmistakable columns. A centered heading stays above them.
        if left.count >= 4, right.count >= 4,
           left.count + right.count >= sorted.count - 2,
           let top = (left + right).map({ $0.rect.midY }).max(),
           let bottom = (left + right).map({ $0.rect.midY }).min() {
            let other = sorted.filter { !left.contains($0) && !right.contains($0) }
            if other.allSatisfy({ $0.rect.midY > top || $0.rect.midY < bottom }) {
                return other.filter { $0.rect.midY > top } + left + right + other.filter { $0.rect.midY < bottom }
            }
        }
        return sorted
    }

    static func paragraphs(_ lines: [LocalPDFLine]) -> [LocalPDFParagraph] {
        let ordered = readingOrder(lines)
        let heights = ordered.map(\.rect.height).filter { $0 > 0 }.sorted()
        let normal = heights.isEmpty ? 0.018 : heights[heights.count / 2]
        var result = [LocalPDFParagraph]()
        var text = ""
        var rect = CGRect.null
        var previous: LocalPDFLine?
        var heading = false
        func flush() {
            if !text.isEmpty { result.append(LocalPDFParagraph(text: text, rect: rect, heading: heading)) }
            text = ""; rect = .null; previous = nil; heading = false
        }
        for item in ordered {
            let value = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let isHeading = item.rect.height > normal * 1.35 && value.count < 150
            if let prev = previous {
                let gap = prev.rect.minY - item.rect.maxY
                let newColumn = item.rect.midY > prev.rect.midY + normal * 2
                let indent = item.rect.minX > prev.rect.minX + 0.035
                if gap > normal * 0.65 || newColumn || indent || heading || isHeading { flush() }
            }
            if text.isEmpty { text = value; heading = isHeading }
            else if text.last == "\u{00AD}" { text.removeLast(); text += value }
            else if text.last == "-", value.first?.isLowercase == true { text += value }
            else { text += " " + value }
            rect = rect.union(item.rect)
            previous = item
        }
        flush()
        return result
    }

    /// Intervals in normalized top-to-bottom coordinates. Cut at white row bands
    /// when possible; overlapping fallback preserves lines or artwork spanning a cut.
    static func slices(rowInk: [Int], preferredHeight: CGFloat) -> [ClosedRange<CGFloat>] {
        guard rowInk.count > 2, preferredHeight.isFinite, preferredHeight > 0 else { return [0...1] }
        let h = min(1, max(0.18, preferredHeight))
        if h >= 0.97 { return [0...1] }
        let count = rowInk.count
        var result = [ClosedRange<CGFloat>]()
        var start: CGFloat = 0
        while start < 0.999 && result.count < 16 {
            if 1 - start <= h * 1.12 { result.append(start...1); break }
            let ideal = start + h
            let low = max(Int((start + h * 0.72) * CGFloat(count)), 1)
            let high = min(count - 2, Int((start + h * 1.08) * CGFloat(count)))
            var cut = ideal
            var clean = false
            if low <= high {
                var best: Int? = nil
                var distance: CGFloat = .greatestFiniteMagnitude
                let rows = CGFloat(count)
                let rowsToCheck: ClosedRange<Int> = low...high
                for row in rowsToCheck {
                    if rowInk[row - 1] != 0 { continue }
                    if rowInk[row] != 0 { continue }
                    if rowInk[row + 1] != 0 { continue }
                    let fraction: CGFloat = CGFloat(row) / rows
                    let difference: CGFloat = abs(fraction - ideal)
                    if difference < distance {
                        best = row
                        distance = difference
                    }
                }
                if let bestRow = best {
                    cut = CGFloat(bestRow) / rows
                    clean = true
                }
            }
            let end = min(1, cut + (clean ? 0 : 0.035))
            result.append(start...end)
            let next = cut - (clean ? 0 : 0.035)
            guard next > start + 0.06 else { result.append(start...1); break }
            start = next
        }
        if let last = result.last, last.upperBound < 1 { result.append(last.upperBound...1) }
        return result
    }
}
