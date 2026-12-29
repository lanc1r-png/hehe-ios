import SwiftUI

struct SettingsPlatformDock: View {
    let platform: String
    let onSelect: (SettingsPlatform) -> Void
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var pending: String?
    @Namespace private var highlight

    private var selected: String { pending ?? platform }
    private var accent: Color {
        guard let id = pending else { return Theme.accent }
        let hex = UserDefaults.standard.string(forKey: "accent.hex." + id) ?? PlatformSwitcher.defaultHex(id)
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
        return Button { choose(item) } label: {
            VStack(spacing: 4) {
                Image(systemName: item.symbol)
                    .font(.system(size: 22, weight: .medium))
                    .frame(height: 25)
                    .foregroundStyle(active ? accent.settingsInk(dark: scheme == .dark, increased: contrast == .increased) : Color.secondary)
                Text(item.name)
                    .font(.caption.weight(active ? .bold : .medium))
                    .foregroundStyle(active ? Color.primary : Color.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if active {
                    Capsule().fill(accent.opacity(contrast == .increased ? 0.25 : 0.16))
                        .overlay(Capsule().strokeBorder(accent.opacity(contrast == .increased ? 0.9 : 0.36), lineWidth: 1))
                        .matchedGeometryEffect(id: "selection", in: highlight)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.name)
        .accessibilityValue(item.service)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var strip: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(SettingsPlatform.all) { item in button(item) }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 16).onEnded { value in
                guard let step = SettingsPlatform.swipe(x: Double(value.translation.width),
                    y: Double(value.translation.height), width: Double(geo.size.width), rtl: direction == .rightToLeft),
                    let index = SettingsPlatform.all.firstIndex(where: { $0.id == selected }) else { return }
                let target = min(SettingsPlatform.all.count - 1, max(0, index + step))
                choose(SettingsPlatform.all[target])
            })
        }
        .frame(height: type >= .xLarge ? 75 : 64).padding(5).glassCapsule()
    }

    var body: some View {
        Group {
            if type >= .xxLarge {
                Menu {
                    ForEach(SettingsPlatform.all) { item in
                        Button { choose(item) } label: {
                            Label(item.name, systemImage: item.id == selected ? "checkmark" : item.symbol)
                        }
                    }
                } label: {
                    Label(SettingsPlatform.all.first { $0.id == selected }?.name ?? "Платформа",
                          systemImage: "chevron.up.chevron.down")
                        .padding(.horizontal, 18).frame(minHeight: 52).glassCapsule()
                }.accessibilityHint("Выбрать платформу")
            } else {
                strip
            }
        }
        .task(id: pending) {
            // The root tab view is recreated on a platform change. Animate first, then commit once.
            guard let id = pending, let item = SettingsPlatform.all.first(where: { $0.id == id }) else { return }
            do { try await Task.sleep(nanoseconds: 280_000_000) } catch { return }
            guard !Task.isCancelled, pending == id, platform == LibSite.current.key else { return }
            onSelect(item)
        }
        .onDisappear { pending = nil }
    }
}
