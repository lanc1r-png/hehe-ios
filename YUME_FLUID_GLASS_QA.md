# Yume Fluid Glass — iPhone, stage 1

Base: network/smart-engine-2 (eafcfdcaa8f83d21cfe370109dca79a072c6e087).
This experiment replaces only the main five-tab surface, not the underlying TabView, router, reader, player, storage, or network engine.

## Design

- Slim floating capsule with thin adaptive material, subtle rim and shadow.
- One moving, native iOS 26+ `Glass.regular.tint` lens (not a shader or screenshot).
- Selection follows taps or horizontal drag; navigation changes only after drag release. No drag in reader or player.
- Platform accent, selected SF Symbols, existing favorites count and existing selection haptics.
- Settings → Platform and appearance → Yume Fluid Glass switches back to the original native control.
- On iOS 16–25, accessibility Dynamic Type sizes, Increase Contrast, Reduce Transparency and compact vertical size (landscape), use the original native tab bar. Reduce Motion disables the custom lens spring.
- Only root screens show the experimental bar; pushed screens and keyboard hide it. This intentionally changes deeper-screen tab accessibility relative to the old bar; use Back to return to the root.
- A single system glass effect and material, no frame capture, timers, or image processing. No performance guarantee without device measurements.

## Verification

Source-level checks:
- five original tab tags, destinations and badge remain;
- all five NavigationStack root markers installed, existing detail `.toolbar(.hidden, for: .tabBar)` unchanged;
- the existing app router, platform id, and Haptics.select() observer remain;
- new preference uses existing backup prefix `set.`.

Prior base workflow 51134721653: build job cancelled, not a confirmed successful release or compilation failure.
Swift/Xcode and physical iPhone unavailable in this environment. Native compilation and actual visual result pending.

## iPhone acceptance checklist

- [ ] Build and install on iPhone 17 (iOS 27) without deleting data.
- [ ] At root of all five tabs: exactly one bottom bar; all labels fit, safe area and Home indicator remain unobstructed. Last scroll content remains reachable.
- [ ] Tap first/last and adjacent tabs rapidly; selected lens settles with no duplicates, flicker or old selection. Horizontal drag previews and commits once. Vertical motion doesn't navigate.
- [ ] Existing new-favorites badge, VoiceOver label/value/selected traits, haptics, and custom accent update for all platforms.
- [ ] Search, catalog filters, favorites, profile login and settings routes continue to work; programmatic tab selection from widget/search/genre also updates lens.
- [ ] Push title, author, offline title, statistics, downloads, reader and player; no custom bar over them. Back and cancelled/completed interactive back restore correctly; sheets and full-screen covers don't strand the bar.
- [ ] Keyboard shows/hides; bar doesn't sit over keyboard; portrait/landscape and all accessibility fallbacks restore native navigation.
- [ ] Compare light/dark, bright cover and dark manga content backgrounds; verify legible icons and labels, real refraction and no overly opaque backing.
- [ ] Toggle experiment off and on from settings and verify the original bar immediately returns; no profile/progress/reader/network regressions.
- [ ] Measure sustained scroll and rapid selection with Instruments; compare against original.

## Follow-up

Review physical device video before changing reader controls. Do not merge the draft PR automatically.
