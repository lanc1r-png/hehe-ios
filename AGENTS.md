# Yume — инструкции для ИИ и рабочий контекст

## Обязательный рабочий процесс
В начале нового чата прочитай этот файл из актуальной рабочей ветки, проверь GitHub PR, коммиты и CI. Не считай историю чата единственным источником истины. После каждой задачи обновляй этот файл в том же коммите или PR: дата, изменения, файлы, ветка, PR, проверки, ограничения и следующий шаг. Не записывай секреты. Не заявляй об успешных тестах без подтверждения. Не объединяй PR в main без согласования.

## Проект
Yume (lanc1r-png/hehe-ios) — нативный клиент iPhone для аниме, манги и ранобэ, SwiftUI, Swift 5, iOS 16+, XcodeGen. Основные файлы: Hehe/App.swift, Hehe/Kino.swift, Hehe/ActivityStats.swift, project.yml. GitHub Actions собирает неподписанный IPA.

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
