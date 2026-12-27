import SwiftUI

private struct WindowInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var yumeTopInset: CGFloat {
        get { self[WindowInsetKey.self] }
        set { self[WindowInsetKey.self] = newValue }
    }
}

/// Read the inset before individual tabs extend their backgrounds under the clock.
struct YumeWindowRoot: View {
    var body: some View {
        GeometryReader { window in
            RootView()
                .environment(\.yumeTopInset, window.safeAreaInsets.top)
                .coordinateSpace(name: "yumeWindowContent")
        }
    }
}

extension View {
    func yumeTabEdges(profileArtwork: Bool = false) -> some View {
        modifier(TabEdges(profileArtwork: profileArtwork))
    }
}

private struct TabEdges: ViewModifier {
    let profileArtwork: Bool
    @Environment(\.yumeTopInset) private var inset
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var artworkOpacity = YumeDesign.profileShield(at: 0)

    private var strong: Bool { opaque || contrast == .increased }

    @ViewBuilder
    private func bottomEdge(_ content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(strong ? .hard : .soft, for: .bottom)
        } else {
            content
        }
    }

    func body(content: Content) -> some View {
        bottomEdge(content)
            .onPreferenceChange(ProfileScrollKey.self) { y in
                guard profileArtwork else { return }
                let next = YumeDesign.profileShield(at: y)
                if next != artworkOpacity { artworkOpacity = next }
            }
            .overlay(alignment: .top) {
                if inset > 0 {
                    GeometryReader { frame in
                        let y = frame.frame(in: .named("yumeWindowContent")).minY
                        let fade = YumeDesign.tabTopGap
                        ZStack {
                            if !strong { Rectangle().fill(.regularMaterial) }
                            Rectangle().fill(Theme.base).opacity(strong ? 1 : 0.9)
                        }
                        .frame(height: inset + fade)
                        .mask(LinearGradient(stops: [
                            .init(color: .black, location: inset / (inset + fade)),
                            .init(color: .clear, location: 1)
                        ], startPoint: .top, endPoint: .bottom))
                        .opacity(profileArtwork && !strong ? artworkOpacity : 1)
                        .offset(y: -inset - y)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}
