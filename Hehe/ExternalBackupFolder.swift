import Foundation
import CryptoKit
import YumeCore

/// Called on StorageIO.backups. Local snapshots and retention never depend on the provider.
/// No entitlement changes: access is granted by the system folder picker.
enum ExternalBackupFolder {
    private static let bookmarkKey = "backup.cloud.bookmark"
    private static let labelKey = "backup.cloud.folderName"
    private static let statusKey = "backup.cloud.status"
    private static let lastKey = "backup.cloud.last"
    private static let idKey = "backup.cloud.installationID"
    private static let digestKey = "backup.cloud.digest"
    private static let defaults = UserDefaults.standard

    static func connect(_ folder: URL) throws {
        let bookmark = try EcosystemFiles.bookmark(for: folder)
        // Keep a stable per-installation filename, also when reconnecting.
        if defaults.string(forKey: idKey).flatMap(UUID.init(uuidString:)) == nil {
            defaults.set(UUID().uuidString, forKey: idKey)
            defaults.removeObject(forKey: digestKey)
        }
        defaults.set(bookmark, forKey: bookmarkKey)
        defaults.set(folder.lastPathComponent, forKey: labelKey)
        defaults.removeObject(forKey: lastKey)
        defaults.set("Папка подключена. Ожидается создание копии.", forKey: statusKey)
    }

    static func disconnect() {
        for key in [bookmarkKey, labelKey, lastKey, statusKey] {
            defaults.removeObject(forKey: key)
        }
        // Keep the ownership marker; never delete the user's external file.
    }

    private static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    private static func readRegular(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    /// The local backup has already been saved. An unavailable folder cannot invalidate it.
    static func publish(local: URL) {
        guard let bookmark = defaults.data(forKey: bookmarkKey),
              let id = defaults.string(forKey: idKey).flatMap(UUID.init(uuidString:)) else { return }
        do {
            let bytes = try readRegular(local)
            guard BackupSafetyPolicy.decode(bytes) != nil else { throw CocoaError(.fileReadCorruptFile) }
            let folder = try EcosystemFiles.folder(for: bookmark)
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let name = "Yume-backup-\(id.uuidString).plist"
            let destination = folder.appendingPathComponent(name, isDirectory: false)
            let newDigest = digest(bytes)
            let lastDigest = defaults.data(forKey: digestKey)
            var error: NSError?
            var outcome: Result<Void, Error>?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destination, options: .forReplacing, error: &error) { url in
                outcome = Result {
                    // A provider error must not be interpreted as an empty folder.
                    let names = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
                    if names.contains(url.lastPathComponent) {
                        let previous = try readRegular(url)
                        if previous == bytes { return }
                        guard BackupSafetyPolicy.mayReplaceCloudCopy(existingDigest: digest(previous), lastWrittenDigest: lastDigest) else {
                            throw Conflict.changedFile
                        }
                    }
                    try bytes.write(to: url, options: .atomic)
                    guard try readRegular(url) == bytes else { throw CocoaError(.fileWriteUnknown) }
                }
            }
            if let error { throw error }
            guard let outcome else { throw CocoaError(.fileWriteUnknown) }
            try outcome.get()
            defaults.set(newDigest, forKey: digestKey)
            defaults.set(Date().timeIntervalSince1970, forKey: lastKey)
            defaults.set("Копия сохранена в выбранной папке.", forKey: statusKey)
        } catch Conflict.changedFile {
            defaults.set("Внешний файл изменён. Он сохранён без перезаписи; выберите другую папку. Локальная копия работает.", forKey: statusKey)
        } catch {
            defaults.set("Внешняя копия недоступна. Локальная сохранена. Проверьте папку или подключите её заново.", forKey: statusKey)
        }
    }

    private enum Conflict: Error { case changedFile }

    /// Read the user-selected plist without altering it or starting a restore.
    static func importBytes(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var outcome: Result<Data, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { actual in
            outcome = Result {
                let bytes = try readRegular(actual)
                guard BackupSafetyPolicy.decode(bytes) != nil else { throw CocoaError(.fileReadCorruptFile) }
                return bytes
            }
        }
        if let error { throw error }
        guard let outcome else { throw CocoaError(.fileReadUnknown) }
        return try outcome.get()
    }
}
