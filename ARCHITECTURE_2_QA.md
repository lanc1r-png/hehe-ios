# Yume iOS · Architecture 2.0

## 00 · Reference

Base 5f2c1674716fd35449397d537c146c8e03690079, Actions run 52047688430, Release Xcode 26.6 (17F113), XcodeGen 2.49.1. Compare the unsigned universal and iPhone18,3 pair using
`python3 scripts/measure-ipa.py Hehe.ipa Hehe-iPhone17.ipa` against Tests/Baselines/5f2c167.json.
The command runs the existing integrity comparison before reporting sizes. Record signed installed app size and Documents & Data separately.

## Device measurements pending

Use the same physical iPhone 17, OS, signing identity, power mode, brightness, network and test fixtures. Alternate builds, keep thermal state comparable. Use a test container with consented data. Never clear the working library. Check the signed app and widget using scripts/check-widget-signature.sh. Keep the universal fallback.

| Scenario | Method | Reference | Candidate |
|---|---|---|---|
| 20 terminated launches, first frame and interactive home | App Launch, p50/p95 ms | pending | pending |
| 20 chapter opens per source and reader, tap to correct visible content | -YumeReaderDiagnostics plus screen trace, p50/p95 ms | pending | pending |
| 5 × 3 min identical scroll paths | Animation Hitches, ms/s | pending | pending |
| 5 × 10 chapters, zoom, OCR and exit | peak and +60s physical footprint MiB | pending | pending |
| 3 × 15 min reading and playback separately | energy, CPU, bytes, thermal state | pending | pending |
| 10 player transitions | first frame, stalls, PiP, AirPlay, remaining sessions | pending | pending |

ChapterLoad alone does not measure first visible content. Compare original download and export hashes, decoded dimensions and identical crops at fit, 2× and maximum zoom. Check RTL, reading anchor, theme, native tabs and accessibility. Upgrade in place and verify account, history, favorites, notes, settings, backups, queue and offline files. Block on any quality or data regression.

## 01 · Account-scoped remote profile

- Tests/ProfileScopeTests.swift exercises site, owner, target, cancellation, logout and A → B → A. Stable disk keys contain no bearer or generation. Friend folders stay in the model only.
- On device, sign in as A, load own folders, inspect friend B, then reopen A offline. Repeat with manga/anime, log out and log back in with another account. Check folder counts, friend list and genres separately. Temporarily delay requests and change folder twice. Only the final selection may publish results or clear its loading flag.
- Legacy profile.folders.*, friends.cache.v1, friends.endpoint and userstats.genres.* lack an owner. Leave untouched and never attribute them to the next user. A first online refresh is required to populate scoped caches. Manual local friends, personalization and local library are unchanged.
- Verify that exports do not add remoteProfile.v2 keys. Verify backup restore, login sheet, own profile and a friend's pagination after an in-place update.

## 02 · Release packaging experiment

Stage 01 run 52078470963 produced verified universal and compact IPAs of 9540124 and 7567969 bytes. The paired comparison uses the current run's exact unsigned inputs, not an earlier build. Run `python3 scripts/release-size.py` from the repository root on the build Mac after creating both original IPAs with the workflow. Use a fresh output directory. Original artifacts remain the fallback.

Archive Hehe-dSYMs separately by commit and UUID. Retain the matching pair before distribution. The experiment checks UUIDs, arm64, bytes of __TEXT after load commands, resources, permissions, both IPA sizes and the compact comparison. It does not validate real crash symbolication, signing or launch. On the test iPhone, verify a signed in-place upgrade, widget/App Group, a symbolicated test stack against these dSYMs, offline chapter, zoom, player and native navigation before making this the default. Do not remove the original artifacts.

## 03 · Networking

Run Tests/run-reader-tests.sh including the cover retry policy and controlled network queue test. Compare stage 02 and this build on iPhone 17 with the same account, site and network. Record engine sent/joined/cache hits and 429s, HTTP transactions, bytes and time to first useful content. Compare cold and warm runs separately.

- Home → catalog → author → back, rapid site changes and a stalled background cover. A visible subscriber may promote the pending read and must survive cancellation of prefetch. Verify cached covers offline, GIFs, large avatars and source-specific covers.
- Verify that HTTP 404, invalid bytes and offline errors do not trigger immediate cover retries. Simulate 429 with Retry-After. Only speculative cover jobs may be discarded, never an explicit user read, download or write. Reopen after cooldown.
- Cancel newest markers before page 2 and refresh. Check empty comments, unavailable episode, empty novel and normal playback. No extra GET for diagnostics. No change to source-page resolution, zoom or offline data.
- Prefetch starts after 250 ms, up to 8 distinct covers per lane. These are tuning choices. Profile device traces before claiming speedups or changing them.

## 04 · Storage and launch

- Run StorageIOTests with Tests/run-reader-tests.sh. Check missing versus corrupt queue, round trip, concurrent manifest edits, superseded pending writes, failure propagation and retry. Existing DataSafetyPolicy tests still exercise the previous manifest and failed atomic replacements.
- On a disposable signed installation, upgrade with a nonempty queue including paused, repair and running entries. Enqueue immediately on launch, pause, reopen and check IDs/order. Test locked storage, malformed queue and insufficient space. An unreadable queue must remain untouched. Fix access or restore a known-good queue before retry. Check bulk deletion during a running download.
- With airplane mode enabled, open manga and novels from Downloads. Include orphan metadata, missing page, long chapter, seamless neighbors, removal and resume. Verify no remote fallback for offlineOnly. Compare page hashes and anchor positions.
- Test opening, backgrounding and reopening with no backup, own backup, external backup and pending restore. Validate export, decline, staged restore on restart and rollback. Validate old and new widget privacy settings including disabled and unavailable App Group.
- Measure first frame, local opening and main-thread file activity against stage 03 using the stage 00 protocol. A first direct lookup before preparation may load its manifest synchronously. Pending restore must finish before consumers initialize. No device performance claim from CI.

## 05 · SwiftUI screen updates
Compare to 22c2b1d using the same signed setup, data and device. Repeat each 60 s scroll five times in Release. Compare median and worst hitch time per second, SwiftUI body counts for HomeView, CatalogView and PosterCard, main-thread CPU and peak footprint. Run timing and body instrumentation separately.

- On a cold home feed, let fresh counts arrive while scrolling. Check matching titles in both rails and the hero. An unrelated count should not invalidate the other posters. Switch platform during a request, including a matching numeric ID.
- Change a status, then remove and re-add the title. Check badges in catalog and home without a manual refresh. Exercise profile folder deep links, catalog genre links and switching platforms.
- With a large library compare all six sorts, tied keys, missing history, custom folders, tag search, empty statuses, collection editing, bulk selection, list/grid and Continue. Check VoiceOver, Dynamic Type and Liquid Glass in light and dark modes.
- Verify signed in-place update with original accounts, history, bookmarks, downloads, settings and backup. No schema changes intended.

## 06 · Reader
Baseline 54aca61. Use identical signed Release configurations and content on iPhone 17. Separate cold HTTP cache, repeat reads and downloaded files in airplane mode. Record 10 launches per case, median and p90 to first visible decoded page (ChapterLoad alone ends before display). Use -YumeReaderDiagnostics and Instruments. Count URLSessionAttempt, PageDecode and DiskWarm. Test absolute, mixed and //manga/ paths. Downloaded chapters should have zero DiskWarm events while adjacent decode remains available.

- Compare a 300+ page strip, long webtoon and standard paged manga. Scroll the same 60 s path in each build. Compare peak footprint, CPU, hitch time/s and energy. Check memory warning and background cancellation. No quality, pixel or cache-budget changes intended.
- Verify source anchor and fraction while crossing previous/next chapters, returning by bookmark, toggling seamless mode, rotating, pinch zoom and switching to book, slide and double-page layouts. Test extended/off and low power. Confirm chapter-scoped prefetch after jumping between equal indices.
- Compare exported original hashes, zoomed detail and saved chapter reopen. Confirm comments keep original page numbers and status/history update only on entry. Test HentaiLib fallback and a signed in-place update with existing accounts, settings, backups and offline data.

## 07 · Anime player
Compare signed Release builds against 1cd61e9 on iPhone 17 with identical accounts, media, quality, network and temperature. Record 10 cold episode opens and 10 fullscreen returns. Compare median and p90 to first picture plus sound, episode GETs on return (target zero for a live session), stalls and peak footprint. Cycle through 20 episodes and inspect retained AVPlayerItem, AVPlayer and observer counts after exit. Compare energy and main-thread JSON work for 15 minutes. Keep system buffering and previous quality options.

- Follow ANIME_PLAYER_QA.md. Test A → B → A, quality/voice changes during pending seek, bad source fallback, retry, interruptions, auto-next, PiP restore and AirPlay to Mac. Old callbacks must never advance another episode. Verify dismissal while PiP is active and final stop.
- Test native and web-to-native fullscreen separately. Checkpoint before background, lock and force-quit after a valid seek. Resume at the latest valid position. Check history at 20 seconds, web-only 45 seconds in active scene, pause and clear. Verify old session metadata is not reused after login changes.
- Verify in-place signed update, existing progress.v1, history, accounts, downloads, backup and accessibility. Confirm no change to picture quality, reader or Liquid Glass.

## 08 · Release candidate
The candidate branch architecture/08-release includes the full staged stack. Compare the matching variants of the same Xcode Release configuration. See the run summary and comparison.json for deltas to Tests/Baselines/5f2c167.json. For physical testing start with Hehe-iPhone17.ipa. Keep the universal Hehe.ipa as fallback. Symbol-stripped copies remain experimental until signed, installed and checked. Keep the matching dSYMs.

1. Preserve an independent copy of the current backup and downloaded files. Use the same signing identity, bundle IDs, App Group and entitlements. Upgrade in place on a test device. Do not uninstall the existing app. Verify existing keychain login, profile and folder separation after A → B → A, each platform, bookmarks, notes, favorites, settings, downloads and queue.
2. Scroll continuously for 60 s. Check recent position before and after backgrounding, immediate export and restart. Restore only in an isolated test container. Verify progress.v1, readpos.v1 and activity.v1. Check identical chapter IDs across platforms and accounts. Offline reading must never send a view event.
3. Execute the comparison table above and scenarios 01–07. Compare image dimensions and exported bytes, Liquid Glass tabs, native full screen, PiP, AirPlay, resume, widget links and notifications.
4. Record candidate SHA, hardware, iOS, signer, sample counts and results. Any data, quality, signing or feature regression blocks promotion. Keep the original stable SHA and independent data copy until approval. Never merge automatically.
