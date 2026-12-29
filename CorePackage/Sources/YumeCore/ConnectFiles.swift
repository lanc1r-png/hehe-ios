#if os(macOS) || os(iOS)
import Foundation

/// Only explicitly selected private folders. No network or provider authentication.
public enum ConnectFiles {
    private static let prefix = "Yume-Connect-"
    public static func bookmark(for folder: URL) throws -> Data {
        try withAccess(folder) {
            guard try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw ConnectError.unavailable }
            #if os(macOS)
            if let scoped = try? folder.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) { return scoped }
            #endif
            return try folder.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }
    public static func folder(for bookmark: Data) throws -> URL {
        var stale = false
        #if os(macOS)
        let url: URL
        if let scoped = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) { url = scoped }
        else { stale = false; url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) }
        #else
        let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
        guard !stale else { throw ConnectError.unavailable }
        return url
    }
    private static func withAccess<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try body()
    }
    private static func identity(_ file: URL) -> UUID? {
        let name = file.lastPathComponent
        guard name.hasPrefix(prefix), name.hasSuffix(".json") else { return nil }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(5)))
    }
    private static func item(_ folder: URL, _ id: UUID) -> URL {
        folder.appendingPathComponent(prefix + id.uuidString + ".json", isDirectory: false)
    }
    private static func read(_ url: URL) throws -> ConnectSnapshot {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let count = info.fileSize, count <= ConnectSnapshot.maxBytes else { throw ConnectError.invalid }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: ConnectSnapshot.maxBytes + 1) ?? Data()
        let value = try ConnectSnapshot.decode(bytes)
        guard value.deviceID == identity(url) else { throw ConnectError.invalid }
        return value
    }
    public static func readFolder(_ folder: URL) throws -> [ConnectSnapshot] {
        try withAccess(folder) {
            var coordinationError: NSError?
            var result: Result<[URL], Error>?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: folder, options: [], error: &coordinationError) { url in
                result = Result {
                    try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                }
            }
            if let coordinationError { throw coordinationError }
            guard let result else { throw ConnectError.unavailable }
            let candidates = try result.get().filter { identity($0) != nil }
            guard candidates.count <= 12, Set(candidates.compactMap(identity)).count == candidates.count else { throw ConnectError.invalid }
            return try candidates.map { file in
                var readError: NSError?
                var value: Result<ConnectSnapshot, Error>?
                NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: file, options: [], error: &readError) { actual in
                    value = Result { try read(actual) }
                }
                if let readError { throw readError }
                guard let value else { throw ConnectError.unavailable }
                return try value.get()
            }
        }
    }
    public static func publish(_ snapshot: ConnectSnapshot, to folder: URL) throws {
        let bytes = try snapshot.encoded()
        try withAccess(folder) {
            // Refuse to place a different account in a folder with prior publications.
            let others = try readFolder(folder)
            guard others.allSatisfy({ $0.scope == snapshot.scope }) else { throw ConnectError.mixedAccounts }
            guard others.count < 12 || others.contains(where: { $0.deviceID == snapshot.deviceID }) else { throw ConnectError.invalid }
            try coordinateWrite(item(folder, snapshot.deviceID)) { actual in
                if FileManager.default.fileExists(atPath: actual.path) {
                    let old = try read(actual)
                    guard old.scope == snapshot.scope, old.deviceID == snapshot.deviceID else { throw ConnectError.invalid }
                    // Refresh a quiet publisher well inside the 15 minute freshness window.
                    if snapshot.generatedAt >= old.generatedAt, snapshot.generatedAt - old.generatedAt < 180,
                       old.favorites == snapshot.favorites, old.resume == snapshot.resume,
                       old.libraryTruncated == snapshot.libraryTruncated { return }
                }
                try bytes.write(to: actual, options: .atomic)
            }
        }
    }
    /// Revoke this publisher only. Never remove another device's file or any raw sync data.
    public static func revoke(deviceID: UUID, scope: String, from folder: URL) throws {
        try withAccess(folder) {
            let file = item(folder, deviceID)
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            try coordinateWrite(file) { actual in
                guard FileManager.default.fileExists(atPath: actual.path) else { return }
                let old = try read(actual)
                guard old.scope == scope, old.deviceID == deviceID else { throw ConnectError.invalid }
                try FileManager.default.removeItem(at: actual)
            }
        }
    }
    private static func coordinateWrite(_ file: URL, body: (URL) throws -> Void) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: file, options: .forReplacing, error: &coordinationError) { actual in
            result = Result { try body(actual) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw ConnectError.unavailable }
        try result.get()
    }
}
#endif
