# Library & Discovery 2.0 — 01–02

Base: settings21/03-status (b825395f). Stages 03–08 remain separate.

## 01
- Use explicit source and captured session for chapter/episode lists. A shared scan joins duplicate callers, checks all titles except dropped; scheduler caps this scan at two requests. No global last-run timestamp. Successful per-title checks have a 30-minute interval; automatic failed attempts cool down for two minutes. Stop on background and resume unfinished checks on active scene. No additional downloads.
- New optional release snapshot in existing favmeta.v1. Old status, count and seen values decode unchanged. First successful scan uses prior successful check or history; if unavailable, backfills dated releases from the last 14 days. Unknown legacy count is retained as an estimate; no invented IDs. Existing snapshots use exact IDs, remember omitted IDs, filter future dates and preserve pending releases during failures. Only opening a specific part or explicit acknowledge clears its notice. Backup flush includes pending metadata.
- Show coverage, partial errors, cached results and names of confirmed parts. Book reader opens exact pending IDs using the existing full chapter index, fetched on deliberate action. The recommendation and release calendar stores are unchanged until 03–04.

## 02
- Compact adaptive grid for smart collections. Add planned and finished; resume contains started and unfinished titles, including newly opened titles; near-end is position in the known ordered chapter/episode list, not a read-count estimate. User status is preserved. Offline preset opens local title directly for existing favorites on the current platform. Full all-platform offline library belongs to 05.
- Existing fav.library.v2 format is unchanged. Personal folder and filter editor explain how membership works. Privacy rules filter titles and hide update collections.

## Acceptance on iPhone 17
1. Imported 150+ library titles including done/planned and dropped. Return from another app with network enabled: scan reaches the tail, progress is incremental, no duplicate parallel scan.
2. First check with older legacy count, no dates, and a known dated publication. Confirm baseline and separate legacy estimate. Add two known releases, open only one; second remains. Explicit acknowledgment does not change read position.
3. Switch source/login during pending requests; no late result from old session; background mid-scan and resume after switching back. Disable Wi-Fi/cellular then retry; preserve cached notices and display errors.
4. Planned, finished, resume, near-end (manga/novel/anime), local offline link, manual/smart folder editing, hidden titles, large text and light/dark.
5. Cold launch and background return on large library: compare main-thread hangs, RAM, network count and scan duration using Instruments. Original reader files, queue and image quality unchanged.

## 03 — Discovery
- Shared source-scoped candidate and metadata cache. Daily catalogue refresh using up to two weighted genre filters, one author search and a rotated catalogue page. Bounded detail enrichment; ratings, reading history and personalization are scored locally. Explicit source and captured session on requests. Real matches are preferred, neutral entries are identified as catalogue suggestions. Negative matches, library/history/collection candidates and hidden titles are excluded. Home reserves recommendation slots before general shelves to avoid duplicate titles.
- QA: allow the initial refresh, verify reasons against actual genres/authors and personal ratings; check a cold-start library, no matching candidates, hidden titles, offline cache, site/account switch and expanded/mode/time filter. Check API request counts and cold launch on-device.

## 04 — Calendar
- Drain all due titles in the selected source through a single background-priority worker rather than a fixed prefix, merge additional callers, publish partial results and preserve snapshots on failures. Stop on background, resume pending titles with per-title throttling; retain all library/followed snapshots and at most 160 other titles. Reuse recent dated chapter records from the existing update index when fresh; the optional field is backward-compatible. Actual chapter releases only; AnimeLib schedule/premieres only; preserve cached schedule when the provider omits the schedule field. Default source matches the active platform; past seven days for manga/novels, upcoming seven for anime. Explicit filter, progress, month and expanded view preserve selection.
- QA: 150+ favorites, same-day chapter releases, 31 December/1 January, timezone changes, actual upstream schedule availability, source error and retries, switch account mid-scan, background/reopen. Verify notifications, cache, overlap with library scan and energy use. On-device and current API behavior still require validation. No reader change.
