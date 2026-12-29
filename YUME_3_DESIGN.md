# Yume 3.0 — 12 · Design

Design 2 remains the baseline. Shared DesignTokens in YumeCore define spacing, accent contrast, responsive pane sizing, safe progress values and increased-contrast/reduced-transparency surface decisions. Native Liquid Glass for floating controls; neutral content surfaces are not glass. Saved accent and theme preferences, routes, user data and media geometry are preserved.

## iOS
- Home: adaptive daily card with real poster, neutral surface, no fixed height and no cover-derived page-wide backdrop. Accurate action label opens title. Continuation and rails respect larger text and Reduce Motion. Discovery mode also applies to the Home shelf; hidden feedback excludes the daily recommendation.
- Catalog, favorites, profile: common adaptive grid sizes and wrapping titles; progress only when finite. Profile cards and Settings surface use opacity/high contrast safeguards. Platform dock retains named choices, animation and swipe; larger type uses native picker/menu. Existing tab navigation and title action routes retained.
- Player/reader: selector rows share content panel style; episode arrows use glass; manga high contrast uses opaque chrome. No changes to AVKit, playback transport, image layout, page order, zoom or comments.
- QA: run SwiftPM and standalone suites; verify iPhone 17 light/dark, custom white/yellow/black accent, larger font, VoiceOver, Reduce Motion, Reduce Transparency, Increase Contrast, landscape and long titles. Check tab, settings switch, Home modes, resume, download and profile. Compare image clarity and current position before/after opening reader controls. No final IPA or merge.
