# Reader Vision: magnifier and selective download removal — 2026-12-21

Base: search/universal-1, e9a3a269, PR #51; CI 50847851502 success.

## Downloads
- Settings → Downloads → Manage saved titles: both physical stores available. Settings → Saved: current physical store and existing offline navigation.
- Tap ellipsis or swipe → delete; Choose → select multiple → bottom delete button; Select all, cancel, storage estimate. Confirmation freezes selection and rechecks available IDs. Explicit deletion overrides auto-cleanup protection.
- Matching queued jobs are removed; if the active writer matches, cancel and await it before deleting the directory. Enqueue blocked for deleting IDs. Disable auto-new and prefetch for removed IDs; can re-enable from title. Other jobs and metadata unaffected. Existing manga/Hentai manifests share physical folder, so removal groups these together, and separate manga/ranobe IDs cannot collide. UI labels the shared store "Манга"; this includes HentaiLib, not a new source classification.
- Manual verification: save two titles, select one, cancel, ensure both present; delete one; reopen remaining title offline, check history/bookmarks. Multi-select across manga/ranobe equal IDs, test unrelated queue continues and selected active job stops. Verify protected chapter and auto-new behavior, failed file/manifest deletion surfaces error, restart after deletion, clear all. Actual file-system write/race tests require iPhone.
- Combined center is for management only; original platform-specific saved library continues opening downloaded titles. Size is chapter manifest estimate, excludes some partial files/cover overhead.

## Magnifier
- Reader toolbar magnifying-glass icon → separate transient sheet. Original selected source page, spread menu asks which page; seamless strip resolves measured anchor as export does. Final chapter card disabled. Existing page save, bookmarks, comments and gestures untouched.
- Drag or tap; circle offset from touch with sampled content centered, 2–5×; slider on long pages scrolls only preview. Close and verify reader remains at same position. Autoscroll pauses via existing interaction path.
- Cached reader image immediately when available; original bytes via existing local-first pipeline; decode detached, max 8192 long edge and 8MP, no invented resolution or upscaling enhancement. On very tall pages keep better existing preview if available; memory warning drops extra high-resolution image. No extra network for local-only pages. Fallback to reader image on source failure. No permanent image cache or new data model. Practical quality depends on original, budget and page aspect ratio.
- Test short/tall, corners and center, RTL/LTR, page spread, offline airplane mode, seamless chapter boundary, rapid open/close, original unavailable, memory warning, VoiceOver movement, Dynamic Type (slider and close button accessible). Compare to current reading location after closing.
- Added deterministic geometry tests and extended DownloadQueuePolicyTests; runner now 26 sets. Xcode/Swift and device unavailable locally; CI and physical acceptance required. Smart Bubble, panel reading and thumbnail navigation not implemented.
