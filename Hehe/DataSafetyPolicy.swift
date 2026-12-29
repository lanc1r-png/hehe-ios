import Foundation

/// Pure, versioned backup checks. Version 1 remains compatible with existing Yume copies.
enum BackupSafetyPolicy {
    static func exportSucceeded(completed: Bool, failed: Bool) -> Bool {
        completed && !failed
    }

    struct Document {
        let date: Date
        let defaults: [String: Any]
        let files: [String: Data]
    }

    static func decode(_ data: Data) -> Document? {
        guard let root = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              root["app"] as? String == "Yume",
              root["version"] as? Int == 1,
              let date = root["date"] as? Date,
              let defaults = root["defaults"] as? [String: Any] else { return nil }
        let files: [String: Data]
        if let value = root["files"] {
            guard let decoded = value as? [String: Data] else { return nil }
            files = decoded
        } else { files = [:] }
        guard files.count <= 2,
              files.allSatisfy({ safeLeaf($0.key) && !$0.value.isEmpty && $0.value.count < 12_000_000 })
        else { return nil }
        return Document(date: date, defaults: defaults, files: files)
    }

    static func safeLeaf(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." &&
        !name.contains("/") && !name.contains("\\") &&
        !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }

    static func allowsAutomaticRestore(hasLocalData: Bool) -> Bool { !hasLocalData }

    /// Only overwrite a cloud copy whose exact bytes were previously written by this installation.
    static func mayReplaceCloudCopy(existingDigest: Data, lastWrittenDigest: Data?) -> Bool {
        guard let lastWrittenDigest else { return false }
        return existingDigest == lastWrittenDigest
    }
}


/// Only app-generated UUID-named, validated snapshots participate in retention.
enum BackupArchivePolicy {
    static let limit = 3
    static let prefixes = ["Yume-external-", "Yume-before-restore-", "Yume-export-"]

    static func managed(_ url: URL) -> Bool {
        guard url.pathExtension == "plist" else { return false }
        let name = url.deletingPathExtension().lastPathComponent
        return prefixes.contains { prefix in
            name.hasPrefix(prefix) && UUID(uuidString: String(name.dropFirst(prefix.count))) != nil
        }
    }

    static func equivalent(_ a: BackupSafetyPolicy.Document, _ b: BackupSafetyPolicy.Document) -> Bool {
        NSDictionary(dictionary: a.defaults).isEqual(NSDictionary(dictionary: b.defaults)) && a.files == b.files
    }

    static func equivalent(_ a: Data, _ b: Data) -> Bool {
        guard let lhs = BackupSafetyPolicy.decode(a), let rhs = BackupSafetyPolicy.decode(b) else { return false }
        return equivalent(lhs, rhs)
    }

    private static func candidates(_ dir: URL) throws -> [(url: URL, modified: Date)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]
        return try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: Array(keys))
            .compactMap { url in
                guard managed(url), let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true, values.isSymbolicLink != true else { return nil }
                return (url, values.contentModificationDate ?? .distantPast)
            }
    }

    /// Keep the newest three distinct valid recovery states. Unknown, invalid,
    /// or unreadable files are never deleted; migration failures leave originals.
    static func reconcile(documents: URL, archive: URL, protect: URL? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: archive, withIntermediateDirectories: true)
        let all = try (candidates(documents) + candidates(archive)).sorted {
            if $0.url.path == protect?.path { return $1.url.path != protect?.path }
            if $1.url.path == protect?.path { return false }
            if $0.modified != $1.modified { return $0.modified > $1.modified }
            return $0.url.path < $1.url.path
        }
        var retained: [BackupSafetyPolicy.Document] = []
        for candidate in all {
            let url = candidate.url
            guard let bytes = try? Data(contentsOf: url), let doc = BackupSafetyPolicy.decode(bytes) else { continue }
            // Recheck identity before modifying a visible file.
            guard (try? Data(contentsOf: url)) == bytes else { continue }
            if retained.contains(where: { equivalent($0, doc) }) || retained.count >= limit {
                try fm.removeItem(at: url)
                continue
            }
            if url.deletingLastPathComponent().standardizedFileURL.path != archive.standardizedFileURL.path {
                let destination = archive.appendingPathComponent(url.lastPathComponent)
                let target = fm.fileExists(atPath: destination.path)
                    ? archive.appendingPathComponent("Yume-external-\(UUID().uuidString).plist") : destination
                try fm.moveItem(at: url, to: target)
            }
            retained.append(doc)
        }
    }

    static func entries(in archive: URL) -> [URL] {
        ((try? candidates(archive)) ?? []).sorted { $0.modified > $1.modified }
            .map(\.url).filter { url in
                guard let bytes = try? Data(contentsOf: url) else { return false }
                return BackupSafetyPolicy.decode(bytes) != nil
            }
    }

    /// Store the exact bytes before any live data can be replaced.
    static func preserve(_ bytes: Data, prefix: String, documents: URL, archive: URL) throws {
        guard let doc = BackupSafetyPolicy.decode(bytes), prefixes.contains(prefix) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: archive, withIntermediateDirectories: true)
        for url in entries(in: archive) {
            if let existing = try? Data(contentsOf: url), let old = BackupSafetyPolicy.decode(existing),
               equivalent(old, doc) {
                try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
                try reconcile(documents: documents, archive: archive, protect: url)
                return
            }
        }
        let target = archive.appendingPathComponent(prefix + UUID().uuidString + ".plist")
        try bytes.write(to: target, options: .atomic)
        try reconcile(documents: documents, archive: archive, protect: target)
    }
}

/// A valid historical manifest is read-only recovery, never a license to
/// overwrite a broken current index. Existing chapter files remain untouched.
enum OfflineManifestPolicy {
    static func primary(_ root: URL) -> URL { root.appendingPathComponent("manifest.json") }
    static func previous(_ root: URL) -> URL { root.appendingPathComponent("manifest.previous.json") }

    struct Load<Value> {
        let value: Value
        let blocked: Bool
    }

    static func load<Value: Codable>(root: URL, empty: Value) -> Load<Value> {
        let fm = FileManager.default
        do {
            // Listing errors (e.g. unavailable storage) must not look like a new library.
            let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])
            let current = primary(root), prior = previous(root)
            if children.contains(where: { $0.lastPathComponent == current.lastPathComponent }) {
                if let data = try? Data(contentsOf: current),
                   let value = try? JSONDecoder().decode(Value.self, from: data) {
                    return Load(value: value, blocked: false)
                }
                let recovered = (try? Data(contentsOf: prior)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
                return Load(value: recovered ?? empty, blocked: true)
            }
            if children.contains(where: { $0.lastPathComponent == prior.lastPathComponent }) {
                let recovered = (try? Data(contentsOf: prior)).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
                return Load(value: recovered ?? empty, blocked: true)
            }
            // An orphaned committed chapter without an index needs explicit repair;
            // loose image files alone may be an interrupted first download.
            for child in children where Int(child.lastPathComponent) != nil {
                if try child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                    let chapterFiles = try fm.contentsOfDirectory(at: child, includingPropertiesForKeys: nil)
                    if chapterFiles.contains(where: { $0.pathExtension == "json" && Int($0.deletingPathExtension().lastPathComponent) != nil }) {
                        return Load(value: empty, blocked: true)
                    }
                }
            }
            return Load(value: empty, blocked: false)
        } catch { return Load(value: empty, blocked: true) }
    }

    /// Retain the old usable index before replacing it. The caller publishes
    /// new in-memory entries only after the actual atomic write succeeds.
    static func commit<Value: Codable>(_ proposed: Value, root: URL,
            write: (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) throws {
        let current = primary(root), prior = previous(root)
        let fm = FileManager.default
        let bytes = try JSONEncoder().encode(proposed)
        let children = try fm.contentsOfDirectory(atPath: root.path)
        if children.contains(current.lastPathComponent) {
            let old = try Data(contentsOf: current)
            _ = try JSONDecoder().decode(Value.self, from: old)
            try write(old, prior)
        } else if children.contains(prior.lastPathComponent) {
            throw CocoaError(.fileReadCorruptFile)
        }
        try write(bytes, current)
    }
}
