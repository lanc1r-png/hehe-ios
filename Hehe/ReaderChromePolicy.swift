import Foundation
#if canImport(YumeCore)
import YumeCore
#endif

/// Pure policy, independent of SwiftUI/UIKit. Glass rendering remains system-owned.
struct ReaderChromePolicy {
    typealias Surface = YumeDesignTokens.Surface

    let surface: Surface
    let increasedContrast: Bool

    init(nativeGlass: Bool, reduceTransparency: Bool, increasedContrast: Bool) {
        surface = YumeDesignTokens.surface(nativeGlass: nativeGlass, reduceTransparency: reduceTransparency, increasedContrast: increasedContrast)
        self.increasedContrast = increasedContrast
    }

    /// One-based chapter-local readout, only with hidden chrome and the current chapter ready.
    /// Clamp transient pager/end-card indices; the counter never changes reading position.
    static func hiddenProgressPage(enabled: Bool, chromeHidden: Bool, chapterReady: Bool,
                                   index: Int, count: Int) -> Int? {
        guard enabled, chromeHidden, chapterReady, count > 0 else { return nil }
        return min(max(index, 0), count - 1) + 1
    }

    static func pageIndex(_ input: String, count: Int) -> Int? {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard count > 0, term.allSatisfy({ $0.isNumber }),
              let value = Int(term), value > 0, value <= count else { return nil }
        return value - 1
    }

    // Only the legacy material receives a light, neutral backing.
    var legacyNeutralOpacity: Double { surface == .material ? 0.20 : 0 }
    var edgeOpacity: Double {
        guard surface != .liquidGlass else { return 0 }
        return increasedContrast ? 0.42 : 0.22
    }
    var edgeWidth: CGFloat {
        guard surface != .liquidGlass else { return 0 }
        return increasedContrast ? 1 : 0.5
    }
}
