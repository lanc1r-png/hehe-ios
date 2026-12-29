import Foundation

/// Cross-device contract. No login, source URL, token, local path, download, or provider payload.
public enum ContinuitySite: String, Codable, Hashable, CaseIterable, Sendable {
    case anime, manga, ranobe
}

public struct ContinuityKey: Codable, Hashable, Sendable {
    public let site: ContinuitySite
    public let titleID: Int
    public init(site: ContinuitySite, titleID: Int) { self.site = site; self.titleID = titleID }
}

public enum ContinuityAnchor: Codable, Equatable, Sendable {
    case start, textOffset(Int), block(Int), illustration(Int), end
    fileprivate var valid: Bool {
        switch self {
        case .start, .end: return true
        case .textOffset(let n), .block(let n), .illustration(let n): return (0...100_000_000).contains(n)
        }
    }
}

public struct ContinuityReading: Codable, Equatable, Sendable {
    public let position: Int
    public let block: Int
    public let percent: Int
    public let pageCount: Int?
    public let sourcePage: Int?
    public let fraction: Double?
    public let anchor: ContinuityAnchor?
    public init(position: Int, block: Int, percent: Int, pageCount: Int? = nil,
                sourcePage: Int? = nil, fraction: Double? = nil, anchor: ContinuityAnchor? = nil) {
        self.position = position; self.block = block; self.percent = percent
        self.pageCount = pageCount; self.sourcePage = sourcePage; self.fraction = fraction; self.anchor = anchor
    }
    fileprivate var valid: Bool {
        (0...100_000_000).contains(position) && (0...100_000_000).contains(block) &&
        (0...100).contains(percent) && (pageCount.map { (1...1_000_000).contains($0) } ?? true) &&
        (sourcePage.map { (0...1_000_000).contains($0) } ?? true) &&
        (fraction.map { $0.isFinite && (0...1).contains($0) } ?? true) &&
        (anchor?.valid ?? true)
    }
}

public struct ContinuityRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: ContinuityKey { key }
    public let key: ContinuityKey
    public let partID: Int
    public let slug: String
    public let title: String
    public let partLabel: String
    public let updated: Date
    public let reading: ContinuityReading?
    public let watching: WatchProgress?
    public init(key: ContinuityKey, partID: Int, slug: String, title: String, partLabel: String,
                updated: Date, reading: ContinuityReading? = nil, watching: WatchProgress? = nil) {
        self.key = key; self.partID = partID; self.slug = slug; self.title = title
        self.partLabel = partLabel; self.updated = updated; self.reading = reading; self.watching = watching
    }
    /// Slug is only a single provider path segment, never an arbitrary URL.
    public static func safeSlug(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 256, value != ".", value != ".." else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
    public func valid(at now: Date) -> Bool {
        guard (1...499_999_999).contains(key.titleID), partID > 0, partID <= 2_147_483_647,
              Self.safeSlug(slug), !title.isEmpty, title.utf8.count <= 512,
              !partLabel.isEmpty, partLabel.utf8.count <= 512,
              !title.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !partLabel.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              updated.timeIntervalSince1970.isFinite, updated.timeIntervalSince1970 >= 0,
              updated <= now.addingTimeInterval(300) else { return false }
        switch key.site {
        case .anime:
            guard reading == nil, let p = watching,
                  p.position.isFinite, (0...31_536_000).contains(p.position),
                  p.duration.isFinite, (0...31_536_000).contains(p.duration),
                  p.duration == 0 || p.position <= p.duration,
                  p.updated.timeIntervalSince1970.isFinite, p.updated.timeIntervalSince1970 >= 0,
                  p.updated <= updated else { return false }
            return true
        case .manga:
            guard watching == nil, let r = reading, r.valid, r.anchor == nil else { return false }
            return r.pageCount.map { r.position < $0 } ?? true
        case .ranobe:
            return watching == nil && reading?.valid == true && reading?.fraction == nil &&
                reading?.sourcePage == nil && reading?.pageCount == nil
        }
    }
}

public enum ContinuityError: LocalizedError {
    case invalidDocument, unsupportedVersion, tooLarge, storageUnavailable, stalePreview, accountMismatch
    public var errorDescription: String? {
        switch self {
        case .invalidDocument: return "Некорректный файл прогресса Yume."
        case .unsupportedVersion: return "Эта версия файла прогресса не поддерживается."
        case .tooLarge: return "Файл или папка синхронизации превышает безопасный размер."
        case .storageUnavailable: return "Локальное хранилище недоступно. Данные не изменены."
        case .stalePreview: return "Прогресс изменился после предпросмотра. Проверьте обновлённый список."
        case .accountMismatch: return "Файл относится к другому аккаунту. Выберите отдельную папку для текущего аккаунта."
        }
    }
}

public struct ContinuityEnvelope: Codable, Equatable, Sendable {
    public static let maxBytes = 512 * 1024
    public static let maxRecords = 120
    public let version: Int
    public let deviceID: UUID
    public let created: Date
    public let accountScope: String
    public let records: [ContinuityRecord]
    public init(deviceID: UUID, accountScope: String = "guest", created: Date = Date(), records: [ContinuityRecord]) {
        self.version = 1; self.deviceID = deviceID; self.created = created; self.accountScope = accountScope; self.records = records
    }
    private func validate(now: Date) throws {
        guard version == 1 else { throw ContinuityError.unsupportedVersion }
        guard records.count <= Self.maxRecords else { throw ContinuityError.tooLarge }
        guard accountScope == "guest" || (accountScope.utf8.count == 64 && accountScope.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }) else { throw ContinuityError.invalidDocument }
        guard created.timeIntervalSince1970.isFinite, created.timeIntervalSince1970 >= 0,
              created <= now.addingTimeInterval(300),
              Set(records.map(\.key)).count == records.count,
              records.allSatisfy({ $0.valid(at: now) }) else { throw ContinuityError.invalidDocument }
        // Every exported activity must precede its container (allow modest clock drift).
        guard records.allSatisfy({ $0.updated <= created.addingTimeInterval(300) }) else {
            throw ContinuityError.invalidDocument
        }
    }
    public func encoded(now: Date = Date()) throws -> Data {
        try validate(now: now)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let bytes = try encoder.encode(self)
        guard bytes.count <= Self.maxBytes else { throw ContinuityError.tooLarge }
        return bytes
    }
    public static func decode(_ data: Data, now: Date = Date()) throws -> Self {
        guard data.count <= maxBytes else { throw ContinuityError.tooLarge }
        let value = try JSONDecoder().decode(Self.self, from: data)
        try value.validate(now: now)
        return value
    }
}

public struct ContinuityPlan: Equatable, Sendable {
    public let accepted: [ContinuityRecord]
    public let conflicts: Int
    public let unchanged: Int

    /// Latest actual activity wins, not largest page number. Equal-date divergent
    /// records require user resolution; a silent overwrite is never attempted.
    public static func merge(local: [ContinuityRecord], remote: [ContinuityEnvelope]) -> Self {
        var localByKey: [ContinuityKey: ContinuityRecord] = [:]
        for r in local where localByKey[r.key].map({ $0.updated < r.updated }) ?? true { localByKey[r.key] = r }
        var remoteByKey: [ContinuityKey: [ContinuityRecord]] = [:]
        for r in remote.flatMap(\.records) { remoteByKey[r.key, default: []].append(r) }
        var accepted: [ContinuityRecord] = []
        var conflicts = 0, unchanged = 0
        for (key, candidates) in remoteByKey {
            guard let newest = candidates.map(\.updated).max() else { continue }
            let top = candidates.filter { $0.updated == newest }
            guard let first = top.first else { continue }
            if let local = localByKey[key], local.updated > newest { unchanged += 1; continue }
            if top.contains(where: { $0 != first }) { conflicts += 1; continue }
            if let local = localByKey[key], local.updated == newest {
                if local == first { unchanged += 1 } else { conflicts += 1 }
                continue
            }
            accepted.append(first)
        }
        accepted.sort {
            if $0.updated != $1.updated { return $0.updated > $1.updated }
            if $0.key.site.rawValue != $1.key.site.rawValue { return $0.key.site.rawValue < $1.key.site.rawValue }
            return $0.key.titleID < $1.key.titleID
        }
        return .init(accepted: accepted, conflicts: conflicts, unchanged: unchanged)
    }
}
