import Foundation
import CoreGraphics

enum NovelScrollTarget: Hashable {
    case top
    case block(Int)
    case end
}

enum NovelPageSpan: Equatable {
    case text(start: Int, end: Int)
    case illustration(Int)
}

struct NovelSourceSpan: Equatable {
    let blockID: Int
    let start: Int
    let length: Int
    let illustration: Bool
}

struct NovelAnchorPolicy {
    static func legacy(_ position: ReadPos) -> NovelReadingAnchor {
        if let anchor = position.novelAnchor { return anchor }
        if position.p > 0 { return .textOffset(position.p) }
        if position.b > 0 { return .block(position.b) }
        return .start
    }

    static func anchor(at index: Int, pages: [NovelPageSpan]) -> NovelReadingAnchor {
        guard index >= 0 else { return .start }
        guard pages.indices.contains(index) else { return pages.isEmpty ? .start : .end }
        switch pages[index] {
        case .text(let start, _): return .textOffset(start)
        case .illustration(let id): return .illustration(id)
        }
    }

    static func page(for anchor: NovelReadingAnchor, pages: [NovelPageSpan], blocks: [NovelSourceSpan]) -> Int {
        guard !pages.isEmpty else { return 0 }
        switch anchor {
        case .start: return 0
        case .end: return pages.count
        case .illustration(let id):
            return pages.firstIndex(of: .illustration(id)) ?? 0
        case .block(let id):
            guard let block = blocks.first(where: { $0.blockID == id }) else { return 0 }
            return page(for: block.illustration ? .illustration(id) : .textOffset(block.start), pages: pages, blocks: blocks)
        case .textOffset(let offset):
            var last: Int?
            for (i, span) in pages.enumerated() {
                guard case .text(let start, let end) = span else { continue }
                if offset < end { return i } // includes a removed leading newline
                if start < end { last = i }
            }
            return last ?? 0
        }
    }

    static func scrollTarget(for anchor: NovelReadingAnchor, blocks: [NovelSourceSpan]) -> NovelScrollTarget {
        switch anchor {
        case .start: return .top
        case .end: return .end
        case .block(let id), .illustration(let id):
            return blocks.contains(where: { $0.blockID == id }) ? .block(id) : .top
        case .textOffset(let offset):
            var last: Int?
            for span in blocks where !span.illustration {
                if offset < span.start { return last.map { .block($0) } ?? .top }
                if offset < span.start + span.length { return .block(span.blockID) }
                last = span.blockID
            }
            return last.map { .block($0) } ?? .top
        }
    }

    static func anchor(for target: NovelScrollTarget, blocks: [NovelSourceSpan]) -> NovelReadingAnchor {
        switch target {
        case .top: return .start
        case .end: return .end
        case .block(let id):
            return blocks.first(where: { $0.blockID == id })?.illustration == true ? .illustration(id) : .block(id)
        }
    }

    static func legacyFields(for anchor: NovelReadingAnchor, blocks: [NovelSourceSpan]) -> (offset: Int, block: Int) {
        let target = scrollTarget(for: anchor, blocks: blocks)
        let block: NovelSourceSpan?
        switch target {
        case .top: block = nil
        case .end: block = blocks.last
        case .block(let id): block = blocks.first { $0.blockID == id }
        }
        let offset: Int
        if case .textOffset(let value) = anchor { offset = max(0, value) }
        else { offset = block?.start ?? 0 }
        return (offset, block?.blockID ?? 0)
    }

    /// The first actual on-screen element, not a LazyVStack prefetch/onAppear.
    /// Detect the end only when the scroll content's real footer reaches the bottom.
    static func visibleTarget(frames: [NovelScrollTarget: CGRect], viewportHeight: CGFloat) -> NovelScrollTarget? {
        guard viewportHeight > 0 else { return nil }
        if let end = frames[.end], abs(end.maxY - viewportHeight) <= 3,
           end.minY < viewportHeight, (frames[.top]?.maxY ?? 0) <= 0 { return .end }
        return frames
            .filter { $0.key != .end && $0.value.maxY > 0 && $0.value.minY < viewportHeight }
            .min { a, b in a.value.minY < b.value.minY }?.key
    }
}

/// A delayed load/restore can only update the chapter that actually started it.
struct NovelChapterEpoch: Equatable {
    let generation: Int
    let chapterID: Int

    func matches(generation: Int, chapterID: Int?) -> Bool {
        self.generation == generation && self.chapterID == chapterID
    }
}
