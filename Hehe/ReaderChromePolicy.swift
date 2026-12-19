import Foundation

/// Pure policy, independent of SwiftUI/UIKit. Glass rendering remains system-owned.
struct ReaderChromePolicy {
    enum Surface: Equatable { case liquidGlass, material, opaque }

    let surface: Surface
    let increasedContrast: Bool

    init(nativeGlass: Bool, reduceTransparency: Bool, increasedContrast: Bool) {
        surface = reduceTransparency ? .opaque : (nativeGlass ? .liquidGlass : .material)
        self.increasedContrast = increasedContrast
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
