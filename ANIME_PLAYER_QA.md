# Yume — проверка экрана просмотра и обложки

На iPhone 17/iOS 27.3 и MacBook Air M5/macOS 27 (также iOS 16 при доступности) после установки соответствующего IPA:

## Экран эпизода
- [ ] Верная серия, предыдущая/следующая, границы первого и последнего эпизода; выбор любой серии из меню, автопереход, восстановление позиции.
- [ ] Несколько озвучек/источников, длинное название, 1080p и другие доступные качества; прежний fallback, web/Safari/Kodik/native, PiP, fullscreen, прерывания звука.
- [ ] Комментарии текущего episode ID, сортировка, реакция, ответы, написание, загрузка следующей страницы, смена эпизода без смешивания комментариев.
- [ ] Светлая/тёмная тема, Dynamic Type (включая accessibility размеры), VoiceOver, Reduce Transparency, 44 pt кнопки, портрет/альбом.

## AirPlay
- [ ] Один Wi-Fi, AirPlay Receiver включён на Mac, разрешён текущему пользователю. Воспроизвести на iPhone, нажать AirPlay, выбрать Mac как видео-устройство; проверить **изображение и звук** на Mac, а не только синюю иконку на iPhone.
- [ ] Dream Cast 1080p из скриншота, другая озвучка, переключение качества в ходе передачи, перемотка, пауза, возврат на iPhone. Сравнить с Safari, проверить отдельный Kodik native fullscreen.
- [ ] При отказе записать код/текст ошибки, источник и качество, состояние внешнего экрана. Повторить воспроизведение, другой доступный источник; если требуется специфический Referer/Origin, стандартный AirPlay может быть невозможен, проверить системный «Повтор экрана» для разрешённого контента. Не считать отказ исправленным без реальных кадров и звука на Mac.
- [ ] Убедиться, что без AirPlay работает локальное видео, в том числе старые header fallback; прогресс не сбрасывается, качество не снижается лишь из-за отсутствия локального кадра.

## Обложка
- [ ] Двойной тап в центре изображения и отдельная кнопка открытия; VoiceOver action, крупное изображение без обрезки, pinch и двойной тап внутри, закрытие без потери позиции страницы.
- [ ] Сравнить оригинальный URL и качество, для книжных тайтлов также; если исходник небольшой, искусственное повышение деталей не применяется. Декодирование одной обложки ограничено 4096 px по длинной стороне; крупный оригинал востребован только при открытии.
- [ ] Слабая сеть/офлайн, fallback существующих URL, индикатор, повтор, закрытие во время загрузки. Убедиться, что лента каталога не запрашивает 4096 px.

Автотесты проверяют порядок и дедупликацию URL, а не реальную сеть или приёмник. Аппаратная приёмка пока не выполнена.

- CI [50511746900](https://github.com/lanc1r-png/hehe-ios/actions/runs/50511746900) для `0bc2d2e4c5024eca05f280971ef7801fd3c46463`: success, 15 Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa, artifact 17319488414). bash -n runner success. Физический AirPlay, UI, масштабирование и проверка качества обложек не выполнены; следующий шаг — установить IPA и проверить ANIME_PLAYER_QA.md.

## Повторная регрессия: обложка, сведения о выпуске, quality и AirPlay
- [ ] На тайтле нет кнопки поверх постера; единственный обычный жест открытия — двойной тап; VoiceOver активирует обложку. Pinch, double tap zoom, закрытие/повтор, старые закладки.
- [ ] Сравнить мелкий и крупный постер, визуально проверить резкость, отсутствие ореолов, качество при zoom, память и закрытие во время загрузки. Оригинальный большой файл не увеличивается. Не считать интерполяцию восстановлением деталей.
- [ ] Открыть онгоинг с известным расписанием, сверить дату премьеры, число доступных/всего, длительность/страну/издателя, 11/12 серии по скриншоту владельца. Сверить японский календарь, не даты русской озвучки. Проверить завершённый тайтл, отсутствующие поля, 400/422 fallback, список серий, старые бэкапы.
- [ ] Убедиться, что озвучка и 1080p/720p читаемы с обычным шрифтом и Dynamic Type, меню показывают текущий выбор, положение сохраняется, комментарии не изменились.
- [ ] Контроль: один AirPlay в системном плеере. Подключить Mac на той же сети, проверить изображение/звук/время на Mac, перемотку, паузу, качество и переключение серии. Не считать выбранный маршрут доказательством трансляции. При остановке >12 с проверить предупреждение. При необходимости нажать «Использовать повтор экрана», выбрать Mac в системном Пункте управления, проверить видео и возврат к AirPlay плеера. При ошибке открыть Safari и сравнить тот же источник/серию; зафиксировать источник и выбранное качество. Провести эти проверки отдельно для веб- и native-вариантов, PiP и fullscreen.


## Stabilization 06 — player reliability (pending device verification)
- Rapidly switch voice A→B→A during a delayed Kodik resolution; return to web while resolving, and switch episode / close player while requests are in flight. Obsolete callbacks must not change the screen or the current loading indicator. Test sign-out or re-login during variant loading.
- While changing quality or retrying a server, verify the existing resume point is kept until the new item's seek is complete; old episode observers and dismissed fullscreen/PiP delegates must never write new episode progress. Exercise open/close fullscreen, PiP start/restore/stop, episode change and returning from PiP.
- Check normal AirPlay routing, pause and seek, route change, and fallback to local screen mirroring. A selected route and time advancement are not proof of image rendering on the receiver.
- A zero presentation size during buffering or pause must not automatically lower the user's chosen quality. If local playback is moving with no presentation size, show a warning and let the user choose a different quality/source. Preserve provider URLs and existing header fallback.
- Verify native/web/Kodik/Safari paths for the same authorized content. Do not expect web embeds to report exact progress; history timer remains an approximation, scoped to the current source.
- New standalone tests exercise callback ticket invalidation, valid-progress and advancement policy. Actual AVFoundation, WebKit and AVKit behavior requires an iPhone/Mac device check. No native build or device check was performed for this patch.
