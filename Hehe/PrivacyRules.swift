import Foundation

struct PrivacyRules: Codable, Equatable {
    var enabled = false
    var sections: Set<String> = []
    var titles: [String: String] = [:]

    func allowsWidgets(optedIn: Bool) -> Bool { optedIn && !enabled }

    func hides(_ section: String) -> Bool { enabled && sections.contains(section) }

    func hiddenIDs(site: String) -> Set<Int> {
        guard enabled else { return [] }
        let prefix = site + ":"
        return Set(titles.keys.compactMap { key in
            key.hasPrefix(prefix) ? Int(key.dropFirst(prefix.count)) : nil
        })
    }

    func hidden(_ id: Int, site: String) -> Bool {
        enabled && titles[site + ":" + String(id)] != nil
    }
}

enum SettingsCategory: String, CaseIterable {
    case platform = "Внешний вид", feel = "Отклик и экран"
    case reader = "Чтение", player = "Аниме-плеер", downloads = "Загрузки"
    case data = "Память и кэш", network = "Сеть и запросы", backup = "Резервные копии", widgets = "Виджеты"
    case ecosystem = "Экосистема"
    case profile = "Оформление профиля", activity = "Моя активность", about = "О приложении", privacy = "Приватность"
    case developer = "Для разработчика", account = "Аккаунт и сброс"

    private func keywords(platform: String) -> String {
        switch self {
        case .platform: return "оформление тема светлая тёмная системная акцент цвет платформа аниме манга ранобэ"
        case .feel: return "вибрация не гасить экран"
        case .reader:
            let common = "ридер режим страницы лента прокрутка листание сдвиг плавно как в книге"
            return platform == "ranobe"
                ? common + " ранобэ размер шрифта шрифт гарнитура интервал между строками тема чтения сепия"
                : common + " манги манга тап по краям фон под страницу"
        case .player: return "видео родной плеер iOS Kodik автопереход с места остановки серия"
        case .downloads: return "центр загрузок скачанное скачать удалить загрузки офлайн лимит места докачивать вперёд wifi wi-fi удалять прочитанное"
        case .data: return "кэш кеш картинок очистить обложки хранилище"
        case .network: return "очередь ограничения соединение интернет"
        case .backup: return "файл восстановить загрузить сохранить отправить резервная копия бэкап бекап backup экспорт импорт создать автосохранение"
        case .ecosystem: return "yume sync синхронизация устройства продолжить yume connect нино nino telegram интеграция папка yume icloud диагностика подключения уведомления"
        case .widgets: return "виджет экран блокировки названия"
        case .profile: return "шапка аватарка фото gif видео личный профиль"
        case .activity: return "статистика просмотрено прочитано"
        case .about: return "версия yume источник"
        case .privacy: return "скрыть скрытые тайтлы разделы друзья календарь история обновления рекомендации"
        case .developer: return "журнал запросов любой сайт синхронизация"
        case .account: return "очистить избранное история просмотр чтение выйти выход управление данными"
        }
    }

    static func results(_ query: String, platform: String) -> [Self] {
        let terms = query.replacingOccurrences(of: "‑", with: "-").split(whereSeparator: { $0.isWhitespace })
        return allCases.filter { category in
            if category == .player && platform != "anime" { return false }
            if [.reader, .downloads].contains(category) && platform == "anime" { return false }
            let index = category.rawValue + " " + category.keywords(platform: platform)
            return terms.allSatisfy { index.localizedStandardContains(String($0)) }
        }
    }
}
