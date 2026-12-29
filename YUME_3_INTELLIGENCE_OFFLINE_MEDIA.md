# Yume 3.0 · 09–11

- Intelligence: on-device, source-scoped ranking, existing feedback, balance / familiar / exploration modes. Neutral catalog entries are labelled as such; no AI claims. Balanced ranks prefer positive evidence and vary repeated genres; no external AI or service keys.
- Offline: common work identity, recoverable running state, disk reserve (64 MiB free before starting a chapter), bounded retry for transient server/network failures; 429 and cancellation are not retried by this policy. The iOS queue and original image files remain unchanged. Disk reserve is a preflight, not a guarantee of final chapter size.
- Reader/player: common source-page ordinal, sanitized fractional position and playback checkpoint validation; native page layouts, AVPlayer and legacy stores retained. No media-file sync or new playback providers.
- QA: run SwiftPM and existing regression runners; verify positive/neutral/hidden recommendations and genre diversification, device restart/network loss/quota and existing downloads, change iPhone/Mac width and restore source page; verify player switching, completed replay and invalid timestamps. Real device and release acceptance remain pending.
