import SwiftUI
import UIKit

// MARK: - Тема и общие элементы дизайна

enum Theme {
    static let defaultAccentHex = YumeDesign.normalizedAccent(nil)
    /// Акцентный цвет берётся из настроек и меняется на лету.
    private static var darkLabel = false
    private static var cachedActionEnd = Color(hex: defaultAccentHex)
    private static var cachedHex = ""
    private static var cachedColor = Color(hex: defaultAccentHex)
    private static var cachedSecondary = Color(hex: defaultAccentHex)
    private static var dirty = true
    private static let observer: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in Theme.dirty = true }

    /// Второй цвет фона: тот же акцент, сдвинутый по оттенку. Меняется вместе с акцентом.
    private static func shifted(_ hex: String) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(Color(hex: hex)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let nh = (h + 0.07).truncatingRemainder(dividingBy: 1)
        return Color(hue: Double(nh), saturation: Double(s), brightness: Double(b))
    }

    private static func refresh() {
        _ = observer
        let hex = YumeDesign.normalizedAccent(UserDefaults.standard.string(forKey: "accent.hex"))
        guard dirty || hex != cachedHex else { return }
        dirty = false
        if hex != cachedHex {
            cachedHex = hex
            cachedColor = Color(hex: hex)
            cachedSecondary = shifted(hex)
            rebuildPalette(UIColor(Color(hex: hex)))
        }
    }

    /// Смешивает два цвета: t = доля второго.
    static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    private static var cachedBase = Color(uiColor: .systemBackground)
    private static var cachedCard = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.08) : UIColor(white: 0, alpha: 0.06) })
    private static var cachedChip = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.10) : UIColor(white: 0, alpha: 0.08) })
    /// «Серый с оттенком акцента» — для неактивных иконок и подписей
    private(set) static var mutedUI: UIColor = .secondaryLabel

    /// Палитра из акцента: светлый фон — белый с 5% акцента, тёмный — почти чёрный с оттенком акцента,
    /// плашки и чипы в светлой теме — с лёгким оттенком акцента вместо серого.
    private static func rebuildPalette(_ acc: UIColor) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        acc.getRed(&r, green: &g, blue: &b, alpha: &a)
        darkLabel = YumeDesign.darkInk(YumeDesign.luminance(Double(r), Double(g), Double(b)))
        // Shift toward the opposite of the label. Every channel moves in
        // the same direction, so the gradient never loses text contrast.
        cachedActionEnd = Color(uiColor: mix(acc, darkLabel ? .white : .black, 0.15))
        let lightBase = mix(.white, acc, 0.05)
        let darkBase = mix(UIColor(red: 0.04, green: 0.035, blue: 0.06, alpha: 1), acc, 0.07)
        cachedBase = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkBase : lightBase })
        let lightCard = acc.withAlphaComponent(0.07)
        cachedCard = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.08) : lightCard })
        let lightChip = acc.withAlphaComponent(0.11)
        cachedChip = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.10) : lightChip })
        let lightMuted = mix(UIColor(white: 0.45, alpha: 1), acc, 0.25)
        mutedUI = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.55) : lightMuted }
    }

    static var accent2: Color { refresh(); return cachedSecondary }

    /// Цвета, которые сами подстраиваются под светлую и тёмную тему.
    static var card: Color { refresh(); return cachedCard }
    static var chip: Color { refresh(); return cachedChip }
    static var base: Color { refresh(); return cachedBase }
    static var muted: Color { refresh(); return Color(uiColor: mutedUI) }

    static var accent: Color { refresh(); return cachedColor }

    static var onAccent: Color { refresh(); return darkLabel ? .black : .white }
    static var actionEnd: Color { refresh(); return cachedActionEnd }
}

extension Color {
    init(hex: String) {
        let t = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: t).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255,
                  green: Double((v >> 8) & 255) / 255,
                  blue: Double(v & 255) / 255)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            // светлая: белый с 5% акцента; тёмная: почти чёрный с оттенком акцента (не чистый чёрный)
            Theme.base
            if !opaque && contrast != .increased {
                RadialGradient(colors: [Theme.accent.opacity(dark ? 0.21 : 0.10), .clear],
                               center: UnitPoint(x: 0.05, y: 0), startRadius: 10, endRadius: 380)
                RadialGradient(colors: [Theme.accent2.opacity(dark ? 0.12 : 0.07), .clear],
                               center: UnitPoint(x: 1, y: 0.18), startRadius: 10, endRadius: 340)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button { Haptics.select(); action() } label: {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Theme.onAccent : Color.primary)
                .frame(minHeight: YumeDesign.control)
                .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.chip), in: Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Pill: View {
    let icon: String
    let text: String
    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.chip, in: Capsule())
    }
}

// MARK: - Страница тайтла: общие детали оформления
struct TitleMetadataLabel: View {
    let icon: String
    let text: String
    var tint: Color? = nil
    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: icon).foregroundStyle(tint ?? Color.secondary)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.primary)
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
    }
}

struct PrimaryActionButton: View {
    let icon: String
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.headline)
                Text(title).font(.headline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: YumeDesign.primary)
            .background(LinearGradient(colors: [Theme.accent, Theme.actionEnd], startPoint: .leading, endPoint: .trailing),
                        in: Capsule())
            .shadow(color: Theme.accent.opacity(0.15), radius: 6, y: 3)
        }
        .buttonStyle(.pressable)
    }
}

struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let reduced = reduceMotion
        configuration.label
            .scaleEffect(YumeDesign.pressScale(pressed: configuration.isPressed, reduceMotion: reduced))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

struct SectionHeader: View {
    let title: String
    var action: (() -> Void)? = nil
    var actionTitle: String? = nil

    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize && actionTitle != nil
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            if let action, actionTitle == nil {
                Button(action: action) {
                    HStack(spacing: 6) {
                        heading
                        Image(systemName: "chevron.forward")
                            .font(.footnote.bold()).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: YumeDesign.control)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(.isHeader)
            } else {
                heading.accessibilityAddTraits(.isHeader)
            }
            if !type.isAccessibilitySize || actionTitle == nil { Spacer(minLength: 0) }
            if let action, let actionTitle {
                Button(action: action) {
                    Text(actionTitle).font(.subheadline.weight(.semibold))
                        .frame(minWidth: YumeDesign.control, minHeight: YumeDesign.control)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(actionTitle) · \(title)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, YumeDesign.gutter)
    }

    private var heading: some View {
        Text(title).font(.title3.bold()).foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ProfileStatStyle: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }
}

private struct ControlSurface<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder func body(content: Content) -> some View {
        if opaque || contrast == .increased {
            content.background(Color(uiColor: .secondarySystemBackground), in: shape)
                .overlay(shape.stroke(Color.primary.opacity(contrast == .increased ? 0.45 : 0.16),
                                      lineWidth: 1).allowsHitTesting(false))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}

extension View {
    func glassShape<S: Shape>(_ shape: S) -> some View {
        modifier(ControlSurface(shape: shape))
    }

    func glassCapsule() -> some View { glassShape(Capsule()) }

    func yumeCircleControl() -> some View {
        self.foregroundStyle(.primary)
            .frame(width: YumeDesign.control, height: YumeDesign.control)
            .contentShape(Circle())
            .glassShape(Circle())
    }

    func yumePanel() -> some View { modifier(YumePanelSurface()) }
    func yumeAdaptivePicker() -> some View { modifier(YumeAdaptivePickerStyle()) }
    func yumeCardTitleLimit() -> some View { modifier(YumeCardTitleLimit()) }
}

private struct YumePanelSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: YumeDesign.panelRadius, style: .continuous)
        content.background(opaque || contrast == .increased
            ? Color(uiColor: .secondarySystemGroupedBackground) : Theme.card, in: shape)
            .overlay {
                shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.35 : 0.08), lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct YumeAdaptivePickerStyle: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    @ViewBuilder func body(content: Content) -> some View {
        if type >= .xxLarge { content.pickerStyle(.menu) }
        else { content.pickerStyle(.segmented) }
    }
}

private struct YumeCardTitleLimit: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    @ViewBuilder func body(content: Content) -> some View {
        if type.isAccessibilitySize { content.lineLimit(nil) }
        else { content.lineLimit(2, reservesSpace: true) }
    }
}
