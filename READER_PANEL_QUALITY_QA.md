# Reader panel quality 3

Source: owner screenshots of pages 1–3, December 22, 2026 (not committed).

- No independent blank margins, thin separators or fragments of adjacent panels.
- Recursive detection must never see overlap from a preceding slanted cut. Final rectangular crops can still overlap to retain slanted panel corners.
- Both children require a minimum page-relative size and distributed local detail, not just a border or a uniform gray patch. A low-confidence split stays combined; small real panels or very sparse art may therefore require manual correction.
- Test full-width panel beneath a two-column row, vertical narration alongside art, solid white/black margins, slanted boundaries, RTL/LTR; merge adjacent false splits using the selected-frame menu. Corrections last for the reader tool session, not a permanent source edit.
- The approximate Python prototype (screenshot raster with red annotation inpainting, not original manga image) found 3, 7 and 3 areas on pages 1, 2 and 3, respectively, vs screenshot counts 10, 13 and 11. It under-segmented some true frames. Synthetic grid (4), slanted (3), empty margins (1 unsplit), narrow strip (1 unsplit) worked in prototype. Final Swift algorithm and source quality may differ.
- Swift regression assertions added; run CI, then verify the same chapters on device. No changes to Smart Bubble, magnifier or widgets.
- Next agreed design direction, not implemented: Yume Glass icon (folded glass Y/book/wings, coral #FF4D5E and graphite; light, dark, clear and tinted).
