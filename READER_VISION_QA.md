# Reader Vision 1 — 2026-12-21

Base reader/magnifier-downloads / remote c4dbfee, PR #52. All four tools in a single sparkles menu in the reader bottom bar. Reader Settings → Reader Vision: master switch and independent switches; global/per-title scope through existing MangaReaderOptions optional fields, old preferences decode, no new mandatory keys. Default enabled for experimentation, no processing until tool opened; with all disabled the menu disappears. Existing page save, bookmarks, comments, pager, strip remain unchanged.

## Guided panels
- Select current page (explicit choice for spread). Snapshot measured source page/chapter, with a chapter-scoped session and original page identities.
- On-device grayscale sample (bounded 384×768) recursively searches near-solid light/dark gutters; follows LTR/RTL within recursive division. No semantic AI accuracy promise. If no separator, whole page or overlapping tall-page regions; clearly labeled proposals. Select numbered area, next/previous crop, swipe in focused view, auto advance across pages in current chapter. End of chapter remains normal reader navigation. Manual rectangle selection via drag, removal/reset; per-page correction kept in current session only.
- After choosing/advancing pages, return to that actual page when sheet dismisses. Simply opening/closing on starting page does not alter progress. In seamless strip an already loaded neighboring chapter uses existing updateStrip path, never invented source index.
- Test conventional 4-panel, RTL, black/white gutters, diagonal/irregular pages, long manhwa, full-page illustration; correct manually; next/previous across source pages, page ends, rapid close, retry network/airplane mode, preserve original reader position. Check visual crop and no accidental publication of a read state.

## Smart Bubble 2
- Uses local Vision text-rectangle detection (not text copying, OCR export, translation or server upload), groups nearby lines and pads. Select detected box or tap unrecognized bubble to open bounded region; manual drag and reset. Actual boundary may not match balloon; cannot guarantee stylized or hand-lettered text detection. No indefinite spinner; image fetch uses existing bounded request path, local fallback; if image unavailable explicit error/retry.
- Test small Russian text, irregular bubbles, overlapping text, missing detections, vertical manhwa, multiple lines. Verify manual enlarged region and no translation. User can turn it off independently.

## Navigator
- Grid of lazily requested 240px thumbnails; small previews use encoded-source pipeline and no full-page cache. Chapter-only, labels from original page IDs. Jump to tapped page via existing seek, dismiss without selection leaves position. In offline-only session local page URLs; unavailable thumbnails remain selectable. Verify current highlight, sparse page IDs, last page, airplane mode, rapid scrolling, network load and memory.

## Resource / accessibility
- Guided mode holds one source image at a time; original decode uses previous 8192px/8MP bounded magnifier path, fallback reader image, low-res detection off-main. Memory warning clears active image and offers close; no claims about physical performance. No changes to reader pager gestures. Native modal and controls, VoiceOver next/previous/manual controls; drag-based fine selection needs visual interaction.
- Verify global/per-title switches persist after relaunch and old backup compatibility, all off removes button, only chosen tools visible. Verify no prefetch just by enabling Vision. Magnifier remains 2–5×; previous physical test pending.
- Added deterministic synthetic raster/coordinate/fallback/line-grouping/settings tests, 27 runner targets. Swift/Xcode and physical device unavailable locally; CI required, device acceptance separate.

## 2026-12-22 — компактный Smart Bubble и порядок панелей
- На узком текстовом блоке и на широком облачке проверить: увеличивается только оригинальный crop; отсутствует большая фоновая карточка, соседний текст доступен для следующего касания, крестик не закрывает текст. Crop сохраняет пропорции и находится внутри viewport. При недостатке свободного пространства он может перекрывать часть рисунка, но не рисует дополнительную подложку.
- На странице из отчёта владельца прежняя нумерация должна читаться 3 → 1 → 5 → 4 → 2 → 6 → 7. В обзоре эти кадры получают новые номера 1…7. Слева в RTL — далее, справа — назад; жесты идут в том же направлении.
- В меню «…» выбрать порядок кадров слева направо, затем обратно; проверить перенумерацию без потери ручных областей, уже выбранного кадра и при переходе между страницами. Настройка глобальная для панельного режима и независима от перелистывания обычной читалки.
- Распознавание облачков и границ кадров не менялось. Сложные асимметричные раскладки всё ещё могут требовать ручной корректировки.

## 2026-12-22 — асимметричные панели и независимые кнопки
- По отчёту владельца: в верхней группе из высокого левого кадра и двух правых, сначала оба правых сверху вниз, затем левый; далее отдельный длинный кадр «Фух» и нижние кадры. Старые обозначения: 1 → 3 → 2 → 4 → 5 → 6. Не искусственно делить длинный кадр по вертикальному разделителю верхнего ряда.
- По BUBBLE (https://bubble.ru/news/kak-chitat-mangu) и Лайфхакеру (https://lifehacker.ru/kak-pravilno-chitat-mangu/amp/): обычные ряды сверху вниз, внутри справа налево; для настоящих асимметричных композиций учитывать группы. Две статьи — ориентир, не алгоритм распознавания. Чёрные/градиентные фоны могут быть частью рисунка; смешанный разделитель требует локального контраста с обеих сторон и подтверждения вдоль ширины.
- Кнопки: справа всегда следующий номер, слева предыдущий. На обзоре первой страницы левая недоступна, правая открывает кадр №1; после последнего кадра переход на первый кадр следующей страницы, обратно — на последний предыдущей. Смена RTL/LTR в меню меняет порядок кадров, не назначение кнопок. Свайп сохраняет направление выбранного режима.
- Автотесты: обе последовательности владельца, схема из руководства, смешанный сдвинутый разделитель, переходы по номерам и страницам; распознавание реального изображения может расходиться с синтетикой. Проверить на оригинальных страницах на iPhone, особенно «Фух».

## 2026-12-22 — Smart Bubble и лупа без повторного открытия
- Открыть Smart Bubble с любой страницы, увеличить облачко, перейти вправо на следующую страницу, влево на предыдущую; также проверить горизонтальные свайпы в обоих направлениях обычного ридера. Старый crop исчезает на переходе/прокрутке длинной страницы. Тап/вертикальный жест не перелистывает.
- Быстро нажать далее/назад при загрузке или сразу после касания текста: ранее запущенный анализ не должен отображаться на новой странице, в том числе при возвращении на ту же страницу. Повторить с отсутствующей страницей, офлайн, нехваткой памяти.
- «Готово» и интерактивное закрытие возвращают к последней успешно показанной странице через существующий seek, не перескакивают на не загруженную; при возврате на исходную страницу сохраняется прежний якорь. Проверить обычный постраничный режим, разворот и вертикальную ленту. Границы главы не пересекаются; в конце раздела открыть следующую главу обычным способом.
- Лупа: те же кнопки страниц; свайп по самой картинке не перелистывает, он перемещает линзу. Линза скрыта на новой странице до касания, меню «…» позволяет выбрать три размера или скрыть/показать. Размер и увеличение остаются при перелистывании внутри сессии. Проверить отсутствие рывка во время жеста при завершении загрузки оригинала, быстрые переходы, память. Декодированные изображения нескольких страниц специально не удерживаются.
