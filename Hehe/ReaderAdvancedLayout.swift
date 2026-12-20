import Foundation
import CoreGraphics

/// A render slot may contain one or two original pages. Unknown and wide
/// images are conservative singletons; no inferred crop or mirrored bitmap.
struct ReaderSpreadPlan {
    let slots: [[Int]]
    private let lookup: [Int]

    init(ratios: [CGFloat], enabled: Bool) {
        var groups: [[Int]] = []
        var indices: [Int] = []
        var i = 0
        func portrait(_ index: Int) -> Bool {
            ratios.indices.contains(index) && ratios[index].isFinite && ratios[index] >= 1.15
        }
        while i < ratios.count {
            let pair = enabled && i > 0 && portrait(i) && portrait(i + 1)
            let group = pair ? [i, i + 1] : [i]
            indices.append(contentsOf: Array(repeating: groups.count, count: group.count))
            groups.append(group)
            i += group.count
        }
        slots = groups
        lookup = indices
    }

    var terminal: Int { slots.count }
    func slot(for source: Int) -> Int {
        guard !lookup.isEmpty else { return 0 }
        if source >= lookup.count { return terminal }
        return lookup[max(0, source)]
    }
    func source(for slot: Int) -> Int {
        if slot >= terminal { return lookup.count }
        return slots.isEmpty ? 0 : slots[max(0, slot)][0]
    }
    func sources(at source: Int) -> [Int] {
        let i = slot(for: source)
        return slots.indices.contains(i) ? slots[i] : []
    }
}

/// A flat strip render position is temporary. Keep the chapter and
/// original source index independent of the window's changing array offsets.
struct ReaderStripKey: Hashable {
    let chapterID: Int
    let sourceIndex: Int
}

enum ReaderChapterWindow {
    static func indices(active: Int, available: Set<Int>, count: Int, includeNext: Bool = true) -> [Int] {
        guard (0..<count).contains(active) else { return [] }
        var result = [active]
        if active > 0 && available.contains(active - 1) { result.insert(active - 1, at: 0) }
        if includeNext && active + 1 < count && available.contains(active + 1) { result.append(active + 1) }
        return result
    }

    static func rebase(_ anchor: ReaderStripGeometry.Anchor, old: [ReaderStripKey], new: [ReaderStripKey],
                       fallback: MangaStripPosition) -> ReaderStripGeometry.Anchor {
        switch anchor {
        case .page(let pos):
            guard old.indices.contains(pos.page), let index = new.firstIndex(of: old[pos.page]) else { return .page(fallback) }
            return .page(.init(page: index, fraction: pos.fraction))
        case .end(let fraction):
            guard let last = old.last, let newIndex = new.firstIndex(of: last) else { return .page(fallback) }
            if newIndex == new.count - 1 { return .end(fraction) }
            return .page(.init(page: newIndex, fraction: 0.999))
        }
    }
}


// A retry of the same chapter is also a new request. An async completion
// may only update the reader if both the source and generation still match.
struct ReaderChapterLoadToken: Equatable {
    let epoch: Int
    let chapterID: Int

    func matches(epoch: Int, chapterID: Int?) -> Bool {
        self.epoch == epoch && self.chapterID == chapterID
    }
}
