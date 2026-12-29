import Foundation

public enum LibrarySyncKind: String, Codable, Hashable, Sendable {
    case favorite, collection, personal, status, bookmark, readHistory
}
public struct LibrarySyncKey: Codable, Hashable, Sendable {
    public let site: ContinuitySite
    public let kind: LibrarySyncKind
    public let identifier: String
    public init(site: ContinuitySite, kind: LibrarySyncKind, identifier: String) {
        self.site = site; self.kind = kind; self.identifier = identifier
    }
    public var titleID: Int? {
        guard let n = Int(identifier), (1...499_999_999).contains(n), String(n) == identifier else { return nil }
        return n
    }
    public var uuid: UUID? { UUID(uuidString: identifier) }
    fileprivate var valid: Bool {
        switch kind {
        case .collection, .bookmark: return uuid?.uuidString == identifier
        default: return titleID != nil
        }
    }
    fileprivate var order: String { site.rawValue + ":" + kind.rawValue + ":" + identifier }
}

public struct LibraryWireTitle: Codable, Equatable, Sendable {
    public let name: String
    public let slug: String?
    public init(name: String, slug: String?) { self.name = name; self.slug = slug }
    fileprivate var valid: Bool { LibraryWireValidation.text(name, limit: 512, empty: false) && (slug.map(ContinuityRecord.safeSlug) ?? true) }
}
public struct LibraryWireRule: Codable, Equatable, Sendable {
    public var query = "", genre = "", tag = "", personalTag = "", status = ""
    public var yearFrom: Int? = nil, yearTo: Int? = nil
    public var minimumRating = 0
    public var offlineOnly = false, newOnly = false, rereadOnly = false
    public init() {}
    fileprivate var valid: Bool {
        [query, genre, tag, personalTag].allSatisfy { LibraryWireValidation.text($0, limit: 512) } &&
        (status.isEmpty || LibraryWireValidation.status(status)) &&
        (yearFrom.map { (1000...3000).contains($0) } ?? true) &&
        (yearTo.map { (1000...3000).contains($0) } ?? true) &&
        (yearFrom == nil || yearTo == nil || yearFrom! <= yearTo!) && (0...10).contains(minimumRating)
    }
}
public struct LibraryWireCollection: Codable, Equatable, Sendable {
    public let id: UUID
    public let site: String
    public let name: String
    public let rule: LibraryWireRule?
    public let members: Set<Int>
    public init(id: UUID, site: String, name: String, rule: LibraryWireRule?, members: Set<Int>) {
        self.id = id; self.site = site; self.name = name; self.rule = rule; self.members = members
    }
    fileprivate var valid: Bool {
        ContinuitySite(rawValue: site) != nil && LibraryWireValidation.text(name, limit: 512, empty: false) &&
        (rule?.valid ?? true) && members.count <= 5_000 && members.allSatisfy { (1...499_999_999).contains($0) }
    }
}
public struct LibraryWirePersonal: Codable, Equatable, Sendable {
    public var tags: [String] = []
    public var rating: Int? = nil
    public var rereading = false
    public var hiddenFromRecommendations = false
    public init() {}
    fileprivate var valid: Bool {
        tags.count <= 100 && tags.allSatisfy { LibraryWireValidation.text($0, limit: 256, empty: false) } &&
        (rating.map { (1...10).contains($0) } ?? true)
    }
}
public struct LibraryWireBookmark: Codable, Equatable, Sendable {
    public let titleID: Int
    public let chapterID: Int
    public let chapterLabel: String
    public let position: Int
    public let note: String
    public let created: Date
    public let fraction: Double?
    public let sourcePage: Int?
    public init(titleID: Int, chapterID: Int, chapterLabel: String, position: Int, note: String, created: Date,
                fraction: Double? = nil, sourcePage: Int? = nil) {
        self.titleID = titleID; self.chapterID = chapterID; self.chapterLabel = chapterLabel; self.position = position
        self.note = note; self.created = created; self.fraction = fraction; self.sourcePage = sourcePage
    }
    fileprivate func valid(at now: Date) -> Bool {
        (1...499_999_999).contains(titleID) && (1...2_147_483_647).contains(chapterID) &&
        (0...100_000_000).contains(position) && LibraryWireValidation.text(chapterLabel, limit: 512, empty: false) &&
        LibraryWireValidation.text(note, limit: 16_384, multiline: true) &&
        created.timeIntervalSince1970.isFinite && created.timeIntervalSince1970 >= 0 && created <= now.addingTimeInterval(300) &&
        (fraction.map { $0.isFinite && (0...1).contains($0) } ?? true) &&
        (sourcePage.map { (0...1_000_000).contains($0) } ?? true)
    }
}
private enum LibraryWireValidation {
    static func text(_ s: String, limit: Int, empty: Bool = true, multiline: Bool = false) -> Bool {
        (empty || !s.isEmpty) && s.utf8.count <= limit && s.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) || (multiline && [9, 10, 13].contains(Int($0.value)))
        }
    }
    static func status(_ s: String) -> Bool { ["active", "planned", "done", "dropped"].contains(s) }
}
public enum LibrarySyncValue: Codable, Equatable, Sendable {
    case favorite(LibraryWireTitle), collection(LibraryWireCollection), personal(LibraryWirePersonal), status(String), bookmark(LibraryWireBookmark), readHistory(Set<Int>)
    fileprivate func valid(for key: LibrarySyncKey, now: Date) -> Bool {
        switch (key.kind, self) {
        case (.favorite, .favorite(let x)): return x.valid
        case (.collection, .collection(let x)): return x.valid && x.id == key.uuid && x.site == key.site.rawValue
        case (.personal, .personal(let x)): return x.valid
        case (.status, .status(let x)): return LibraryWireValidation.status(x)
        case (.readHistory, .readHistory(let chapters)): return key.site != .anime && !chapters.isEmpty && chapters.count <= 25_000 && chapters.allSatisfy { (1...2_147_483_647).contains($0) }
        case (.bookmark, .bookmark(let x)): return key.site != .anime && x.valid(at: now) && (key.site == .manga || (x.fraction == nil && x.sourcePage == nil))
        default: return false
        }
    }
}
public struct LibrarySyncRecord: Codable, Equatable, Sendable {
    public let key: LibrarySyncKey
    public let updated: Date
    /// nil is a deletion marker; never interpreted as an absent/unknown snapshot.
    public let value: LibrarySyncValue?
    public init(key: LibrarySyncKey, updated: Date, value: LibrarySyncValue?) { self.key = key; self.updated = updated; self.value = value }
    public func valid(at now: Date) -> Bool {
        key.valid && updated.timeIntervalSince1970.isFinite && updated.timeIntervalSince1970 >= 0 &&
        updated <= now.addingTimeInterval(300) && (value?.valid(for: key, now: now) ?? true)
    }
}
public struct LibrarySyncLedger: Codable, Equatable, Sendable {
    public private(set) var initialized = false
    public private(set) var records: [LibrarySyncRecord] = []
    public static let maxRecords = 8_000
    public init() {}
    public func validate(now: Date = Date()) throws {
        guard records.count <= Self.maxRecords else { throw ContinuityError.tooLarge }
        guard Set(records.map(\.key)).count == records.count, records.allSatisfy({ $0.valid(at: now) }) else { throw ContinuityError.invalidDocument }
    }
    /// Legacy values have unknown edit timestamps. Mark them as such, rather than defeating newer edits.
    /// Only a complete, validated local scan may produce removal markers.
    public mutating func observe(_ current: [LibrarySyncKey: LibrarySyncValue], now: Date = Date()) throws {
        try validate(now: now)
        var next = Dictionary(uniqueKeysWithValues: records.map { ($0.key, $0) })
        let keys = Set(next.keys).union(current.keys)
        for key in keys {
            let raw = current[key]
            if let previous = next[key], previous.value == raw { continue }
            // Favorites are membership records; richer provider metadata remains local.
            if case .favorite(_)? = next[key]?.value, case .favorite(_)? = raw { continue }
            let updated = initialized ? max(now, next[key]?.updated.addingTimeInterval(0.001) ?? now) : Date(timeIntervalSince1970: 0)
            let row = LibrarySyncRecord(key: key, updated: updated, value: raw)
            guard row.valid(at: now) else { throw ContinuityError.invalidDocument }
            next[key] = row
        }
        let sorted = next.values.sorted { $0.key.order < $1.key.order }
        guard sorted.count <= Self.maxRecords else { throw ContinuityError.tooLarge }
        records = sorted; initialized = true
    }
    public mutating func accept(_ changes: [LibrarySyncRecord], now: Date = Date()) throws {
        try validate(now: now)
        var next = Dictionary(uniqueKeysWithValues: records.map { ($0.key, $0) })
        for row in changes {
            guard row.valid(at: now) else { throw ContinuityError.invalidDocument }
            next[row.key] = row
        }
        guard next.count <= Self.maxRecords else { throw ContinuityError.tooLarge }
        records = next.values.sorted { $0.key.order < $1.key.order }; initialized = true
    }
}

public struct LibrarySyncPlan: Equatable, Sendable {
    public let accepted: [LibrarySyncRecord]
    public let conflicts: Int
    public static func merge(local: [LibrarySyncRecord], remote: [[LibrarySyncRecord]]) -> Self {
        var localByKey: [LibrarySyncKey: LibrarySyncRecord] = [:]
        for row in local { localByKey[row.key] = row }
        var remoteByKey: [LibrarySyncKey: [LibrarySyncRecord]] = [:]
        for row in remote.flatMap({ $0 }) { remoteByKey[row.key, default: []].append(row) }
        var accepted: [LibrarySyncRecord] = [], conflicts = 0
        for (key, candidates) in remoteByKey {
            if key.kind == .readHistory {
                // Chapter-open markers are a set, not a counter. Concurrent
                // additions must converge; only a newest explicit tombstone
                // may propose removal (the app requires confirmation).
                let localRow = localByKey[key]
                let all = candidates + (localRow.map { [$0] } ?? [])
                guard let latest = all.map(\.updated).max() else { continue }
                if let deletion = all.first(where: { $0.updated == latest && $0.value == nil }) {
                    if all.contains(where: { $0.updated == latest && $0.value != nil }) { conflicts += 1 }
                    else if localRow != deletion { accepted.append(deletion) }
                    continue
                }
                let tombstoneDate = all.filter { $0.value == nil }.map(\.updated).max()
                var union = Set<Int>()
                for row in all {
                    if let tombstoneDate, row.updated <= tombstoneDate, row != localRow { continue }
                    if case .readHistory(let ids)? = row.value { union.formUnion(ids) }
                }
                let merged = LibrarySyncRecord(key: key, updated: latest, value: .readHistory(union))
                if merged != localRow { accepted.append(merged) }
                continue
            }
            guard let newest = candidates.map(\.updated).max(), let first = candidates.first(where: { $0.updated == newest }) else { continue }
            if let local = localByKey[key], local.updated > newest { continue }
            if candidates.contains(where: { $0.updated == newest && $0.value != first.value }) { conflicts += 1; continue }
            if let local = localByKey[key], local.updated == newest {
                if local.value != first.value { conflicts += 1 }
                continue
            }
            accepted.append(first)
        }
        return .init(accepted: accepted.sorted { $0.key.order < $1.key.order }, conflicts: conflicts)
    }
}

public struct EcosystemEnvelope: Codable, Equatable, Sendable {
    public static let maxBytes = 4 * 1024 * 1024
    public let version: Int
    public let progress: ContinuityEnvelope
    /// nil means the sender has not opted into library transfer; never implies deletion.
    public let library: [LibrarySyncRecord]?
    public init(progress: ContinuityEnvelope, library: [LibrarySyncRecord]?) {
        self.version = 2; self.progress = progress; self.library = library
    }
    private func validate(now: Date) throws {
        guard version == 2 else { throw ContinuityError.unsupportedVersion }
        _ = try progress.encoded(now: now)
        if let library {
            guard library.count <= LibrarySyncLedger.maxRecords else { throw ContinuityError.tooLarge }
            guard Set(library.map(\.key)).count == library.count,
                  library.allSatisfy({ $0.valid(at: now) && $0.updated <= progress.created.addingTimeInterval(300) }) else { throw ContinuityError.invalidDocument }
        }
    }
    public func encoded(now: Date = Date()) throws -> Data {
        try validate(now: now)
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        let bytes = try e.encode(self)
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
