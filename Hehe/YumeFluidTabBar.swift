import SwiftUI
import UIKit

/// The native TabView remains the navigation owner. This state only describes whether its
/// selected NavigationStack is currently displaying its root screen.
@MainActor
final class YumeFluidNavigationState: ObservableObject {
    @Published private var pushedTabs: Set<Int> = []

    func showsBar(for tab: Int) -> Bool { !pushedTabs.contains(tab) }

    func rootAppeared(_ tab: Int) {
        if pushedTabs.contains(tab) { pushedTabs.remove(tab) }
    }

    func rootDisappeared(_ tab: Int, selectedTab: Int) {
        // Switching tabs is not a navigation push.
        if tab == selectedTab && !pushedTabs.contains(tab) { pushedTabs.insert(tab) }
    }

    func reset() { if !pushedTabs.isEmpty { pushedTabs.removeAll() } }
}

private struct YumeFluidEnabledKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var yumeFluidEnabled: Bool {
        get { self[YumeFluidEnabledKey.self] }
        set { self[YumeFluidEnabledKey.self] = newValue }
    }
}

/// Keep the original root and native destination lifecycle, including interactive back.
struct YumeFluidRootMarker: ViewModifier {
    let tab: Int
    @EnvironmentObject private var navigation: YumeFluidNavigationState
    @Environment(\.yumeFluidEnabled) private var enabled

    func body(content: Content) -> some View {
        content
            .modifier(YumeNativeTabBarVisibility(hidden: enabled))
            .onAppear { navigation.rootAppeared(tab) }
            .onDisappear {
                navigation.rootDisappeared(tab, selectedTab: AppRouter.shared.tab)
            }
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

    // Keep platform tint while bringing icon luminance toward the foreground.
    private var selectedInk: Color {
        let dark = colorScheme == .dark
        return Color(uiColor: Theme.mix(UIColor(accent), dark ? .white : .black, dark ? 0.52 : 0.48))
    }

    private var spring: Animation? {
        reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78)
    }

    private func tabIndex(at x: CGFloat, step: CGFloat) -> Int {
        guard step > 0 else { return selection }
        return max(0, min(items.count - 1, Int(floor(x / step))))
    }

    private func lensOffset(step: CGFloat) -> CGFloat {
        let center = (CGFloat(max(0, min(items.count - 1, selection))) + 0.5) * step
        let x = reduceMotion ? center : (dragX ?? center)
        return max(0, min(step * CGFloat(items.count - 1), x - step / 2))
    }

    var body: some View {
        GeometryReader { geometry in
            let step = geometry.size.width / CGFloat(items.count)
            ZStack(alignment: .leading) {
                // A single, genuinely refractive system glass lens. The backing is
                // deliberately a thin material, not another overlapping glass effect.
                Color.clear
                    .frame(width: max(0, step - 2), height: geometry.size.height)
                    .glassEffect(.regular.tint(accent.opacity(0.22)), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.04), accent.opacity(0.24)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 0.65
                        )
                    }
                    .offset(x: lensOffset(step: step) + 1)
                    .animation(dragX == nil ? spring : nil, value: selection)
                    .animation(dragX == nil ? spring : nil, value: dragX == nil)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                HStack(spacing: 0) {
                    ForEach(items) { item in
                        tabButton(item)
                    }
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .local)
                    .updating($dragX) { value, state, _ in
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
                        selection = tabIndex(at: value.location.x, step: step)
                    }
            )
        }
        .frame(height: 60)
        .padding(4)
        .background {
            Capsule()
                .fill(.thinMaterial)
                .overlay { Capsule().fill(accent.opacity(0.035)) }
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(colors: [.white.opacity(colorScheme == .dark ? 0.31 : 0.72),
                                                .white.opacity(0.05), .black.opacity(0.12)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.8
                    )
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.24 : 0.11), radius: 11, x: 0, y: 5)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    private func tabButton(_ item: Item) -> some View {
        let selected = item.id == selection
        let hasBadge = item.id == 2 && badge > 0
        return Button {
            selection = item.id
        } label: {
            VStack(spacing: 3) {
                Image(systemName: selected ? item.selectedIcon : item.icon)
                    .font(.system(size: 21, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? selectedInk : Color.primary)
                    .frame(width: 29, height: 27)
                    .overlay(alignment: .topTrailing) {
                        if hasBadge {
                            Text(badge > 99 ? "99+" : String(badge))
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .frame(minHeight: 15)
                                .background(Color.red, in: Capsule())
                                .offset(x: 10, y: -4)
                                .accessibilityHidden(true)
                        }
                    }
                Text(item.title)
                    .font(.caption2.weight(selected ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .foregroundStyle(Color.primary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(item.title)
        .accessibilityValue(hasBadge ? "Новых обновлений: \(badge)" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
