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
        case .resume(let site, let id):
            guard Self.sites.contains(site), id > 0 else { return Self.settings.url }
            path = "resume/\(site)/\(id)"
        case .release(let site, let id):
            guard Self.sites.contains(site), id > 0 else { return Self.settings.url }
            path = "release/\(site)/\(id)"
        }
        return URL(string: Self.scheme + "://" + path) ?? URL(string: "yume-widget://settings")!
    }

    /// Accessory widgets opting out of personal detail also opt out of
    /// deep-linking to a private title from the lock screen.
    static func contentRoute(primary: Self?, accessory: Bool, showLockTitles: Bool) -> Self {
        guard !accessory || showLockTitles else { return .settings }
        return primary ?? .settings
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
        let age = now.timeIntervalSince(checked)
        guard age >= -5 * 60, age < 24 * 3600 else { return false }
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
        let allowed: Set<String> = kind == .reading ? ["manga", "ranobe"] : kind == .watching ? ["anime"] : []
        var seen = Set<String>()
        return list.filter { allowed.contains($0.site) && $0.titleID > 0 && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.updated == $1.updated ? $0.id < $1.id : $0.updated > $1.updated }
            .filter { seen.insert($0.id).inserted }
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

enum YumeWidgetReadState: Equatable {
    case unavailable
    case missing
    case unreadable
    case ready(YumeWidgetSnapshot)

    var snapshot: YumeWidgetSnapshot? {
        if case .ready(let value) = self { return value }
        return nil
    }
}

enum YumeWidgetStorage {
    static let defaultGroup = "group.com.example.hehe.widgets"
    static let maxSnapshotBytes = 256 * 1024

    /// A missing key retains the old v1 default; an explicitly invalid or
    /// unexpanded configuration must not silently open a different container.
    static func resolveGroup(_ configured: String?) -> String? {
        guard let configured else { return defaultGroup }
        guard configured.hasPrefix("group."), configured.count > 6,
              !configured.contains("$("), !configured.contains("/"), !configured.contains("\\"), !configured.contains(":"),
              !configured.unicodeScalars.contains(where: {
                  CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
              }) else { return nil }
        return configured
    }

    static var configuredGroup: String? {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "YumeAppGroup") {
            guard let value = configured as? String else { return nil }
            return resolveGroup(value)
        }
        return resolveGroup(nil)
    }

    static var group: String { configuredGroup ?? "YumeAppGroup не настроен" }
    static let filename = "yume-widget-snapshot-v1.json"

    static func decodeSnapshot(_ data: Data) -> YumeWidgetSnapshot? {
        guard !data.isEmpty, data.count <= maxSnapshotBytes else { return nil }
        return try? JSONDecoder().decode(YumeWidgetSnapshot.self, from: data)
    }

    #if os(iOS)
    static var fileURL: URL? {
        guard let group = configuredGroup else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(filename)
    }

    static func readState() -> YumeWidgetReadState {
        guard let url = fileURL else { return .unavailable }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let count = (attributes[.size] as? NSNumber)?.int64Value,
                  count > 0, count <= Int64(maxSnapshotBytes) else { return .unreadable }
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard let snapshot = decodeSnapshot(data) else { return .unreadable }
            return .ready(snapshot)
        } catch {
            let ns = error as NSError
            if ns.domain == NSCocoaErrorDomain,
               [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(ns.code) { return .missing }
            return .unreadable
        }
    }

    static func read() -> YumeWidgetSnapshot? { readState().snapshot }
    #endif
}

/// Live Activity must show only known generic download states, never the
/// raw status string if a future caller includes a title or a filename.
struct YumeDownloadPresentation: Equatable {
    let completed: Int
    let total: Int
    let fraction: Double
    let status: String

    init(completed: Int, total: Int, pageDone: Int, pageTotal: Int, status: String) {
        let total = max(0, total)
        let done = min(total, max(0, completed))
        self.total = total
        self.completed = done
        let partial = pageTotal > 0 && done < total ? Double(min(pageTotal, max(0, pageDone))) / Double(pageTotal) : 0
        self.fraction = total > 0 ? min(1, (Double(done) + partial) / Double(total)) : 0
        let allowed = ["На паузе", "Ожидаем Wi-Fi", "Ожидаем сеть", "Скачивается", "В очереди", "Есть ошибки", "Загрузка завершена"]
        self.status = allowed.contains(status) ? status : "Загрузки"
    }
}
