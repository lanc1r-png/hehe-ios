# Stabilization 07 — mechanical source separation

Baseline: Stage 06 `e46066385aab3282c97208335f5199f507e58f8b`.

## Boundaries
| File | Extracted source lines |
|---|---:|
| Hehe/LibModels.swift | 344 |
| Hehe/LibAPI.swift | 705 |
| Hehe/BackupManager.swift | 286 |
| Hehe/WatchProgressStore.swift | 87 |
| Hehe/AnimePlayer.swift | 1263 |

App.swift: 18,714 → 16,029 lines; 879,483 → 752,116 UTF-8 bytes (minus 2,685 lines, 127,367 bytes). Existing declaration bodies, ordering inside each group, access modifiers and initializers are unchanged. Existing imports are copied into new files intentionally; remove unused imports only after a green native build. No new target/dependency and no change to XcodeGen source discovery (`sources: [Hehe, Shared]`).

## Separate compile fix
Stage 06 CI reported missing CGRect helpers in the standalone NovelAnchorPolicy suite. Added explicit CoreGraphics imports to Hehe/NovelAnchorPolicy.swift and Tests/NovelAnchorPolicyTests.swift only (no policy logic change).

## Source verification
- Reconstructing the original App.swift by reinserting all five extracted blocks matches the exact source at baseline. Each moved body equals its original byte-for-byte, excluding the copied import preamble.
- No declaration was intentionally duplicated; all extracted sections start/end at complete top-level declaration boundaries. No fileprivate or referenced App.swift top-level private declarations occur in these sections. Conditional compilation directives are balanced within each moved block.
- Storage keys, serialized data models, API requests/headers, player quality and reader behavior remain unchanged by extraction. No schema migration, deletion or reset.
- The standalone regression runner is unchanged; it does not compile App.swift directly. All source files belong to the existing Hehe target.

## Acceptance pending
- [ ] XcodeGen generation includes each new Swift file exactly once.
- [ ] Existing standalone Swift suites compile and pass (especially NovelAnchorPolicy after the import fix).
- [ ] Release iOS build succeeds and IPA is produced.
- [ ] Install over existing build without deleting app data; confirm favorites, backups/restore, resumes and downloaded chapters remain intact.
- [ ] Smoke test all platform tabs, media quality and progress, AirPlay/PiP, and reader modes, including previous stabilization fixes.

Static move/reconstruction verification only; native build, execution and device QA were not performed by this patch.
