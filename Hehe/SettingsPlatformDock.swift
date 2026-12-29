import SwiftUI

/// The labels stay visible. Only the icon tile gets the active Liquid Glass
/// highlight, leaving the search field visually distinct.
struct SettingsPlatformDock: View {
    let platform: String
    @Binding var pending: String?
    let onSelect: (SettingsPlatform) -> Void
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Namespace private var highlight

    private var selected: String { pending ?? platform }

    private func accent(_ item: SettingsPlatform) -> Color {
        let saved = UserDefaults.standard.string(forKey: "accent.hex." + item.id)
        let hex = SettingsPlatform.accentHex(for: item.id, current: platform,
                                            currentHex: UserDefaults.standard.string(forKey: "accent.hex"),
                                            savedHex: saved)
        return Color(hex: YumeDesign.normalizedAccent(hex))
    }

    private func choose(_ item: SettingsPlatform) {
        guard item.id != selected else { return }
        if reduced {
            pending = nil
            if item.id != platform { onSelect(item) }
        } else {
            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                pending = item.id == platform ? nil : item.id
            }
        }
    }

    private func button(_ item: SettingsPlatform) -> some View {
        let active = item.id == selected
        let color = accent(item)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { choose(item) } label: {
            VStack(spacing: 5) {
                Image(systemName: item.symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(color.settingsInk(dark: scheme == .dark, increased: contrast == .increased))
                    .frame(width: 46, height: 46)
                    .background {
                        ZStack {
                            shape.fill(color.opacity(active ? 0.18 : 0.07))
                            if active {
                                shape.fill(Color.clear)
                                    .glassShape(shape)
                                    .overlay(shape.fill(color.opacity(opaque ? 0.20 : 0.14)))
                                    .overlay(shape.strokeBorder(color.opacity(contrast == .increased ? 0.9 : 0.48),
                                                               lineWidth: contrast == .increased ? 2 : 1))
                                    .matchedGeometryEffect(id: "selection", in: highlight)
                            }
                        }.allowsHitTesting(false)
                    }
                Text(item.name)
                    .font(.caption.weight(active ? .bold : .medium))
                    .foregroundStyle(active ? Color.primary : Color.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.name)
        .accessibilityValue(item.service)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var strip: some View {
        HStack(spacing: 4) {
            ForEach(SettingsPlatform.all) { item in button(item) }
        }
        .contentShape(Rectangle())
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: DockWidth.self, value: geo.size.width)
            }.allowsHitTesting(false)
        }
        .onPreferenceChange(DockWidth.self) { width = $0 }
        .simultaneousGesture(DragGesture(minimumDistance: 16).onEnded { value in
            guard let step = SettingsPlatform.swipe(x: Double(value.translation.width),
                y: Double(value.translation.height), width: Double(width), rtl: direction == .rightToLeft),
                let index = SettingsPlatform.all.firstIndex(where: { $0.id == selected }) else { return }
            let target = min(SettingsPlatform.all.count - 1, max(0, index + step))
            choose(SettingsPlatform.all[target])
        })
    }

    @State private var width: CGFloat = 0
    private struct DockWidth: PreferenceKey {
        static let defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Платформа").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .padding(.leading, 8).accessibilityAddTraits(.isHeader)
            if type >= .xxLarge {
                // All four labels remain available in the accessible picker.
                Menu {
                    ForEach(SettingsPlatform.all) { item in
                        Button { choose(item) } label: {
                            Label(item.name, systemImage: item.id == selected ? "checkmark" : item.symbol)
                        }
                    }
                } label: {
                    HStack {
                        Text(SettingsPlatform.all.first { $0.id == selected }?.name ?? "Платформа")
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .padding(.horizontal, 16).frame(minHeight: 52)
                    .glassShape(RoundedRectangle(cornerRadius: 16))
                }.accessibilityHint("Выбрать платформу")
            } else {
                strip
            }
        }
        .task(id: pending) {
            // Root tabs are recreated once when the platform really changes.
            guard let id = pending, let item = SettingsPlatform.all.first(where: { $0.id == id }) else { return }
            do { try await Task.sleep(nanoseconds: 280_000_000) } catch { return }
            guard !Task.isCancelled, pending == id, platform == LibSite.current.key else { return }
            onSelect(item)
        }
        .onDisappear { pending = nil }
    }
}
