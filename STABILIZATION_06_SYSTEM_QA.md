# Stage 06 — media and system acceptance

Base: corrected Stage 05 9baafe88fa05fa76b35ce2731bc67eec1980930e. All previous reading resolution and data-safety behavior retained.

- Player: independent selection/fullscreen tickets, stale callbacks and session-generation guards, corrected resume seek and episode progress, quality preservation and warning on local advancement without video. Existing provider configuration kept. See ANIME_PLAYER_QA.md.
- Widget: explicit unavailable/missing/unreadable/ready states, validated App Group, bounded snapshot, preview privacy, hidden lock-screen title routes to settings, deadline-based reload, verified withdrawal. Live Activity clamped progress and generic allowed status, VoiceOver.
- Existing pure test suites extended. Native tests/build pending until CI confirms exact commit.

Physical device: signed app and extension must have the same registered App Group in provisioning profiles. Check all widget types, real empty data vs corrupt/unavailable data, privacy toggles, widget gallery, VoiceOver, Dynamic Island/Live Activity pause/offline/finish, deep links, and actual AirPlay/PiP. iOS may temporarily retain an old timeline. No fake widget data or signing workaround. Use disposable test data for storage checks. Existing device QA remains unconfirmed. Full writer Live Activity lifecycle and account-scoping of durable state are separate follow-ups.