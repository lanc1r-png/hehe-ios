# Stage 05 — reader thumbnail and long-strip resource limits

## Changes
- Navigator has its own memory-only 240 px thumbnail cache (12 MiB / 128 count eviction hints) and one in-flight thumbnail worker; active thumbnails share the existing URLCache, byte registry and ImageIO decode capacity as warm/background requests.
- Reuse the full reader's already decoded image when its exact source key matches; never fetch the original just to resize that cached page. A cold cache can still require original encoded bytes because the source supplies no separate thumbnail URL. Never invent/truncate a provider URL or perform extra range calls. Tiny thumbnail cache is not used as the reading/export image.
- Lazy-grid image references are released on disappearance. SwiftUI tasks cancel on disappearance/identity changes; pooled work removes the cancelled subscriber, including queued jobs. A memory warning clears caches and switches the navigator to numbered placeholders, retaining navigation.
- Propagate effective priority at queue admission to the byte request and decode layers. Actual visible pages retain reserved foreground slots; near and thumbnail work use the bounded background capacity. A shared same-key request that has already started is not restarted solely for priority escalation.
- The existing decoded-page width policy is unchanged for normal pages and tall strips that fit. Very tall previews exceeding approximately 12M decoded pixels are downsampled further (about 46 MiB RGBA, rather than a 1600 × 16000 preview near 98 MiB). This intentionally trades some preview detail on extreme strips for memory headroom; original export and magnifier paths remain unchanged.

## Automated policy tests
- Reference-counted cancellation, queued foreground promotion affecting nested priority, cancel a speculative running/queued pair while a visible request completes.
- Legacy normal-page sizing, pixel limits on exceptional strip aspect ratios, monotonic screen width target.
- Thumbnail aspect, maximum edge, no upscaling, non-positive input, cache and concurrency constants.

## Physical iPhone acceptance (pending)
1. Open a 100+ page manga chapter, read several pages, open navigator, scroll fast and dismiss. Check for correctly ordered previews and immediate return to the selected source page. Reopen: cached thumbnails should appear without repeat network requests while retained.
2. With controlled test host/network, inspect signposts `ThumbnailCacheHit`, `ThumbnailFromPageCache`, `ThumbnailWork`, `URLSessionAttempt`. Already-decoded pages should not issue a thumbnail network request; cold server images can require source bytes. No production stress testing.
3. While navigator thumbnails or prefetches are queued, select a distant uncached page; visible loading has admission priority and is not held behind every queued thumbnail. Rapid dismiss cancels queued and unshared active thumbnail work, not visible requests subscribed to the same bytes.
4. Trigger memory warning while navigator is open; thumbnails release and placeholders remain selectable. Verify subsequent reading still loads visible pages. Check repeated open/close, low-power and offline chapters.
5. Compare ordinary pages and 10:1+ aspect manhwa strips with Instruments (decoded memory, FPS, time to first page). Compare source export bytes and magnifier against baseline. Verify zoom quality acceptable; note extreme-strip preview size tradeoff and that ImageIO may allocate temporary decode memory. Pixel budget and NSCache hints do not guarantee a hard total RAM limit.
6. Existing reader gestures, seamless chapters, saved positions, original page export, and Stage 04 novel anchor behavior are regression checks.

Native Swift/macOS Xcode compilation and real device verification are pending.
