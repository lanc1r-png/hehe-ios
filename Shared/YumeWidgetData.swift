import Foundation

enum YumeWidgetKind: String, CaseIterable {
    case reading, watching, releases
    var name: String {
        switch self {
        case .reading: return "Продолжить чтение"
        case .watching: return "Продолжить просмотр"
        case .releases: return "Ближайшие релизы"
        }
    }
    var symbol: String {
        switch self {
        case .reading: return "book.fill"
        case .watching: return "play.rectangle.fill"
        case .releases: return "calendar"
        }
    }
}

enum YumeWidgetRoute: Equatable {
    case settings, downloads
    case resume(site: String, id: Int)
    case release(site: String, id: Int)

    static let scheme = "yume-widget"
    static let sites: Set<String> = ["anime", "manga", "ranobe"]

    var url: URL {
        let path: String
        switch self {
        case .settings: path = "settings"
        case .downloads: path = "downloads"
        case .resume(let site, let id): path = "resume/\(site)/\(id)"
        case .release(let site, let id): path = "release/\(site)/\(id)"
        }
        // Only enum routes built from locally validated source IDs are used.
        return URL(string: Self.scheme + "://" + path) ?? URL(fileURLWithPath: "/")
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme, let host = url.host,
              url.user == nil, url.password == nil, url.port == nil,
              url.query == nil, url.fragment == nil else { return nil }
        let parts = url.path.split(separator: "/")
        if host == "settings", url.path.isEmpty { self = .settings; return }
        if host == "downloads", url.path.isEmpty { self = .downloads; return }
        guard parts.count == 2, Self.sites.contains(String(parts[0])),
              let id = Int(parts[1]), id > 0,
              url.path == "/\(parts[0])/\(id)" else { return nil }
        let site = String(parts[0])
        switch host {
        case "resume": self = .resume(site: site, id: id)
        case "release": self = .release(site: site, id: id)
        default: return nil
        }
    }
}

struct YumeWidgetTitle: Codable, Equatable, Identifiable {
    let site: String
    let titleID: Int
    let title: String
    let subtitle: String
    let updated: Date
    var percent: Int? = nil
    var id: String { "\(site):\(titleID)" }

    var route: YumeWidgetRoute { .resume(site: site, id: titleID) }
    var safeProgress: Double? {
        guard let percent, (0...100).contains(percent) else { return nil }
        return Double(percent) / 100
    }
}

struct YumeWidgetRelease: Codable, Equatable, Identifiable {
    let site: String
    let titleID: Int
    let title: String
    let label: String
    let date: Date
    let exactTime: Bool
    let chapter: Bool
    let checked: Date
    var id: String { "\(site):\(titleID):\(label):\(date.timeIntervalSince1970)" }

    var route: YumeWidgetRoute { .release(site: site, id: titleID) }
    func relevant(at now: Date, calendar: Calendar = .current) -> Bool {
        guard now.timeIntervalSince(checked) < 24 * 3600 else { return false }
        if chapter { return date <= now && now.timeIntervalSince(date) < 7 * 86400 }
        if exactTime { return date >= now }
        return calendar.startOfDay(for: date) >= calendar.startOfDay(for: now)
    }

    func expiry(calendar: Calendar = .current) -> Date {
        let end: Date
        if chapter { end = date.addingTimeInterval(7 * 86400) }
        else if exactTime { end = date.addingTimeInterval(1) }
        else { end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date.addingTimeInterval(86400) }
        return min(end, checked.addingTimeInterval(24 * 3600))
    }
}

struct YumeWidgetSnapshot: Codable, Equatable {
    var reading: [YumeWidgetTitle] = []
    var watching: [YumeWidgetTitle] = []
    var releases: [YumeWidgetRelease] = []
    var showLockTitles = false

    func titles(_ kind: YumeWidgetKind) -> [YumeWidgetTitle] {
        let list = kind == .reading ? reading : kind == .watching ? watching : []
        return list.filter { YumeWidgetRoute.sites.contains($0.site) && $0.titleID > 0 }
            .sorted { $0.updated > $1.updated }
    }

    func upcoming(at now: Date) -> [YumeWidgetRelease] {
        releases.filter { !$0.chapter && YumeWidgetRoute.sites.contains($0.site) && $0.titleID > 0 && $0.relevant(at: now) }
            .sorted { $0.date < $1.date }
    }
    func recentChapters(at now: Date) -> [YumeWidgetRelease] {
        releases.filter { $0.chapter && YumeWidgetRoute.sites.contains($0.site) && $0.titleID > 0 && $0.relevant(at: now) }
            .sorted { $0.date > $1.date }
    }
}

enum YumeWidgetStorage {
    static let defaultGroup = "group.com.example.hehe.widgets"
    static var group: String {
        guard let configured = Bundle.main.object(forInfoDictionaryKey: "YumeAppGroup") as? String,
              configured.hasPrefix("group."), !configured.contains("$(") else { return defaultGroup }
        return configured
    }
    static let filename = "yume-widget-snapshot-v1.json"
    #if os(iOS)
    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(filename)
    }
    static func read() -> YumeWidgetSnapshot? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(YumeWidgetSnapshot.self, from: data)
    }
    #endif
}
