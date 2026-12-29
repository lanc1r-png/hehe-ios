import Foundation

/// Deliberately separate from the full continuity/library backup contracts.
public enum ConnectSite: String, Codable, Hashable, CaseIterable, Sendable {
    case anime, manga, ranobe
}

public enum ConnectStatus: String, Codable, Equatable, Sendable {
    case active, planned, done, dropped
}

public struct ConnectKey: Codable, Hashable, Sendable {
    public let site: ConnectSite
    public let titleID: Int
    public init(site: ConnectSite, titleID: Int) { self.site = site; self.titleID = titleID }
    fileprivate var valid: Bool { (1...499_999_999).contains(titleID) }
}

public struct ConnectFavorite: Codable, Equatable, Identifiable, Sendable {
    public var id: ConnectKey { key }
    public let key: ConnectKey
    public let title: String
    public let status: ConnectStatus?
    public let unread: Int
    public let total: Int?
    public let checkedAt: Int?
    public init(key: ConnectKey, title: String, status: ConnectStatus?, unread: Int, total: Int?, checkedAt: Int?) {
        self.key = key; self.title = title; self.status = status; self.unread = unread
        self.total = total; self.checkedAt = checkedAt
    }
    fileprivate func valid(at now: Int) -> Bool {
        key.valid && ConnectSnapshot.validLabel(title) && (0...1_000_000).contains(unread) &&
        (total.map { (0...1_000_000).contains($0) } ?? true) &&
        (checkedAt.map { (0...now + 300).contains($0) } ?? true)
    }
}

public struct ConnectResume: Codable, Equatable, Identifiable, Sendable {
    public var id: ConnectKey { key }
    public let key: ConnectKey
    public let title: String
    public let partID: Int
    public let partLabel: String
    public let percent: Int?
    public let updatedAt: Int
    public init(key: ConnectKey, title: String, partID: Int, partLabel: String, percent: Int?, updatedAt: Int) {
        self.key = key; self.title = title; self.partID = partID; self.partLabel = partLabel
        self.percent = percent; self.updatedAt = updatedAt
    }
    fileprivate func valid(at now: Int) -> Bool {
        key.valid && (1...2_147_483_647).contains(partID) && ConnectSnapshot.validLabel(title) &&
        ConnectSnapshot.validLabel(partLabel) && (percent.map { (0...100).contains($0) } ?? true) &&
        (0...now + 300).contains(updatedAt)
    }
}

public struct ConnectSnapshot: Codable, Equatable, Sendable {
    public static let maxBytes = 192 * 1024
    public static let maxFavorites = 120
    public static let maxResume = 12
    public static let liveSeconds = 15 * 60
    public static let displaySeconds = 24 * 60 * 60
    public let version: Int
    public let deviceID: UUID
    // Existing compatibility scope (not an authentication credential). No raw user ID.
    public let scope: String
    public let generatedAt: Int
    public let favorites: [ConnectFavorite]
    public let resume: [ConnectResume]
    public let libraryTruncated: Bool

    public init(deviceID: UUID, scope: String, generatedAt: Int, favorites: [ConnectFavorite],
                resume: [ConnectResume], libraryTruncated: Bool) {
        version = 1; self.deviceID = deviceID; self.scope = scope; self.generatedAt = generatedAt
        self.favorites = favorites; self.resume = resume; self.libraryTruncated = libraryTruncated
    }

    public static func timestamp(_ date: Date = Date()) -> Int { Int(date.timeIntervalSince1970) }
    public static func label(_ raw: String) -> String {
        let cleaned = raw.components(separatedBy: .controlCharacters).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var value = ""
        for character in cleaned {
            if value.utf8.count + String(character).utf8.count > 384 { break }
            value.append(character)
        }
        return value.isEmpty ? "Тайтл" : value
    }
    fileprivate static func validLabel(_ raw: String) -> Bool {
        !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && raw.utf8.count <= 384 &&
        !raw.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }
    public func validate(now: Int = ConnectSnapshot.timestamp()) throws {
        guard version == 1, (0...now + 300).contains(generatedAt),
              scope == "guest" || (scope.utf8.count == 64 && scope.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }),
              favorites.count <= Self.maxFavorites, resume.count <= Self.maxResume,
              Set(favorites.map(\.key)).count == favorites.count, Set(resume.map(\.key)).count == resume.count,
              favorites.allSatisfy({ $0.valid(at: generatedAt) }), resume.allSatisfy({ $0.valid(at: generatedAt) })
        else { throw ConnectError.invalid }
    }
    public func encoded(now: Int = ConnectSnapshot.timestamp()) throws -> Data {
        try validate(now: now)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.maxBytes else { throw ConnectError.invalid }
        return bytes
    }
    public static func decode(_ data: Data, now: Int = ConnectSnapshot.timestamp()) throws -> Self {
        guard data.count <= maxBytes else { throw ConnectError.invalid }
        let value = try JSONDecoder().decode(Self.self, from: data)
        try value.validate(now: now)
        return value
    }
    public func isLive(now: Int = ConnectSnapshot.timestamp()) -> Bool { now - generatedAt <= Self.liveSeconds }
    public func isDisplayable(now: Int = ConnectSnapshot.timestamp()) -> Bool { now - generatedAt <= Self.displaySeconds }

    // One coherent snapshot rather than mixing stale per-device favorite counts.
    // If different accounts were accidentally put in one folder, show nothing.
    public static func latest(_ values: [Self], now: Int = ConnectSnapshot.timestamp()) throws -> Self? {
        for value in values { try value.validate(now: now) }
        guard Set(values.map(\.scope)).count <= 1 else { throw ConnectError.mixedAccounts }
        return values.filter { $0.isDisplayable(now: now) }.sorted {
            if $0.generatedAt != $1.generatedAt { return $0.generatedAt > $1.generatedAt }
            return $0.deviceID.uuidString < $1.deviceID.uuidString
        }.first
    }

    public var updates: [ConnectFavorite] {
        favorites.filter { $0.unread > 0 && $0.status != .dropped }.sorted {
            if $0.unread != $1.unread { return $0.unread > $1.unread }
            if $0.key.site.rawValue != $1.key.site.rawValue { return $0.key.site.rawValue < $1.key.site.rawValue }
            return $0.key.titleID < $1.key.titleID
        }
    }

    /// Transparent suggestions, not fabricated AI recommendations.
    public var suggestions: [ConnectFavorite] {
        let picks = updates.filter { $0.status != .done } + favorites.filter { $0.status == .planned }
        var seen = Set<ConnectKey>()
        return Array(picks.filter { seen.insert($0.key).inserted }.prefix(5))
    }
}

/// First observation is a baseline. No notification on replay, first observation of a device,
/// stale snapshot, missing metadata, or a decrease in a provider count.
public struct ConnectReleaseTracker: Sendable {
    private var counts: [ConnectKey: Int] = [:]
    private var scope: String?
    private var devices = Set<UUID>()
    public init() {}
    public mutating func reset() { counts = [:]; scope = nil; devices = [] }
    public mutating func observe(_ snapshot: ConnectSnapshot, now: Int = ConnectSnapshot.timestamp()) -> Bool {
        guard snapshot.isLive(now: now) else { return false }
        let sameScope = scope == snapshot.scope
        if !sameScope { reset(); scope = snapshot.scope }
        let knownDevice = !devices.insert(snapshot.deviceID).inserted
        if devices.count > 12 { devices = [snapshot.deviceID] }
        var increased = false
        for row in snapshot.favorites {
            guard let total = row.total, let checked = row.checkedAt else { continue }
            if sameScope, knownDevice, let old = counts[row.key], total > old, row.unread > 0, row.status != .dropped,
               now - checked <= ConnectSnapshot.liveSeconds { increased = true }
            counts[row.key] = max(counts[row.key] ?? total, total)
        }
        // Keep memory bounded in long sessions; dropping an old key only resets its baseline.
        if counts.count > 2_000 { counts = Dictionary(uniqueKeysWithValues: snapshot.favorites.compactMap { row in row.total.map { (row.key, $0) } }) }
        return increased
    }
}

public enum ConnectError: LocalizedError {
    case invalid, mixedAccounts, unavailable
    public var errorDescription: String? {
        switch self {
        case .invalid: return "Некорректный файл Yume Connect."
        case .mixedAccounts: return "В папке Yume Connect обнаружены разные аккаунты."
        case .unavailable: return "Папка Yume Connect недоступна."
        }
    }
}

/// Only a typed local resume request; no arbitrary URLs, source slugs or actions.
public struct ConnectResumeRoute: Equatable, Sendable {
    public let key: ConnectKey
    public let partID: Int
    public init(key: ConnectKey, partID: Int) { self.key = key; self.partID = partID }
    public init?(_ url: URL) {
        guard let c = URLComponents(url: url, resolvingAgainstBaseURL: false),
              c.scheme == "yume-connect", c.host == "resume", c.user == nil, c.password == nil,
              c.port == nil, c.query == nil, c.fragment == nil else { return nil }
        let parts = c.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 4, parts[0].isEmpty,
              let site = ConnectSite(rawValue: String(parts[1])),
              let id = Int(parts[2]), let part = Int(parts[3]),
              String(id) == String(parts[2]), String(part) == String(parts[3]),
              (1...499_999_999).contains(id), (1...2_147_483_647).contains(part) else { return nil }
        self.init(key: .init(site: site, titleID: id), partID: part)
    }
    public var url: URL? {
        guard key.valid, (1...2_147_483_647).contains(partID) else { return nil }
        return URL(string: "yume-connect://resume/\(key.site.rawValue)/\(key.titleID)/\(partID)")
    }
}
