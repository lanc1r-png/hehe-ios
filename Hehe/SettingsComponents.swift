import SwiftUI
import YumeCore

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

private struct SettingsPreviewAccentKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    var settingsPreviewAccent: Color? {
        get { self[SettingsPreviewAccentKey.self] }
        set { self[SettingsPreviewAccentKey.self] = newValue }
    }
}

struct SettingsBackdrop: View {
    @Environment(\.settingsPreviewAccent) private var previewAccent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    var body: some View {
        ZStack(alignment: .top) {
            (scheme == .dark ? Color(hex: "101014") : Color(uiColor: .systemGroupedBackground))
            if !opaque && contrast != .increased {
                LinearGradient(colors: [(previewAccent ?? Theme.accent).opacity(scheme == .dark ? 0.15 : 0.08), .clear],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 270)
            }
        }.ignoresSafeArea()
    }
}

struct SettingsCategoryRow: View {
    let category: SettingsCategory
    let value: String?
    var displayTitle: String? = nil
    var valueColor: Color = .secondary
    @Environment(\.dynamicTypeSize) private var type

    private var title: some View {
        Text(displayTitle ?? category.rawValue).font(.body).foregroundStyle(.primary)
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
        .accessibilityLabel(displayTitle ?? category.rawValue)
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
    @Environment(\.settingsPreviewAccent) private var previewAccent
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .body) private var glyph: CGFloat = 17
    var body: some View {
        let accent = previewAccent ?? Theme.accent
        Image(systemName: name)
            .font(.system(size: min(20, glyph), weight: .semibold))
            .foregroundStyle(accent.settingsInk(dark: scheme == .dark, increased: contrast == .increased))
            .frame(width: 30, height: 30)
            .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension View {
    func settingsTitleStyle() -> some View {
        // The native navigation bar collapses the large title during scrolling.
        // On iOS 26 it uses its own Liquid Glass scroll-edge appearance.
        navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.automatic, for: .navigationBar)
    }
}

/// Read-only preview of the same sync state as the ecosystem hub. The transport
/// knows remote file IDs, not device names, model, presence or connection status.
@MainActor
struct SettingsEcosystemOverview: View {
    @ObservedObject private var sync = EcosystemSync.shared
    @ObservedObject private var auth = AuthStore.shared
    @Environment(\.settingsPreviewAccent) private var previewAccent
    @Environment(\.dynamicTypeSize) private var type

    private var accent: Color { previewAccent ?? Theme.accent }

    private func device(_ title: String, detail: String, icon: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.title2.weight(.medium))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        NavigationLink(value: SettingsCategory.ecosystem) {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let permitted = sync.readableScope
                let status = HubChannelStatus.resolve(configured: sync.enabled, enabled: sync.enabled,
                    permitted: permitted, busy: sync.busy, mediaActive: sync.mediaActive,
                    failed: sync.hubFailed, lastSuccess: sync.lastSuccess, now: context.date)
                let scanned = permitted && sync.deviceScanAt != nil
                let remoteCount = scanned ? sync.deviceFiles.count : 0
                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 12) {
                        SettingsIcon(name: "arrow.triangle.2.circlepath")
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Экосистема Yume").font(.headline)
                            Text("Синхронизация и интеграции").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    Divider()
                    let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        device("Этот iPhone", detail: "Текущее устройство", icon: "iphone")
                        Image(systemName: "arrow.left.arrow.right").foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        device("Другие устройства", detail: scanned ? "Найдено файлов: \(remoteCount)" : "Не проверены",
                               icon: "rectangle.on.rectangle")
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        SwiftUI.Label(status.title, systemImage: status == .ready ? "checkmark.circle" :
                              status == .failed ? "exclamationmark.triangle" : "clock")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(status == .failed ? Color.orange : Color.primary)
                        if permitted, let last = sync.lastSuccess {
                            Text("Последний обмен · " + last.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .foregroundStyle(.primary)
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .modifier(SettingsSurface())
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Открыть настройки синхронизации, подключения и диагностики")
    }
}
