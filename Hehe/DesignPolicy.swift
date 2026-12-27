import Foundation

/// Shared dimensions in points. Minimums allow larger accessibility sizes.
enum YumeDesign {
    static let tabTopGap: CGFloat = 10

    /// Protect the clock as soon as the profile controls start scrolling underneath.
    static func profileShield(at y: CGFloat) -> Double {
        0.4 + 0.6 * Double(min(1, max(0, -y / control)))
    }

    static let gutter: CGFloat = 14
    static let control: CGFloat = 44
    static let search: CGFloat = 48
    static let primary: CGFloat = 54
    static let sectionGap: CGFloat = 22
    static let rowGap: CGFloat = 10
    static let panelRadius: CGFloat = 20

    static func pressScale(pressed: Bool, reduceMotion: Bool) -> CGFloat {
        pressed && !reduceMotion ? 0.975 : 1
    }

    /// WCAG relative luminance in sRGB. Choose the higher contrast endpoint.
    static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func linear(_ channel: Double) -> Double {
            let value = min(1, max(0, channel))
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    static func darkInk(_ luminance: Double) -> Bool {
        (luminance + 0.05) / 0.05 >= 1.05 / (luminance + 0.05)
    }
}
