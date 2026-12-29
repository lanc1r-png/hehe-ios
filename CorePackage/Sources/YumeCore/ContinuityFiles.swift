#if os(iOS) || os(macOS)
import Foundation

/// User-selected file/folder only. Security-scope access is balanced per operation.
public enum ContinuityFiles {
    private static let prefix = "Yume-Sync-"

    private static func withAccess<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private static func boundedRead(_ url: URL) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw ContinuityError.invalidDocument }
        guard let size = info.fileSize, size <= ContinuityEnvelope.maxBytes else { throw ContinuityError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: ContinuityEnvelope.maxBytes + 1) ?? Data()
        guard data.count <= ContinuityEnvelope.maxBytes else { throw ContinuityError.tooLarge }
        return data
    }

    private static func coordinatedRead(_ url: URL) throws -> ContinuityEnvelope {
        var coordinationError: NSError?
        var result: Result<ContinuityEnvelope, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { actual in
            result = Result { try ContinuityEnvelope.decode(boundedRead(actual)) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw ContinuityError.storageUnavailable }
        return try result.get()
    }

    public static func readFile(_ url: URL) throws -> ContinuityEnvelope {
        try withAccess(url) { try coordinatedRead(url) }
    }

    private static func deviceID(of file: URL) -> UUID? {
        let name = file.lastPathComponent
        guard name.hasPrefix(prefix), name.hasSuffix(".json") else { return nil }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(5)))
    }

    public static func readFolder(_ url: URL, excluding ownID: UUID) throws -> [ContinuityEnvelope] {
        try withAccess(url) {
            var coordinationError: NSError?
            var result: Result<[URL], Error>?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { actual in
                result = Result {
                    try FileManager.default.contentsOfDirectory(at: actual, includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles])
                }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw ContinuityError.storageUnavailable }
            let candidates = try result.get().filter { deviceID(of: $0) != nil }
            guard candidates.count <= 32 else { throw ContinuityError.tooLarge }
            var records: [ContinuityEnvelope] = []
            for file in candidates.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard let id = deviceID(of: file), id != ownID else { continue }
                let envelope = try coordinatedRead(file)
                guard envelope.deviceID == id else { throw ContinuityError.invalidDocument }
                records.append(envelope)
            }
            return records
        }
    }

    public static func publish(_ envelope: ContinuityEnvelope, to folder: URL) throws {
        let data = try envelope.encoded()
        try withAccess(folder) {
            let item = folder.appendingPathComponent(prefix + envelope.deviceID.uuidString + ".json", isDirectory: false)
            var coordinationError: NSError?
            var result: Result<Void, Error>?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: item, options: .forReplacing, error: &coordinationError) { actual in
                result = Result {
                    if FileManager.default.fileExists(atPath: actual.path) {
                        let previous = try ContinuityEnvelope.decode(boundedRead(actual))
                        guard previous.deviceID == envelope.deviceID, previous.accountScope == envelope.accountScope else { throw ContinuityError.invalidDocument }
                    }
                    try data.write(to: actual, options: .atomic)
                }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw ContinuityError.storageUnavailable }
            try result.get()
        }
    }
}
#endif
