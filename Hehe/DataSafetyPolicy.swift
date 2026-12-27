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
