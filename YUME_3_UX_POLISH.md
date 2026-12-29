# Yume 3.0 • Stage 18 UX Polish
Base: Stage 17 quiet-updates, a64a2d88734d2f958714496fb06a361d578be37a. GitHub Actions 52545467394 succeeded on that base. Stage 16 backup/continuity fixes are retained. Version 3.0 (301).

- Approved first concept: four labelled platform buttons without a shared capsule, individual glyph surfaces and animated Liquid Glass active tile. Saved custom platform colors remain authoritative. New default Ranobe tint is warm; resetting to default remains intentional. Reduce Motion, contrast, older iOS materials, and large type menu fallback retained.
- Settings now isolate media controls by platform. Ranobe font, family, spacing, theme and bold use the same persistent reader keys and ranges. Actual playback quality and available audio/subtitle tracks remain source-specific in the player.
- Search links to the owning settings page and includes the actual contextual controls. Native large title collapses on scroll, profile glow reduced, status summaries and selection feedback use existing preferences.
- Ecosystem overview shows verified local Sync state and file count, never assumes a Mac is connected or online. Existing Sync, Connect, backup, diagnostics, account and privacy handling remain unchanged.
- Quiet updates: the stage 17 tab/list/grid fix is retained; dormant FavCard badge property removed. The release scanner, list, update counts inside the voluntary center, privacy, and manual mark-as-viewed action remain.
- Checks: structural quiet-update test and shell syntax run locally; SettingsLayoutTests extended and invoked by existing CI. Apple SDK and simulator/device unavailable locally. CI and signed iPhone visual/functional QA pending.

## On-device acceptance
1. Compare light/dark, enlarged type, VoiceOver, Reduce Motion, Reduce Transparency, and high contrast. Search and dock are visually distinct. Rapid taps/swipes select just the last intended platform and preserve independent colors.
2. Scroll Settings to observe the native compact navigation bar. Confirm selected color and profile status reflect the current platform correctly.
3. Check anime controls, reading and downloads visibility, and Ranobe font/line spacing reflected in the reader with no title progress loss. Confirm quick search opens the corresponding settings page and toggles existing options.
4. Verify ecosystem status before configured, after successful folder scan, after account change, and after failure. No remote online or model claims. Existing external backup and manual transfer unchanged.
5. Produce a new release, check Favorites tab/list/grid before and after foreground and refresh. No visual new release badge; open New Chapters/Episodes manually and check release list, manual viewed action and current privacy behavior.
