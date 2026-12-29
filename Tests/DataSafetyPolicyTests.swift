import Foundation

@main
struct DataSafetyPolicyTests {
    struct Fixture: Codable, Equatable { let chapters: [Int] }
    struct InjectedFailure: Error {}
    static func main() throws {
        precondition(BackupSafetyPolicy.exportSucceeded(completed: true, failed: false))
        precondition(!BackupSafetyPolicy.exportSucceeded(completed: false, failed: false))
        precondition(!BackupSafetyPolicy.exportSucceeded(completed: true, failed: true))
        func encoded(_ dict: [String: Any]) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        }

        let good: [String: Any] = ["app": "Yume", "version": 1, "date": Date(), "defaults": ["read.v1": Data([1])]]
        let valid = try encoded(good)
        precondition(BackupSafetyPolicy.decode(valid) != nil)
        for (key, value) in [("app", "Other" as Any), ("version", 2 as Any), ("defaults", ["not", "a", "dictionary"] as Any)] {
            var bad = good; bad[key] = value
            let bytes = try encoded(bad)
            precondition(BackupSafetyPolicy.decode(bytes) == nil)
        }
        var invalidMedia = good
        invalidMedia["files"] = ["../data": Data([1])]
        let invalidBytes = try encoded(invalidMedia)
        precondition(BackupSafetyPolicy.decode(invalidBytes) == nil)
        precondition(!BackupSafetyPolicy.safeLeaf(".."))
        precondition(!BackupSafetyPolicy.safeLeaf("folder/file"))
        precondition(!BackupSafetyPolicy.safeLeaf("folder\\file"))
        precondition(BackupSafetyPolicy.safeLeaf("avatar-123.jpg"))
        precondition(BackupSafetyPolicy.allowsAutomaticRestore(hasLocalData: false))
        precondition(!BackupSafetyPolicy.allowsAutomaticRestore(hasLocalData: true))
        precondition(!BackupSafetyPolicy.mayReplaceCloudCopy(existingDigest: Data([1]), lastWrittenDigest: nil))
        precondition(!BackupSafetyPolicy.mayReplaceCloudCopy(existingDigest: Data([1]), lastWrittenDigest: Data([2])))
        precondition(BackupSafetyPolicy.mayReplaceCloudCopy(existingDigest: Data([1]), lastWrittenDigest: Data([1])))

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let docs = root.appendingPathComponent("Documents", isDirectory: true)
        let archive = root.appendingPathComponent("Archive", isDirectory: true)
        try fm.createDirectory(at: docs, withIntermediateDirectories: true)
        let active = docs.appendingPathComponent("Yume-backup.plist")
        try valid.write(to: active)
        let unrelated = docs.appendingPathComponent("Yume-external-user.plist")
        try valid.write(to: unrelated)
        let corruptCopy = docs.appendingPathComponent("Yume-external-\(UUID().uuidString).plist")
        try Data([0]).write(to: corruptCopy)
        func state(_ number: Int, date: Date) throws -> Data {
            var value = good
            value["date"] = date
            value["defaults"] = ["read.v1": Data([UInt8(number)])]
            return try encoded(value)
        }
        let baseDate = Date(timeIntervalSince1970: 1000)
        let duplicateA = try state(4, date: baseDate)
        let duplicateB = try state(4, date: baseDate.addingTimeInterval(10))
        precondition(BackupArchivePolicy.equivalent(duplicateA, duplicateB))
        var media = good
        media["files"] = ["avatar.jpg": Data([1])]
        let mediaBytes = try encoded(media)
        precondition(!BackupArchivePolicy.equivalent(valid, mediaBytes))
        for index in 0..<6 {
            let url = docs.appendingPathComponent("Yume-before-restore-\(UUID().uuidString).plist")
            let bytes = try state(min(index, 4), date: baseDate.addingTimeInterval(Double(index)))
            try bytes.write(to: url)
            try fm.setAttributes([.modificationDate: baseDate.addingTimeInterval(Double(index))], ofItemAtPath: url.path)
        }
        try BackupArchivePolicy.reconcile(documents: docs, archive: archive)
        let migrated = BackupArchivePolicy.entries(in: archive)
        precondition(migrated.count == 3)
        precondition(try! Data(contentsOf: active) == valid)
        precondition(fm.fileExists(atPath: unrelated.path))
        precondition(fm.fileExists(atPath: corruptCopy.path))
        precondition((try! fm.contentsOfDirectory(atPath: docs.path)).count == 3)
        let newest = try state(9, date: Date())
        try BackupArchivePolicy.preserve(newest, prefix: "Yume-external-", documents: docs, archive: archive)
        try BackupArchivePolicy.preserve(newest, prefix: "Yume-external-", documents: docs, archive: archive)
        let retained = BackupArchivePolicy.entries(in: archive)
        precondition(retained.count == 3)
        precondition(retained.filter { BackupArchivePolicy.equivalent((try? Data(contentsOf: $0)) ?? Data(), newest) }.count == 1)
        try BackupArchivePolicy.reconcile(documents: docs, archive: archive)
        precondition(BackupArchivePolicy.entries(in: archive).count == 3)

        let empty = Fixture(chapters: [])
        let first = Fixture(chapters: [1, 2])
        let second = Fixture(chapters: [3])
        let primary = OfflineManifestPolicy.primary(root)
        let previous = OfflineManifestPolicy.previous(root)
        let title = root.appendingPathComponent("5")
        try fm.createDirectory(at: title, withIntermediateDirectories: true)
        let image = title.appendingPathComponent("1_0.img")
        try Data([42]).write(to: image)
        let partial = OfflineManifestPolicy.load(root: root, empty: empty)
        precondition(!partial.blocked && partial.value == empty)

        try OfflineManifestPolicy.commit(first, root: root)
        let initial = OfflineManifestPolicy.load(root: root, empty: empty)
        precondition(!initial.blocked && initial.value == first)
        let firstBytes = try Data(contentsOf: primary)
        do {
            try OfflineManifestPolicy.commit(second, root: root) { data, url in
                if url == primary { throw InjectedFailure() }
                try data.write(to: url, options: .atomic)
            }
            preconditionFailure("injected index failure must propagate")
        } catch is InjectedFailure {}
        let afterFailure = try Data(contentsOf: primary)
        precondition(afterFailure == firstBytes)
        precondition(fm.fileExists(atPath: image.path))

        try OfflineManifestPolicy.commit(second, root: root)
        let secondState = OfflineManifestPolicy.load(root: root, empty: empty)
        precondition(!secondState.blocked && secondState.value == second)
        let priorBytes = try Data(contentsOf: previous)
        precondition(priorBytes == firstBytes)

        let corrupt = Data("corrupt".utf8)
        try corrupt.write(to: primary, options: .atomic)
        let recovery = OfflineManifestPolicy.load(root: root, empty: empty)
        precondition(recovery.blocked && recovery.value == first)
        do {
            try OfflineManifestPolicy.commit(second, root: root)
            preconditionFailure("corrupt primary must never be replaced")
        } catch {}
        let protectedBytes = try Data(contentsOf: primary)
        precondition(protectedBytes == corrupt)
        precondition(fm.fileExists(atPath: image.path))

        try fm.removeItem(at: previous)
        let isolated = OfflineManifestPolicy.load(root: root, empty: empty)
        precondition(isolated.blocked && isolated.value == empty)
        try fm.removeItem(at: primary)
        try Data("{}".utf8).write(to: title.appendingPathComponent("1.json"))
        let orphan = OfflineManifestPolicy.load(root: root, empty: empty)
        precondition(orphan.blocked)
        precondition(fm.fileExists(atPath: image.path))
        print("Data safety policy tests passed")
    }
}
