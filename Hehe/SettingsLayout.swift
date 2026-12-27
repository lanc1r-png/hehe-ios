import Foundation

enum SettingsGroup: String, CaseIterable {
    case interface = "Оформление и интерфейс"
    case storage = "Данные и хранилище"
    case personal = "Персонализация"
    case account = "Управление данными"
    case tools = "Дополнительно"

    var categories: [SettingsCategory] {
        switch self {
        case .interface: return [.platform, .feel, .reader, .player]
        case .storage: return [.downloads, .data, .backup]
        case .personal: return [.profile, .privacy, .widgets]
        case .account: return [.account]
        case .tools: return [.developer]
        }
    }

    func rows(in matches: [SettingsCategory]) -> [SettingsCategory] {
        categories.filter { matches.contains($0) }
    }
}

extension SettingsCategory {
    var symbol: String {
        switch self {
        case .platform: return "paintpalette.fill"
        case .feel: return "iphone.radiowaves.left.and.right"
        case .reader: return "book.fill"
        case .player: return "play.rectangle.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .data: return "internaldrive.fill"
        case .backup: return "icloud.fill"
        case .profile: return "person.crop.circle.fill"
        case .privacy: return "lock.fill"
        case .widgets: return "square.grid.2x2.fill"
        case .account: return "gearshape.fill"
        case .developer: return "hammer.fill"
        }
    }
}
