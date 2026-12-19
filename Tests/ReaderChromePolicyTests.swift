@main
struct ReaderChromePolicyTests {
    static func main() {
        for native in [false, true] {
            for reduce in [false, true] {
                for highContrast in [false, true] {
                    let p = ReaderChromePolicy(nativeGlass: native, reduceTransparency: reduce,
                                               increasedContrast: highContrast)
                    if reduce {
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
        print("ReaderChromePolicyTests passed")
    }
}
