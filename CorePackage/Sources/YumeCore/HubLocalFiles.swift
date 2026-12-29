#if os(iOS) || os(macOS)
import Foundation

/// The caller supplies only the app's own Documents root. No bookmark, account
/// migration, provider lookup, or full backup access. Fixed child names.
public enum HubLocalFiles {
    public enum Kind: String, Sendable { case exchange = "Yume-Exchange", connect = "Yume-Connect" }
    public static let outboundName = "Yume-Progress-Outgoing.json"
    public static let inboundName = "Yume-Progress-Incoming.json"

    public static func folder(documents: URL, kind: Kind, create: Bool = false) throws -> URL {
        let base = try documents.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard base.isDirectory == true, base.isSymbolicLink != true else { throw ContinuityError.storageUnavailable }
        let url = documents.appendingPathComponent(kind.rawValue, isDirectory: true)
        if create, !FileManager.default.fileExists(atPath: url.path) {
            // A broken symlink cannot be replaced by createDirectory.
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        }
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw ContinuityError.storageUnavailable }
        return url
    }
    public static func safeFile(_ url: URL, maximum: Int) throws {
        let v = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true,
              let size = v.fileSize, size >= 0, size <= maximum else { throw ContinuityError.invalidDocument }
    }

    /// The test writes a random tiny probe, removes only that file, and never
    /// touches existing progress, Connect, backup or externally selected folders.
    public static func probe(documents: URL) throws {
        let dir = try folder(documents: documents, kind: .exchange, create: true)
        let url = dir.appendingPathComponent(".yume-probe-" + UUID().uuidString)
        let data = Data("Yume".utf8)
        try data.write(to: url, options: .withoutOverwriting)
        do {
            try safeFile(url, maximum: 4)
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let read = try handle.read(upToCount: 5) ?? Data()
            guard read == data else { throw ContinuityError.storageUnavailable }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        try FileManager.default.removeItem(at: url)
    }

    public static func writeProgress(_ envelope: ContinuityEnvelope, documents: URL) throws -> URL {
        let dir = try folder(documents: documents, kind: .exchange, create: true)
        let item = dir.appendingPathComponent(outboundName)
        let bytes = try envelope.encoded()
        guard (try? FileManager.default.destinationOfSymbolicLink(atPath: item.path)) == nil else { throw ContinuityError.invalidDocument }
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: item, options: .forReplacing, error: &coordinationError) { actual in
            result = Result {
                if FileManager.default.fileExists(atPath: actual.path) {
                    try safeFile(actual, maximum: ContinuityEnvelope.maxBytes)
                    let handle = try FileHandle(forReadingFrom: actual)
                    defer { try? handle.close() }
                    let data = try handle.read(upToCount: ContinuityEnvelope.maxBytes + 1) ?? Data()
                    let old = try ContinuityEnvelope.decode(data)
                    guard old.accountScope == envelope.accountScope, old.deviceID == envelope.deviceID else {
                        throw ContinuityError.accountMismatch
                    }
                } else if (try? FileManager.default.destinationOfSymbolicLink(atPath: actual.path)) != nil {
                    throw ContinuityError.invalidDocument
                }
                try bytes.write(to: actual, options: .atomic)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw ContinuityError.storageUnavailable }
        try result.get()
        return item
    }

    public static func incoming(documents: URL) throws -> URL {
        let dir = try folder(documents: documents, kind: .exchange, create: true)
        let url = dir.appendingPathComponent(inboundName)
        try safeFile(url, maximum: ContinuityEnvelope.maxBytes)
        return url
    }
}
#endif
