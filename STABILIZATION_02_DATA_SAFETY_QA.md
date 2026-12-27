# Stabilization 02 — data safety
Base: 193fb1e00e8b723f1493dddf5cd2a6ced56fe35e. No new storage format or chapter path migration.

## Changes
- Backup v1 schema validation, safe filenames, serial writer, preservation of unknown/corrupt external copies. Explicitly confirmed restoration is staged and applied before live stores initialize on launch. Current state gets a separate rollback copy before restore. An invalid or failed staged restore remains recoverable and may be explicitly cancelled; old local data stays in place. V1 merge semantics retained (keys absent from source are preserved). Existing fresh-install auto-restore is retained for empty settings; existing permitted data requires confirmation. Missing video/large profile files are not treated as restored; existing profile metadata is preserved where no source file exists.
- Manifest primary and previous snapshots use the existing dictionary schema. Corruption or unavailable storage blocks index writes; prior valid index is read-only recovery, never silently overwrites primary. Orphan chapter JSON with no index also blocks writes. Partial image-only downloads remain resumable.
- On manifest write failure, records are not published and deletion does not proceed. User-initiated index removal is committed before file deletion; interrupted cleanup may leave unindexed files. No sweeper or automatic destructive repair. File removal and manifest update are not one atomic filesystem transaction; rollback/recovery UI and exact disk quota are later stages.
- New manga/novel images must pass the same ImageIO completeness condition as resume.

## Automated tests (execution pending)
Tests/DataSafetyPolicyTests.swift: supported and unsupported backups, path validation, auto-restore gate, partial images, fault-injected index write, prior snapshot, corrupt/missing primary, orphan chapter. Wired into existing runner; native build/test output pending.

## Physical device acceptance (use only a disposable copy of test data)
1. Export an independent backup and upgrade without uninstalling. Open old downloaded manga and novel chapters in airplane mode, verify history, favorites, reading position, settings and collection data.
2. On a disposable test copy of the app data, supply an older Yume v1 backup. Existing state must remain unchanged before explicit confirmation and restart. Confirm, restart; confirm imported state and separate Yume-before-restore file. Cancel an unneeded external copy; original preserved separately.
3. Invalid backup and corrupt index fixtures must not be overwritten. With a valid previous manifest, show read-only recovery plus warning. With neither valid, preserve chapter bytes and show warning, not instruction to delete/reinstall.
4. Force a write failure on test data before removing a chapter/title. Old manifest and actual media remain unchanged. After a successful explicit deletion, verify title/chapters removed, unrelated favorites/history and files untouched.
5. Interrupt a first download with only partial images and verify resume; verify complete files are reused and incomplete image response cannot mark chapter complete. Verify App Group/widget behavior unchanged.
6. Confirm existing backup/profile and offline content work with both manga and ranobe, and reports are accurate. No claims of physical acceptance until an actual iPhone test.
