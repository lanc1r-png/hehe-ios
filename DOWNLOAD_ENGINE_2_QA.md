# Download Engine 2.0 — initial integration and QA

Base: reader/offline-library-fix 57ac723, CI 50708294975 success. No changes to the old manifest schema or downloaded chapter file paths. Queue persisted separately in Application Support/download-queue-v2.json; chapter identity includes source, title and chapter. One chapter active at a time; user-configurable concurrent file downloads. Pauses/cancellation retain completed individual files; no automatic deletion unless existing explicit overflow purge is enabled. Protected chapters and last-read chapter are excluded from purge. Old downloaded files remain local-first.

## Device checklist (pending)
- Update over old IPA without uninstalling; verify old downloaded manga and novels open in airplane mode, next chapter, return navigation, progress, saved page.
- Queue mixed manga/novel chapters; switch platform; priority, pause one/all, resume, cancel, retry. Kill/relaunch, confirm pending and paused states and intact old files. Test network loss, Wi-Fi-only, reconnect, limit pause.
- On failed illustrations or manga pages, ensure no incomplete chapter marked complete; repair via offline title context menu, verify valid pages reused, invalid file replaced.
- Test per-title reserve 0/3/5/10/20 on manga and novel reading; trip preset; auto-new on title list refresh (first observation is baseline, not backfill).
- Test native Live Activity lock screen and Dynamic Island on signed IPA, enable/disable, background, stale, pause, complete; inspect extension signing and iOS 16 fallback.
- Verify storage purge with protected and current chapters, no silent removal outside existing explicit purge policy.

## Known boundaries
- Queue is durable but background task is time-limited by iOS, not a fully persistent background URLSession. Force-quit cannot keep transfers running. Resume is at file granularity, not byte range.
- Automatic new chapters are discovered on successful title refresh, not continuously in background. Reserve covers next chapters, not indefinite background synchronization.
- Legacy storage still shares MangaLib/HentaiLib folders; queue identity is source-aware but no unsafe storage migration was attempted. Repair uses selected source; verify correct platform.
- Progress processing throughput includes reused local files, not a precise network-speed reading. Existing quota accounts for committed chapters; partial files and one in-progress chapter can exceed the nominal limit. No hard quota guarantee.
- Live Activity extension requires proper signing on device; no claim of actual iOS UI behavior without physical QA.
