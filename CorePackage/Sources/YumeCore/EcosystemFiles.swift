#if os(iOS) || os(macOS)
import Foundation

/// User-selected file/folder only. Security-scope access is balanced per operation.
public enum EcosystemFiles {
    private static let prefix = "Yume-Ecosystem-"

    public static func bookmark(for folder: URL) throws -> Data {
        try withAccess(folder) {
            guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw ContinuityError.invalidDocument }
            #if os(macOS)
            if let scoped = try? folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) { return scoped }
            #endif
            return try folder.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    public static func folder(for bookmark: Data) throws -> URL {
        var stale = false
        #if os(macOS)
        let resolved: URL
        if let scoped = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) { resolved = scoped }
        else { stale = false; resolved = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) }
        #else
        let resolved = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
        guard !stale else { throw ContinuityError.storageUnavailable }
        return resolved
    }


    private static func withAccess<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }

    private static func boundedRead(_ url: URL) throws -> Data {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw ContinuityError.invalidDocument }
        guard let size = info.fileSize, size <= EcosystemEnvelope.maxBytes else { throw ContinuityError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: EcosystemEnvelope.maxBytes + 1) ?? Data()
        guard data.count <= EcosystemEnvelope.maxBytes else { throw ContinuityError.tooLarge }
        return data
    }

    private static func coordinatedRead(_ url: URL) throws -> EcosystemEnvelope {
        var coordinationError: NSError?
        var result: Result<EcosystemEnvelope, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &coordinationError) { actual in
            result = Result { try EcosystemEnvelope.decode(boundedRead(actual)) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw ContinuityError.storageUnavailable }
        return try result.get()
    }

    public static func readFile(_ url: URL) throws -> EcosystemEnvelope {
        try withAccess(url) { try coordinatedRead(url) }
    }

    private static func deviceID(of file: URL) -> UUID? {
        let name = file.lastPathComponent
        guard name.hasPrefix(prefix), name.hasSuffix(".json") else { return nil }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(5)))
    }

    public static func readFolder(_ url: URL, excluding ownID: UUID) throws -> [EcosystemEnvelope] {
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
            guard candidates.count <= 12 else { throw ContinuityError.tooLarge }
            var records: [EcosystemEnvelope] = []
            for file in candidates.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard let id = deviceID(of: file), id != ownID else { continue }
                let envelope = try coordinatedRead(file)
                guard envelope.progress.deviceID == id else { throw ContinuityError.invalidDocument }
                records.append(envelope)
            }
            return records
        }
    }

    public static func publish(_ envelope: EcosystemEnvelope, to folder: URL) throws {
        let data = try envelope.encoded()
        try withAccess(folder) {
            let item = folder.appendingPathComponent(prefix + envelope.progress.deviceID.uuidString + ".json", isDirectory: false)
            var coordinationError: NSError?
            var result: Result<Void, Error>?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: item, options: .forReplacing, error: &coordinationError) { actual in
                result = Result {
                    if FileManager.default.fileExists(atPath: actual.path) {
                        let previous = try EcosystemEnvelope.decode(boundedRead(actual))
                        guard previous.progress.deviceID == envelope.progress.deviceID, previous.progress.accountScope == envelope.progress.accountScope else { throw ContinuityError.invalidDocument }
                        if previous.progress.records == envelope.progress.records && previous.library == envelope.library { return }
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
