<div align="center">

<img src="assets/banner.png" alt="Yume" width="100%">

# Yume

**Аниме, манга и ранобэ в одном нативном приложении для iPhone**

[![Build](https://github.com/lanc1r-png/hehe-ios/actions/workflows/build-ipa.yml/badge.svg)](https://github.com/lanc1r-png/hehe-ios/actions/workflows/build-ipa.yml)
![Platform](https://img.shields.io/badge/iOS-16%2B-7c5cff?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white)
![UI](https://img.shields.io/badge/UI-SwiftUI-0A84FF)
![Status](https://img.shields.io/badge/status-в%20разработке-a87aff)

</div>

---

## О проекте

Yume — неофициальный клиент для iPhone, написанный целиком на SwiftUI. Смотри аниме, читай мангу и ранобэ в быстром интерфейсе с тёмной и светлой темами, своим акцентным цветом и аккуратными анимациями.

> Приложение личное и не связано с сайтами-источниками. Все материалы принадлежат их правообладателям.

## Возможности

<table>
<tr>
<td width="33%" valign="top">

### 🎬 Аниме
- каталог, поиск и фильтры
- плеер с выбором качества и озвучки
- картинка в картинке
- продолжение с места остановки
- следующая серия сама
- «Продолжить смотреть» с удалением по тайтлу

</td>
<td width="33%" valign="top">

### 📖 Манга и манхва
- режимы «Страницы» и «Лента»
- три вида листания, зум, нижний слайдер
- фон под страницу: белый или чёрный по краям
- автопрокрутка ленты с регулировкой скорости
- комментарии к главе и к странице
- закладки на страницы

</td>
<td width="33%" valign="top">

### 📚 Ранобэ
- постраничная читалка в стиле книги
- темы, шрифты, интервал, размер текста
- выделения цветом и заметки
- поиск по тексту главы
- закладки и офлайн-чтение

</td>
</tr>
</table>

### Для всех разделов

| | |
|---|---|
| ❤️ **Избранное** | списки «Смотрю / В планах / Просмотрено / Брошено», сортировка, кнопка «Продолжить» на обложке |
| 👤 **Профиль** | вход через сайт, ваши списки, серия дней, уровень |
| 👥 **Друзья** | список друзей, статус «в сети», их списки и тайтлы |
| 🔗 **Связанное и похожие** | отдельные панели на странице тайтла, без длинной прокрутки |
| 🧑‍🎨 **Авторы** | все работы автора |
| ⬇️ **Загрузки** | скачивание глав манги и ранобэ, лимит места, автоудаление прочитанного |
| 📊 **Статистика** | сколько просмотрено и прочитано |
| ☁️ **Резервная копия** | прогресс, избранное и настройки сохраняются в файле Yume-backup.plist в папке приложения; для переустановки экспортируйте копию отдельно. Скачанные главы не включены. |
| 🎨 **Оформление** | акцентный цвет, тема, тактильный отклик |

## Установка

Приложение собирается без подписи, поэтому его ставят через стороннюю подпись.

1. Открой вкладку **[Actions](../../actions)** и выбери успешную сборку нужного коммита (проверь `BUILD-INFO.txt` внутри артефакта).
2. Скачай универсальный артефакт **Hehe-unsigned-ipa**, распакуй архив и из этой папки выполни `shasum -a 256 -c Hehe.ipa.sha256` (для новых стабилизационных сборок).
3. Перед обновлением экспортируй резервную копию и сохрани скачанные главы отдельно. Не удаляй установленное приложение. Для обновления нужна совместимая подпись с тем же идентификатором приложения и App Group.
4. Установи `Hehe.ipa` на iPhone через AltStore, Sideloadly или другой инструмент для установки IPA со своей подписью. Не используй неподписанный IPA как доказательство работы виджетов. Опциональный компактный IPA предназначен только для iPhone 17 (`iPhone18,3`); при его отсутствии выбирай универсальный.

## Сборка

Проект описан в `project.yml` и собирается через [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open Hehe.xcodeproj
```

Сборку на GitHub запускает любой push: [`build-ipa.yml`](.github/workflows/build-ipa.yml) собирает неподписанный IPA и кладёт его в артефакты.

### Локальный IPA без подписи (тот же набор обязательных проверок)

Используй отдельный чистый checkout нужного коммита, Xcode с iOS SDK, поддерживающим Icon Composer, XcodeGen и Python 3.9+. Сравни версии инструментов с `BUILD-INFO.txt` CI. Команды рассчитаны на Terminal macOS и создают новый временный каталог, не перезаписывая установленное приложение, прежние IPA или данные.

```bash
(
  set -euo pipefail
  git rev-parse HEAD
  xcodebuild -version
  xcodegen --version
  python3 Tests/validate-app-icon.py
  python3 Tests/test-verify-ipa.py
  bash Tests/run-reader-tests.sh
  xcodegen generate
  grep -F 'AppIcon.icon in Resources' Hehe.xcodeproj/project.pbxproj
  WORK=$(mktemp -d)
  xcodebuild -project Hehe.xcodeproj -scheme Hehe \
    -configuration Release -sdk iphoneos -derivedDataPath "$WORK/build" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
  APP="$WORK/build/Build/Products/Release-iphoneos/Hehe.app"
  PL="$APP/Info.plist"
  /usr/libexec/PlistBuddy -c "Delete :UIBackgroundModes" "$PL" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :UIBackgroundModes array" "$PL"
  /usr/libexec/PlistBuddy -c "Add :UIBackgroundModes:0 string audio" "$PL"
  for K in UIFileSharingEnabled LSSupportsOpeningDocumentsInPlace; do
    /usr/libexec/PlistBuddy -c "Delete :$K" "$PL" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :$K bool true" "$PL"
  done
  /usr/libexec/PlistBuddy -c "Print :com.apple.security.application-groups:0" YumeWidgets.entitlements | grep -Fx '$(YUME_APP_GROUP)'
  mkdir "$WORK/Payload"
  cp -R "$APP" "$WORK/Payload/"
  (cd "$WORK" && zip -rq Hehe.ipa Payload)
  python3 scripts/verify-ipa.py "$WORK/Hehe.ipa"
  (cd "$WORK" && shasum -a 256 Hehe.ipa > Hehe.ipa.sha256)
  {
    echo "Commit: $(git rev-parse HEAD)"
    xcodebuild -version
    xcodegen --version
    echo "SDK: iphoneos; configuration: Release; signing: disabled"
    echo "Variant: universal"
    echo "IPA bytes: $(wc -c < "$WORK/Hehe.ipa" | tr -d ' ')"
  } > "$WORK/BUILD-INFO.txt"
  echo "IPA, checksum and build info: $WORK"
)
```

Эта процедура повторяет исходный код, режим сборки, содержимое и проверки CI, но не обещает побитово одинаковый IPA: версии SDK, времена упаковки и метаданные могут отличаться. Контрольная сумма относится к конкретному скачанному файлу, **до его подписи**.

Виджеты и Live Activity проверяются после нормальной подписи: `bash scripts/check-widget-signature.sh путь/к/подписанному.ipa` проверяет фактические entitlements приложения и расширения. Нужна соответствующая зарегистрированная группа и provisioning; проверка подписи не доказывает доступ к App Group на устройстве. Финальный [чек-лист стабилизации](STABILIZATION_08_RELEASE_QA.md) отделяет CI от испытаний на реальном iPhone.


## Структура

```
Hehe/                   код приложения и разделённые компоненты (SwiftUI)
project.yml             описание проекта для XcodeGen
icon-1024.png           иконка приложения
assets/                 баннер и картинки для README
.github/workflows/      сборка IPA
```

## Технологии

SwiftUI · NavigationStack · AVKit / AVPlayerViewController · TextKit · WebKit · Network · URLSession · XcodeGen · GitHub Actions

---

<div align="center">
<sub>Сделано с любовью к хорошему вечеру с аниме 🌙</sub>
</div>
