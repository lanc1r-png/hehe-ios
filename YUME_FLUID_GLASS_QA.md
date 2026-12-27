# Archived experiment — superseded on 2026-12-27

Owner rejected this custom tab bar. Stabilization 1.0 Stage 01 restores native iOS Liquid Glass navigation. This document is historical only; its experiment checks are no longer active requirements. Verify native tabs, platform switching, badge, keyboard, pushed destinations, accessibility, and preserved reader/download/network behavior on iPhone 17. Do not delete user data or reinstall to test.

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

## Stage 2 — architecture and compact glass (2026-12-24)

Physical iPhone 17 recording of stage 1: the bar could disappear after changing platform; oversized 68 pt capsule, full-height selection, plastic backing and detached-looking motion. The prior CI run 51603801019 was cancelled; the owner demonstrated a local installed build.

- Stable root shell with a real bottom layout slot; only platform content is rebuilt by the existing platform ID. The 54 pt surface (48 pt touch targets, 3 pt vertical insets) plus 2 pt bottom spacing never intentionally overlays rows. The Home indicator remains in the system safe area. Native fallback and keyboard/push visibility remain.
- Root lifecycle is scoped to platform and root visit, with deferred validation against current platform and selected tab. Stale callbacks and A-B-A changes cannot classify a replaced root as the current navigation push. The native TabView remains the navigation owner.
- One actual system glass surface on the whole capsule, one compact 42 pt translucent selection (no second glass effect or custom rim/shadow stack), 19 pt icons. Plain buttons avoid competing press scaling. A single short non-overshooting animation drives selection; finger preview updates icons/labels and lens together, high-priority horizontal scrub commits once on release. Reduce Motion uses discrete positions. Existing haptic observer still runs for committed changes only.
- Native glass samples the themed navigation slot rather than scrolling covers; this intentionally prioritizes unobstructed content. Platform transition snapshot, reader, player, routes, data and settings are unchanged.
- Added standalone Swift policy/geometry tests to existing regression runner for platform replacement, deferred tab changes, push/back, stale root visits, repeat notifications, A-B-A and layout/drag bounds. Source checks and bash syntax checks only locally; Swift/Xcode unavailable. CI and device acceptance pending.

### Stage 2 device gate
- Switch all four platforms via Home and Settings, including A-B-A and repeated quick taps; panel stays present after transition and updates accent; no duplicate native tab bar.
- Compare light/dark and native toggle; verify 54 pt capsule feels compact and every label fits, bottom of settings/favorites/catalog can be seen unobstructed. Verify Home indicator and tap targets.
- Rapidly switch 0→4→1→0, then drag between tabs and release, cancel vertical/edge drag, test reduced motion; no unintended navigation, no independent bouncing, one haptic for a committed tab.
- Enter titles, downloads, statistics, reader/player; test Back, interactive back cancellation/completion, sheets, keyboard, widget routing and accessibility fallback. Confirm content safe area on device; visual fidelity and frame performance cannot be certified without physical QA.
