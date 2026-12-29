import Foundation

enum SettingsGroup: String, CaseIterable {
    case interface = "Оформление и интерфейс"
    case media = "Настройки платформы"
    case storage = "Данные и хранилище"
    case ecosystem = "Экосистема"
    case personal = "Персонализация"
    case account = "Управление данными"
    case tools = "Дополнительно"

    var categories: [SettingsCategory] {
        switch self {
        case .interface: return [.platform, .feel]
        case .media: return [.reader, .player]
        case .storage: return [.downloads, .data, .network, .backup]
        case .ecosystem: return [.ecosystem]
        case .personal: return [.profile, .activity, .privacy, .widgets]
        case .account: return [.account]
        case .tools: return [.about, .developer]
        }
    }

    func title(platform: String) -> String {
        guard self == .media else { return rawValue }
        switch platform {
        case "anime": return "Просмотр аниме"
        case "ranobe": return "Чтение ранобэ"
        case "manga": return "Чтение манги"
        default: return "Чтение"
        }
    }

    static func group(for category: SettingsCategory) -> Self {
        allCases.first { $0.categories.contains(category) } ?? .tools
    }

    func rows(in matches: [SettingsCategory]) -> [SettingsCategory] {
        categories.filter { matches.contains($0) }
    }
}

extension SettingsCategory {
    func title(platform: String) -> String {
        if self == .reader {
            return platform == "ranobe" ? "Читалка ранобэ" : "Читалка"
        }
        return rawValue
    }

    var symbol: String {
        switch self {
        case .platform: return "paintpalette.fill"
        case .feel: return "iphone.radiowaves.left.and.right"
        case .reader: return "book.fill"
        case .player: return "play.rectangle.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .data: return "internaldrive.fill"
        case .backup: return "icloud.fill"
        case .ecosystem: return "link"
        case .profile: return "person.crop.circle.fill"
        case .privacy: return "lock.fill"
        case .widgets: return "square.grid.2x2.fill"
        case .account: return "gearshape.fill"
        case .network: return "network"
        case .activity: return "chart.bar.fill"
        case .about: return "info.circle.fill"
        case .developer: return "hammer.fill"
        }
    }
}

enum SettingsShortcut: String, CaseIterable {
    case wifi = "Только по Wi‑Fi"
    case prefetch = "Докачивать вперёд"
    case haptics = "Вибрация"
    case awake = "Не гасить экран"
    case tap = "Тап по краям"
    case background = "Фон под страницу"
    case native = "Родной плеер iOS"
    case kodik = "Kodik без веб-плеера"
    case resume = "С места остановки"
    case next = "Автопереход"
    case readerMode = "Режим чтения"
    case pageAnimation = "Анимация листания"
    case fontSize = "Размер шрифта"
    case fontFamily = "Шрифт"
    case lineGap = "Межстрочный интервал"
    case readerTheme = "Тема чтения"

    var category: SettingsCategory {
        switch self {
        case .wifi, .prefetch: return .downloads
        case .haptics, .awake: return .feel
        case .tap, .background, .readerMode, .pageAnimation, .fontSize, .fontFamily, .lineGap, .readerTheme: return .reader
        case .native, .kodik, .resume, .next: return .player
        }
    }

    static func results(_ query: String, platform: String) -> [Self] {
        let terms = query.lowercased().replacingOccurrences(of: "‑", with: "-")
            .split(whereSeparator: { $0.isWhitespace })
        guard !terms.isEmpty else { return [] }
        let visible = SettingsCategory.results("", platform: platform)
        return allCases.filter { option in
            guard visible.contains(option.category) else { return false }
            if [.tap, .background].contains(option) && platform == "ranobe" { return false }
            if [.fontSize, .fontFamily, .lineGap, .readerTheme].contains(option) && platform != "ranobe" { return false }
            var name = option.rawValue.replacingOccurrences(of: "‑", with: "-")
            if option == .wifi { name += " wifi вайфай" }
            if option == .prefetch { name += " предзагрузка" }
            if option == .readerMode { name += " страницы лента прокрутка" }
            if option == .pageAnimation { name += " листание сдвиг плавно как в книге" }
            if option == .lineGap { name += " расстояние между строками интервалы" }
            if option == .fontFamily { name += " гарнитура засечки" }
            if option == .readerTheme { name += " сепия светлая тёмная фон" }
            return terms.allSatisfy { name.localizedStandardContains(String($0)) }
        }
    }
}

struct SettingsUsage: Sendable {
    let bytes: [Int]
    init(downloads: Int, covers: Int, pages: Int, backup: Int) {
        bytes = [downloads, covers, pages, backup].map { max(0, $0) }
    }
    var cache: Int { bytes[1] + bytes[2] }
    var total: Int { bytes.reduce(0, +) }
    func fraction(_ index: Int) -> Double {
        total > 0 && bytes.indices.contains(index) ? Double(bytes[index]) / Double(total) : 0
    }
}

extension SettingsUsage {
    static func chapters(_ count: Int) -> String {
        if (11...14).contains(count % 100) { return "\(count) глав" }
        switch count % 10 {
        case 1: return "\(count) глава"
        case 2...4: return "\(count) главы"
        default: return "\(count) глав"
        }
    }
}

struct SettingsPlatform: Identifiable {
    let id: String
    let name: String
    let service: String
    let symbol: String

    static let all = [
        Self(id: "anime", name: "Аниме", service: "AnimeLib", symbol: "play.rectangle.fill"),
        Self(id: "ranobe", name: "Ранобэ", service: "RanobeLib", symbol: "text.book.closed.fill"),
        Self(id: "manga", name: "Манга", service: "MangaLib", symbol: "books.vertical.fill"),
        Self(id: "hentai", name: "Хентай", service: "HentaiLib", symbol: "flame.fill")
    ]

    static func defaultAccentHex(_ id: String) -> String {
        switch id {
        case "ranobe": return "E5BC80"
        case "manga": return "4F9DFF"
        case "hentai": return "FF6FA8"
        default: return "A87AFF"
        }
    }

    // Existing custom colors, including previously selected defaults, stay intact.
    static func accentHex(for id: String, current: String, currentHex: String?, savedHex: String?) -> String {
        if id == current, let currentHex { return currentHex }
        return savedHex ?? defaultAccentHex(id)
    }

    static func swipe(x: Double, y: Double, width: Double, rtl: Bool) -> Int? {
        guard width > 0, x.isFinite, y.isFinite, abs(x) >= 24,
              abs(x) > abs(y) * 1.5 else { return nil }
        let steps = max(1, Int((min(1, abs(x) / width) * Double(all.count)).rounded()))
        return (x > 0) != rtl ? steps : -steps
    }
}

enum SettingsBackupStatus: Equatable {
    case failed, pending, external, missing, today, yesterday, dated(Date)

    static func resolve(date: Date?, failed: Bool, pending: Bool, external: Bool,
                        now: Date = Date(), calendar: Calendar = .current) -> Self {
        if failed { return .failed }
        if pending { return .pending }
        if external { return .external }
        guard let date else { return .missing }
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let prior = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: prior) { return .yesterday }
        return .dated(date)
    }

    var label: String {
        switch self {
        case .failed: return "Ошибка"
        case .pending: return "Подготовлена"
        case .external: return "Найдена копия"
        case .missing: return "Не создана"
        case .today: return "Сегодня"
        case .yesterday: return "Вчера"
        case .dated(let date): return date.formatted(.dateTime.day().month().year())
        }
    }
}
