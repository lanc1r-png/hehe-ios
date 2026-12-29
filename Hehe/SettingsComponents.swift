import SwiftUI

struct SettingsSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: YumeDesign.panelRadius, style: .continuous)
        content
            .background(scheme == .dark ? Color(hex: "1C1C22") : Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                if contrast == .increased {
                    shape.stroke(Color.primary.opacity(0.35), lineWidth: 1).allowsHitTesting(false)
                }
            }
    }
}

struct SettingsBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        ZStack(alignment: .top) {
            (scheme == .dark ? Color(hex: "101014") : Color(uiColor: .systemGroupedBackground))
            if !opaque && contrast != .increased {
                LinearGradient(colors: [Theme.accent.opacity(scheme == .dark ? 0.15 : 0.08), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 270)
            }
        }.ignoresSafeArea()
    }
}

struct SettingsCategoryRow: View {
    let category: SettingsCategory
    let value: String?
    var valueColor: Color = .secondary
    @Environment(\.dynamicTypeSize) private var type

    private var title: some View {
        Text(category.rawValue).font(.body).foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        NavigationLink(value: category) {
            HStack(spacing: 12) {
                SettingsIcon(name: category.symbol)
                if let value {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            title.fixedSize()
                            Spacer(minLength: 0)
                            Text(value).font(.subheadline).foregroundStyle(valueColor).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            title
                            Text(value).font(.subheadline).foregroundStyle(valueColor)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    title
                    Spacer(minLength: 0)
                }
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, type.isAccessibilitySize ? 12 : 7)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(category.rawValue)
        .accessibilityValue(value ?? "")
    }
}

struct SettingsSearchField: View {
    @Binding var query: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.primary.opacity(0.74)).accessibilityHidden(true)
            TextField("Поиск по настройкам", text: $query, prompt: Text("Поиск по настройкам").foregroundColor(.primary.opacity(0.64)))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focused).submitLabel(.search).onSubmit { focused = false }
            if !query.isEmpty {
                Button { query = ""; focused = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.leading, 16).padding(.trailing, 4)
        .frame(minHeight: 46)
        .glassCapsule()
    }
}

extension Color {
    // Preserve the saved hue. Adjust the symbol only if it blends with the tinted surface.
    func settingsInk(dark: Bool, increased: Bool) -> Color {
        let color = UIColor(self)
        let base = dark ? UIColor(Color(hex: "1C1C22")) : UIColor.white
        let backdrop = Theme.mix(base, color, 0.18)
        func luminance(_ value: UIColor) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            value.getRed(&r, green: &g, blue: &b, alpha: &a)
            return YumeDesign.luminance(Double(r), Double(g), Double(b))
        }
        let bg = luminance(backdrop)
        let end: UIColor = dark ? .white : .black
        for step in 0...10 {
            let trial = step == 0 ? color : Theme.mix(color, end, CGFloat(step) / 10)
            let fg = luminance(trial)
            if (max(bg, fg) + 0.05) / (min(bg, fg) + 0.05) >= (increased ? 4.5 : 3.0) {
                return Color(uiColor: trial)
            }
        }
        return Color(uiColor: end)
    }
}

struct SettingsIcon: View {
    let name: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .body) private var glyph: CGFloat = 17
    var body: some View {
        let accent = Theme.accent
        Image(systemName: name)
            .font(.system(size: min(20, glyph), weight: .semibold))
            .foregroundStyle(accent.settingsInk(dark: scheme == .dark, increased: contrast == .increased))
            .frame(width: 30, height: 30)
            .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension View {
    @ViewBuilder func settingsTitleStyle() -> some View {
        if #available(iOS 17.0, *) {
            self.toolbarTitleDisplayMode(.inlineLarge)
        } else {
            self.navigationBarTitleDisplayMode(.large)
        }
    }
}
