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

## 2026-12-12 — Yume 2.0, этап 01 (частичная реализация)
Ветка redesign/01-design-system, PR #24, база redesign/yume-2. Swift-коммит 8f4a629. App.swift: Theme.Layout и Typography, более спокойный AppBackground, контраст muted, общие SearchBar (матовая поверхность вместо стекла), PrimaryActionButton (сплошной акцент, контрастный текст), Chip и PosterCard. Пользовательские цвета и ключи данных не менялись. Kino.swift не менялся; общие компоненты требуют проверки на отсутствие влияния на кинотеатр. Не завершено: внедрение токенов заголовков/отступов/карточек/прогресса/модальных окон на всех целевых экранах, CI и проверка iPhone. Следующий шаг: проверить сборку и визуальный результат, затем завершить этап 01 до этапа 02. Локальный build-ipa.sh подтверждён владельцем; создаёт dist/Hehe.ipa. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/01-design-system && git pull --ff-only && ./build-ipa.sh && open dist. В новом чате читать AGENTS.md и REDESIGN_V2.md именно из этой ветки, проверить PR и CI. main не объединять.

### 2026-12-12 — этап 01, продолжение
Коммит 667ac664, PR #24: App.swift — GlassPill заменён на матовую подложку, рейтинг использует основной цвет текста для читаемости в обеих темах; TitleHero — общий радиус обложки; SummaryCard — общий заголовок, отступы и радиус; ContinueCard/WideCard — общие размеры, типографика, ослабленный динамический фон, контрастная метка, accessibility label прогресса. Логика прогресса и загрузок не изменена. CI предыдущих коммитов в очереди/выполняется; итоговая сборка и устройство не проверены. Следующее: проверить CI, визуально проверить карточки, затем завершить стандарты модальных окон и заголовков с учётом этапов 02/06/09. Этап 01 не принят. Ветка и команда сборки прежние. main не изменён.

### Этап 01 — заголовки и настройки читалки
Коммит b0bb3763: App.swift — общая типографика заголовков главной, каталога, избранного, настроек и одного общего заголовка раздела; VoiceOver header traits; карточки MangaReaderSettings используют общий радиус и отступы, адаптивную обводку. Логика чтения не менялась. Общие настройки также используются кинотеатром, визуальное влияние требует проверки. Полная унификация всех модальных окон отложена до соответствующих этапов, чтобы не менять поведение читалок. CI на момент проверки в очереди/выполняется, iPhone не проверен. Следующее: проверить CI и собрать IPA для визуальной приёмки этапа 01; затем этап 02. main не изменён.

### Этап 02 — навигация (начат)
Ветка redesign/02-navigation от redesign/01-design-system. План: улучшить читаемость нативной панели, проверить safe area, скрытие на тайтле и восстановление, светлую/тёмную темы. Реализовано: ReadableTabBar запрашивает regularMaterial и видимый фон системной панели, исключая kino. iOS 26 может переопределять оформление системного стекла; эффект не подтверждён на устройстве. CI этапа 01 ещё не завершён, этапы 01/02 не приняты. Следующее: проверка компиляции и визуальная проверка на iPhone, затем корректировка отступов и верхних панелей. main не изменён.
Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/02-navigation && git pull --ff-only && rm -rf build Hehe.xcodeproj && xcodegen generate && ./build-ipa.sh && open dist

### Этап 02 — отступы основных вкладок
PR #25, Swift f956720d9c10bfa3f34a6a6f27614c9332a084f6: Theme.Layout.tabEndSpacing = 40; применён в главной, каталоге, избранном, профиле и настройках (kino сохраняет 90). Декоративные спейсеры скрыты от VoiceOver. Существующее скрытие tabBar на DetailView/NovelDetailView сохранено. Это дополнительный отступ, не замена системной safe area. CI этапа 01 ещё в очереди; визуальная проверка и восстановление панели не подтверждены. Следующее: проверить сборку, последний элемент каждой вкладки, возврат из тайтла и контраст на iOS 26; при необходимости корректировать. main не изменён.

### Этап 03 — главная, первая реализация
Ветка redesign/03-home, PR #26, Swift 64eff98909ee203726ef9902e5437906fdf73f27. TodayHero: спокойнее динамический фон, общие радиусы, метка без градиента, контрастная кнопка 44 pt, минимальная вместо фиксированной высоты. ContinueHero: сплошной акцент, читаемый фон, VoiceOver прогресс. HomeView: удаление истории через существующее контекстное меню и accessibility action вместо крестика, общие отступы. Порядок разделов и топ-5 сохранены. todayPick уже учитывает >=300 голосов для части пула; рейтинг ленты пока не изменён. CI этапов 01/02 в очереди или выполняется, этап 03 не проверен. Следующее: аудит PopularHero/рейтинга и CI, проверка iPhone. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/03-home && git pull --ff-only && rm -rf build Hehe.xcodeproj && xcodegen generate && ./build-ipa.sh && open dist

Этап 03 продолжение: 32f411cafd16ece5b14d5f739e451c1c69d7bfb2, PopularHero — менее насыщенный фон, запасной URL обложки, общие радиусы, минимальная высота; SectionHeader — единый шрифт и отступ. Владелец разрешил последовательную реализацию 04–16 без промежуточных согласований; main не объединять. CI и устройство остаются непроверенными.

### Этап 04 — каталог, первая реализация
Ветка redesign/04-catalog, PR #27, Swift 25c0c50ac181fb8844588c341e7ecce92480f7e4. CatalogView: контраст выбранных фильтров, 44 pt для сортировки и активных фильтров, нейтральный счётчик, общие отступы. AnimeCard: общий радиус, более крупный заголовок до трёх строк, однотонный прогресс. Общая карточка также используется в избранном. Поиск, сортировка, пагинация и адаптивная сетка сохранены. CI и устройство не проверены. Следующее: этап 05, затем проверить все накопленные изменения. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/04-catalog && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 05 — избранное
Ветка redesign/05-favorites, PR #28, Swift 842f45b21a06f81a6423dc8b70d81feaf7fd6113. Завершённый статус отображается как прочитано/просмотрено, отсутствие локальной истории не называется «Не начато». Реальный прогресс не подменяется статусом. Фильтры 44 pt, контраст onAccent, VoiceOver selected; кнопки сортировки, обновлений, статуса и продолжения подписаны; книга вместо play для чтения. Сохранены папки, сетка/список, синхронизация и сортировка. CI/устройство не проверены. Следующий этап 06. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/05-favorites && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 06 — страница тайтла
Ветка redesign/06-title, PR #29, Swift 55413f8912fad0fe0fa3ca04c99de63cf335c168. TitleHero: метаданные без отдельных плашек, крупнее название. PrimaryActionButton: продолжение в две строки, номер и процент сохраняются из исходной строки. GenreStrip и TitleActionsRow: нейтральные поверхности, 44 pt. SummaryCard: body, раскрытие доступно для любого непустого текста (может быть избыточно для коротких описаний). DetailView/NovelDetailView: ослаблен динамический фон. Верхний toolbar и все четыре действия сохранены; динамическое появление заголовка при скролле пока не реализовано. CI и устройство не проверены. Следующий этап 07. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/06-title && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 07 — главы, серии и тома
Ветка redesign/07-chapters, PR #30, Swift 1d92f64f48672e7f4cdad20b53ca0186e6c3712a. Независимые подписи текущей/прочитанной главы, дата не скрывается ошибкой загрузки, отдельная кнопка скачивания 44 pt с VoiceOver и disabled для скачанной главы (удаление через прежнее контекстное меню). MangaChapterPicker: однотонный акцент, подписи, отступ под плавающей кнопкой, читаемый заголовок тома. Серии: общая типографика и нейтральный номер. Поиск, сортировка, сворачивание томов и логика скачивания сохранены. Общий компонент строк не извлечён; CI и устройство не проверены. Следующий этап 08. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/07-chapters && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 08 — читалка манги
Ветка redesign/08-reader, PR #31, Swift e7e2daeaf27c86f4fc1ef53b8bc8c5a7ea0de6a9. Верхняя панель: непрозрачнее название, кнопки 44 pt, подписи VoiceOver, сохранены glass-группы. Нижняя: тёмная подложка 82%, общие радиусы, 44 pt навигация и автопрокрутка, доступные подписи слайдеров и позиция страницы. Движок, жесты, кеш, прогресс, переходы и комментарии не изменены. Проверка на iPhone, в ландшафте и CI не проведена. Следующий этап 09. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/08-reader && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 09 — настройки читалки
Ветка redesign/09-reader-settings, PR #32, Swift d09ddfde61161a5b0fc366c8a391f9d4ac60e931. Плитки без градиента и свечения, контраст onAccent, вертикальная раскладка при accessibility Dynamic Type, подписи и значения слайдеров, selected traits, Reduce Motion, компактные отступы и пояснения. Все bindings и диапазоны сохранены. Отдельный сброс индивидуальных параметров не добавлен; переключение области оставлено прежним. CI этапа 08 в очереди, этап 09 и iPhone не проверены. Следующий этап 10. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/09-reader-settings && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 10 — комментарии
Ветка redesign/10-comments, PR #33, Swift 8d4076ca2911d909b434b697ecac3b1248df8379. CommentRow: вместо вложенных карточек разделители, body и межстрочный интервал, имя/дата отдельно, FlowLayout действий, 44 pt, аватар maxPixel 96. CommentsList: повтор загрузки при ошибке; ComposeSheet и сортировка подписаны. ChapterCommentsView: доступная область обсуждения, кнопки страниц 44 pt, нейтральный фон (если использовался AppBackground). API, ответы, реакции, отправка, кеш и переключение страниц сохранены. CI и iPhone не проверены; возврат к позиции чтения требует теста. Следующий этап 11. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/10-comments && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 11 — профиль
Ветка redesign/11-profile, PR #34, Swift 20619b5990fc45d6c385c1e00099791a86f09a92. Плавнее переход баннера, уменьшено свечение аватара, Reduce Motion для параллакса/размытия, статистика в две колонки (одна при accessibility Dynamic Type), нейтральные карточки, общие заголовки и радиусы, 44 pt для статусов и папок, однотонные полосы прогресса. GIF/видео, пользовательские изображения, друзья, коллекции, данные и маршруты сохранены. CI и iPhone не проверены; визуальная проверка баннера обязательна. Следующий этап 12. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/11-profile && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 12 — статистика и достижения
Ветка redesign/12-statistics, PR #35. ActivityStats.swift 674c50b68d45bd8e38d8834d68cec245803cc7bc: выделение выбранного дня, сброс выбора при смене периода/типа, высота графика и общие отступы. App.swift 4edb99ed08a971bcb19f3859fcb1639a3be6cdf9: нулевые дни видимы, VoiceOver недельного графика, нулевой прогресс без искусственного минимума, явные текущие/целевые значения достижений, адаптивная сетка, нейтральные жанры. Формулы и источники данных не изменены. Проверка достоверности на реальных данных и CI не проведена, предыдущий CI в очереди. Следующий этап 13. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/12-statistics && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 13 — основные настройки
Ветка redesign/13-settings, PR #36, Swift c308adfbf907cefcb455fd3fc0892cba1ecf3888. Группы по назначению, предупреждение о копии рядом с резервированием, аккаунт отдельно от сброса, диагностика свернута. Заголовки VoiceOver, 44 pt строк, адаптивный переключатель платформ, контраст и доступность цветов. Порядок кино сохранён, общие helper-изменения могут влиять на кино. Ключи AppStorage, подтверждения удаления и действия сохранены. Отдельные подстраницы не реализованы; CI и iPhone не проверены. Следующий этап 14. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/13-settings && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 14 — аниме и ранобэ
Ветка redesign/14-media, PR #37, Swift d21aea510d1349bc1425d62b86f6b74372fb7edf. PlayerScreen: 44 pt, контраст меню, VoiceOver озвучки/качества/серий/полноэкранного режима. NovelReaderSettings: подписи шрифта/яркости, выбранная тема, адаптивная сетка, большой detent; NovelReaderView: подпись настроек и зоны кнопок. Движки, AppStorage, PiP и источники не изменены. Отдельный аудит загрузок и всех дополнительных экранов не завершён. CI и iPhone не проверены. Следующий этап 15. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/14-media && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 15 — анимации и отклик
Ветка redesign/15-motion, PR #38, Swift 5a7524ee00161b2f8124e33ae9f81c69727066f9. Reduce Motion для панелей обеих читалок и SwiftUI переходов страниц; масштаб нажатия 98% вместо 97% вне кино. Haptics уже централизован и учитывает set.haptics, не изменён. Переход платформ уже учитывает Reduce Motion вне кино. Явно выбранные UIKit-анимации перелистывания, GIF и видео сохранены; их поведение при Reduce Motion требует отдельной проверки. CI и iPhone не проверены. Следующий этап 16: проверить сборку и исправить ошибки, затем устройство. main не изменён. Команда: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/15-motion && git pull --ff-only && ./build-ipa.sh && open dist

### Этап 16 — предварительный аудит, НЕ релиз
Сравнение с design/accessibility-final до финальной правки: 59 коммитов впереди, 0 позади; App.swift +494/-350, ActivityStats.swift +14/-9, AGENTS +57, REDESIGN +81. Подтверждены успешные CI отдельных сборок этапов 03–09 (09: https://github.com/lanc1r-png/hehe-ios/actions/runs/48969527608). Последний этап 15 queued: https://github.com/lanc1r-png/hehe-ios/actions/runs/48970249505. Полная сборка не подтверждена. Статически просмотрены настройки, комментарии, скачивание, графики и тема ранобэ; исправлен несовпадающий радиус рамки темы: 382f9bbd7e7248d7e9924261eb4bf9803c4400e0. Остаток: динамический toolbar тайтла, общий компонент строк, сброс индивидуальных настроек, подстраницы настроек, дополнительные экраны/загрузки, UIKit Reduce Motion. Проверить на устройстве светлую/тёмную темы, все платформы, пользовательские цвета, длинные названия, VoiceOver, Dynamic Type, Reduce Transparency/Motion, офлайн, прогресс, комментарии, GIF/видео, PiP, резервные копии, кино. Не считать пройденными без тестов. Ветка redesign/16-final; main не объединять. Скрипт build-ipa.sh в локальной папке проекта не подтверждён; если он в Downloads, использовать его фактический путь после переключения ветки. Следующий шаг: дождаться CI, изучить ошибки и исправить, затем приёмка на iPhone.


## 2026-12-12 — восстановление контекста и сверка GitHub (новый чат)
- Источник: прочитаны AGENTS.md на design/accessibility-final и redesign/16-final, REDESIGN_V2.md, список открытых PR и последние коммиты. design/accessibility-final (d9690e2909ee3c026697b11b89481bf01a57a941, PR #23) — историческая базовая ветка, **не** последняя ветка разработки. Актуальная цепочка Yume 2.0 — PR #24–39; рабочая вершина redesign/16-final, PR #39 (draft), SHA a6bbded1cb66095d2352eafd5af2ab382754484c. Она на 62 коммита впереди design/accessibility-final и на 0 позади.
- Проверка CI на момент чтения: последний run ветки redesign/16-final 48970400428 — queued, итог НЕ подтверждён; run 48970249505 ветки redesign/15-motion — in_progress, итог НЕ подтверждён. Предыдущие отдельные успешные сборки не доказывают успешность финальной цепочки. Установка и функциональная проверка iPhone не подтверждены.
- Исправление статуса: заголовок «Текущий статус — 2026-12-12» выше описывает PR #23 и должен рассматриваться как архивная запись. Продолжать работы с redesign/16-final, а не повторять этап 12 в design/accessibility-final. Для полной информации читать REDESIGN_V2.md.
- Предстоящий этап: после проверки финального CI и логов ошибок — устранить блокирующие проблемы в отдельном последовательном изменении, затем выполнить аудит toolbar тайтла, списков глав, сброса индивидуальных настроек, дочерних экранов настроек, загрузок, UIKit Reduce Motion и регрессий; каждое изменение сопровождать обновлением AGENTS.md и REDESIGN_V2.md в той же ветке/коммите. Не менять main и не закрывать PR без согласия. Не обозначать этап 16 завершённым без реальных тестов.
- Локальная сборка: `cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/16-final && git pull --ff-only && rm -rf build Hehe.xcodeproj && xcodegen generate && ./build-ipa.sh && open dist`. В репозитории build-ipa.sh отсутствует; команду применять лишь если локальный файл действительно существует. Использовать фактический путь файла, если скрипт лежит в Downloads; не утверждать, что он находится в корне.
- В этой задаче изменения кода НЕ вносились; скорректирована только передача контекста. Итоги CI на момент записи неполные. Следующий шаг: повторно запросить актуальный run 48970400428, изучить jobs/logs при ошибке, затем перейти к безопасным кодовым правкам и ручной приёмке.


### 2026-12-12 — QA по пяти скриншотам владельца
PR #39, ветка redesign/16-final, Swift-коммит bfde7147a434ba43efb7859848faab80207ad623, Hehe/App.swift. Владелец согласовал пакет правок: 1) перекрытие R-17 кнопкой просмотра — вертикальный fixedSize метаданных TitleHero, усилен фон аниме; 2) плеер — крестик закрытия, подписи озвучки/качества и до двух строк значения; 3) друзья — компактные карточки и статистика, отдельные системные toolbar items, нижний отступ, сохранены AnimatedRemoteImage, статусы и огоньки; 4–5) профиль — общая тонированная поверхность вместо непрозрачной чёрной, усилен переход баннера, три метрики в ряд при трёх элементах и обычном размере текста, скрыт индикатор прокрутки, подпись достижения показывает остаток до порога (формула прогресса между уровнями сохранена). Данные, движки и main не изменены. Это первая часть пакета: ещё проверить фактическое устранение перекрытия, доработать расположение контролов плеера, комментарии, график недели и жанры; CI и визуальная проверка на iPhone не подтверждены. Следующий шаг — CI, исправления и повторная приёмка. Команда Mac: cd ~/Projects/hehe-ios && git fetch origin && git switch redesign/16-final && git pull --ff-only && ./build-ipa.sh && open dist (при наличии локального скрипта).

- QA №6: 18909fa492e8e40777dfe8e9957f352b1337143b — в избранном (сетка и список) убрана техническая надпись «Нет локального прогресса»; существующий прогресс, статусы и данные сохранены. Проверка сборки и визуальная приёмка ожидаются.

- QA follow-up 8762d58dd233bcd3973298e06d6c6b768a18bb3d: separate episode navigation from source/quality controls, use anime title in toolbar and episode title in navigation row, add cover tint to player, tighten shared comments while preserving touch targets, replace clipped genre rail with vertical legend, shorten explanation and add subtle weekly chart guides. No playback/data changes intended. Build and device verification pending; do not mark QA complete.

- Static review: removed extra closing brace in genre legend (1a0115f07f5109c61fa5aa314d01fb765f836985); CI still required.

- По запросу владельца удалён раздел «Кино» из выбора платформ и корневой навигации (851b47f0c6780cca4b68e7a04b1a698be7ca5473); сохранённые настройки kino переводятся на anime с восстановлением его цвета. Старый код интеграции и данные пока оставлены, не доступны через обычную навигацию; физическое удаление исходников отдельно не выполнено. CI и проверка миграции на устройстве ожидаются.

- Полное удаление исходников Kinomig по запросу владельца: App.swift e3c7ac93cd172adf543e9792a9762acd582af56e, удалён Hehe/Kino.swift faae43a5ae0fcd466ce69ece546c8a51214ba663. Убраны специальные настройки, переходы, стили и адрес Kinomig. Оставлена только миграция старого значения kino в anime; общие видеоплееры и диагностика сохранены. project.yml использует sources: [Hehe], отдельной ссылки на файл нет. Старые пользовательские данные и история Git не удалялись. CI не подтверждён.

- Повторная QA по скриншотам: R-17 всё ещё перекрывался. 5c2df5542ebde6f0f83032247928eba14e07b012: FlowLayout теперь использует общий алгоритм строк для измерения и размещения, возвращает предложенную ширину и явно задаёт anchor .topLeading; общий TitleBackdrop для аниме и книг использует крупную обложку, размытие и плавное затемнение с учётом темы. Акценты платформ сохранены. Компиляция и визуальная приёмка ещё не подтверждены.

- QA по новым скриншотам: 43dfb68a161e94a9c3f32ae2c3b189715560c645. Цвет обложки больше не является неподвижным фоном всего экрана: TitleBackdrop размещён в background самого TitleHero (аниме и книги), прокручивается с ним, затухает до Theme.base к нижней границе метаданных. Остальной экран использует Theme.base, включая главы, серии и описание. Акценты платформ сохранены. CI и визуальная проверка на iPhone ожидаются.

- QA 15:23: 46630d500a806f035893e31c27a62eab54c7ba2f: устранение резкой верхней границы шапки — фон TitleHero расширен вверх на 180 pt без изменения размера контента, scroll clipping отключён на двух экранах тайтла, navigation bar background automatic. Нижнее затухание и Theme.base для описания/глав сохранены. 180 pt — выбранный запас для верхней safe area; проверить на устройстве, при прокрутке и в разных ориентациях. CI не подтверждён.

- QA reader fd31417d36eca6566c902d2c2e4531861ac682d8: slider uses actual shown page when not dragging, resets drag state on chapter load, recreates slider by chapter index; accessibility value follows actual page. Saved position restoration unchanged. Verify same-length chapters, hidden chrome, vertical/paged modes and resume on device; CI pending.


### Build compatibility fix (2026-12-12)
- Fixed iOS 17-only scrollClipDisabled calls in DetailView and NovelDetailView using an availability-guarded View helper; retained iOS 16 deployment target.
- Commit: 0a59fb4. Local Xcode rebuild and visual verification pending.

- Offline library QA (ae45cc4): downloaded title now opens OfflineTitleView from existing manifest, lists saved chapters, supports resume and per-chapter deletion, launches existing manga/novel readers with offlineOnly flag and no chapter API fallback. Existing files untouched. Library remains scoped to existing current store; manga/novel progress uses existing platform keys. Manga comments prefetch and SiteSync view disabled in offline mode. Build and airplane-mode QA pending; catalog/favorites offline caching not changed.

- Offline launch/reader snapshot (e72ca71): immutable chapter launch payload and automatic downloads presentation on initial offline network status. Device verification pending.
- Chapter regression QA (e92a7d8, 92edb90ea8f69bd0ed1267aff6eccabaf55e2f02): accept alternate chapter response envelopes, surface malformed records, retain downloaded fallback on empty lists, preserve downloaded chapter metadata on refresh, add retry on title chapter errors. Compared earlier chapter service; exact server-side cause remains unconfirmed. No downloaded files deleted. Xcode build and online/offline device tests pending. Next: inspect actual API response if chapters remain empty, test page loading and switching.

- Device QA: owner confirmed reader slider fixed. Solo Leveling and The Beginning After the End show no chapters; Omniscient Reader works. ce8efef2678d9086712a94fee3e977c89689a2f3: capture site for chapter requests, retry empty response using canonical slug from verified same-ID details and bypass local HTTP cache, expose title ID/slug on repeated empty response. Actual API payload not captured; root cause unconfirmed. Build/device QA pending. Existing downloads untouched.

- Rights notice (1119410a99173eb71a98779dd0cd36d1994c5177): owner attributes missing chapters to rights removal. For MangaLib Solo Leveling (7580) and exact Russian title Начало после конца, show neutral licensed-work notice only after repeated successful empty chapter responses. Other empty responses show generic unavailability; network errors retain retry. Manual known-title matching, no verified API licensing flag; expand only with verified metadata. Reader unchanged; build/device QA pending.

- Universal licensing (63172c8378c0cd3bb196f001a142b2e572e8d0a4): replaced manual title matching with optional Codable is_licensed metadata (Bool or integer), prefer same-ID detail flag, retain catalog flag if detail omits it. Show notice only on successful repeated empty chapter list and positive flag. Generic empty and network errors remain separate; existing chapters remain accessible. Source: https://github.com/cerXXXX/MangaLibApiGuide and https://github.com/LLIJIYAPNIK/libsocial-sdk/blob/main/docs/api-notes.md. No live payload or Xcode/device verification yet; flag indicates licensing, not independently confirmed removal reason.
