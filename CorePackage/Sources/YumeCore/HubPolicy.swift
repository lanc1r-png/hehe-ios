import Foundation

/// Status is based on observed local operations, never on a presumed online peer.
public enum HubChannelStatus: Equatable, Sendable {
    case disconnected, awaitingCheck, working, paused, mediaDeferred, failed, ready, stale, cleanupRequired
    public static func resolve(configured: Bool, enabled: Bool, permitted: Bool, busy: Bool,
                               mediaActive: Bool, failed: Bool, lastSuccess: Date?,
                               now: Date = Date(), staleAfter: TimeInterval = 15 * 60) -> Self {
        guard configured else { return .disconnected }
        if busy { return .working }
        if !enabled { return .cleanupRequired }
        if !permitted { return .paused }
        if failed { return .failed }
        if mediaActive { return .mediaDeferred }
        guard let lastSuccess else { return .awaitingCheck }
        let age = now.timeIntervalSince(lastSuccess)
        return age.isFinite && age >= -300 && age <= staleAfter ? .ready : .stale
    }
    public var title: String {
        switch self {
        case .disconnected: return "Не подключено"
        case .awaitingCheck: return "Ещё не проверено"
        case .working: return "Выполняется"
        case .paused: return "Приостановлено"
        case .mediaDeferred: return "После закрытия ридера/плеера"
        case .failed: return "Есть ошибка"
        case .ready: return "Последняя операция успешна"
        case .stale: return "Давно не обновлялось"
        case .cleanupRequired: return "Нужно завершить отключение"
        }
    }
}

public enum HubFolderCheck: Equatable, Sendable {
    case notConfigured, blocked, busy, readable(Int), unavailable, localWritable
    public var title: String {
        switch self {
        case .notConfigured: return "Папка не подключена"
        case .blocked: return "Проверка приостановлена настройками аккаунта или приватности"
        case .busy: return "Другая операция выполняется"
        case .readable(let count): return "Чтение доступно · файлов Connect/Sync: \(count)"
        case .unavailable: return "Не удалось безопасно прочитать или записать папку"
        case .localWritable: return "Проверочная запись и удаление успешны"
        }
    }
}

/// A discovered file is not proof of an online or paired device.
public struct HubDeviceFile: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let publishedAt: Date
    public let progressCount: Int
    public let includesLibrary: Bool
    public init(id: UUID, publishedAt: Date, progressCount: Int, includesLibrary: Bool) {
        self.id = id; self.publishedAt = publishedAt
        self.progressCount = max(0, progressCount); self.includesLibrary = includesLibrary
    }
    public var shortID: String { String(id.uuidString.prefix(8)) }
    public static func project(_ files: [HubDeviceFile], excluding own: UUID) -> [HubDeviceFile] {
        let sorted = files.filter { $0.id != own }.sorted {
            if $0.publishedAt != $1.publishedAt { return $0.publishedAt > $1.publishedAt }
            if $0.id != $1.id { return $0.id.uuidString < $1.id.uuidString }
            if $0.progressCount != $1.progressCount { return $0.progressCount > $1.progressCount }
            return $0.includesLibrary && !$1.includesLibrary
        }
        var seen = Set<UUID>()
        return sorted.filter { seen.insert($0.id).inserted }
    }
}
