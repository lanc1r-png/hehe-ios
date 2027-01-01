# Yume — инструкции для ИИ и рабочий контекст

## Обязательный рабочий процесс
В начале нового чата прочитай этот файл из актуальной рабочей ветки, проверь GitHub PR, коммиты и CI. Не считай историю чата единственным источником истины. После каждой задачи обновляй этот файл в том же коммите или PR: дата, изменения, файлы, ветка, PR, проверки, ограничения и следующий шаг. Не записывай секреты. Не заявляй об успешных тестах без подтверждения. Не объединяй PR в main без согласования.

## Проект
Yume (lanc1r-png/hehe-ios) — нативный клиент iPhone для аниме, манги и ранобэ, SwiftUI, Swift 5, iOS 16+, XcodeGen. Основные файлы: Hehe/App.swift, Hehe/ActivityStats.swift, project.yml. GitHub Actions собирает неподписанный IPA.

## Требования владельца
Работать непосредственно с GitHub, поэтапно, с отдельными ветками и PR. Давать одну команду для получения изменений и сборки на Mac. Сохранять индивидуальные акцентные цвета платформ, светлую и тёмную темы, нативную навигацию и Liquid Glass там, где поддерживается. Не ломать плеер, читалки, GIF, загрузки, прогресс, избранное, настройки и резервные копии. Не менять форматы пользовательских данных без необходимости и плана миграции.

## Текущий статус — 2026-12-12
Рабочая ветка: design/accessibility-final, основана на design/motion. PR #23 — черновик финального этапа. Этапы 1–11 внесены в код, этап 12: внесены целевые исправления общих компонентов и статистики, проверка ещё не завершена. PR #22 (design/motion) — Reduce Motion для основных переходов и кнопок; CI успешно завершён для 9c558ab1978904a46106a9c7796b47d42b07e2a9 (run 48965561819). Проверки на iPhone не подтверждены. PR #23 добавил ACCESSIBILITY_QA.md. Следующий шаг: проверить CI последнего коммита, затем провести аудит остальных экранов и регрессионное тестирование на iPhone. Не считать редизайн завершённым до выполнения этапа 12.

## План редизайна
1. Цветовая идентичность
2. Нижняя навигация и Liquid Glass
3. Главный экран
4. Каталог
5. Избранное
6. Страница тайтла
7. Главы, серии и тома
8. Профиль
9. Статистика и достижения
10. Настройки
11. Анимации и тактильный отклик
12. Доступность и финальная проверка (в работе)

## Сборка
Локальная команда владельца: `cd ~/Projects/hehe-ios && git fetch origin && git switch design/accessibility-final && git pull --ff-only && ./build-ipa.sh`. Скрипт build-ipa.sh отсутствует в проверенном дереве GitHub; его наличие локально не подтверждено. Альтернатива — GitHub Actions Build unsigned IPA. Проверять актуальность ветки перед выдачей команды.

## Журнал передачи контекста
- 2026-12-12: создана ветка design/accessibility-final и PR #23, добавлен ACCESSIBILITY_QA.md. Подтверждена успешная CI-сборка этапа 11.
- 2026-12-12: по просьбе владельца добавлен AGENTS.md в PR #23. Новых изменений Swift в этой задаче нет. Следующий шаг — реализация этапа 12.

- 2026-12-12: PR #23 — App.swift: контраст текста выбранных чипов, высота 44 pt, VoiceOver selected/header, скрытие декоративного фона и обложки, Reduce Motion для описания. ActivityStats.swift: одна колонка при accessibility Dynamic Type и название переключателя активности. CI итогового коммита 314f1c8 успешно завершён (run 48966120700); ручные тесты не подтверждены. Полный аудит контраста и всех экранов не завершён.

## Формат будущих записей
Дата | задача | ветка / PR | изменённые файлы | результат CI и ручных тестов | ограничения | следующий шаг. Обновляй также текущий статус и команду сборки при изменении ветки. Сохраняй существенные решения, но сокращай устаревшие подробности без потери контекста.

## Аудит масштаба редизайна — 2026-12-12
Сравнение main...design/accessibility-final до этой записи: 28 коммитов, App.swift +468/-355, ActivityStats.swift +221, документация +82. PR #12–23 образуют последовательную цепочку. Владелец отметил слабую визуальную разницу после установки. Изменения преимущественно точечные, не полноценный визуальный редизайн; не представлять их как полную переработку экранов. Точный SHA установленного IPA не подтверждён. Следующий шаг — согласовать масштаб визуальной переработки и проверить установленную версию.


## Читалка — 2026-12-18
- Ветка design/accessibility-final / PR #23: вертикальная лента на переиспользуемых UICollectionView-ячейках, номер исходной страницы и относительное смещение, отдельный источник post_page для комментариев, нижние кнопки вместо жестов и дублирующих кнопок. Единый нейтральный материал, Reduce Transparency/Motion, область нажатия 44 pt, акцент платформы сохраняется.
- Файлы: Hehe/App.swift, Hehe/MangaStrip.swift, Hehe/ReadingPosition.swift, Tests/ReaderPositionTests.swift, .github/workflows/build-ipa.yml, READER_QA.md. Старые сохранения читаются через необязательные поля; скачанные изображения и индексы файлов не меняются.
- Проверки: добавлена автоматическая проверка совместимости сохранений и геометрии позиции в CI. На момент записи Xcode/устройство недоступны в рабочей среде; результат новой CI-сборки и тесты на iPhone ещё не подтверждены. Следующий шаг — CI и сценарии из READER_QA.md.

## Расширенные настройки читалки — 2026-12-18
- design/accessibility-final / PR #23: дополнены 13 функций, нативная контекстная Form, SF Symbols, системные Picker/Toggle/Slider, системная навигация, сохраняется платформенный акцент. Лента и комментарии из 3b615d2 сохранены.
- Файлы: Hehe/App.swift, Hehe/MangaReaderPreferences.swift, Hehe/MangaReaderSettings.swift, Hehe/MangaReaderTools.swift, Hehe/MangaStrip.swift, Hehe/ReadingPosition.swift, Tests/ReaderPositionTests.swift, .github/workflows/build-ipa.yml, READER_QA.md. Новые глобальные настройки manga.options.v1; необязательное advanced для старых настроек тайтлов, необязательные fraction/sourcePage для закладок. Глобальный режим действует на тайтлы без индивидуального режима. Бэкап включает эти ключи.
- Ограничения: обрезка только в постраничном режиме, консервативная и обратимая; 1:1 относится к декодированному изображению; в ленте двойной тап открывает отдельный экран увеличения. Live Text работает при поддержке VisionKit; перевод системный iOS 17.4+ с поддерживаемыми языками. Поворот запрашивается официальным API, может быть отклонён ОС. Расширенная предзагрузка использует диск, не увеличивает окно декодирования длинных изображений.
- Проверки: тесты совместимости и логики добавлены в CI, предыдущий 3b615d2 в очереди на момент проверки. Xcode и iPhone недоступны, визуальные/ручные тесты и замеры производительности не выполнены. Следующий шаг — CI и сценарии READER_QA.md; не считать сборку подтверждённой до успешного результата.
- CI 50383291075 для d2c26a7: тесты совместимости и XcodeGen успешны, компиляция остановилась на недоступных в iOS 16 свойствах VisionKit selectedText/text. Исправлено: iOS 17+ selectedText с проверкой доступности, на iOS 16 встроенное меню выделения/копирования и отдельная кнопка копирования transcript. Повторный CI требуется.

## Reader Engine 2.0 — 2026-12-19, этап 01
- Ветка design/accessibility-final / PR #23, базовый SHA 285129f. Постоянный план: READER_ENGINE_2_PLAN.md (8 этапов, контракт функций, критерии, статус, baseline). Не начинать этап 02 без согласования и проверки этапа 01.
- Изменения: Hehe/ReaderDiagnostics.swift и точки измерения в Hehe/App.swift (opt-in -YumeReaderDiagnostics, системные OSSignposter, без пользовательских данных), расширенные Tests/ReaderPositionTests.swift, Tests/run-reader-tests.sh и вызов в .github/workflows/build-ipa.yml. Пользовательское поведение, форматы и зависимости не менялись.
- Исходный CI 50383738154: failure, build job cancelled; компиляция не подтверждена. В Linux отсутствуют swiftc/Xcode, bash -n прошёл; новый CI и приборные замеры iPhone ожидают подтверждения. Не объявлять этап принятым до проверок.

- 2026-12-19: CI [50410673132](https://github.com/lanc1r-png/hehe-ios/actions/runs/50410673132) для кодового коммита `85ac4a24992e9e5548d82dfee1836bfeef8c6ffb` завершён успешно: регрессионные тесты, XcodeGen, Release iphoneos, упаковка IPA и artifact upload. Физические замеры и ручные проверки ещё не выполнены. Документационный коммит фиксирует результат без изменений приложения.

## Reader Engine 2.0 — 2026-12-19, этап 02
- Ветка design/accessibility-final / PR #23; база 0bd06ff, CI этапа 01 success. Владелец согласовал этап 02. Новый ReaderWorkPool.swift (приоритеты, coalescing, отмена по подписчикам, лимиты и поколения) и MangaImagePipeline.swift (общий byte registry для warm/display, bounded decode, отдельный NSCache, адаптация без снижения legacy разрешения). App.swift: интеграция, auto readiness, per-page error, очистка reader cache; UI и форматы данных не менялись.
- Добавлены Tests/ReaderWorkPoolTests.swift и вызов в Tests/run-reader-tests.sh. Синтаксис bash проверен, локального swiftc/Xcode нет. CI после коммита и ручные замеры/QA ожидаются. Не считать NSCache лимитом полной RAM; HTTP cache rules сохранены, последовательный no-store запрос может повториться. Этап 03 не начинать без согласования.

- 2026-12-19: CI [50412331790](https://github.com/lanc1r-png/hehe-ios/actions/runs/50412331790) для кодового коммита `a70088dc943d6f22a069ed3eb27a3464c7df72db` — success: оба набора Swift-тестов, XcodeGen, Release iphoneos, упаковка и upload IPA. На физическом iPhone сценарии ещё не проверены. Кэш обложек оставлен 260 MiB, новый reader cache 160 MiB — суммарные настроенные бюджеты могут быть выше прежнего общего кэша; это не измеренный пик RAM. Сравнить память на реальном устройстве, не объявлять выигрыш до измерений. Этап 03 не начинали.

## Reader Engine 2.0 — 2026-12-19, этап 03
- База 8381834, design/accessibility-final / PR #23. Новый MangaPager.swift и ReaderPagerState.swift: native slide/pageCurl, интерактивный fade, единое состояние и окно соседних хостов; App.swift: интеграция и блокирование перелистывания при зуме; MangaImagePipeline.swift: чтение готового изображения из cache. Ранобэ BookPager и MangaStrip не заменялись. Новых зависимостей нет.
- Tests/ReaderPagerStateTests.swift и общий runner, дополнительные signposts, план и QA обновлены. Локально Xcode/swiftc отсутствуют; CI и ручная приёмка ожидаются. Изменения вида: curl на весь viewport; Reduce Motion отключает curl. Не заявлять выигрыша FPS без измерений. Этап 04 только после согласования.

- 2026-12-19: CI [50413843829](https://github.com/lanc1r-png/hehe-ios/actions/runs/50413843829) для кодового коммита `1bc2eb1009dd3b398e16f410f8863b5557070c7e` — success: все три набора Swift-тестов, XcodeGen, Release iphoneos, упаковка и upload IPA. Ручная приёмка, реальный hitch rate и peak RAM на iPhone не подтверждены. Этап 04 не начат.

## Reader Engine 2.0 — 2026-12-19, этап 04
- База 780b40f, design/accessibility-final / PR #23. MangaStripCell.swift (UIImageView, lifecycle, отмена/поколения, видимый retry/status, VoiceOver), MangaStrip.swift (native layout, сохранение якоря, пакет ratio, coalesced callbacks), ReaderStripGeometry.swift (чистая геометрия и бинарный поиск). Terminal card остаётся SwiftUI; App.swift, MangaPager, кэш, форматы и сеть не изменены.
- Tests/ReaderStripGeometryTests.swift и общий runner, signposts, план и QA обновлены. Локально bash -n успешен, swiftc/Xcode нет. CI, реальные жесты, крупные текстуры, RAM и FPS ещё требуют проверки. Не изменена политика декодирования; tile rendering не вводили. Этап 05 только после согласования.
- CI 50424351893: предыдущие три набора тестов пройдены, новый не скомпилировался из-за отсутствия явного import CoreGraphics на macOS. Исправлено в geometry и тесте; также обеспечен первый отчёт после появления view в окне. Повторный CI требуется.

- 2026-12-19: CI [50424467706](https://github.com/lanc1r-png/hehe-ios/actions/runs/50424467706) для кодового коммита `4848b822bacf74d01f43231098d7c3407418f1dd` — success: четыре набора Swift-тестов, XcodeGen, Release iphoneos, упаковка и upload IPA. Реальная прокрутка, крупные полотна, VoiceOver, офлайн, пик RAM и hitch rate требуют ручной проверки на iPhone. Этап 05 не начат.

## Reader Engine 2.0 — 2026-12-19, этап 05
- База 9645168, design/accessibility-final / PR #23. ReaderGesturePolicy.swift + App.swift (FitScrollView, ZoomableImageView, AutoScroller, MangaReaderView), MangaPager.swift, MangaStripCell.swift, MangaStrip.swift: zoom/pan/tap arбитраж, только видимый host выполняет tap, VoiceOver zoom/fade, явная остановка автохода при взаимодействии/фоне, hard pause отдельно от image timeout, clock-based end dwell без Task. Без изменения форматов, кэша, анимаций/стилей, источников, структуры комментариев.
- Tests/ReaderGesturePolicyTests.swift и общий runner, план/QA обновлены. Локально bash -n успешен, swiftc/Xcode нет. CI и ручные проверки ожидаются. Этап 06 не начат.
- CI 50429988073: все пять тестовых наборов и XcodeGen пройдены, Release остановлен на совпадении имени приватного метода Coordinator.accessibilityScroll с UIKit NSObject.accessibilityScroll. Переименован в handleAccessibilityScroll, семантика не изменена; повторный CI требуется.

- 2026-12-19: CI [50430239482](https://github.com/lanc1r-png/hehe-ios/actions/runs/50430239482) для кодового коммита `e455c9809c3e8c464055e3d9e84933719c3003f1` — success: пять наборов Swift-тестов, XcodeGen, Release iphoneos, упаковка и upload IPA. UIKit-жесты, VoiceOver, off/on по сценам, офлайн-чтение и замеры на iPhone ещё требуют ручной проверки. Этап 06 не начат.

## Reader Engine 2.0 — 2026-12-19, этап 06
- База 8dcd756, design/accessibility-final / PR #23. ReaderAdvancedLayout.swift, MangaSpreadView.swift, MangaReaderPreferences.swift, MangaReaderSettings.swift, App.swift, ReaderStripGeometry.swift, MangaStrip.swift, MangaStripCell.swift: опциональные бесшовные соседние главы только в ленте, масштабирование самой ленты и двухстраничные развороты с выбором оригинала для комментариев/Live Text/закладок. Все три выключены по умолчанию; первая, широкие и неизвестные страницы одиночные; новые зависимости/код Aidoku отсутствуют.
- Tests/ReaderAdvancedLayoutTests.swift, runner, план и QA обновлены. bash -n успешен, Swift/Xcode локально отсутствуют; CI и ручная проверка ожидаются. Временный zoom, reloadData при смене окна, нет измерений FPS/RAM. Этап 07 только после согласования.
- Уточнение этапа 06: terminal card следует за горизонтальным viewport при zoom, чтобы не исчезнуть за краем ленты; поведение проверить на устройстве.

- 2026-12-19: CI [50431463315](https://github.com/lanc1r-png/hehe-ios/actions/runs/50431463315) для `b083b64d6298ce61972838d33e0ed70c69780323` — success: шесть Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa). Уточнение terminal card `ba44337aef6cabaef7f8fb0552969a3c45243bd9`: [50431803569](https://github.com/lanc1r-png/hehe-ios/actions/runs/50431803569), success: шесть Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa). Физический iPhone, сеть, VoiceOver и Instruments не проверены. Этап 07 не начинали.

## Reader Engine 2.0 — 2026-12-19, этап 07
- База b281270, design/accessibility-final / PR #23; CI этапа 06 success. ReaderResourcePolicy.swift, ReaderSystemResources.swift, App.swift, MangaImagePipeline.swift, MangaReaderTools.swift: системные runtime-бюджеты, power/thermal/memory/scene notifications, диапазон CADisplayLink автохода, readiness sampler, отмена speculative preload, сериализация и отмена Live Text. Не меняли исходное разрешение, форматы/настройки, диск/загрузки, UIKit manual paging и три анимации, язык/зависимости. Cache clear на выходе касается только decoded reader images; повторное открытие может снова декодировать из диска.
- Tests/ReaderResourcePolicyTests.swift, runner, план и QA обновлены. bash -n прошёл; Xcode/swiftc локально недоступны; CI и ручная приёмка ожидаются. 120 Hz — верхний запрос OS, не обещание FPS. NSCache — бюджет, не предел всего RAM. В условиях ограничений снизилась speculative предзагрузка; текущие и видимые страницы сохраняются. Этап 08 только после согласования.
- Уточнение этапа 07: initial system budget рассчитывается до регистрации thermal observer, чтобы соответствовать требованию Foundation.
- Pure prefetchWindow: тесты фактических индексов, порядка и batch в нормальном/экономном/thermal режимах; текущая страница запрашивается отдельно.

- 2026-12-19: CI [50434762766](https://github.com/lanc1r-png/hehe-ios/actions/runs/50434762766) для `986836a1a0adb6bb11c56f78e9520675471a68f9` — success: семь Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa). Уточнения prefetchWindow/initial thermal state `5168685942cb3b02b559dedf958d0a4fa41d6986`: [50434902997](https://github.com/lanc1r-png/hehe-ios/actions/runs/50434902997), success: семь Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa). Физический iPhone, сеть, VoiceOver, Instruments, батарея и VisionKit runtime не проверены. Этап 08 не начинали.

## Reader Engine 2.0 — 2026-12-19, этап 08
- База 5168685, design/accessibility-final / PR #23 draft. CI этапа 07 success (50434902997). Проверены 18 исходников/runner по SHA. App.swift + ReaderAdvancedLayout.swift: загрузка главы/повтор с проверкой epoch и chapterID, предотвращение stale completion/error; остальные функции, параметры, язык/зависимости и данные не изменены.
- Tests/ReaderIntegrationTests.swift и runner: cross-stage матрица 4032 случая + сохранения/генерация запросов. READER_DEVICE_CHECKLIST.md — самостоятельный чек-лист для владельца, приоритеты и форма баг-репорта; READER_QA.md и план обновлены. bash -n прошёл; Swift/Xcode/iPhone недоступны; CI и аппаратная приёмка ожидаются. Не считать финальный этап полностью принятым без ручной проверки, не объединять PR в main.

- 2026-12-19: финальный CI [50435753789](https://github.com/lanc1r-png/hehe-ios/actions/runs/50435753789) для `2a09ec377917fd14f534a90b96de4d9409c4d304` — success: все восемь наборов Swift-тестов (включая 4032 cross-stage случая), XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa, artifact 17288361917). Все восемь этапов реализации завершены; ручная приёмка и аппаратные замеры не выполнены, статус PR #23 draft, не объединять. Владелец получает READER_DEVICE_CHECKLIST.md и команду сборки; дальнейшие исправления — по результатам реального QA.

## Reader Engine 2.1 — 2026-12-19, этап 01
- design/accessibility-final / PR #23 draft; база f6a22ea, CI 2.0 50435753789 success. Владелец согласовал этап 01, новый постоянный план READER_ENGINE_2_1_PLAN.md. Этап 02 без согласования не начинать.
- MangaImagePipeline.swift, ReaderImageFetchPolicy.swift, App.swift, MangaStrip.swift, MangaStripCell.swift: bounded remote retry/mirror ordering, стабильное окно предзагрузки, резерв transport, безопасное состояние видимой ячейки/меню при загрузке, инкрементальные соседние главы. Не меняли исходное разрешение, сохранения, загрузки, HentaiLib, анимации или оформление. Причина конкретного сетевого сбоя и приборный эффект не подтверждены.
- Tests/ReaderImageFetchTests.swift + runner; Linux без Swift/Xcode, CI и ручная проверка ожидаются. См. READER_ENGINE_2_1_PLAN.md и READER_QA.md.

- 2026-12-19: CI [50451241745](https://github.com/lanc1r-png/hehe-ios/actions/runs/50451241745) для e59e66baaa8396304900cb81394f540757b635de завершён success: девять Swift-наборов, XcodeGen, Release iphoneos, упаковка IPA и artifact upload. Физическая приёмка/сеть/память/плавность не подтверждены. Этап 02 не начат.

## Reader Engine 2.1 — этап 02, 2026-12-19
- База fe39beb, design/accessibility-final / PR #23 draft; владелец согласовал восстановление book curl. ReaderBookGeometry.swift, MangaPager.swift, MangaSpreadView.swift, App.swift: центрированная родная pageCurl рамка, фиксация при интерактивном/программном переходе, фактическое decoded/cropped sizing, отдельно tap полей, screen-fit развороты; slide/fade, source IDs, ReaderPagerState, ранобэ, этап 01 сохранены. Входящая страница иной пропорции может иметь внутренние поля до конца перехода, zoom остаётся в рамке. CI pending, UIKit/iPhone ещё не проверены. Tests/ReaderBookGeometryTests.swift + runner. Этап 03 не начинать.

- 2026-12-19: первая CI [50452066107](https://github.com/lanc1r-png/hehe-ios/actions/runs/50452066107) — девять прежних тестов прошли, новый тест не скомпилировался из-за неоднозначного .nan; исправлен явный CGFloat.nan. Итоговый CI [50452180923](https://github.com/lanc1r-png/hehe-ios/actions/runs/50452180923) для `34850c3d43681a99930d71f5a23de11ca8cf5603` — success: десять Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA. UIKit-жесты/физический iPhone/производительность не проверены. Этап 03 не начат.


## Reader Engine 2.1 — этап 03, 2026-12-19
- design/accessibility-final / PR #23 draft; база d3fa451. Hehe/App.swift, ReaderCommentSelection.swift: один native large detent, нейтральный закреплённый header с адаптивным scope picker, immutable chapter/source snapshot; прокрутка списка отдельно, page statuses отделены, прежний кеш/compose/реакции/сортировка сохранены. Никаких изменений загрузки, pager, настроек или общего Glass.
- Tests/ReaderCommentSelectionTests.swift + runner; план, QA и device checklist обновлены. Swift/Xcode отсутствуют локально; CI success, iPhone не проверен. Следующий шаг — ручная проверка C03a–C03f; этап 04 вне текущей задачи.

- 2026-12-19: CI [50453063861](https://github.com/lanc1r-png/hehe-ios/actions/runs/50453063861) для `399ae5448345850d86aefe33d6327c00db44b5c4` — success: все 11 Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload неподписанного IPA (Hehe-unsigned-ipa, artifact 17295379176). Локально bash -n runner success, Swift/Xcode нет. Физический iPhone, визуальные анимации, VoiceOver и Instruments не проверены. Этап 04 вне задачи.


## Reader Engine 2.1 — этап 04, 2026-12-19
- design/accessibility-final / PR #23 draft; база 67f917e. Hehe/MangaStrip.swift, ReaderChromePolicy.swift и App.swift: untinted regular Glass, legacy regularMaterial, opaque accessibility fallback, единые верхняя/нижняя поверхности, semantic foreground и поддержка темы, native sliders, активные акценты. Контролы/комментарии/положение/загрузка и pager прежние. Этап 05 вне задачи.
- Tests/ReaderChromePolicyTests.swift + runner, план/QA/checklist. CI success, визуальная/аппаратная приемка не выполнена. Следующий шаг — ручная проверка G04a–G04f.

- 2026-12-19: CI [50492000208](https://github.com/lanc1r-png/hehe-ios/actions/runs/50492000208) для `b556fd5b8b8af0281ccb5b0af47b1e53f8452e09` — success: 12 Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa, artifact 17311287221). Локально bash -n runner success, Swift/Xcode нет. Визуальный контраст, доступность, iOS 16 runtime, iPhone 17/iOS 27.3 и Instruments требуют ручной проверки. Этап 05 вне задачи.


## Reader Engine 2.1 — этап 05, 2026-12-19
- design/accessibility-final / PR #23 draft; база a53fa2d. MangaReaderSettings.swift + ReaderSettingsPresentation.swift: собственные плитки режимов/анимаций, нативные контролы, адаптивные карточки, подразделы и визуальная схема tap zones. Все прежние bindings, поля, ключи, ограничения и reset сохранены; App.swift/engine/settings models не изменены.
- Tests/ReaderSettingsPresentationTests.swift + runner, план/QA/checklist. Локально bash -n success, Swift/Xcode нет; CI success, iPhone не проверен. Следующий шаг — ручная проверка S05a–S05f. Этап 06 вне текущей задачи.

- 2026-12-19: CI [50493968998](https://github.com/lanc1r-png/hehe-ios/actions/runs/50493968998) для `e49cd1387bc40d9503ce16ea2cff1b267a19e16c` — success: 13 Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa, artifact 17312147869). Локально bash -n runner success, Swift/Xcode нет. Внешний вид, VoiceOver/Dynamic Type, iOS 16 runtime, сохранения на устройстве и Instruments требуют ручной проверки. Этап 06 вне текущей задачи.


## Reader Engine 2.1 — этап 06, 2026-12-19
- Стартовый HEAD f93030c70d2f2d073dd4693f3cf1e9fe5d946dd5, PR #23 draft; CI документации этапа 05 [50494402780](https://github.com/lanc1r-png/hehe-ios/actions/runs/50494402780) success. Сверены актуальные исходники/контракты всех пяти этапов, offline localPages, source IDs, native curl/slide/fade, resource windows, sheets, settings storage и runner.
- Найдено два конкретных несоответствия: CommentsViewModel.reload очищал items, но оставлял pageIDs/partialPages, из-за чего после отправки возможны пустые или устаревшие page comments; и настройки детектировали auto только по типу/пропорциям, игнорируя действующую seamless session. Это вывод по коду, не воспроизведённые на iPhone сбои.
- Исправлено: reload инвалидирует поколение запросов, очищает page IDs/partial/loading и replies одновременно с items; просроченные completion не записывают данные/не сбрасывают флаги нового запроса. После send/reply перечитываются текущая выбранная и исходная страница reader (без дубля), параллельно с первым запросом главы; постраничный post_page, API, cache chapter IDs, sheet и позиции неизменны. Общие комментарии используют тот же безопасный reload без sourcePages.
- Единая ReaderSettingsPresentation.automaticStrip для режима reader и отображения settings: auto остаётся лентой при активной бесшовной сессии даже в короткой соседней главе, явный pages/scroll имеет прежний приоритет. Никаких изменений persisted keys, форматов, качества изображений, загрузчика, Glass, анимаций, SDK min iOS 16 или зависимостей.
- Добавлен ReaderEngine21IntegrationTests, 14-й набор: 2304 комбинации auto/pages/scroll, detected/seamless/session/scope, RTL, анимация, Reduce Motion, spreads, Reduce Transparency; в каждом случае четыре ресурсных профиля. Проверяются sparse source restore, rebase и incremental edits, local-first URL ordering, HTTP budget, pager cancel, curl bounds/freeze, контекст post_page, generation invalidation, chrome policy и неизменность options. Это deterministic Swift, не network/UI tests.
- Все 13 предыдущих наборов сохранены. Bash syntax локально; Swift/Xcode и физический iPhone недоступны. CI и аппаратная приёмка отдельно. Не считать пройденными реальную сеть, 60/120 Гц, Instruments, батарею, UI, VoiceOver и iOS 16 runtime без измерений. HentaiLib API/auth не изменялись. PR не объединять.
- Следующий шаг: аппаратная приёмка владельцем по READER_DEVICE_CHECKLIST.md; не закрывать незаполненные тесты. Команда сборки на Mac прежняя, либо скачать unsigned IPA CI.

- 2026-12-19: итоговый CI [50502514923](https://github.com/lanc1r-png/hehe-ios/actions/runs/50502514923) для `29909f4dc4b3e9da0b53e1521f428cbe5700531c` — success: все 14 Swift-наборов (включая 4032 прежних и 2304 новых cross-stage cases), XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa, artifact 17315348649). Локально bash -n runner success, Swift/Xcode нет. Все шесть этапов реализации завершены; аппаратная приёмка, сеть, UI/VoiceOver/Dynamic Type, iOS 16 runtime, 60/120 Гц и Instruments не проверены. Кандидат на установку, не окончательно принятая сборка. PR #23 draft, не объединять. Следующий шаг — установить IPA и выполнить READER_DEVICE_CHECKLIST.md.


## Аппаратная регрессия книжного перелистывания — 2026-12-19
- Владелец показал скрин манги с практически прямой полосой сгиба и референс-видео из собственной читалки ранобэ: динамический диагональный загиб, видимый бледный зеркальный оборот, завершение или отмена жеста. На скрине чёрные поля неподвижны. Точный SHA установленного IPA неизвестен.
- Сравнение 3b615d2 / актуального HEAD 52eadc9: Manga BookPager ранее был односторонним, но работающий Novel BookPager использует themedBack=true / isDoubleSided=true и отдельные обороты. MangaPager 2.1 оставался isDoubleSided=false. Это подтверждённое отличие конфигурации, не доказательство единственной причины визуальной регрессии.
- Исправление ограничено режимом book: нативный UIPageViewController .pageCurl с одинарным spine.min, отдельные физические front/back и корректные пары для setViewControllers. Оборот — нейтральная бумага, 16% зеркальный отпечаток уже декодированных изображений (без запросов и дополнительных загрузчиков; при отсутствии кэша чистый лист). Оборот не имеет номера прогресса, жестов или VoiceOver. Для RTL зеркалится физический порядок разворота; front/back смежность покрыта тестом во всех позициях, включая end card. Геометрия листа/неподвижные поля, защита от изменения размера в полёте, zoom, исходные номера и Reduce Motion сохраняются. Slide/fade/лента/ранобэ не изменены.
- Оборот использует кэш исходных изображений, не точный снимок обрезки/зона увеличения; сгиб и тени рассчитывает UIKit. Swift/Xcode/iPhone недоступны локально; автоматические тесты и IPA via CI, визуальное подтверждение только на устройстве. Проверить захват за верхний и нижний углы, левый/правый край, медленный диагональный жест и удержание, отмену и быстрый свайп, taps/slider, RTL/LTR, две страницы, разные пропорции, zoom, Reduce Motion, отсутствие прогресса на обороте. PR #23 draft, не объединять.

- CI [50509635214](https://github.com/lanc1r-png/hehe-ios/actions/runs/50509635214) для `2bee3734e0a0635da5ce1fd57ad87755938f561f`: success, все 14 Swift-наборов, XcodeGen, Release iphoneos, упаковка IPA и artifact upload (Hehe-unsigned-ipa, 17318661930); bash -n runner локально success. Точный внешний вид и движение загиба на iPhone 17/iOS 27.3 не подтверждены; требуется повторная аппаратная приёмка по видео владельца.


## Просмотр аниме и обложки — 2026-12-19
- Ветка design/accessibility-final / PR #23; база b5ba73e, CI предыдущего документационного коммита 50510142931 success. По скринам владельца: старый экран эпизода тесно размещал озвучку/качество между стрелками, AirPlay выбирал Mac, но приёмник не воспроизводил видео; владелец также запросил двойной тап для полноэкранной обложки. SHA установленного IPA неизвестен.
- App.swift: отдельная навигация предыдущая/текущая (меню всех серий)/следующая, карточки озвучки и качества с SF Symbols, нейтральные системные поверхности вместо акцентного фона, системное меню и заметная строка AirPlay, доступность/Dynamic Type, оформление комментариев только для эпизодов (сортировка, реакции, ответы, отправка и исходный episode ID сохранены). Видео остаётся нативным; нет зависимостей. TitleHero общий для аниме/книжных тайтлов: двойное касание или явная кнопка открывает TitleCoverViewer; крупнейший URL, запасные существующие варианты, декодирование максимум 4096 px, масштабирование pinch/double tap, закрытие/повтор. Кэш каталога и reader engine не изменены.
- AirPlay: обнаружено использование AVURLAssetHTTPHeaderFieldsKey (Apple Developer Forums thread 671139 отмечает, что API не поддерживается); это возможная, но не измеренная причина отказа приёмника. AnimePlaybackPolicy ставит стандартный URL без специальных заголовков перед старыми fallback-вариантами, включая существующие CDN; повторные одинаковые попытки исключены. Нативный AVRoutePickerView.prioritizesVideoDevices, allowsExternalPlayback, сохранение AVPlayer при смене качества/зеркала, наблюдение за external playback/ошибкой окончания и защита от устаревших item callbacks; автоматическое снижение качества по presentationSize==zero отключено при внешнем воспроизведении. Для Kodik native fullscreen тот же direct-first с прежним fallback при отказе. Не добавлены прокси, обход ограничений, изменения авторизации. Заголовки старого пути по-прежнему могут не работать на приёмнике; UI предлагает другое легитимное видео/системный повтор экрана и повтор попытки. Реальные AirPlay, CDN, PiP, VoiceOver и качество обложек требуют устройства.
- AnimePlaybackPolicyTests добавлен 15-м Swift-набором в существующий CI, проверяет порядки/дедупликацию. ANIME_PLAYER_QA.md — отдельный чек-лист. Swift/Xcode локально недоступны; CI отдельно, PR не объединять.

- CI [50511746900](https://github.com/lanc1r-png/hehe-ios/actions/runs/50511746900) для `0bc2d2e4c5024eca05f280971ef7801fd3c46463`: success, 15 Swift-наборов, XcodeGen, Release iphoneos, упаковка и upload IPA (Hehe-unsigned-ipa, artifact 17319488414). bash -n runner success. Физический AirPlay, UI, масштабирование и проверка качества обложек не выполнены; следующий шаг — установить IPA и проверить ANIME_PLAYER_QA.md.


## Карточка тайтла и повторная аппаратная регрессия плеера — 2026-12-19
- Владелец запросил убрать кнопку с обложки, оставить двойной тап, улучшить резкость, добавить сведения о выпуске и расписание, исправить невидимый текст качества и убрать дублирующий AirPlay. Скрин показывает, что внешний экран выбран, но Mac не декодирует видео; причина на стороне CDN/AVFoundation пока не подтверждена.
- TitleHero: без видимого оверлея; двойной тап и default accessibility action. Viewer: перебор явных URL оригинала/large/xl/default/md/thumbnail, сравнение декодированных размеров, лимит 4096; полотно <1800 px — Core Image Lanczos до 2x/2400 px, мягкий sharpen 0.22, off-main, GPU по умолчанию, оригинал при сбое. Большие изображения и каталог/reader не фильтруются. Upscale не восстанавливает утраченные детали.
- AnimeLib detail: запрос releaseDate/time/episodes_count/episodesSchedule/publisher и опциональный country, fallback при 400/422 и к прежнему details. Поля documented in https://github.com/MrTimoxaYT/libsocial-api-unofficial-docs (неофициально, реальные authenticated responses недоступны в окружении). items_count total/uploaded, даты расписания только из episodesSchedule, японский календарь, не created_at и не прогноз; отсутствующие поля не выдумываются. JSON fixtures — синтетические и не подтверждают фактический ответ сайта. Метаданные не меняют сохранённый Anime/History, кроме optional Cover URL с обратной совместимостью.
- Player: независимые полноширинные строки озвучки и качества, нативные Menu с текущими значениями, убран дополнительный AVRoutePickerView. Системный AirPlay остаётся внутри VideoPlayer; аудиосессия playback/moviePlayback активируется, внешний маршрут наблюдается, stall watchdog 3×4 с без прогресса (пауза не ошибка). Пользовательский режим повтора экрана отключает внешнее воспроизведение AVPlayer и сохраняет качество/позицию при retry, выбор Mac через Пункт управления. Возврат к системному AirPlay доступен; Safari — диагностический fallback. Не добавлен прокси и не обходятся ограничения источника. Прямая передача в Mac, фактическое качество, VoiceOver и расписание реального тайтла требуют устройства. Новый 16-й набор TitleMetadataTests, расширен AnimePlaybackPolicyTests. PR #23 draft, не объединять.


## Компактный счётчик страниц — 2026-12-19
- Ветка design/accessibility-final / PR #23; база 54c87fb, CI 50515388204 success. Счётчик в MangaReaderView сохранился, но MangaReaderOptions.showProgress по умолчанию false; это подтверждённая причина скрытия для новых/несохранённых настроек, фактическое значение на iPhone неизвестно.
- Включён default true без изменения схемы сохранений; сознательно не перезаписываем уже сохранённые false (они неотличимы от прежнего дефолта). Настройки → Экран → Счётчик страниц при скрытом меню позволяет включить его для текущей глобальной/индивидуальной области. Компактная нейтральная системная glass-капсула по центру снизу, только скрытое меню, текущая загруженная глава, без перехвата жестов. Доступность, прежний fallback iOS 16 и Reduce Transparency сохранены. ReaderChromePolicy ограничивает счётчик исходным диапазоном страниц, в том числе end card. Настройки, жесты, декодирование и плеер вне задачи не менялись.
- Tests/ReaderChromePolicyTests.swift: видимость и границы; Tests/ReaderPositionTests.swift: default enabled и round-trip старого false. READER_QA.md обновлён. Swift/Xcode/iPhone локально недоступны; CI отдельно, визуальную проверку на iPhone не считать пройденной до аппаратной приёмки. Не объединять PR.


## Reader Floating Glass — этап 01, 2026-12-21
- Владелец согласовал редизайн читалки и отдельный последующий этап фильтров каталога. База design/accessibility-final / f37b929, CI 50530413834 success. Рабочая ветка reader/floating-glass-stage1; отдельный draft PR к design/accessibility-final, не объединять до согласования. Smart Bubble PR #40 остаётся самостоятельным и не включён в эту ветку.
- Hehe/App.swift: три независимые верхние поверхности (круг закрытия, капсула названия, капсула настроек и списка глав); нижний прогресс, две круглые главы и центральная капсула инструментов. Убраны общий фон и разделители. В ленте сохраняются отдельная плавающая кнопка комментариев только при открытом меню и капсула автопрокрутки. Нативный нейтральный mangaReaderGlass, существующий GlassGroup, legacy и Reduce Transparency fallback. Системный Slider с compact controlSize и областью 44 pt (размер бегунка определяется ОС), основные кнопки 48 pt, адаптивный заголовок и fallback узкой строки инструментов. Полноэкранный счётчик без изменений.
- Обработчики, состояние, engine, gestures, офлайн, форматы и настройки не изменены. READER_QA.md дополнен ручными сценариями. Локально Swift/Xcode нет; статически проверено, что код до/после изменённого блока и скрытый счётчик не изменены. CI следует проверить; фактическое преломление стекла, размеры и поведение на iPhone не подтверждены.
- Следующий шаг: собрать и проверить на iPhone. Этап 02 — фильтры каталога (категории, поиск жанров и тегов, период выпуска с проверкой API источников), пока не начат.


## Catalog Filters — этап 02, 2026-12-21
- База reader/floating-glass-stage1 / 5a47e63, PR #41, CI 50685631330 success. Отдельная ветка catalog/filters-stage2; draft PR к предыдущему этапу, без объединения.
- App.swift: нативный Form с категориями, searchable списки и видимый выбранный раздел, draft с применением/отменой, сброс, год/диапазон и быстрые десятилетия, активный чип, сохранение фильтров/сортировки по ключу текущей платформы без сохранения поискового запроса. Каталог сохраняет прежнюю сортировку/пагинацию и чипы; ошибки поздней страницы видны.
- Исправлено смешивание типов: API /constants возвращает общесетевые site_ids, декодирование отдельной DTO (не меняются сохранённые NamedItem), фильтрация для текущего Site-Id, дедупликация, алфавит и явные ошибки/повтор загрузки. Если site_ids отсутствуют, ничего не выдумываем, сохраняем параметры источника. Страна/происхождение для ранобэ представлено текущим types[], отдельный неподтверждённый country не отправляем. Исключения тегов не реализованы — контракт не подтверждён.
- Год передаётся year_min/year_max (неофициальные сведения https://github.com/Edgarchuk/MangaLibApi); при известных годах за пределами периода ошибка, не подмена выдачи. Неизвестный год не отклоняем, поскольку метаданные могут отсутствовать. Живые API на всех платформах не подтверждены. Сведения о site_ids: https://github.com/LLIJIYAPNIK/libsocial-sdk/blob/main/docs/api-notes.md.
- Добавлены CatalogFilterPolicy.swift, CatalogFilterPolicyTests.swift, runner и CATALOG_FILTER_QA.md. Swift/Xcode локально недоступны; CI и физическая проверка ожидаются. Следующий шаг: отдельный аудит и исправление вылета книжного перелистывания по сообщению владельца; не объединять PR.


## Аварийный вылет при переключении «Как книга» — 2026-12-21
- Владелец сообщил о вылете при выборе книжного режима. Точная платформа, установленный SHA и crash .ips пока неизвестны. База catalog/filters-stage2 / 81377a0 (PR #42), включает PR #41. Отдельная ветка reader/book-curl-crash-fix, draft PR к этапу 02.
- Аудит: MangaPager при включении book пользовался double-sided native curl, отдельными front/back-контроллерами, кэшем оборотов и менял параметры native pan; прямой причины crash без .ips не доказано. В BookPager ранобэ найдено конкретное нарушение контракта: themedBack=true / isDoubleSided=true со spine.min, но setViewControllers([h]) и при установке, и при переходе. Контракт Apple: https://developer.apple.com/documentation/uikit/uipageviewcontroller/setviewcontrollers(_:direction:animated:completion:).
- Исправление безопасности: оба режима используют native .pageCurl с .min и одним front, isDoubleSided=false; оборот формирует UIKit (зеркальный пользовательский оборот с белой бумагой временно убран, вид может отличаться). MangaPager: удалены custom BookBack/кэш, bookBackImages; геометрия листа/центрирование/fit и другие анимации оставлены. Не меняем max touches у системного book pan, не начинаем программный переход в активном pan, возвращаемся к pending selection после него. Novel BookPager: ReaderPagerState сериализует программные переходы и interactive/cancel; single front, сохранены backColor темы, native gesture, source index, Reduce Motion для программных переходов.
- ReaderPagerState.swift + Tests/ReaderPagerStateTests.swift: один front вместо устаревшей схемы физического оборота, проверка границ и обратимости RTL/LTR; старые тесты interactive/cancel/queued selection сохранены. READER_QA.md новый checklist. CI и физический iPhone ещё не проверены, нельзя гарантировать устранение вылета или сходство с Apple Books. Если вылет повторится, нужен .ips (Настройки → Конфиденциальность и безопасность → Аналитика и улучшения → Данные аналитики, Hehe/Yume, время сбоя). Не объединять.


## Сохранение исходной страницы манги — 2026-12-21
- Владелец запросил удалить Manga Live Text (копирование, перевод) и заменить кнопку на загрузку текущей страницы. База reader/book-curl-crash-fix / f6111a2, PR #43, CI 50686801637 success. Ветка reader/save-original-page; отдельный draft PR к #43, без объединения.
- App.swift: нижний SF Symbol arrow.down.to.line, блокировка повторного запроса и прогресс, snapshot исходной страницы/главы при тапе, выбор одного файла для разворота, вертикальная лента учитывает измеренный ключ главы и страницы; карточка конца не экспортируется. Подтверждение после сохранения, ошибки/резервное сохранение в Файлы. Удалён экран MangaLiveTextSheet, state, analyzer/interaction, импорты VisionKit/Translation из MangaReaderTools.swift и упоминание в MangaReaderSettings.swift. Smart Bubble PR #40 остаётся самостоятельным; настройки, закладки, комментарии, pager и офлайн-скачивание глав не меняются.
- MangaImagePipeline.swift: originalImage использует существующий byte registry/HTTP cache, raw URL, local-first, штатные mirror/retry и таймаут. Не экспортирует UIImage, crop, фильтры, zoom или экран; MangaOriginalImage.swift сохраняет оригинальные Data и определяет тип через метаданные ImageIO, без декодирования в полный растр. Источник предоставляет один путь и зеркала, более высокие варианты не выдумываем, не обещаем качество выше исходника.
- MangaPageExporter.swift + project.yml: PhotoKit add-only, NSPhotoLibraryAddUsageDescription, импорт исходного ресурса с расширением и именем, fallback FileDocument при отказе доступа/неподдерживаемом формате; файл сохраняет исходные байты. Фактическое поведение Photos и форматы webp/avif требуют устройства.
- Tests/MangaOriginalImageTests.swift + runner проверяет PNG/JPEG, точное равенство исходных байтов, расширение и отказ HTML/пустого файла. READER_QA.md дополнен. Swift/Xcode локально отсутствуют; CI и ручная проверка ожидаются.


## Восстановление офлайн-чтения — 2026-12-21
- Владелец сообщил: «Скачанное» показывает чёрный экран с жёлтым предупреждением или повторно всплывает меню загрузок; физический SHA неизвестен. База reader/save-original-page / 0227b7f, PR #44, CI 50690755739 success (тесты, сборка Release, IPA). Рабочая ветка reader/offline-library-fix, отдельный draft PR к #44.
- Аудит: SettingsView открывал OfflineLibraryView через destination-view NavigationLink, затем список использовал value-link Novel с регистрацией на дочернем экране; обычная NovelDetailView запускала сетевую загрузку полного тайтла и показывала меню скачивания. Точный системный warning на iPhone не воспроизведён. Теперь один OfflineRoute на корне Settings NavigationStack для обоих переходов; OfflineTitleView — локальная карточка и список сохранённых глав, кнопка продолжения по ID, поиск, подтверждение удаления главы, fullScreenCover reader из неизменяемого snapshot. Обложка только с диска; без запроса тайтла/списка глав.
- MangaReaderView и NovelReaderView: offlineOnly открывает только локальные файлы и главы, не запрашивает соседей с сервера и не отправляет view/подгрузку комментариев; локальные прогресс, история, закладки, перелистывание и сохранение страницы остаются. В ранобэ slug больше не нужен для локального чтения; отсутствующая иллюстрация показывает ошибку вместо запроса сети. Маркер прочитанного ставится после успешной загрузки. Обычная карточка при offline fallback также запускает локальный режим; меню загрузок скрыто.
- OfflineStore: прежняя папка/manifest.json/.img и схема сохранены. Метаданные отсутствующих в свежем списке скачанных глав удерживаются; старые пропуски восстанавливаются по ключам manifest, при наличии данные номера/тома читаются из chapter JSON, иначе явный ID. MangaService.localPages использует тот же парсер и индексы, что загрузка, проверяет существование и размер файлов; не удаляет и не перескачивает автоматически. При реально отсутствующем файле даётся текст ошибки; повреждения самих изображений могут обнаруживаться на этапе декодирования. Разделение хранилищ платформ не менялось.
- OfflineChapterPolicy.swift, OfflineTitleView.swift, App.swift, Tests/OfflineChapterPolicyTests.swift, runner, READER_QA.md. Проверки CI ожидаются, Swift/Xcode и iPhone локально недоступны; обязательна ручная проверка в авиарежиме после холодного запуска/возврата в список. Не объединять.

- CI 50708154238: предыдущие 18 Swift-наборов прошли; новый тест поймал stale URL resource-values после перезаписи пустого файла (строка 26). Проверка локального файла теперь читает актуальные атрибуты FileManager, повторный CI нужен.

## Download Engine 2.0 — 2026-12-21
- Ветка download/engine-2, база reader/offline-library-fix / 57ac723 (CI 50708294975 success). Отдельный draft PR, не объединять.
- App.swift, DownloadQueuePolicy.swift, DownloadCenterView.swift, OfflineTitleView.swift: сохраняемая очередь по source/title/chapter, пауза/продолжение, приоритет, отмена, повтор, Wi-Fi, лимит без сброса, проверка изображений и ремонт с повторным использованием исправных страниц, защита от автоочистки, запас глав и поездка, автозагрузка новых глав при обновлении тайтла.
- DownloadLiveActivity.swift, Shared/DownloadActivityAttributes.swift, DownloadActivityExtension, project.yml: Live Activity с общим прогрессом, без названия тайтла в уведомлении. Требуется проверка подписи расширения на iPhone. Фоновая работа ограничена iOS; не гарантируется непрерывная загрузка при force-quit.
- Tests/DownloadQueuePolicyTests.swift, runner, DOWNLOAD_ENGINE_2_QA.md: тесты логики и ручной чек-лист; Xcode/Swift отсутствуют локально. CI новой ветки и iPhone pending. Остаточные ограничения описаны в QA (жёсткий дисковый лимит, фоновое обнаружение релизов, скорость обработки).
- Сборка владельца: `cd ~/Projects/hehe-ios && git fetch origin && git switch download/engine-2 && git pull --ff-only && ./build-ipa.sh` (локальный скрипт не в репозитории).

## Library 2.0 — 2026-12-21
- Download Engine 2.0 опубликован по явному разрешению владельца: PR #46, коммит a57c4f1, CI 50834440401 (на момент подготовки queued). Ветка library/collections-2, отдельный draft PR поверх download/engine-2, не объединять.
- App.swift, LibraryCollectionPolicy.swift, LibraryCollectionsStore.swift, LibraryCollectionsView.swift: переключатель «Библиотека / Коллекции» в избранном; обычные и умные коллекции по платформе, личные теги и оценки, повторный просмотр/чтение, маркер исключения из будущих рекомендаций, сохранение фильтра, локальные массовые статусы/коллекции/теги и очередь скачивания книг. Существующие серверные папки и прогресс без миграции; fav.library.v2 входит в бэкап через ранее существующий префикс.
- Tests/LibraryCollectionPolicyTests.swift, runner, LIBRARY_2_QA.md. Проверка Swift/Xcode и физического устройства локально невозможна; требуется CI. Ограничения: на основе текущих избранных/доступных метаданных, не глобальная библиотека всех платформ; личные оценки не отправляются на сервер; повторный просмотр — флаг, будущие рекомендации пока не реализованы.
- Команда сборки после проверки CI: `cd ~/Projects/hehe-ios && git fetch origin && git switch library/collections-2 && git pull --ff-only && ./build-ipa.sh` (скрипт локальный, не в репозитории).

## Release Calendar — 2026-12-21
- База library/collections-2 / e395266 (PR #47 CI 50835495572 queued на момент проверки); Download Engine PR #46 CI 50834440401 и 50835470720 success. Ветка calendar/release-1; отдельный draft PR, не объединять.
- App.swift, TitleMetadata.swift, ReleaseCalendarPolicy.swift, ReleaseCalendarStore.swift, ReleaseCalendarView.swift: календарь внизу главной обычных площадок, недели и фильтры, нативное episodesSchedule и точность дат, фактические главы MangaLib/RanobeLib, кеш и ограниченная фоновая очередь запросов, opt-in локальные уведомления и финальная запланированная серия. Никаких придуманных дат; HentaiLib исключён из общего календаря.
- Tests/ReleaseCalendarPolicyTests.swift, runner, RELEASE_CALENDAR_QA.md. Ограничения: не полный глобальный каталог; подписки на студии и постоянный push не реализованы; главы обнаруживаются при обновлении; физический iPhone и Xcode/Swift локально недоступны. CI новой ветки pending.
- Сборка после CI: `cd ~/Projects/hehe-ios && git fetch origin && git switch calendar/release-1 && git pull --ff-only && ./build-ipa.sh` (локальный скрипт владельца).

## Personal Discovery — 2026-12-21
- База calendar/release-1 / d587b1a (PR #48 CI 50838702489 success); Library PR #47 CI 50835495572 success. Ветка discovery/personal-1, отдельный draft PR поверх calendar/release-1, не объединять.
- DiscoveryPolicy.swift, DiscoveryView.swift, App.swift: локальный рейтинг по истории/избранному, оценкам, жанрам, тегам, авторам, коллекциям/повторному чтению; негативные сигналы; объяснение совпадений, холодный старт, исключения/восстановление на базе Library 2.0, планы и фильтр по подтверждённой длительности серии. Панель внизу главной обычных площадок.
- Метаданные уточняются явно, через штатный API, до 16 карточек за действие; кеш разделён по площадкам; профиль вкусов не передаётся. Пул текущих лент, не полный глобальный каталог. Tests/DiscoveryPolicyTests.swift, runner, PERSONAL_DISCOVERY_QA.md. Swift/Xcode/iPhone локально недоступны; CI и ручной тест обязательны.
- Сборка после CI: `cd ~/Projects/hehe-ios && git fetch origin && git switch discovery/personal-1 && git pull --ff-only && ./build-ipa.sh` (локальный скрипт владельца).

## Apple Ecosystem — 2026-12-21
- База discovery/personal-1 / 16afb76 (PR #49 CI 50841888392 success). Ветка apple/ecosystem-1, отдельный draft PR, не объединять.
- Shared/YumeWidgetData.swift, Hehe/WidgetBridge.swift, DownloadActivityExtension/YumeContentWidgets.swift: общий WidgetBundle, домашний/lock-screen «Продолжить чтение», «Продолжить просмотр», «Ближайшие релизы»; малый/средний, аксессуарные форматы. Локальный opt-in snapshot, отдельная приватность экрана блокировки, исключены HentaiLib/Кино, срок актуальности дат, без сетевых запросов из расширения. App.swift: валидированные yume-widget deep links к известному тайтлу/autoContinue или общему центру загрузок; смена платформы и обновления snapshot при истории/сворачивании; ReleaseCalendarStore.swift обновляет после кеширования.
- DownloadLiveActivity.swift, DownloadActivityWidget.swift: активность очереди/пауза/ожидание/ошибки/завершение, ссылка на центр, сериализация обновлений. Нет гарантии постоянной работы iOS в фоне.
- project.yml, YumeWidgets.entitlements, CI: одна общая App Group, URL scheme, проверка вложенного appex. Подписание App Groups обоих targets обязательно; сторонние подписчики могут не предоставить entitlement. Без него приложение продолжает работать, виджеты без данных. Tests/YumeWidgetTests.swift, runner, APPLE_ECOSYSTEM_QA.md. Swift/Xcode/iPhone локально недоступны; CI unsigned и ручная проверка подписи обязательны.
- Сборка после CI: `cd ~/Projects/hehe-ios && git fetch origin && git switch apple/ecosystem-1 && git pull --ff-only && ./build-ipa.sh` (локальный скрипт владельца).

## Universal Search 1 — 2026-12-21
- Ветка search/universal-1 от apple/ecosystem-1 (17fa3cf); draft PR #51. Главная/Каталог: единый поиск с источниками, авторы, локальная библиотека, заметки, опечатки и раскладка; удалён Cinema (Kino.swift, настройки, вкладки), старый выбор мигрирует на anime; сохранён нативный аниме-плеер. Исправлен обязательный Widget.init() после CI 50843672360 (failure). YUME_ROADMAP.md сохраняет идеи; UNIVERSAL_SEARCH_QA.md — ограничения и приёмка.
- Файлы: App.swift, UniversalSearchPolicy.swift, UniversalSearchView.swift, WidgetBridge.swift, YumeContentWidgets.swift, Tests/UniversalSearchTests.swift и runner. Локально Swift/Xcode нет; CI, живые API и физический iPhone требуют проверки. Не мержить без согласования.
- Дополнение PR #51: поиск по названию внутри FilterSheet сохранён вместе с фильтрами, в локальном индексе учитываются метаданные очереди загрузок; первый CI 50847519891 в очереди.

## Selective downloads and Reader Vision magnifier — 2026-12-21
- База search/universal-1 / e9a3a269, PR #51, CI 50847851502 success. Ветка reader/magnifier-downloads, отдельный draft PR.
- DownloadCenterView, SavedDownloadsView, App.swift, DownloadQueuePolicy: явное меню одного тайтла, мультивыбор и подтверждение, оба физических хранилища в центре; scoped библиотека сохранила offline route. Отмена выбранных заданий, await активного writer перед удалением, блок enqueue и отключение автозагрузки удалённых тайтлов, очистка protection только после успеха; история/избранное/закладки не затронуты. Manga/Hentai используют общую физическую папку, раздельный ranobe. Ошибки диска/manifest сообщаются.
- MangaMagnifierView, ReaderMagnifierPolicy: новая иконка лупы в читалке, отдельный экран, snapshot исходной страницы в т.ч. разворот/лента, смещённая круглая лупа 2–5×, слайдер длинной страницы, original bytes local-first, отдельный bounded decode до 8192 px/8MP, fallback существующего изображения, без изменения pager/zoom/сохранений. Не Smart Bubble/panel reading.
- Tests/ReaderMagnifierPolicyTests.swift, расширение DownloadQueuePolicyTests и runner, READER_MAGNIFIER_QA.md/YUME_ROADMAP.md. Локально Xcode/Swift нет, CI и физический iPhone требуют проверки. Не мержить без согласования.

## Reader Vision 1 — 2026-12-21
- База reader/magnifier-downloads / c4dbfee, PR #52 (CI 50852324456 in_progress на момент проверки). Ветка reader/vision-1, отдельный draft PR.
- MangaReaderPreferences/Settings: необязательные master+4 флага (общие/индивидуальные), один пункт Reader Vision в настройках и один sparkles menu в reader; отключённые инструменты убираются, все off скрывают меню; default on, распознавание только при открытии. Лупа сохранена.
- ReaderVisionPolicy.swift / ReaderVisionViews.swift / App.swift: bounded grayscale gutter heuristic, RTL/LTR, long-page/full fallback, выделение/удаление/сброс областей; guided crop, свайп или кнопки, переход по страницам в snapshot главы, restore через seek только при изменении страницы; Smart Bubble 2 локальные Vision text rectangles + группировка/поля/ручной fallback, не точное распознавание контура и не OCR/перевод; grid 240px lazy thumbnails, chapter source ID, safe jump. Original local-first pipeline, bounded decode 8192/8MP; memory warning drops image; underlying pager/strip gestures untouched. Ручные коррекции только в сессии.
- Tests/ReaderVisionPolicyTests.swift + runner (27 targets), READER_VISION_QA.md/YUME_ROADMAP.md; локально Xcode/Swift отсутствуют, CI и физический iPhone pending. Не мержить. Не гарантировать точность распознавания на произвольной манге.

## Reader Vision stability 2 — 2026-12-22
- База reader/vision-1 / 2078cf37; предыдущий CI 50855294185 failure, job cancelled. Новая ветка reader/vision-stability-2, отдельный draft PR, не мержить автоматически.
- Видео владельца показывает внезапный перенос лупы; исправлен дискретный выбор положения во время одного жеста, фиксирован статус качества, отложена смена изображения до завершения жеста. Smart Bubble теперь отдельный tap-to-crop экран без последовательности и OCR: локальная растровая граница светлого облачка + текстовая геометрия и crop вокруг касания при неудаче; для сложных открытых контуров возможен только fallback. Панели: тонкие/наклонные границы с перекрывающимися crop, сохранены RTL/LTR и ручные коррекции. Python-прототип новой геометрии на двух снимках владельца вернул 4 основные области вместо одной, синтетика 3; это не подтверждение работы Swift/UIKit/Vision. Кадры и видео не добавлены в репозиторий.
- Виджеты: общий конфиг YUME_APP_GROUP в обоих targets, фактическое состояние контейнера, read-back snapshot, проверка подписанного IPA scripts/check-widget-signature.sh. Подписчик обязан предоставить одну зарегистрированную App Group обоим targets, код не может выдать entitlement. Не удалять приложение/данные для диагностики.
- Swift/Xcode/iPhone недоступны локально. Добавлены тесты геометрии и synthetic panels/bubble; git diff --check и bash -n успешны. CI и ручная проверка устройства ожидаются. См. READER_VISION_STABILITY_QA.md.

- 2026-12-22, PR #54: CI 50938341026 — Reader regression tests и XcodeGen success, сборка Release failure (MangaMagnifierView.swift:127, параметр image затенял свойство @State). Уточнено self.image при завершении жеста; логика не менялась. Повторный CI ожидается, проверка физического iPhone не выполнена.

## Reader Vision panel quality 3 — 2026-12-22
- База reader/vision-stability-2 / c1081f18, PR #54, CI 50960822514 success. Новая ветка reader/panel-quality-3, отдельный draft PR.
- Три скриншота владельца (страницы 1–3) показывают пере-сегментацию, пустые поля и разрезанные рисунки. ReaderVisionPolicy: раздельные неперекрывающиеся cores для рекурсии и overlap лишь при финальном crop; минимальный размер относительно исходной страницы, integral map распределённого локального контраста, валидация обоих детей до выбора кандидата, более строгая поддержка разделителя и отвергание обрезанных краевых полос. При сомнениях оставляем крупную область. ReaderVisionViews: объединение соседних кадров через меню, ручные коррекции сохранены в сессии. Smart Bubble, лупа, загрузки и настройки не изменены.
- Tests/ReaderVisionPolicyTests.swift: текстурированные синтетические панели, узкие поля и фон, стабильность наклонного разделения, merge. Python-прототип проверен на приблизительном растре трёх скриншотов (красные рамки удалялись для анализа, оригинальные страницы недоступны), уменьшил число областей, наблюдается недосегментация. Это не результат нативного Swift/Vision на iPhone. Swift/Xcode локально отсутствуют; CI и iPhone pending.
- Следующий этап по согласованию: Yume Glass, оригинальная Y-эмблема раскрытой книги/крыльев из сложенных стеклянных лент, коралл #FF4D5E, графит, светлое/тёмное/прозрачное/монохромное оформление. Пока иконки/asset catalog не менялись.

## Yume Glass app icon — 2026-12-22
- База reader/panel-quality-3 / eb9f56d0, PR #55, CI 50963276484 success. Ветка design/yume-glass-icon, отдельный draft PR.
- По согласованному концепту создан Y-символ сложенных коралловых стеклянных лент (книга/крылья), 1024×1024, прозрачный foreground; по отзыву владельца переработан матовый вариант в более глубокое рубиновое стекло с бликами на сгибах, создана светлая и нейтральная тональная версия того же силуэта. Нативный Hehe/AppIcon.icon: жемчужный light, графитовый dark, mono/clear/tinted рендерит iOS; XcodeGen fileTypes.icon file:true, старый AppIcon.appiconset fallback с light/dark/tinted + синхронизирован root icon-1024.png для локальных скриптов. CI больше не перезаписывает каталог одним PNG.
- Tests/validate-app-icon.py прошёл локально, bash/JSON/diff проверены. Icon Composer JSON собран по доступным примерам, а не экспортирован из GUI (полной публичной схемы нет). Проверка Xcode/CI и физического iPhone ожидается, фактическое clear/tinted оформление зависит от ОС и обоев. См. YUME_GLASS_ICON_QA.md. Bundle ID, настройки, загрузки, читалки и плеер не менялись.

## Icon resource size optimization — 2026-12-22
- База design/yume-glass-icon / ab40d8b4, PR #56, CI 50965580453 success. Ветка build/compact-ipa, отдельный draft PR.
- Реально распакованы оба CI IPA: до 6,440,958 B, после 10,231,633 B. Сжатый Assets.car 944,633 -> 4,786,843 B, сжатый executable 5,288,168 B одинаков в обоих. В Assets.car есть native icon stack, три 1024px fallback renditions, три исходных слоя. Изменение веса не связано с логикой приложения.
- ASSETCATALOG_COMPILER_OPTIMIZATION=space в основном target. scripts/compact-ipa.sh компилирует тот же AppIcon.icon для конкретной модели iPhone18,3 и baseline iOS 26.0 через actool; новая отдельная unsigned IPA, оригинальная универсальная сохранена. Проверяет native icon stack и все три compiled appearances, неизменность всех остальных файлов по SHA256 и фактическое уменьшение размера; отказ при signed IPA. CI публикует универсальный и компактный артефакты отдельно. Artwork, слои, bundle ID и пользовательские данные не изменены.
- bash -n, git diff --check, source icon validation локально; Apple toolchain/новый размер и iPhone pending. Не обещать точный выигрыш до CI. См. IPA_SIZE_QA.md.

## Reader Vision — компактный Smart Bubble и порядок кадров — 2026-12-22
- База build/compact-ipa / 54d45b77, PR #57 (CI 50976408129 в очереди на момент проверки). Ветка reader/bubble-layout-order, отдельный draft PR.
- ReaderVisionViews.swift / ReaderVisionPolicy.swift: только crop исходного облачка с фиксированной геометрией, без фоновой плашки; положение рядом с выделением, маленький крестик, доступ к другим областям. Панели сортируются после детекции по строкам сверху вниз, справа налево по умолчанию, LTR доступен в меню «…» и сохраняется отдельно от направления обычной читалки. Ручные области и выбранный кадр сохраняются при смене направления. Алгоритмы распознавания, данные, иконки и паковка не менялись.
- ReaderVisionPolicyTests.swift: геометрия компактного crop, RTL 3→1→5→4→2→6→7 по отчёту, LTR и synthetic column-first. READER_VISION_QA.md обновлён. Linux без Swift/Xcode/iPhone; git diff --check и bash -n, CI и устройство требуют проверки. Не мержить. Следующая сборка владельца: cd ~/Projects/hehe-ios && git fetch origin && git switch reader/bubble-layout-order && git pull --ff-only && ./build-ipa.sh

## Reader Vision — асимметричные панели и навигация — 2026-12-22
- База reader/bubble-layout-order / 9b3e81f4, PR #58 CI 50977678043 success (push). Новый draft PR reader/panel-layout-navigation. Не мержить.
- ReaderVisionPolicy.swift: полные горизонтальные группы первичны; при отсутствии разделения по горизонтали — порядок столбцов с учётом RTL/LTR, fallback для пересекающихся областей. Ориентиры BUBBLE/Лайфхакер и уточнение владельца 1→3→2→4→5→6, длинная панель «Фух» целиком. Подтверждённый общий горизонтальный разделитель приоритетнее вертикального; смешанная тонкая граница (тёмный контур/светлый промежуток, малый сдвиг) требует контраста с обеих сторон и распределённого подтверждения в пяти сегментах. Не гарантировать точность на всех рисунках.
- ReaderVisionViews.swift: правая кнопка всегда следующий кадр, левая предыдущий; единый navigationTarget для доступности и перехода; свайп остаётся в направлении RTL/LTR. Smart Bubble, обычный ридер, данные, иконки и загрузки не менялись.
- Tests/ReaderVisionPolicyTests.swift и READER_VISION_QA.md: обе схемы владельца, пример трёх кадров под широким, синтетическая смешанная граница, переходы. Python проверил только детектор evidence на синтетическом примере, не Swift/UI; git diff --check и bash -n прошли. Swift/Xcode/iPhone не доступны локально; CI и физическая приёмка нового PR ожидаются. Следующая сборка владельца: cd ~/Projects/hehe-ios && git fetch origin && git switch reader/panel-layout-navigation && git pull --ff-only && ./build-ipa.sh

## Reader Vision — непрерывные режимы Smart Bubble и лупа — 2026-12-22
- База reader/panel-layout-navigation / cc09460e, PR #59, CI 50979984444: regression tests и XcodeGen success, Release ещё проверялся. Новая ветка reader/continuous-vision, отдельный draft PR.
- Smart Bubble: ReaderVisionPageCursor (индекс/ревизия) и компактные общие кнопки страниц, горизонтальные свайпы с учётом обычного направления чтения, отмена и отбрасывание устаревших задач загрузки/анализа, сброс crop на переходе и прокрутке. Распознавание и компактный crop не изменены. Лупа использует эту же сессию страниц, сохраняет 2…5× и размер линзы (три варианта) внутри сессии, скрыта до касания новой страницы; меню скрыть/показать; свайпы по изображению по-прежнему управляют линзой, не навигацией. App.swift: единый sheet/возврат к последней успешно показанной странице текущей главы через существующий seek, без вмешательства в обычные жесты. Автопрокрутка не запускается под sheet; без изменений форматов, офлайн-хранилища и панельного режима.
- ReaderVisionPolicyTests.swift/ReaderMagnifierPolicyTests.swift: границы навигации, A→B→A, retry/stale generation, свайпы, размер/геометрия линзы. READER_VISION_QA.md обновлён. git diff --check и bash -n локально; Swift/Xcode/iPhone недоступны, CI и физическая приёмка ожидаются. Переход между главами в инструментах не реализован; параметры лупы сохраняются до закрытия сессии. Не мержить. Следующая сборка владельца: cd ~/Projects/hehe-ios && git fetch origin && git switch reader/continuous-vision && git pull --ff-only && ./build-ipa.sh

## Yume Frame — утверждённая иконка — 2026-12-22
- База reader/continuous-vision / f3fb2096, PR #60, CI 50980790896 success. Ветка design/yume-frame-icon, отдельный draft PR; не мержить.
- Владелец утвердил и предоставил готовый рисунок IMG_6053.jpeg (1408×1408). Использован непосредственно, без генеративного изменения лица/причёски. Native AppIcon.icon: прозрачный внешний фон, оригинальная композиция в 1024px, light #D5CCCA/dark #121216, один общий цветной слой + монохромный. Системные clear/tinted используют native appearance, фактическое оформление зависит от ОС. Удалены старые ribbon assets; fallback PNG и root icon синхронизированы. Уменьшение размера IPA не обещать до сборки.
- Tests/validate-app-icon.py, git diff --check и локальный визуальный просмотр 180/60px прошли. Xcode/iPhone недоступны; CI и приёмка всех системных оформлений ожидаются. Никаких изменений функций, кода приложения, bundle ID или данных. См. YUME_GLASS_ICON_QA.md. Сборка: cd ~/Projects/hehe-ios && git fetch origin && git switch design/yume-frame-icon && git pull --ff-only && ./build-ipa.sh

## Yume Frame — меньше внешних отступов — 2026-12-22
- База design/yume-frame-icon / 8ea884c4, PR #61; предыдущий CI 50994008570 reported failure, job cancelled; владелец собрал и установил локально (скриншот). Новая ветка design/yume-frame-scale, draft PR.
- Исходный утверждённый рисунок IMG_6053.jpeg сохранён, экспорт 892×900 в 1024×1024 (87.1%×87.9%), центрирование, внешняя кремовая кромка подрезана на 5px исходника, фрагменты не перерисованы. Синхронно изменены оба native PNG, три fallback и root icon; manifest, цвета, функции и данные без изменений. Локально validate-app-icon.py/diff check/preview 192px и приблизительная маска; фактическое системное clear и iPhone pending. Не мержить. Сборка: cd ~/Projects/hehe-ios && git fetch origin && git switch design/yume-frame-scale && git pull --ff-only && ./build-ipa.sh

## Smart Network Engine 2.0 — 2026-12-22
- База design/yume-frame-scale / 3a1daea2, PR #62. Ветка network/smart-engine-2, отдельный draft PR; не мержить. По согласованию владельца переработана обработка частых HTTP 429.
- Hehe/SmartNetworkEngine.swift: общий per-host scheduler, приоритеты, FIFO, ограничение частоты и параллельности, коалесцирование безопасных GET с учётом заголовков/авторизации/сессии/Wi-Fi, отмена подписок, Retry-After (секунды/HTTP date), адаптивное замедление и постепенное восстановление, один повтор GET, без повторов мутаций. App.swift: интеграция API, обложек, GIF, загрузок глав; отменён глобальный broadcast перезагрузок; сокращены рейтинговые/авторские запросы, сохранены результаты при refresh того же фильтра. MangaImagePipeline.swift: 429 без перебора зеркал, кэш и офлайн-файлы сохранены. WebKit/видеопотоки/Kodik не изменены; не обещать отсутствие 429.
- Tests/SmartNetworkEngineTests.swift и общий runner, SMART_NETWORK_QA.md. Локально git diff --check, bash -n; Swift/Xcode/iPhone недоступны, macOS CI и замеры на телефоне ожидаются. Сборка владельца: cd ~/Projects/hehe-ios && git fetch origin && git switch network/smart-engine-2 && git pull --ff-only && ./build-ipa.sh

- 2026-12-22, продолжение PR #63 (база 5fb21cfe, предыдущий CI 51077464859 ещё queued): добавлены приватный ограниченный RAM-кэш метаданных с TTL/HTTP directives/контекстом Site-Id и Authorization, независимый выбор платформы при async-запросах главной и каталога, принудительный pull-to-refresh, инвалидация при записи/авторизации/очистке, отказ от старого суточного общего кэша рейтинга, компактный баннер. Новый Hehe/NetworkStatusView.swift из Настройки → Память и данные: активные/ожидающие запросы по хосту, счётчики за запуск, размер и очистка API-кэша. Общий API остаётся общей квотой; не пытаться обходить 429. Код App.swift, SmartNetworkEngine.swift, NetworkStatusView.swift, Tests/SmartNetworkEngineTests.swift, SMART_NETWORK_QA.md. Проверено git diff --check и bash -n, Swift и iPhone недоступны, CI ожидается. Не мержить. Команда сборки та же (network/smart-engine-2).

- 2026-12-22, PR #63: CI 51080763839 для 9b004732 завершён failure: все регрессионные тесты, в том числе SmartNetworkEngineTests, и XcodeGen прошли; Release остановлен в NetworkStatusView.swift:60 (локальная let snapshot затенила @State). Исправлено присваивание self.snapshot в обработчике очистки API-кэша; сетевой движок и данные не изменены. Повторный CI требуется, на iPhone не проверено. Ветка network/smart-engine-2.


## Yume Fluid Glass — iPhone, этап 1 — 2026-12-24
- База network/smart-engine-2 / eafcfdcaa8f83d21cfe370109dca79a072c6e087, PR #63: CI 51134721653 — job cancelled, успешная сборка не подтверждена. Ветка design/fluid-glass-ios, draft PR #64. Только iPhone, macOS не меняли, не мержить.
- Hehe/YumeFluidTabBar.swift, Hehe/App.swift: отдельная плавающая капсула с тонким системным материалом, движущаяся настоящая линза glassEffect(.regular.tint), пружина, drag preview с переходом при отпускании, пять существующих вкладок, счётчик избранного и акценты платформ. Нативный TabView/AppRouter, исходная тактильная обратная связь, навигационные стеки и данные сохранены. Новая панель на корневых экранах, скрывается при push и клавиатуре; в дочерних экранах возврат через Back. Настройки → Внешний вид → Yume Fluid Glass (set.fluidGlass, выключение возвращает системную). iOS 16–25, Reduce Transparency, Increase Contrast, accessibility Dynamic Type и compact vertical size используют нативную панель; Reduce Motion отключает пружину. Ридер/плеер/сеть/хранилище не менялись.
- Исходники прочитаны обратно с GitHub и совпадают с подготовленными; проверены пять маркеров, TabView, badge, Haptics и прежние скрытия таб-бара. Xcode/Swift и iPhone недоступны; CI, визуальная проверка, интерактивный back, отсутствие двойной панели и производительность ожидаются. См. YUME_FLUID_GLASS_QA.md. Следующий шаг: собрать и показать запись работы на iPhone до распространения стиля на читалку.
- Сборка владельца: cd ~/Projects/hehe-ios && git fetch origin && git switch design/fluid-glass-ios && git pull --ff-only && ./build-ipa.sh (локальный скрипт владельца; в репозитории отсутствует). Альтернатива — GitHub Actions.


## Yume Fluid Glass — iPhone, этап 2 — 2026-12-24
- База design/fluid-glass-ios / c1d83f3a, PR #64; CI 51603801019 завершился cancelled job, владелец показал работающий локальный IPA. Утверждены исправления: исчезновение при смене платформ, рывки, слишком большая панель и матовый эффект. Ветка design/fluid-glass-ios-v2, отдельный draft PR к предыдущей ветке; не мержить. Только iPhone.
- Hehe/App.swift: постоянный root shell, .id(platform) только у TabView, отдельный нижний layout slot без наложения на контент; сохранены AppRouter, нативная навигация, fallback, клавиатура и Haptics.select(). Hehe/YumeFluidNavigationPolicy.swift и Hehe/YumeFluidTabBar.swift: проверка актуальной платформы, root marker/visit, отложенная проверка selection, единая анимация без bounce и конкурирующего press-scale, bar 54 pt + 2 pt снизу, tap 48 pt, 19 pt иконки, одна нативная glassEffect(.regular) на всей капсуле, компактный tinted highlight 42 pt, единый drag preview с committed selection. Фон слота тематический, не обложки, чтобы контент не приходилось читать через стекло; сохранена существующая платформенная snapshot-анимация. Читалки/плеер/сеть/данные/macOS не менялись.
- Tests/YumeFluidNavigationPolicyTests.swift, Tests/run-reader-tests.sh и YUME_FLUID_GLASS_QA.md: покрыты утерявшие актуальность lifecycle events, A-B-A, switch/push/back, метрики, границы жестов; локально Swift/Xcode отсутствуют, проверки источников и bash -n, CI и физическая QA ожидаются. Следующий шаг — принять на iPhone 17, не распространять на читалку до подтверждения. Сборка владельца: cd ~/Projects/hehe-ios && git fetch origin && git switch design/fluid-glass-ios-v2 && git pull --ff-only && ./build-ipa.sh.

## Stabilization 1.0 — Stage 01 — 2026-12-27
- Owner rejected experimental Fluid Glass navigation (both stages) in favor of the native iOS Liquid Glass tab bar. This supersedes the Fluid Glass acceptance/extension plans above.
- Restore App.swift and test runner from network/smart-engine-2 (eafcfdca); remove the experimental Swift files and policy tests. Keep all pre-experiment reader, network, download, icon and storage changes. No preference or user-data migration; old set.fluidGlass value is simply unused.
- The tree of runtime files must match eafcfdca. Validate 28 prior test suites, full unsigned Release IPA and physical iPhone 17 navigation before acceptance. No claim of device validation until actually tested.

## 2026-12-27 · Architecture 2.0 / 00
- Reference 5f2c167, run 52047688430. scripts/measure-ipa.py verified both reference IPAs and recorded Tests/Baselines/5f2c167.json. ARCHITECTURE_2_QA.md tracks pending physical iPhone 17 measurements. No app changes in this commit. Stacked with stage 01 for draft review, no merge.

## 2026-12-27 · Architecture 2.0 / 01
- architecture/01-profile-isolation, draft PR to stabilization/08-release. App.swift, ProfileViewModel.swift, ProfileScope.swift separate account, platform and target, reject superseded folder/page results and scope remote friends/genre caches. No legacy deletion or reassignment. Local manual friends unchanged.
- Tests/ProfileScopeTests.swift in Tests/run-reader-tests.sh. Local Python integrity suite, icon validation, shell syntax and reference IPA pair passed. Swift compilation and candidate IPA require CI. Physical checks in ARCHITECTURE_2_QA.md remain pending. Next, review stage 01 before any Release optimization. Do not merge automatically.

## 2026-12-27 · Architecture 2.0 / 02
- architecture/02-release-size from c224491 (PR 74, run 52078470963 passed and both IPA checksums verified). Draft stacked on stage 01. CI retains normal artifacts and tests copied binaries with Apple strip and matching dSYMs. scripts/release-size.py, Tests/test-release-size.py, build-ipa.yml, ARCHITECTURE_2_QA.md.
- Synthetic checks and local reference verification passed. Check CI comparison.json, UUIDs, real device and symbolication before promotion. No merge or default distribution change.

## 2026-12-27 · Architecture 2.0 / 03
- architecture/03-networking stacked on PR 75 c9fe9f0, run 52080483078 passed. Stage 02 compact 7567967 → 5366556 bytes, UUIDs verified. No merge.
- CoverImages.swift, CoverRequestPolicy.swift, App.swift, SmartNetworkEngine.swift, LibAPI.swift, AnimePlayer.swift. Cancel owned prefetch, promote visible reads, scope decoded caches, suppress duplicate diagnostics, honor host cooldown and retry temporary errors only. Added CoverRequestTests and SmartNetworkEngineTests in the regression runner. See ARCHITECTURE_2_QA.md.
- Local IPA Python suites, icon validation and bash syntax checked. Swift, Release and new IPA require CI. Device timings and signed QA pending. Next stage 04 after review.

## 2026-12-27 · Architecture 2.0 / 04
- architecture/04-storage-launch stacked on #76 ebce25a, CI 52085301255 successful. Draft review only. OfflineStore and DownloadManager extracted from App.swift. StorageIO, StorageBackgroundTask, BackupManager, OfflineTitleView, DownloadCenterView, WidgetBridge, ActivityStats and WatchProgressStore handle serialized file work and lifecycle writes.
- Tests/StorageIOTests.swift added to Tests/run-reader-tests.sh. Python IPA tests, icon validation and bash syntax checked locally. Swift and Release need CI, physical stress, signed update and interrupted writes remain in ARCHITECTURE_2_QA.md. Keep stable branch untouched. Next stage 05 after review.

## 2026-12-27 · Architecture 2.0 / 05
- Current branch architecture/05-swiftui, draft PR targeting architecture/04-storage-launch (#77, 22c2b1d, run 52087798752 passed). No merge. App.swift split into HomeView, CatalogView, FavoritesView. ScreenProjections and FavoriteStatusContent scope updates by platform/title and index library lookups.
- Tests/ScreenProjectionTests.swift in Tests/run-reader-tests.sh and ARCHITECTURE_2_QA.md. Local Python IPA tests, icon and shell checks. Verify Swift, Release and IPA via Actions on this commit. No device performance claims. Next stage 06 reader after review.
- Mac with XcodeGen installed, from repo root: `git fetch origin && git switch architecture/05-swiftui && git pull --ff-only && xcodegen generate && xcodebuild -project Hehe.xcodeproj -scheme Hehe -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`

## 2026-12-27 · Architecture 2.0 / 06
- Current branch architecture/06-reader, draft PR targeting architecture/05-swiftui (#78, 54aca61, run 52089198102 passed). No merge. App.swift, MangaService, DownloadManager, MangaStrip, ReaderAdvancedLayout, ReaderImageFetchPolicy and MangaImagePipeline reuse chapter metadata, skip redundant CDN resolution and local disk warming, and advance prefetch by cursor. Decoding parameters, export and persisted data unchanged.
- Extended ReaderAdvancedLayoutTests and ReaderImageFetchTests. Local Python IPA suites, icon validation and bash syntax passed. Check Actions on this commit for Swift and Release. Device QA pending in ARCHITECTURE_2_QA.md. Next 07 player after review.
- Mac with XcodeGen, from repository root: `git fetch origin && git switch architecture/06-reader && git pull --ff-only && xcodegen generate && xcodebuild -project Hehe.xcodeproj -scheme Hehe -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`

## 2026-12-27 · Architecture 2.0 / 07
- Current branch architecture/07-player, draft PR targeting architecture/06-reader (#79, 1cd61e9, run 52090573080 passed). No merge. AnimePlayer, PlaybackObservers, AnimePlaybackPolicy, LibAPI and WatchProgressStore address player ownership, same-session reuse, web fullscreen checkpoints, server cache scope and periodic encoding.
- Tests/AnimePlaybackPolicyTests.swift and Tests/WatchProgressTests.swift via Tests/run-reader-tests.sh. Local Python IPA suites, icon and bash syntax checks passed. Check Actions on this commit. Physical PiP, AirPlay, interruptions and timings pending in ARCHITECTURE_2_QA.md. Next 08 final after review.
- Mac with XcodeGen, from repository root: `git fetch origin && git switch architecture/07-player && git pull --ff-only && xcodegen generate && xcodebuild -project Hehe.xcodeproj -scheme Hehe -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`

## 2026-12-27 · Architecture 2.0 / 08
- Current branch architecture/08-release, draft PR targeting architecture/07-player (#80, 64bd87d, run 52110690716 passed). Stable 5f2c167 untouched. App.swift, ReadPosStore, BackupManager, SessionContextPolicy fix continuous checkpoints, manual export and session-specific chapter receipts.
- Tests/ReleaseContinuityTests.swift via Tests/run-reader-tests.sh. scripts/verify-ipa.py, scripts/release-size.py and Python fixtures check device targets and report baseline deltas. Local baseline pair remeasured, Python suites, icon and shell checks run. Check Actions on this commit. Signed device validation remains in ARCHITECTURE_2_QA.md. No merge or promotion until review.
- Mac with XcodeGen, from repository root: `git fetch origin && git switch architecture/08-release && git pull --ff-only && xcodegen generate && xcodebuild -project Hehe.xcodeproj -scheme Hehe -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`

## 2026-12-27 · Design 2.0 / 00
- design2/00-audit → architecture/08-release e9cf347 (#81, cancelled build retried). DESIGN_2.md records source audit, user feedback, device scenarios and stage boundaries. No app changes. Next 01 and 02 authorized together. Native tabs and reader quality are mandatory.

## 2026-12-27 · Design 2.0 / 01
- design2/01-system → design2/00-audit (#82). Extracted Theme and shared controls to DesignSystem.swift with DesignPolicy.swift. Updated App, CatalogView, HomeView, FavoritesView and UniversalSearchView. New DesignPolicyTests in the regression runner. Local Python suites and shell checks, Swift and Release via Actions. Device contrast and Dynamic Type pending. Next 02.

## 2026-12-27 · Design 2.0 / 02
- design2/02-navigation → design2/01-system (#83), draft PR #84. NavigationChrome.swift, App.swift, CatalogView, HomeView, FavoritesView and RateLimitBanner in LibAPI.swift. Shared window inset, profile fade, native tab edges. DesignPolicyTests cover fade bounds. No reader, player, persistent data or platform routing changes.
- Python integrity, size, icon and shell checks locally. Swift regressions and Release IPA require the macOS Actions job. Follow DESIGN_2.md on iPhone 17 for visual acceptance. Stop before 03.
- Review removed residual +4 and -4 pt header offsets and ensured the legacy tab tint reads the initialized palette.

## 2026-12-27 · Reader comment control
- design2/reader-comments after #84. App.swift and READER_DEVICE_CHECKLIST.md. Always use the bottom island for a loaded page, including downloads. Offline comment requests require explicit opt-in on a manga platform. No offline preload. Source page and chapter freeze before opening. Python checks locally, ReaderCommentSelectionTests and Release via Actions. Device case C03g pending. Next Design 03 and 04.

## 2026-12-27 · Design 03
- design2/03-home on design2/reader-comments (#85). HomeView, HomeFeedPolicy, DiscoveryView, ReleaseCalendarView, NovelDetailView in App.swift. Compact history, scoped updates, unique shelves and positive matches, next chapter choice for completed online chapters. HomeFeedTests in regression runner. Python checks locally, Swift/Release via Actions, DESIGN_2.md on device pending. Next 04.

## 2026-12-27 · Design 04
- design2/04-catalog after #86. CatalogView, CatalogFilterPolicy, UniversalSearchView and CatalogFilterPolicyTests. Adaptive compact toolbar, removable conditions, one task per committed filter, duplicate ID guard. Retain year ranges, local query, universal search and platform settings. Local Python tests, Swift and Release via Actions. Verify device scenarios in DESIGN_2.md. Stop before 05.

## 2026-12-27 · Design 05
- design2/05-library on #87. FavoritesView, App, CatalogView, LibraryPosition and LibraryChapters. Separate status, saved position and release notices. Load one chapter list on demand with session checks. Added LibraryPositionTests to the runner. Local Python and shell checks, Swift/Release via Actions, device scenarios in DESIGN_2.md pending. Next 06.

## 2026-12-27 · Design 06
- design2/06-title on #88. TitleHero.swift, App.swift, TitleResumePolicy and TitleResumeTests. Adaptive cover header with native quick actions, library state and last position. One target calculation for episode label and player. Removed full-screen blurred covers on both detail screens. Local Python and shell checks, Swift/Release via Actions, visual and device validation pending per DESIGN_2.md. Stop before 07.

## 2026-12-27 · Stability follow-up
- fix/resume-library-network on design2/06-title (#89). App.swift moves external backup handling to Settings, removes repeated activation work, retains cached friends on unconfirmed responses and publishes comment batches incrementally. DownloadManager treats system expiration separately from user pause. SmartNetworkEngine limits CDN downloads to two background slots with normal host spacing and cooldown. ProfileScope, ReaderCommentSelection and corresponding tests updated. No model migration or image conversion.
- Local Python and runner syntax checks. Actions for native regression/build/IPA. On iPhone 17 test rapid app switching, background expiration vs manual pause, Wi-Fi restrictions, external backup preservation, profile per account/site, delayed and failed comment batches, original downloaded page hashes. No crash log or Instruments trace provided. Do not mark device behavior as verified. Stop before Design 07.
- #90 review: #88 and #89 standalone runs failed at LibraryChapters.swift catch variable shadowing. Renamed UI flag in this branch. Defer favorites as background requests and skip idle queue activation work.

## 2026-12-27 · Design 07
- design2/07-chapters on #90. App, PartHistory and VisitLog, bounded per-platform history and ID-based navigation. VisitLogTests added. Local Python/runner checks, CI and device cases per DESIGN_2.md. Next 08 without Wrapped.

## 2026-12-27 · Design 08
- design2/08-activity after #91. App.swift, ActivityCalendar, MonthDays and MonthDaysTests. Preserve existing profile header. Calendar reads activity.v1 with no new persistence. Local Python/runner checks, CI and device cases per DESIGN_2.md. Next optional privacy and settings.

## 2026-12-27 · Design 09
- design2/09-settings after #92. Settings categories, privacy filters and widget pause. PrivacyRules and PrivacyTests added to regression runner. Local Python/runner checks, CI and device cases per DESIGN_2.md. No stage 10.

## 2026-12-27 · Design 10
- design2/10-reader-player after #93. App.swift, ReaderChromePolicy, AnimePlayer, PlayerEpisodePicker, AnimePlaybackPolicy and policy tests. Local Python/runner checks, CI and manual checks in DESIGN_2.md. No changes to image decoding, export, storage formats or full-screen AVKit ownership.

## 2026-12-27 · Design 11
- design2/11-stabilization on #94 (d6f73cc, successful CI 52152663052), separate draft PR. App, BackupManager/DataSafetyPolicy, DownloadManager/DownloadQueuePolicy, FavoritesView/PrivacyRules/WidgetBridge, ReaderCommentSelection, ReadPosStore/ReadingPosition, PlayerEpisodePicker/WatchProgressStore. Six regression suites extended. Local Python, icon and runner checks before push. Check the push workflow for the Release IPA. Device comparison and acceptance scenarios in DESIGN_2.md. No merge or changes to stable.

## 2026-12-28 · Settings 2.0 · 01
- settings2/01-foundation, draft PR on design2/11-stabilization (#95, 33d45dd, verified run 52155914374). App.swift, SettingsLayout.swift and SettingsComponents.swift define grouped compact rows, platform accents, inline values, light/dark surfaces and scalable labels. SettingsLayoutTests in the regression runner check unique section membership and platform coverage. Local IPA Python checks, icon and runner syntax before push. Verify Release via Actions and check large text, light/dark and contrast on iPhone 17. Existing disclosure behavior remains until navigation work. Next 02 account, search and platform switcher.

## 2026-12-28 · Settings 2.0 · 02
- settings2/02-home on settings2/01-foundation (4c64285a). After #96. App, SettingsComponents, SettingsLayout, PrivacyRules and layout tests. Next 03 navigation and storage. Local Python IPA checks, icon and runner syntax before push. Swift tests and Release via Actions, visual and device validation pending.

## 2026-12-28 · Settings 2.0 · 03
- settings2/03-pages on settings2/02-home (f4d3b01b). After #97. App, SettingsComponents, SettingsStorage, BackupManager, SettingsLayout, PrivacyRules, layout tests. Next 04 QA and accessibility. Local Python IPA checks, icon and runner syntax before push. Swift tests and Release via Actions, visual and device validation pending.

## 2026-12-28 · Settings 2.0 · 04
- settings2/04-polish on settings2/03-pages (d617e253). After #98. App, SettingsLayout, SettingsStorage, PrivacyRules, SettingsLayoutTests. iPhone 17 QA — проверить навигацию назад и поиск Wi-Fi, контраст и VoiceOver с крупным шрифтом, смену четырёх платформ, экспорт и отмену, очистку кэша с офлайн-чтением. No merge. Local Python IPA checks, icon and runner syntax before push. Swift tests and Release via Actions, visual and device validation pending.

## 2026-12-28 · Settings 2.1 · 01
- settings21/01-dock on settings2/04-polish (7cac48a1). After #99. App, SettingsLayout, SettingsPlatformDock, SettingsLayoutTests. Switch using saved accents, with no second splash in Settings. Next 02 finishing touches. Local Python IPA checks, icon and runner syntax before push. Swift tests and Release via Actions, visual and device validation pending.

## 2026-12-28 · Settings 2.1 · 02
- settings21/02-visual on settings21/01-dock (2067a49b). After #100. App, SettingsComponents and SettingsPlatformDock. Reuse theme luminance for readable icons. Next 03 backup and storage status. Local Python IPA checks, icon and runner syntax before push. Swift tests and Release via Actions, visual and device validation pending.

## 2026-12-28 · Settings 2.1 · 03
- settings21/03-status on settings21/02-visual (6a25d1ca). After #101. Read metadata and image cache usage off main, show backup review and error states, test calendar and precedence. No changes to backup writes. Local Python IPA checks, icon and runner syntax before push. Swift tests and Release via Actions, visual and device validation pending.

## 2026-12-28 · Library & Discovery 2.0 · 01–02
- library2/01-02-updates-collections on settings21/03-status (b825395f, successful CI 52189873055). Release IDs, shared cancellable scan, per-title freshness, migration of legacy counts, incremental status with failure/cache, adaptive collections, position-based progress and offline shortcut for existing favorites. Files: FavUpdater, LibraryUpdatePolicy, NewInFavoritesView, App, LibAPI, BackupManager, LibraryChapters, LibraryCollectionPolicy/Store/View, regression tests and LIBRARY_DISCOVERY_2.md. Local Python IPA/size/icon checks and shell syntax; Swift/Release via Actions, device validation pending. Next 03–04 only after authorization; no merge.

## 2026-12-28 · Library & Discovery 2.0 · 03–04
- library2/03-04-discovery-calendar on library2/01-02-updates-collections (699c152f, verified workflow 52200460027). New DiscoveryCache, DiscoveryPolicy/View, HomeView, LibAPI, LibraryCollectionsStore; ReleaseCalendarPolicy/Store/View, LibraryUpdatePolicy, TitleMetadata and background pause. Three policy test suites extended. Local Python/runner checks, CI asynchronous at user's request, device acceptance in LIBRARY_DISCOVERY_2.md. No merge; final IPA after 08. Next 05–06 only upon authorization.

## 2026-12-28 · Library & Discovery 2.0 · 05
- library2/05-offline-library on library2/03-04-discovery-calendar (#104, 3925ea2, CI 52202058929 queued at start). OfflineLibraryShortcut, SavedDownloadsView, OfflineTitleView, OfflineStore/OfflineChapterPolicy, App, MangaService, DownloadManager/Center, Favorites/Home, LibraryCollectionsView. Direct all-platform local access, opened markers and safe resume, optional source provenance; legacy directories/media unchanged. OfflineChapterPolicyTests extended; local Python/runner checks, CI asynchronous per owner. Device QA in LIBRARY_DISCOVERY_2.md. No merge or final IPA; next 06 only with authorization.

## 2026-12-28 · Library & Discovery 2.0 · 06
- library2/06-offline-reliability on #105 (0dae143d; CI 52204040012 reader/IPA tests success but Release failed on DiscoveryCache.swift:191; split typed sorting here). OfflineIntegrity, OfflineChapterPolicy/Store/TitleView, MangaService, App, DownloadManager, StorageIO and regression tests. Read-only integrity scan, deliberate repair, preserve source ordinal/partial reading, block automatic chapter gaps, conservative completion-based eviction. No file migration or image conversion. Local Python/runner checks; CI asynchronous; real iPhone acceptance in LIBRARY_DISCOVERY_2.md. Final IPA after 08; no merge; next 07 with authorization.

## 2026-12-28 · Library & Discovery 2.0 · 07
- library2/07-smart-downloads on library2/06-offline-reliability (#106, e750eccd; job 161437303442 cancelled before compilation). DownloadManager/QueuePolicy, FavUpdater, App, DownloadCenterView, OfflineTitleView, tests and LIBRARY_DISCOVERY_2.md. Trip reserve, real size preview, explicit title keep, safe completed cleanup, active-source opt-in subscriptions in existing scanner, cache separation. Local Python/runner static checks passed; Swift and release build pending. No merge or final IPA; 08 only on authorization.

## 2026-12-29 · Yume 3.0 · 00–02
- Branch ecosystem3/00-02-foundation based on library2/08-backup-final (d4a1344a, verified CI 52263187920). Draft PR intended; no merge. YUME_3_FOUNDATION.md records baseline and QA, App.swift retries chapter-wide comments, WatchProgressStore uses common Swift package and guards persistence, project.yml and tests/runner updated. Existing library2 fixes retained. Swift/Xcode unavailable locally; new CI and devices pending. Next stage 03 after acceptance.

- 00–02 follow-up: extract shared SmartNetworkPolicy unchanged (including iOS-only background slot helper) with direct-source regression runner. Scheduler and transport remain platform-specific; no change to rate limits or cache behavior. CI pending.

## 2026-12-29 · Yume 3.0 · 03–05
- ecosystem3/03-05-continuity on 00–02 foundation: opt-in manual typed progress exchange, bounded coordinated file transport, local checkpoint and guarded native import, rewatch semantics, settings/continue integration, tests and QA in YUME_3_CONTINUITY.md. No server, auto sync, native Handoff, full library merge or final IPA. CI/device validation pending; prior foundation iOS job cancelled, Mac passed. No merge.

## 2026-12-29 · Yume 3.0 · 06–08
- Branch ecosystem3/06-08-auto-library-continuity: opt-in persistent-folder foreground sync, typed library ledger, safe deletion confirmation, common chapter-open set, Home continuity/device widgets. CloudKit not enabled; actual signed preflight documented. See YUME_3_ECOSYSTEM.md. No merge/final IPA; CI/device acceptance pending.

## 2026-12-29 · Yume 3.0 · 09–11
- ecosystem3/09-11-intelligence-offline-engines: shared explainable discovery modes, bounded offline work and portable media position policies; integrate existing native interfaces; regression tests in YumeCore. No external AI, server, media transfer or release merge. Build and device acceptance pending.

## 2026-12-29 · Yume 3.0 · 12 Design
- ecosystem3/12-design on 09–11. Shared semantic design tokens, accent contrast, accessibility surface policy and adaptive sizing. Native iOS tabs and Mac split navigation retained; no data/schema or reader image layout changes. Prior Mac CI 52488130852 passed, iOS 52487339220 job cancelled (not diagnosed compile error). See YUME_3_DESIGN.md. New CI and visual acceptance pending; no merge or release.

## 2026-12-29 · Yume 3.0 · 13 Connect
- ecosystem3/13-connect on Stage 12. Separate opt-in bounded read-only Connect scope with atomic file publication/revoke, validated confirmed native resume routes, Nino Desktop consumer and read-only Telegram command adapter. SwiftPM tests and Python command tests. No cloud bridge deployment, provider mutations, push or final release. See YUME_3_CONNECT.md; only device/CI verification remains for local integration.

- 13 Connect follow-up: exact-source v0.6.0 GAS patch + isolated private Drive reader/owner-gated direct command handler. Flag default off, explicit Drive OAuth and owner approval required, no deployment. Node 4 mock tests and patched-source syntax passed. Shared Swift contract remains unchanged; Mac pins the first Stage 13 core commit.

## 2026-12-29 · Yume 3.0 · 14 Ecosystem Hub
- ecosystem3/14-hub on Stage 13. Dedicated searchable ecosystem settings, real operation status and anonymous file-based devices, explicit read-only diagnostics, bounded local Documents fallback for Connect and manual progress with confirmation; existing backup, transports, schema and entitlement unchanged. Shared HubPolicy/HubLocalFiles and SwiftPM tests. No cloud bridge deployment or main merge. See YUME_3_HUB.md; Apple CI/device acceptance pending.

## 2026-12-29 · Stage 15 · Beta 3.0 (300)
- ecosystem3/15-beta builds on #115. Fixed HubTests argument order from failed run 52534318546. ConnectFiles skips redundant writes within 180 seconds and refuses a thirteenth publisher before creating an unreadable folder. ConnectTests added. App and extension versioned together in project.yml. No new schema or signing changes. Check CI, then verify private folder access, offline reader and player handoff on device. No main merge.

## 2026-12-29 · Stage 16 · Cloud backup follow-up
- ecosystem3/16-cloud-backup based on verified Stage 15 c23e9a6 (CI 52536873142). Separate external copy destination with a persisted security-scoped folder bookmark, unique per-installation filename, local-first save, coordinated atomic external write, and exact-byte ownership check. No change to v1 plist or existing local retention; external import is opt-in and staged through the existing restore policy. Manual continuity section explains why automatic sync disables manual transfers. Preserve existing sync/Connect settings and signing. DataSafetyPolicyTests extended; Apple build, provider behavior and signed iPhone QA pending. No merge to main.

## 2026-12-29 · Stage 18 · UX Polish
- ecosystem3/18-ux-polish on #118 (a64a2d8, successful CI 52545467394), proposed stacked PR to ecosystem3/17-quiet-updates. User approved all settings refinements, first dock concept and quiet new-release center. SettingsPlatformDock, SettingsComponents, SettingsLayout, PrivacyRules, App, EcosystemHubView, project.yml (3.0/301 both targets), QA YUME_3_UX_POLISH.md, expanded SettingsLayoutTests and Python quiet-update check in existing build workflow.
- Retains stage 16 backup and 17 quiet-updates, no restore/schema, media engine or sync changes. Preserve independent saved platform accents. New default warm Ranobe accent; no migration. Contextual Ranobe settings use reader's existing keys. Source-specific video quality/tracks stay inside player. Remote file records do not prove an online Mac.
- Local quiet-update structural test and bash syntax passed; no Swift/Xcode/device locally. New CI and signed iPhone visual QA are pending. Do not merge to main. Check new CI and QA; owner can build from this branch using XcodeGen and existing build script.

## 2026-12-29 · Local Library · iPhone only · ecosystem3/19-23-local-library
- 19 · Base #119 caa5342. LocalVolume, LocalBooks, LocalDecoder, LocalVolumeTests + runner. UUID-bound local catalog in Application Support, coordinated reads with scoped access, atomic staging, separate notes/progress and per-input errors. Decoder begins with individual pictures. No Mac changes or stage 24 sync. Runner syntax and quiet-update test passed locally, Swift/Xcode unavailable. Next 20 · PDF, comic archives, folders and reader. Check each GitHub Actions run. No merge.
- 20 · PR #120 after 2510cc1. LocalArchive, LocalDecoder, LocalReader + pinned libarchive in project.yml. PDFKit, folders and ZIP/CBZ mapped to generated filenames, first-page thumbnails, chapter/page navigation, reading position, zoom, spreads, RTL, scroll and BookPager, bookmarks and notes. YAML parsing, shell syntax and quiet-update test passed. Verify archive linkage, reader and covers in CI/on iPhone. Next 21 · books and embedded artwork.
- 21 · PR #120 after e346a68. LocalDocument and LocalBookText, SwiftSoup pinned by SHA. EPUB container/manifest/spine, FB2 binary images, TXT (including CP1251) and HTML converted to local readable blocks, metadata, chapter index and illustrations. No web execution. Extended Foundation tests for links and Unicode pagination. YAML and shell syntax checked; stage 19 regression job step passed. Pending Apple compilation, real book QA. Next 22 · additional archive, Kindle and DjVu inputs.
- 22 · PR #120 after 2ae08cd. Added LocalExtras, DjVu and libmobi pinned in project.yml, RAR/CBR and 7Z/CB7 via libarchive. Self-contained DjVu, unencrypted BOOKMOBI/AZW3 conversion only. Added preflight regression cases. Config parsed and shell syntax checked. Stage 19 CI 52576865805 passed. Later CI pending. Verify native package builds and test actual books on device, review third-party licenses before distribution. Next 23 · integrated shelf, gallery covers, search, metadata and collections.
- 23 · PR #120 after 04d9ebc. iOS 3.0/302. LocalShelf in SavedDownloadsView next to existing downloads, OfflineLibraryShortcut counts, app document routes, metadata and collections, long press and accessible menu, PhotosPicker override separate from automatic artwork. LocalBooks and LocalDecoder write custom JPEG and reading state separately from import. See YUME_LOCAL_LIBRARY.md for limits and iPhone acceptance tests. Local Python integration and quiet-update checks, YAML and bash syntax passed. Stage 19 CI succeeded. Stages 20–22 queued at this checkpoint, final CI and device tests pending. Resume with Actions for the newest SHA on this branch, fix any compile or packaging regressions before release. No Mac changes, stage 24 sync, or merge.


## 2027-01-01 · iOS manga pager black screen
- fix/manga-reader-black-screen based on local-reader2/07-08-library-glass (5dbe51b0, CI 52809589344 success). Hehe/MangaPager.swift: reuse UIKit-retained hosts, guard native callbacks, recover a stalled or inconsistent native pager without committing an unconfirmed swipe; keep latest explicit seek. ReaderPagerState.swift and Tests/ReaderPagerStateTests.swift cover logical recovery. Hehe/App.swift retains the mounted image on cache eviction/task restart. No storage, design or signing changes. Draft PR against the latest local-reader branch; no main merge.
- Report: chapter 5 of «Две матери», page 13/25, image disappears mid-read and only close responds. Cause on device not confirmed; code paths identified by static review. Swift/Xcode absent locally, CI and physical iPhone QA pending. Test slide/book/fade, LTR/RTL, quick flicks, interrupted pan, slider during transition, idle on page, 4G/Wi-Fi, memory pressure and background/resume. Do not mark the incident resolved until reproduced/verified on device.
