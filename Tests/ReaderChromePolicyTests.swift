@main
struct ReaderChromePolicyTests {
    static func main() {
        precondition(ReaderChromePolicy.pageIndex(" 1 ", count: 51) == 0)
        precondition(ReaderChromePolicy.pageIndex("51", count: 51) == 50)
        precondition(ReaderChromePolicy.pageIndex("1", count: 0) == nil)
        for input in ["0", "-1", "52", "1.5", "", "2a", String(repeating: "9", count: 80)] {
            precondition(ReaderChromePolicy.pageIndex(input, count: 51) == nil)
        }
        for native in [false, true] {
            for reduce in [false, true] {
                for highContrast in [false, true] {
                    let p = ReaderChromePolicy(nativeGlass: native, reduceTransparency: reduce,
                                               increasedContrast: highContrast)
                    if reduce || highContrast {
                        precondition(p.surface == .opaque && p.legacyNeutralOpacity == 0)
                    } else if native {
                        precondition(p.surface == .liquidGlass && p.legacyNeutralOpacity == 0)
                        precondition(p.edgeOpacity == 0 && p.edgeWidth == 0)
                    } else {
                        precondition(p.surface == .material && p.legacyNeutralOpacity > 0 && p.legacyNeutralOpacity < 0.5)
                    }
                    if p.surface != .liquidGlass {
                        precondition(p.edgeOpacity == (highContrast ? 0.42 : 0.22))
                        precondition(p.edgeWidth == (highContrast ? 1 : 0.5))
                    }
                }
            }
        }
        func progress(_ enabled: Bool = true, _ hidden: Bool = true, _ ready: Bool = true,
                      _ index: Int = 4, _ count: Int = 20) -> Int? {
            ReaderChromePolicy.hiddenProgressPage(enabled: enabled, chromeHidden: hidden, chapterReady: ready,
                                                 index: index, count: count)
        }
        precondition(progress() == 5)
        precondition(progress(false) == nil)
        precondition(progress(true, false) == nil)
        precondition(progress(true, true, false) == nil)
        precondition(progress(true, true, true, 0, 0) == nil)
        precondition(progress(true, true, true, -1, 20) == 1)
        precondition(progress(true, true, true, 20, 20) == 20)
        precondition(progress(true, true, true, 0, 1) == 1)
        print("ReaderChromePolicyTests passed")
    }
}
