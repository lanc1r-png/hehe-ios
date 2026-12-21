# Universal Search 1 — 2026-12-21

- Entry point: Home and Catalog. One sheet with source chips and modes Titles / Authors / My library / Notes. Catalog FilterSheet retains a dedicated title query for combined filtering.
- All searches anime, manga, ranobe concurrently; HentaiLib requires explicit selection and does not add terms to shared recent searches.
- Explicit site ID and headers for each request; keep partial results and independent retry/pagination. Global platform changes only when opening a result.
- Local index includes favorites/history/download jobs, personal tags, known saved titles and up to 250 recent catalog records per source. Notes/bookmarks/highlights stay local. Unknown legacy manga/Hentai manifests cannot safely be classified by site and are omitted. Known downloads open the existing offline detail path.
- Fuzzy matching: normalized spelling, ё/е, word prefixes, swaps, limited edit distance, transliteration, wrong keyboard. Empty remote result triggers at most two retries; no promise of complete fuzzy search across a provider's entire catalog. Author lookup uses /people, then target_model=people and target_id. Live API behavior requires device validation.
- Cinema: removed source, tabs, settings, transition and code. Previously stored unsupported platform migrates to anime, with saved accent restored. Existing cinema preference/data keys left untouched; no destructive migration. AnimeLib playback code unchanged.
- Widget extension: implement required zero-argument initializer; previous CI 50843672360 failed at WidgetKit conformance.

## Manual acceptance
1. Search Наруто, Naruto, Нрауто, yfhenj. Verify exact matches first and explicitly indicated fallback; compare fresh vs cached titles.
2. Switch chips quickly and type quickly; no stale results, no source changes until selection. Retry a source failure, next page and author works. Confirm result opens correct source.
3. Search a known author in Authors; verify works actually belong to selected person. Try no results and API error.
4. Airplane mode: known downloaded title, personal tag and bookmark/highlight text. Verify local title opens saved chapters. Unknown legacy manga/Hentai download should not leak across scopes.
5. Check HentaiLib explicitly; confirm its search does not appear in All or recent history. Check note details contain correct title, chapter, text; opens title, not exact bookmark location.
6. Upgrade from last-used Cinema. Launch to Anime, correct accent, all five tabs; no Cinema in settings or Home switcher. Anime episode loads/plays; existing downloads and reader behavior unchanged.
7. Dynamic Type, VoiceOver, dark/light, Reduce Motion, on-device IPA validation.

Automated policy test added; macOS CI and live iPhone checks pending at commit time. No backend changes.
