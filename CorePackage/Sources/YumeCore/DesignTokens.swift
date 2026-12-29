import Foundation

/// Shared semantic design decisions; native views own interaction and rendering.
public enum YumeDesignTokens {
    public enum Surface: Equatable { case liquidGlass, material, opaque }
    public static let accentDefault = "A87AFF"
    public static let touchTarget: Double = 44
    public static let mobileGutter: Double = 14
    public static let mobileSectionGap: Double = 22
    public static let mobilePanelRadius: Double = 20
    public static let desktopPanelRadius: Double = 16
    public static let posterRadius: Double = 14
    public static let gridGap: Double = 14
    public static let mediaControl: Double = 44
    public static let desktopCardGap: Double = 12

    public static func surface(nativeGlass: Bool, reduceTransparency: Bool, increasedContrast: Bool) -> Surface {
        if reduceTransparency || increasedContrast { return .opaque }
        return nativeGlass ? .liquidGlass : .material
    }
    /// Normalize for rendering, never rewrite the saved preference.
    public static func accent(_ raw: String?) -> String {
        var hex = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, hex.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return accentDefault }
        return hex.uppercased()
    }
    public static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func linear(_ channel: Double) -> Double {
            let v = channel.isFinite ? min(max(channel, 0), 1) : 0
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    public static func luminance(hex: String) -> Double {
        let v = UInt32(accent(hex), radix: 16) ?? 0xA87AFF
        return luminance(Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255)
    }
    public static func darkInk(_ luminance: Double) -> Bool {
        let l = luminance.isFinite ? min(max(luminance, 0), 1) : 0
        return (l + 0.05) / 0.05 >= 1.05 / (l + 0.05)
    }
    public static func columns(width: Double, minimum: Double, gap: Double, maximum: Int) -> Int {
        let cap = max(1, min(64, maximum))
        guard width.isFinite, width > 0, minimum.isFinite, minimum > 0, gap.isFinite, gap >= 0 else { return 1 }
        let fitted = (width + gap) / (minimum + gap)
        guard fitted.isFinite else { return 1 }
        if fitted >= Double(cap) { return cap }
        return max(1, Int(fitted.rounded(.down)))
    }
    public static func mobileCatalogMinimum(accessibility: Bool) -> Double { accessibility ? 186 : 110 }
    public static func discoveryColumns(contentWidth: Double) -> Int {
        columns(width: contentWidth, minimum: 320, gap: desktopCardGap, maximum: 2)
    }
    public static func progress(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return min(max(value, 0), 1)
    }
}
