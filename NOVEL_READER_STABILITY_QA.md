# Stage 04 — novel reader anchor and chapter lifecycle

Scope: novel reader only. Existing manga pager/strip/Reader Vision and storage paths unchanged. The optional novelAnchor field extends legacy ReadPos; no migration is required. Existing positions decode with p/b fallback and legacy 100% does not automatically mean end card.

## Automated policy checks

- Text offset remains the same after a different number of layout pages, including skipped newline boundaries.
- Illustration identity uses source block ID and not generated page number.
- End card survives repagination; scroll block and text offset resolve in both directions.
- Legacy and new position JSON round-trip.
- Off-screen lazy blocks do not become visible anchors; initial short chapter does not trigger end just because footer fits.
- Chapter token rejects obsolete generation/chapter.

## Physical iPhone acceptance (pending)

1. Open a novel chapter, choose a middle text page, change font/line spacing and rotate. The same UTF-16 position remains in the selected page, within the limitations of layout and content changes.
2. Open an image page and then the terminal card. Change font/rotate and close/reopen without changing chapter. Each resumes on its own source image/end card respectively.
3. Switch page→scroll→page without scrolling. The source block should remain correct; unchanged text anchor is retained when the scroll restore lands on that block. Scroll to another block/image and switch back; open the corresponding paged location. In scroll mode precise sub-paragraph pixel offset is not persisted.
4. Switch to a bookmark in another chapter and rapidly pick previous/next chapters (including a delayed/empty response or offline failure). No old content, error, loading flag or delayed scroll restore may overwrite the active chapter.
5. Scroll backward and forward across long mixed text/image chapters. Confirm progress follows the actual first visible block rather than LazyVStack prefetched rows; force background/foreground or close and resume.
6. Verify existing text bookmarks/highlights, three animations, read history, local downloaded chapters and automatic download queue. Repeat manga/strip/book reader smoke tests: no changes intended.
7. Check iOS 16 fallback, portrait/landscape, physical iPhone 17.

## Boundaries

Text offsets are unchanged from prior paginator's UTF-16 stream; upstream edits can invalidate offsets. Scroll-mode positioning is block-granular, not intra-paragraph. This is not a storage schema migration: no downloaded files or existing position keys are rewritten wholesale. Native Swift/Xcode compilation and real device verification are pending. Thumbnail and memory budget work is out of this stage.
