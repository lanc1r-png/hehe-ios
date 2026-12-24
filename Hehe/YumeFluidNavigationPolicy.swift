import Foundation

/// A root disappearing is not necessarily a navigation push. Tab selection, platform
/// replacement and an intervening root appearance invalidate a queued departure.
struct YumeFluidNavigationPolicy: Equatable {
    struct Departure: Equatable {
        let platform: String
        let tab: Int
        let marker: UUID
        let visit: UUID
    }

    private struct Root: Equatable {
        let marker: UUID
        let visit: UUID
        var pushed: Bool
    }

    private(set) var platform: String?
    private var roots: [Int: Root] = [:]

    mutating func selectPlatform(_ value: String) {
        guard platform != value else { return }
        platform = value
        roots.removeAll()
    }

    mutating func rootAppeared(platform value: String, tab: Int, marker: UUID, visit: UUID = UUID()) {
        selectPlatform(value)
        roots[tab] = Root(marker: marker, visit: visit, pushed: false)
    }

    func departure(platform value: String, tab: Int, marker: UUID) -> Departure? {
        guard platform == value, let root = roots[tab], root.marker == marker else { return nil }
        return Departure(platform: value, tab: tab, marker: marker, visit: root.visit)
    }

    mutating func commit(_ event: Departure, activePlatform: String, selectedTab: Int) {
        guard platform == activePlatform, event.platform == activePlatform,
              event.tab == selectedTab, let root = roots[event.tab],
              root.marker == event.marker, root.visit == event.visit, !root.pushed else { return }
        roots[event.tab]?.pushed = true
    }

    func showsBar(platform value: String, tab: Int) -> Bool {
        guard platform == value else { return true }
        return roots[tab]?.pushed != true
    }
}

enum YumeFluidTabMetrics {
    static let contentHeight: CGFloat = 48
    static let verticalPadding: CGFloat = 3
    static let bottomPadding: CGFloat = 2
    static let barHeight = contentHeight + 2 * verticalPadding

    static func index(at x: CGFloat, step: CGFloat, count: Int) -> Int {
        guard count > 0, step > 0, x.isFinite, step.isFinite else { return 0 }
        return Int(min(CGFloat(count - 1), max(0, floor(x / step))))
    }

    static func center(for index: Int, step: CGFloat, count: Int) -> CGFloat {
        guard count > 0, step.isFinite, step > 0 else { return 0 }
        return (CGFloat(max(0, min(count - 1, index))) + 0.5) * step
    }

    static func clampedCenter(_ x: CGFloat, step: CGFloat, count: Int) -> CGFloat {
        guard count > 0, step.isFinite, step > 0, x.isFinite else { return 0 }
        return max(step / 2, min(step * (CGFloat(count) - 0.5), x))
    }
}
