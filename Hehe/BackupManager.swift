import SwiftUI
import AVKit
import AVFoundation
import Foundation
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

    private static func isOwnCopy(_ m: Double) -> Bool {
        guard let mine = UserDefaults.standard.object(forKey: mineMTimeKey) as? Double else { return false }
        return abs(m - mine) < 0.001
    }

    // A lightweight indicator for Settings. Never decode the entire archive on the root screen.
    static var requiresReview: Bool {
        lock.lock(); defer { lock.unlock() }
        guard !hasPendingRestore, let stamp = fileMTime() else { return false }
        return !isOwnCopy(stamp)
    }

    static func externalCopyDate() -> Date? {
        lock.lock(); defer { lock.unlock() }
        guard let m = fileMTime(), !isOwnCopy(m),
              let d = try? Data(contentsOf: autoURL) else { return nil }
        return BackupSafetyPolicy.decode(d)?.date
    }

    private static func markOwnCopy(_ date: Date) {
        UserDefaults.standard.set(date, forKey: mineKey)
        if let m = fileMTime() { UserDefaults.standard.set(m, forKey: mineMTimeKey) }
    }

    /// Declining a valid external copy preserves it under another filename
    /// before ordinary autosaving may replace the active backup.
    static func acceptExternal() {
        lock.lock(); defer { lock.unlock() }
        guard let d = try? Data(contentsOf: autoURL), let doc = BackupSafetyPolicy.decode(d) else { return }
        let preserved = autoURL.deletingLastPathComponent()
            .appendingPathComponent("Yume-external-\(UUID().uuidString).plist")
        do {
            try d.write(to: preserved, options: .atomic)
            if let current = try? Data(contentsOf: autoURL), current == d { markOwnCopy(doc.date) }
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
            let rollback = autoURL.deletingLastPathComponent()
                .appendingPathComponent("Yume-before-restore-\(UUID().uuidString).plist")
            do { try old.write(to: rollback, options: .atomic) } catch { return false }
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
            if let external = try? Data(contentsOf: autoURL), external == bytes { markOwnCopy(doc.date) }
            return true
        }
        // Fresh installs can restore automatically. Existing data requires
        // the confirmation dialog, regardless of the incoming file date.
        guard let m = fileMTime(), !isOwnCopy(m),
              BackupSafetyPolicy.allowsAutomaticRestore(hasLocalData: !snapshot().isEmpty),
              let bytes = try? Data(contentsOf: autoURL),
              let doc = BackupSafetyPolicy.decode(bytes), apply(doc) else { return false }
        if fileMTime() == m { markOwnCopy(doc.date) }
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
        lock.lock(); defer { lock.unlock() }
        guard !hasPendingRestore else { return nil }
        let fm = FileManager.default
        // Do not overwrite any unrecognized file, even if it is corrupt.
        let hadFile = fm.fileExists(atPath: autoURL.path)
        let before = fileMTime()
        if hadFile {
            guard let m = before, isOwnCopy(m),
                  let existing = try? Data(contentsOf: autoURL), BackupSafetyPolicy.decode(existing) != nil else { return nil }
        }
        let stamp = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        guard let bytes = data(date: stamp) else { return nil }
        do {
            // Recheck identity after serializing profile files.
            guard fm.fileExists(atPath: autoURL.path) == hadFile, fileMTime() == before else { return nil }
            try bytes.write(to: autoURL, options: .atomic)
            markOwnCopy(stamp)
            return autoURL
        } catch { return nil }
    }

    static func shareURL() -> URL? {
        lock.lock(); defer { lock.unlock() }
        if let u = writeAuto() { return u }
        // Export today's local state without replacing an external/blocked copy.
        guard let d = data() else { return nil }
        let export = autoURL.deletingLastPathComponent()
            .appendingPathComponent("Yume-export-\(UUID().uuidString).plist")
        do { try d.write(to: export, options: .atomic); return export } catch { return nil }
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
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    let didExport: () -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            guard BackupSafetyPolicy.exportSucceeded(completed: completed, failed: error != nil) else { return }
            DispatchQueue.main.async { didExport() }
        }
        return controller
    }

    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

