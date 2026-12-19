import Foundation

/// Logical indices stay in source order. The end-of-chapter card is the last
/// logical index regardless of physical paging direction.
enum ReaderPagerMode: String {
    case slide, fade, book
    init(setting: String, reduceMotion: Bool) {
        let mode = Self(rawValue: setting) ?? .slide
        self = reduceMotion && mode == .book ? .fade : mode
    }
}

struct ReaderPagerState {
    enum Flight: Equatable {
        case interactive(origin: Int)
        case programmatic(target: Int)
    }
    private(set) var shown: Int
    private(set) var flight: Flight?

    init(shown: Int) { self.shown = shown }

    static func neighbor(of index: Int, forward: Bool, rtl: Bool, count: Int) -> Int? {
        guard count > 0, (0..<count).contains(index) else { return nil }
        let next = index + ((forward != rtl) ? 1 : -1)
        return (0..<count).contains(next) ? next : nil
    }

    static func forward(from: Int, to: Int, rtl: Bool) -> Bool { (to > from) != rtl }

    static func window(around index: Int, count: Int) -> [Int] {
        guard count > 0, (0..<count).contains(index) else { return [] }
        return Array(max(0, index - 1)...min(count - 1, index + 1))
    }

    mutating func beginInteractive() -> Bool {
        guard flight == nil else { return false }
        flight = .interactive(origin: shown)
        return true
    }

    /// The binding represents external navigation too (slider/bookmark/tap).
    /// A concurrent external selection wins over an older swipe.
    mutating func finishInteractive(actual: Int, completed: Bool, requested: Int) -> Int? {
        guard case let .interactive(origin) = flight else { return nil }
        flight = nil
        guard completed else { return nil }
        shown = actual
        return requested == origin && actual != origin ? actual : nil
    }

    mutating func beginProgrammatic(target: Int) -> Bool {
        guard flight == nil, target != shown else { return false }
        flight = .programmatic(target: target)
        return true
    }

    mutating func finishProgrammatic(actual: Int) {
        guard case .programmatic = flight else { return }
        shown = actual
        flight = nil
    }

    static func fadeProgress(displacement: CGFloat, forward: Bool, width: CGFloat) -> CGFloat {
        min(max((forward ? -displacement : displacement) / max(width, 1), 0), 1)
    }

    static func commitFade(displacement: CGFloat, velocity: CGFloat, forward: Bool) -> Bool {
        let sign: CGFloat = forward ? -1 : 1
        let travel = displacement * sign
        return travel >= 60 || (travel >= 18 && velocity * sign >= 450)
    }
}

/// Physical faces alternate in UIKit's forward order. Logical progress and
/// bookmarks refer exclusively to fronts, including the terminal card.
enum ReaderBookFace: Equatable {
    case front(Int)
    case back(Int)

    func neighbor(forward: Bool, rtl: Bool, count: Int) -> Self? {
        switch self {
        case .front(let index):
            guard let other = ReaderPagerState.neighbor(of: index, forward: forward, rtl: rtl, count: count) else { return nil }
            return .back(forward ? index : other)
        case .back(let index):
            guard (0..<count).contains(index) else { return nil }
            if !forward { return .front(index) }
            return ReaderPagerState.neighbor(of: index, forward: true, rtl: rtl, count: count).map { .front($0) }
        }
    }
}
