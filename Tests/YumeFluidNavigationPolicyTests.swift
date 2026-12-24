import Foundation

@main
struct YumeFluidNavigationPolicyTests {
    static func main() {
        var state = YumeFluidNavigationPolicy()
        let old = UUID(), fresh = UUID(), other = UUID()
        state.rootAppeared(platform: "manga", tab: 0, marker: old)
        let leavingManga = state.departure(platform: "manga", tab: 0, marker: old)!
        state.selectPlatform("anime")
        state.commit(leavingManga, activePlatform: "anime", selectedTab: 0)
        precondition(state.showsBar(platform: "anime", tab: 0), "old platform must not hide new bar")

        state.rootAppeared(platform: "anime", tab: 0, marker: fresh)
        let leavingAnime = state.departure(platform: "anime", tab: 0, marker: fresh)!
        state.commit(leavingAnime, activePlatform: "anime", selectedTab: 1)
        precondition(state.showsBar(platform: "anime", tab: 0), "tab change must not count as a push")
        state.commit(leavingAnime, activePlatform: "anime", selectedTab: 0)
        precondition(!state.showsBar(platform: "anime", tab: 0), "genuine same-tab push hides bar")
        state.rootAppeared(platform: "anime", tab: 0, marker: fresh)
        state.commit(leavingAnime, activePlatform: "anime", selectedTab: 0)
        precondition(state.showsBar(platform: "anime", tab: 0), "returned root must beat queued disappearance")

        state.rootAppeared(platform: "anime", tab: 0, marker: other)
        precondition(state.departure(platform: "anime", tab: 0, marker: fresh) == nil, "replaced root marker must be rejected")
        let current = state.departure(platform: "anime", tab: 0, marker: other)!
        state.selectPlatform("anime")
        state.commit(current, activePlatform: "anime", selectedTab: 0)
        precondition(!state.showsBar(platform: "anime", tab: 0), "duplicate platform notification must not discard current state")

        state.selectPlatform("manga")
        state.rootAppeared(platform: "manga", tab: 0, marker: old)
        state.commit(leavingManga, activePlatform: "manga", selectedTab: 0)
        precondition(state.showsBar(platform: "manga", tab: 0), "A-B-A must invalidate earlier visits even if marker repeats")
        precondition(state.showsBar(platform: "hentai", tab: 0), "new platform visible before first root appearance")
        state.rootAppeared(platform: "ranobe", tab: 4, marker: fresh)
        state.rootAppeared(platform: "ranobe", tab: 3, marker: other)
        let settings = state.departure(platform: "ranobe", tab: 4, marker: fresh)!
        state.commit(settings, activePlatform: "ranobe", selectedTab: 4)
        precondition(!state.showsBar(platform: "ranobe", tab: 4))
        precondition(state.showsBar(platform: "ranobe", tab: 3), "unrelated tab unaffected")

        precondition(YumeFluidTabMetrics.barHeight == 54)
        precondition(YumeFluidTabMetrics.contentHeight >= 44)
        precondition(YumeFluidTabMetrics.index(at: -99, step: 70, count: 5) == 0)
        precondition(YumeFluidTabMetrics.index(at: 70, step: 70, count: 5) == 1)
        precondition(YumeFluidTabMetrics.index(at: 1000, step: 70, count: 5) == 4)
        precondition(YumeFluidTabMetrics.center(for: 4, step: 70, count: 5) == 315)
        precondition(YumeFluidTabMetrics.clampedCenter(0, step: 70, count: 5) == 35)
        precondition(YumeFluidTabMetrics.clampedCenter(999, step: 70, count: 5) == 315)
        print("Yume Fluid Glass navigation and metrics tests passed")
    }
}
