# Optional cloud Telegram source — Nino Bridge v0.6.0

This is a **source-only** optional extension matched to the owner's saved Nino Cloud Default v0.6.0 GAS source by SHA-256. It is not deployed; no Google Drive permission, trigger, owner binding, Worker, D1, bot token or property was changed. Do not copy the owner's complete GAS source into GitHub.

## Flow
Yume iOS/Mac → explicitly selected private Google Drive folder (Files/File Provider) → existing GAS poll every minute → exact verified owner Telegram command → one deterministic plain-text reply through existing sendMessage. Mac may be off if a current snapshot was already uploaded from iPhone. The iCloud-only folder cannot be accessed by GAS. Google Drive File Provider bookmark/write support must be device-tested; if it fails, owner can manually copy only the limited Connect JSON to the private Drive folder and refresh when needed. Data expires for display after 24 hours; stale after 15 min. No always-on iOS, push, new server or AI call. No remote edits; library command is read-only.

## Owner decisions BEFORE deploying
- Explicitly authorize using a dedicated private Google Drive folder for the limited Yume Connect data, and the additional Google Drive **read-only** OAuth permission (DriveApp may request broad Drive read scope). Review the actual consent screen; do not proceed if unacceptable. No public links or shared folders, no raw Yume Sync or notes.
- Confirm the deployed bridge actually matches v0.6.0. Preserve its source, properties, state, offset, owner/chat binding, and existing trigger. Review empty queue and no uncertain operations before pausing. If live version differs, stop and port against its actual source; the patch tool intentionally refuses other versions.
- Set `YUME_CONNECT_ENABLED=false` initially; configure `YUME_CONNECT_DRIVE_FOLDER_ID` to the exact private folder ID and `YUME_CONNECT_SCOPE` to the existing snapshot compatibility value (guest or 64 lowercase hex). Never publish these values or share a folder publicly. Use only a trusted account and verify the folder contains only the intended Connect files. If owner changes, disable and reconfigure deliberately.

## Prepare a copy locally, not a deployment
From this directory:
```sh
python3 patch_bridge.py /private/path/Nino-Bridge-v0.6.0.gs /private/path/Nino-Bridge-v0.6.0-connect.gs
node --check < /private/path/Nino-Bridge-v0.6.0-connect.gs
node --test test-drive.mjs
```
The SHA check protects the exact v0.6.0 insertion point. Only one line of routing is inserted before normal cloud/mail routing, plus the standalone Connect module. No source secrets are committed. The **owner must explicitly approve the real Apps Script edit/permissions** before any live action. With the bridge paused, review the generated source and required OAuth scope; after explicit approval and backup, update the existing script while retaining properties/state/trigger. Enable the feature only after checking owner scope and folder privacy. Test commands from the paired private chat (not a channel or group). Verify exactly one reply per update; unknown/unverified input is ignored, old/mixed/public/malformed data is not disclosed, failures pause with no automatic retries. Use existing resumeAfterReview for uncertain delivery; do not resend uncertain updates. To roll back, disable the feature flag first; remove the extension only while paused and reviewed. Existing normal mail/cloud routes are untouched when disabled.

The direct read-only command path does not use a Cloudflare grant or Dotmail; GAS already owns bot sendMessage and its authenticated private-owner route. The command owner gate is checked again; recipient fixed to persisted owner chat, offset and claimed operation saved before send then marked accepted or uncertain. No parse_mode, user-controlled file ID, arbitrary URL, file attachments, direct remote library modifications, or automatic outgoing messages. It reads at most 12 matching files, 192 KiB each, pinned scope, private sharing status, and bounded output. Google Drive provider sync can be delayed; revoke by disabling publication/removing all intended Connect files, then wait for provider propagation. Old Telegram replies already sent cannot be retracted automatically.

Tests: 4 Node mock suites passed (disabled/owner gate, verified commands/recipient/replay, uncertain-send pause, stale/mixed/public/malformed), 3 Python adapter suites passed. Exact v0.6.0 source patched locally and passed JavaScript syntax check; original live integration and Drive OAuth have not been tested or deployed.
