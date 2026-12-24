import SwiftUI
import UIKit

/// Retained by the stable root shell, not by a platform's recreated TabView.
@MainActor
final class YumeFluidNavigationState: ObservableObject {
    @Published private var policy = YumeFluidNavigationPolicy()

    private var activePlatform: String { LibSite.current.key }

    func showsBar(for tab: Int, platform: String) -> Bool {
        policy.showsBar(platform: platform, tab: tab)
    }

    func platformChanged(_ platform: String) {
        guard activePlatform == platform, policy.platform != platform else { return }
        policy.selectPlatform(platform)
    }

    func rootAppeared(_ tab: Int, platform: String, marker: UUID) {
        guard platform == activePlatform else { return }
        policy.rootAppeared(platform: platform, tab: tab, marker: marker)
    }

    func rootDisappeared(_ tab: Int, platform: String, marker: UUID) {
        guard platform == activePlatform,
              let departure = policy.departure(platform: platform, tab: tab, marker: marker) else { return }

        // SwiftUI can deliver onDisappear before the TabView binding catches up.
        // Re-evaluate the *live* selection and reject obsolete root visits on the next turn.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            var next = self.policy
            next.commit(departure, activePlatform: self.activePlatform, selectedTab: AppRouter.shared.tab)
            if next != self.policy { self.policy = next }
        }
    }
}

private struct YumeFluidEnabledKey: EnvironmentKey {
    static let defaultValue = false
}

private struct YumeFluidPlatformKey: EnvironmentKey {
    static let defaultValue = "anime"
}

extension EnvironmentValues {
    var yumeFluidEnabled: Bool {
        get { self[YumeFluidEnabledKey.self] }
        set { self[YumeFluidEnabledKey.self] = newValue }
    }

    var yumeFluidPlatform: String {
        get { self[YumeFluidPlatformKey.self] }
        set { self[YumeFluidPlatformKey.self] = newValue }
    }
}

struct YumeFluidRootMarker: ViewModifier {
    let tab: Int
    @State private var marker = UUID()
    @EnvironmentObject private var navigation: YumeFluidNavigationState
    @Environment(\.yumeFluidEnabled) private var enabled
    @Environment(\.yumeFluidPlatform) private var platform

    func body(content: Content) -> some View {
        content
            .modifier(YumeNativeTabBarVisibility(hidden: enabled))
            .onAppear { navigation.rootAppeared(tab, platform: platform, marker: marker) }
            .onDisappear { navigation.rootDisappeared(tab, platform: platform, marker: marker) }
    }
}

struct YumeNativeTabBarVisibility: ViewModifier {
    let hidden: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if hidden {
            content.toolbar(.hidden, for: .tabBar)
        } else {
            content
        }
    }
}

@available(iOS 26.0, *)
struct YumeFluidTabBar: View {
    @Binding var selection: Int
    let badge: Int
    let accent: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragX: CGFloat? = nil

    private struct Item: Identifiable {
        let id: Int
        let title: String
        let icon: String
        let selectedIcon: String
    }

    private let items = [
        Item(id: 0, title: "Главная", icon: "house", selectedIcon: "house.fill"),
        Item(id: 1, title: "Каталог", icon: "square.grid.2x2", selectedIcon: "square.grid.2x2.fill"),
        Item(id: 2, title: "Избранное", icon: "heart", selectedIcon: "heart.fill"),
        Item(id: 3, title: "Профиль", icon: "person.crop.circle", selectedIcon: "person.crop.circle.fill"),
        Item(id: 4, title: "Настройки", icon: "gearshape", selectedIcon: "gearshape.fill")
    ]

    private var selectedInk: Color {
        let dark = colorScheme == .dark
        return Color(uiColor: Theme.mix(UIColor(accent), dark ? .white : .black, dark ? 0.52 : 0.48))
    }

    var body: some View {
        GeometryReader { geometry in
            let step = geometry.size.width / CGFloat(items.count)
            let preview = dragX.map { YumeFluidTabMetrics.index(at: $0, step: step, count: items.count) } ?? selection
            let selectedCenter = YumeFluidTabMetrics.center(for: preview, step: step, count: items.count)
            let center = reduceMotion ? selectedCenter : YumeFluidTabMetrics.clampedCenter(dragX ?? selectedCenter, step: step, count: items.count)
            let lensWidth = max(0, step - 6)
            ZStack(alignment: .leading) {
                // One system glass surface under the entire bar. The selection is only
                // a translucent tint, not a second independently refracting surface.
                Capsule()
                    .fill(accent.opacity(colorScheme == .dark ? 0.19 : 0.12))
                    .overlay {
                        Capsule().strokeBorder(accent.opacity(colorScheme == .dark ? 0.28 : 0.16), lineWidth: 0.5)
                    }
                    .frame(width: lensWidth, height: 42)
                    .offset(x: center - lensWidth / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                HStack(spacing: 0) {
                    ForEach(items) { item in
                        tabButton(item, preview: preview)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A single, non-overshooting animation for the complete selection visual.
            // While held, the lens and preview track the finger without interpolation.
            .animation(reduceMotion || dragX != nil ? nil : .easeOut(duration: 0.20), value: center)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .local)
                    .updating($dragX) { value, state, transaction in
                        transaction.animation = nil
                        guard abs(value.translation.width) > abs(value.translation.height) else {
                            state = nil
                            return
                        }
                        state = value.location.x
                    }
                    .onEnded { value in
                        guard abs(value.translation.width) > abs(value.translation.height),
                              value.location.y >= -18,
                              value.location.y <= geometry.size.height + 18 else { return }
                        let target = YumeFluidTabMetrics.index(at: value.location.x, step: step, count: items.count)
                        if target != selection { selection = target }
                    }
            )
        }
        .frame(height: YumeFluidTabMetrics.contentHeight)
        .padding(.vertical, YumeFluidTabMetrics.verticalPadding)
        .padding(.horizontal, 3)
        .glassEffect(.regular, in: Capsule())
        .frame(maxWidth: 520)
        .padding(.horizontal, 12)
        .padding(.bottom, YumeFluidTabMetrics.bottomPadding)
        .background {
            // The navigation slot is separate from scroll content, so labels/controls
            // never need to be read through the glass. The theme remains behind it.
            LinearGradient(colors: [Theme.base, Theme.base, accent.opacity(colorScheme == .dark ? 0.12 : 0.07)],
                           startPoint: .top, endPoint: .bottom)
                .background(Theme.base)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func tabButton(_ item: Item, preview: Int) -> some View {
        let selected = item.id == selection
        let highlighted = item.id == preview
        let hasBadge = item.id == 2 && badge > 0
        return Button {
            if selection != item.id { selection = item.id }
        } label: {
            VStack(spacing: 2) {
                Image(systemName: highlighted ? item.selectedIcon : item.icon)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(highlighted ? selectedInk : Color.primary)
                    .frame(width: 26, height: 23)
                    .overlay(alignment: .topTrailing) {
                        if hasBadge {
                            Text(badge > 99 ? "99+" : String(badge))
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minHeight: 15)
                                .background(Color.red, in: Capsule())
                                .offset(x: 8, y: -3)
                                .accessibilityHidden(true)
                        }
                    }
                Text(item.title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .foregroundStyle(highlighted ? selectedInk : Color.primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(hasBadge ? "Новых обновлений: \(badge)" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
