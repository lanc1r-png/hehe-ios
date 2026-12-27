# Stabilization 03 — contextual network safety

Base: e12f9bd009854da693961c977169f4cf5aca162c. No migration of persisted account or offline records. Preserve Stage 02 data safety.

- Capture site and account session for author searches, title metadata, library refresh and several profile requests. A previously captured guest request cannot silently borrow a newly signed-in account. Session generation changes on every login/logout; reject old results, errors and stale 401/403 before updating current session state. Scope in-flight folder sync by site and generation; keep source-aware metadata writes. Existing persistent caches and libraries are not fully account-separated.
- Invalidation detaches old reads from the coalescing registry. Explicit refresh registers a replacement same-key request; existing callers get their own result, but obsolete completion can neither replace nor evict fresh cache. Explicit Cookie requests cannot coalesce. Host gates, Retry-After, retry bounds, cancellation and server pacing unchanged. Does not eliminate 429 or undo prior in-flight traffic.

## Tests (execution pending)
- SessionContextPolicyTests: stale generation, same-token new login, captured guest and captured token behavior.
- SmartNetworkEngineTests: controlled URLProtocol response order, invalidation and successful mutation, forced refresh, obsolete no-store completion, joining the fresh request, explicit cookie isolation.
- Existing regression suites and unsigned IPA build.

## Device checks
- Switch platforms A → B → A during slow author/favorite refresh. Check source, IDs, pagination, badge and correct target store.
- Sign out and sign in while delayed profile/list requests remain active; repeat with same credentials. A late old 401 must not sign out the new session. Confirm correct current profile and no stale error.
- Search/refresh with overlapping GETs, controlled 429/Retry-After, offline cancellation and downloaded chapter availability; verify no extra production requests to force throttling.
- Check normal favorite/reading progress and Stage 02 backup/restore and offline data on test copies. Do not delete the user's data for diagnosis.
- Native build and physical-device acceptance remain pending.
