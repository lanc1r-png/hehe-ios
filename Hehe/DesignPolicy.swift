import Foundation
#if canImport(YumeCore)
import YumeCore
#endif

/// Shared dimensions in points. Minimums allow larger accessibility sizes.
enum YumeDesign {
    static let tabTopGap: CGFloat = 10

    /// Protect the clock as soon as the profile controls start scrolling underneath.
    static func profileShield(at y: CGFloat) -> Double {
        0.4 + 0.6 * Double(min(1, max(0, -y / control)))
    }

    static let gutter = CGFloat(YumeDesignTokens.mobileGutter)
    static let control = CGFloat(YumeDesignTokens.touchTarget)
    static let search: CGFloat = 48
    static let primary: CGFloat = 54
    static let sectionGap = CGFloat(YumeDesignTokens.mobileSectionGap)
    static let rowGap: CGFloat = 10
    static let panelRadius = CGFloat(YumeDesignTokens.mobilePanelRadius)
    static let posterRadius = CGFloat(YumeDesignTokens.posterRadius)
    static let gridGap = CGFloat(YumeDesignTokens.gridGap)
    static func catalogMinimum(accessibility: Bool) -> CGFloat { CGFloat(YumeDesignTokens.mobileCatalogMinimum(accessibility: accessibility)) }
    static func normalizedAccent(_ raw: String?) -> String { YumeDesignTokens.accent(raw) }
    static func progress(_ raw: Double?) -> Double? { YumeDesignTokens.progress(raw) }

    static func pressScale(pressed: Bool, reduceMotion: Bool) -> CGFloat {
        pressed && !reduceMotion ? 0.975 : 1
    }

    /// WCAG relative luminance in sRGB. Choose the higher contrast endpoint.
    static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        YumeDesignTokens.luminance(r, g, b)
    }

    static func darkInk(_ luminance: Double) -> Bool {
        YumeDesignTokens.darkInk(luminance)
    }
}
