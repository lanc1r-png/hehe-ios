import SwiftUI

struct SettingsSurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 21, style: .continuous)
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
    var body: some View {
        ZStack(alignment: .top) {
            (scheme == .dark ? Color(hex: "101014") : Color(uiColor: .systemGroupedBackground))
            if !opaque {
                LinearGradient(colors: [Theme.accent.opacity(scheme == .dark ? 0.11 : 0.06), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 270)
            }
        }.ignoresSafeArea()
    }
}

struct SettingsCategoryRow: View {
    let category: SettingsCategory
    let value: String?
    let expanded: Bool
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .body) private var glyph: CGFloat = 17

    private var title: some View {
        Text(category.rawValue).font(.body).foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: category.symbol)
                    .font(.system(size: min(20, glyph), weight: .medium))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 30, height: 30)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                if let value {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            title.fixedSize()
                            Spacer(minLength: 0)
                            Text(value).font(.subheadline).foregroundStyle(.secondary).fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            title
                            Text(value).font(.subheadline).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    title
                    Spacer(minLength: 0)
                }
                Image(systemName: expanded ? "chevron.down" : "chevron.forward")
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
        .accessibilityValue([value, expanded ? "Развёрнуто" : "Свёрнуто"].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(expanded ? "Свернуть настройки" : "Показать настройки")
    }
}

struct SettingsSearchField: View {
    @Binding var query: String
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Поиск по настройкам", text: $query)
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
