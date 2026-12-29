import SwiftUI
import AVKit
import AVFoundation
import Foundation
import CryptoKit
import WebKit
import Security
import Network
import Combine
import ImageIO
import CoreImage
import UniformTypeIdentifiers
import PhotosUI

// MARK: - Резервная копия (прогресс, избранное, история, настройки)
enum BackupManager {
    private static let prefixes = ["favorites", "history", "progress", "read", "search.", "set.",
                                   "accent.", "reader.", "manga.", "novel.", "off.",
                                   "activity", "bookmarks", "highlights", "favmeta", "fav.", "friends", "profile."]
    private static let lock = NSRecursiveLock()
    private static let mineKey = "backup.mine"
    private static let mineMTimeKey = "backup.mine.mtime"
    private static let mineDigestKey = "backup.mine.sha256"
    private static var archiveMaintained = false
    private static let pendingKey = "backup.pendingRestoreID"
    private static var pendingFailed = false

    private static func allowed(_ key: String) -> Bool {
        if key.hasPrefix("friends.cache") { return false }
        return prefixes.contains { key.hasPrefix($0) }
    }

    static var autoURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Yume-backup.plist")
    }

    private static var archiveURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YumeBackupArchive", isDirectory: true)
    }

    private static var documentsURL: URL { autoURL.deletingLastPathComponent() }

    private static func maintainArchive() {
        guard !archiveMaintained else { return }
        do {
            try BackupArchivePolicy.reconcile(documents: documentsURL, archive: archiveURL)
            archiveMaintained = true
        } catch { /* Retry without discarding unreadable copies. */ }
    }

    static func performMaintenance() {
        lock.lock(); defer { lock.unlock() }
        maintainArchive()
    }

    struct ArchiveEntry: Identifiable, Sendable {
        let id: String
        let date: Date
    }

    static func archivedCopies() -> [ArchiveEntry] {
        lock.lock(); defer { lock.unlock() }
        maintainArchive()
        return BackupArchivePolicy.entries(in: archiveURL).compactMap { url in
            guard let bytes = try? Data(contentsOf: url), let doc = BackupSafetyPolicy.decode(bytes) else { return nil }
            return ArchiveEntry(id: url.lastPathComponent, date: doc.date)
        }
    }

    private static func pendingURL(_ id: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Yume-pending-restore-\(id).plist")
    }

    static var hasPendingRestore: Bool {
        lock.lock(); defer { lock.unlock() }
        return UserDefaults.standard.string(forKey: pendingKey) != nil
    }

    static var restoreNeedsAttention: Bool {
        lock.lock(); defer { lock.unlock() }
        return pendingFailed
    }

    static func snapshot() -> [String: Any] {
        let all = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        return all.filter { allowed($0.key) }
    }

    static func data(date: Date = Date()) -> Data? {
        var root: [String: Any] = ["app": "Yume", "version": 1, "date": date, "defaults": snapshot()]
        let files = ProfileLook.backupFiles()
        if !files.isEmpty { root["files"] = files }
        return try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
    }

    private static func fileMTime() -> Double? {
        (try? FileManager.default.attributesOfItem(atPath: autoURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970
    }

    private static func matchesOwnTime(_ m: Double) -> Bool {
        guard let mine = UserDefaults.standard.object(forKey: mineMTimeKey) as? Double else { return false }
        return abs(m - mine) < 0.001
    }

    private static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    /// The timestamp alone is not reliable after Files/iCloud touches a file.
    /// Check actual bytes before any external copy may be overwritten.
    private static func isOwnCopy(_ m: Double, bytes: Data) -> Bool {
        guard let doc = BackupSafetyPolicy.decode(bytes) else { return false }
        let defaults = UserDefaults.standard
        if let saved = defaults.data(forKey: mineDigestKey), saved == digest(bytes) {
            if fileMTime() == m { markOwnCopy(doc.date, bytes: bytes) }
            return true
        }
        // Upgrade legacy own copies only with both original markers.
        if defaults.data(forKey: mineDigestKey) == nil,
           matchesOwnTime(m), let date = defaults.object(forKey: mineKey) as? Date,
           abs(date.timeIntervalSince(doc.date)) < 0.001 {
            if fileMTime() == m { markOwnCopy(doc.date, bytes: bytes) }
            return true
        }
        // A byte-different copy with identical recoverable state is safe too.
        if let local = data(), BackupArchivePolicy.equivalent(local, bytes), fileMTime() == m {
            markOwnCopy(doc.date, bytes: bytes)
            return true
        }
        return false
    }

    // A lightweight indicator for Settings. Never decode the entire archive on the root screen.
    static var requiresReview: Bool {
        lock.lock(); defer { lock.unlock() }
        guard !hasPendingRestore, let stamp = fileMTime() else { return false }
        return !matchesOwnTime(stamp)
    }

    static func externalCopyDate() -> Date? {
        lock.lock(); defer { lock.unlock() }
        guard let m = fileMTime(), let d = try? Data(contentsOf: autoURL),
              !isOwnCopy(m, bytes: d) else { return nil }
        return BackupSafetyPolicy.decode(d)?.date
    }

    private static func markOwnCopy(_ date: Date, bytes: Data) {
        UserDefaults.standard.set(date, forKey: mineKey)
        UserDefaults.standard.set(digest(bytes), forKey: mineDigestKey)
        if let m = fileMTime() { UserDefaults.standard.set(m, forKey: mineMTimeKey) }
    }

    /// Declining a valid external copy preserves it under another filename
    /// before ordinary autosaving may replace the active backup.
    static func acceptExternal() {
        lock.lock(); defer { lock.unlock() }
        guard let m = fileMTime(), let d = try? Data(contentsOf: autoURL),
              let doc = BackupSafetyPolicy.decode(d), !isOwnCopy(m, bytes: d) else { return }
        do {
            try BackupArchivePolicy.preserve(d, prefix: "Yume-external-", documents: documentsURL, archive: archiveURL)
            archiveMaintained = true
            if let current = try? Data(contentsOf: autoURL), current == d { markOwnCopy(doc.date, bytes: d) }
        } catch { return }
    }

    /// Stage a validated copy. Never mutate the live stores while they can
    /// still flush old data: the selected snapshot is applied before they
    /// are initialized on the next launch.
    static func restore(_ bytes: Data) -> Int? {
        lock.lock(); defer { lock.unlock() }
        guard !hasPendingRestore, let doc = BackupSafetyPolicy.decode(bytes),
              validProfileMedia(doc) else { return nil }
        let id = UUID().uuidString
        let url = pendingURL(id)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url, options: .atomic)
            UserDefaults.standard.set(id, forKey: pendingKey)
            UserDefaults.standard.synchronize()
            pendingFailed = false
            return doc.defaults.keys.filter(allowed).count
        } catch { return nil }
    }

    /// Leave failed staged bytes intact; cancelling only clears the request.
    static func cancelPendingRestore() {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.removeObject(forKey: pendingKey)
        pendingFailed = false
    }

    private static func validProfileMedia(_ doc: BackupSafetyPolicy.Document) -> Bool {
        for key in ["profile.header", "profile.avatar"] {
            guard let value = doc.defaults[key] else { continue }
            guard let data = value as? Data,
                  let m = try? JSONDecoder().decode(ProfileMedia.self, from: data),
                  BackupSafetyPolicy.safeLeaf(m.file) else { return false }
        }
        return true
    }

    /// Apply only on launch. Persist the current snapshot before changing
    /// anything. Incoming files may be added, never overwrite different
    /// existing media bytes. Missing media was not included in v1 copies.
    private static func apply(_ doc: BackupSafetyPolicy.Document) -> Bool {
        guard validProfileMedia(doc), let bid = Bundle.main.bundleIdentifier else { return false }
        let currentDefaults = UserDefaults.standard.persistentDomain(forName: bid) ?? [:]
        if !snapshot().isEmpty {
            guard let old = data() else { return false }
            do {
                try BackupArchivePolicy.preserve(old, prefix: "Yume-before-restore-", documents: documentsURL, archive: archiveURL)
                archiveMaintained = true
            } catch { return false }
        }

        let fm = FileManager.default
        do {
            for (file, bytes) in doc.files {
                let target = ProfileLook.dir.appendingPathComponent(file)
                if fm.fileExists(atPath: target.path) {
                    guard try Data(contentsOf: target) == bytes else { return false }
                } else {
                    let temporary = target.deletingLastPathComponent().appendingPathComponent(".restore-\(UUID().uuidString)")
                    defer { try? fm.removeItem(at: temporary) }
                    try bytes.write(to: temporary, options: .atomic)
                    try fm.moveItem(at: temporary, to: target)
                }
            }
        } catch { return false }

        var incoming = doc.defaults.filter { allowed($0.key) }
        for key in ["profile.header", "profile.avatar"] {
            if let bytes = incoming[key] as? Data,
               let m = try? JSONDecoder().decode(ProfileMedia.self, from: bytes),
               !fm.fileExists(atPath: ProfileLook.url(m).path) {
                // Videos/large GIFs were deliberately omitted from v1.
                incoming.removeValue(forKey: key)
                incoming.removeValue(forKey: key + ".on")
            }
        }
        var merged = currentDefaults
        for (key, value) in incoming { merged[key] = value }
        merged.removeValue(forKey: pendingKey)
        UserDefaults.standard.setPersistentDomain(merged, forName: bid)
        UserDefaults.standard.synchronize()
        return true
    }

    @discardableResult
    static func restoreOnLaunch() -> Bool {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.removeObject(forKey: "backup.folder.bookmark")
        if let id = UserDefaults.standard.string(forKey: pendingKey) {
            guard UUID(uuidString: id) != nil else { pendingFailed = true; return false }
            let staged = pendingURL(id)
            guard let bytes = try? Data(contentsOf: staged),
                  let doc = BackupSafetyPolicy.decode(bytes), apply(doc) else {
                pendingFailed = true
                return false
            }
            // The request was consumed in the persistent-domain update.
            try? FileManager.default.removeItem(at: staged)
            if let external = try? Data(contentsOf: autoURL), external == bytes { markOwnCopy(doc.date, bytes: bytes) }
            return true
        }
        // Fresh installs can restore automatically. Existing data requires
        // the confirmation dialog, regardless of the incoming file date.
        guard let m = fileMTime(), let bytes = try? Data(contentsOf: autoURL),
              !isOwnCopy(m, bytes: bytes),
              BackupSafetyPolicy.allowsAutomaticRestore(hasLocalData: !snapshot().isEmpty),
              let doc = BackupSafetyPolicy.decode(bytes), apply(doc) else { return false }
        if fileMTime() == m { markOwnCopy(doc.date, bytes: bytes) }
        return true
    }

    @MainActor private static let autosaves = SnapshotWriter<Bool>()
    @MainActor private static var autoLease: StorageBackgroundTask?

    /// Snapshot() reads defaults, so pending in-memory changes must be
    /// committed before the background writer sees an export request.
    @MainActor static func flushProgress() {
        ProgressStore.shared.flush()
        ReadPosStore.shared.flush()
        ActivityStore.shared.flush()
        FavMetaStore.shared.flush()
    }

    @MainActor static func scheduleAuto() {
        if autoLease == nil { autoLease = StorageBackgroundTask("yume.backup.auto") }
        autosaves.submit(true, save: { _ in
            await StorageIO.run(on: StorageIO.backups) { _ = writeAuto() }
        }, completion: { _ in
            autoLease?.finish()
            autoLease = nil
        })
    }

    @discardableResult
    static func writeAuto() -> URL? {
        guard let local = writeLocal() else { return nil }
        ExternalBackupFolder.publish(local: local)
        return local
    }

    private static func writeLocal() -> URL? {
        lock.lock(); defer { lock.unlock() }
        maintainArchive()
        guard !hasPendingRestore else { return nil }
        let fm = FileManager.default
        // Do not overwrite any unrecognized file, even if it is corrupt.
        let hadFile = fm.fileExists(atPath: autoURL.path)
        let before = fileMTime()
        var previous: Data?
        if hadFile {
            guard let m = before, let existing = try? Data(contentsOf: autoURL),
                  isOwnCopy(m, bytes: existing) else { return nil }
            previous = existing
        }
        let stamp = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        guard let bytes = data(date: stamp) else { return nil }
        do {
            // Recheck identity after serializing profile files.
            guard fm.fileExists(atPath: autoURL.path) == hadFile, fileMTime() == before else { return nil }
            if let previous {
                guard (try? Data(contentsOf: autoURL)) == previous else { return nil }
                // Compare meaningful state, not the timestamp in the envelope.
                if BackupArchivePolicy.equivalent(previous, bytes) { return autoURL }
            }
            try bytes.write(to: autoURL, options: .atomic)
            markOwnCopy(stamp, bytes: bytes)
            return autoURL
        } catch { return nil }
    }

    static func shareURL() -> URL? {
        lock.lock(); defer { lock.unlock() }
        _ = writeLocal()
        // Share an immutable temporary file, never the active auto backup.
        guard let d = data() else { return nil }
        return temporaryExport(d)
    }

    static func shareArchived(_ id: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        guard BackupSafetyPolicy.safeLeaf(id) else { return nil }
        let url = archiveURL.appendingPathComponent(id)
        guard BackupArchivePolicy.managed(url), BackupArchivePolicy.entries(in: archiveURL).contains(where: { $0.path == url.path }),
              let bytes = try? Data(contentsOf: url) else { return nil }
        return temporaryExport(bytes)
    }

    private static var exportRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("YumeBackupExports", isDirectory: true)
    }

    private static func temporaryExport(_ bytes: Data) -> URL? {
        guard BackupSafetyPolicy.decode(bytes) != nil else { return nil }
        let fm = FileManager.default
        // A crashed share sheet may leave a temporary export until the next export.
        if let old = try? fm.contentsOfDirectory(at: exportRoot, includingPropertiesForKeys: [.contentModificationDateKey]) {
            for dir in old where UUID(uuidString: dir.lastPathComponent) != nil {
                if let date = try? dir.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   Date().timeIntervalSince(date) > 86400 { try? fm.removeItem(at: dir) }
            }
        }
        let dir = exportRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = dir.appendingPathComponent("Yume-backup.plist")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            try bytes.write(to: url, options: .atomic)
            return url
        } catch {
            try? fm.removeItem(at: dir)
            return nil
        }
    }

    static func finishExport(_ url: URL) {
        let dir = url.deletingLastPathComponent()
        guard url.lastPathComponent == "Yume-backup.plist",
              UUID(uuidString: dir.lastPathComponent) != nil,
              dir.deletingLastPathComponent().standardizedFileURL.path == exportRoot.standardizedFileURL.path else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    static var lastAuto: Date? {
        (try? FileManager.default.attributesOfItem(atPath: autoURL.path))?[.modificationDate] as? Date
    }

    static func readAppFolderCopy() -> (Data?, String) {
        lock.lock(); defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: autoURL.path) else {
            return (nil, "в папке приложения нет файла Yume-backup.plist")
        }
        guard let d = try? Data(contentsOf: autoURL), BackupSafetyPolicy.decode(d) != nil else {
            return (nil, "копия повреждена или её формат не поддерживается; исходный файл сохранён")
        }
        return (d, "")
    }

    /// Что лежит в копии: для сообщения после восстановления.
    static func summary(_ data: Data) -> String {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let defs = root["defaults"] as? [String: Any] else { return "" }
        func count(_ keys: [String]) -> Int {
            keys.reduce(0) { sum, k in
                guard let d = defs[k] as? Data, let a = (try? JSONSerialization.jsonObject(with: d)) as? [Any] else { return sum }
                return sum + a.count
            }
        }
        let fav = count(["favorites.v1", "favorites.novels.v1", "favorites.manga.v1", "favorites.hentai.v1"])
        let hist = count(["history.v1", "history.novels.v1", "history.manga.v1", "history.hentai.v1"])
        var s = "В копии: избранное \(fav), история \(hist)"
        if let d = root["date"] as? Date { s += ", сохранена \(ruDate(d))" }
        return s + "."
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.propertyList] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
    var countsAsCurrentBackup = true
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    let didExport: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            BackupManager.finishExport(url)
            guard BackupSafetyPolicy.exportSucceeded(completed: completed, failed: error != nil) else { return }
            DispatchQueue.main.async { didExport() }
        }
        return controller
    }

    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

