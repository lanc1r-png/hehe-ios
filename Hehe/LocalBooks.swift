import Foundation
import Combine

/// Only imported volumes live here. No server IDs, account, backup or sync records.
@MainActor
final class LocalBooks: ObservableObject {
    static let shared = LocalBooks()
    nonisolated static let writes = DispatchQueue(label: "yume.local.states", qos: .userInitiated)
    nonisolated static let queue = DispatchQueue(label: "yume.local.import", qos: .userInitiated)
    @Published private(set) var volumes: [LocalVolume] = []
    @Published private(set) var states: [UUID: LocalReading] = [:]
    @Published private(set) var busy = false
    @Published private(set) var activity = ""
    @Published var issue: String?
    private var loaded = false
    private var job: Task<Void, Never>?

    func state(_ book: LocalVolume) -> LocalReading { states[book.id] ?? LocalReading() }

    func load() async {
        guard !loaded else { return }
        loaded = true
        do {
            let result = try await StorageIO.perform(on: Self.queue) { try LocalImport.index() }
            for (book, state) in result.0 where states[book.id] == nil {
                volumes.append(book)
                states[book.id] = state
            }
            if result.1 { issue = LocalIssue.partial.localizedDescription }
        } catch { loaded = false; issue = error.localizedDescription }
    }

    func add(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !busy else { issue = "Уже идёт импорт. Добавь файл ещё раз после завершения."; return }
        busy = true
        job = Task {
            defer { busy = false; activity = ""; job = nil }
            await load()
            var failures = [String]()
            for (index, url) in urls.enumerated() {
                if Task.isCancelled { break }
                activity = "\(index + 1) из \(urls.count) · " + url.lastPathComponent
                do {
                    let book = try await StorageIO.perform(on: Self.queue) { try LocalImport.copy(url) }
                    states[book.id] = LocalReading()
                    volumes.insert(book, at: 0)
                } catch { failures.append(url.lastPathComponent + " — " + error.localizedDescription) }
            }
            if !failures.isEmpty { issue = failures.joined(separator: "\n") }
        }
    }

    func stopAfterCurrent() { job?.cancel() }

    func edit(_ book: LocalVolume, _ change: (inout LocalReading) -> Void) {
        guard let old = states[book.id] else { return }
        var state = old
        change(&state)
        state.page = min(book.pages - 1, max(0, state.page))
        guard old != state else { return }
        states[book.id] = state
        let snapshot = state
        Self.writes.async {
            do { try LocalFiles.save(snapshot, at: book.folder.appendingPathComponent("reading.json")) }
            catch { Task { @MainActor in LocalBooks.shared.issue = "Не удалось сохранить позицию или настройки. " + error.localizedDescription } }
        }
    }

    @Published private(set) var artworkVersion = [UUID: UUID]()
    func replaceCover(_ data: Data?, for book: LocalVolume) async {
        guard states[book.id] != nil else { return }
        do {
            try await StorageIO.perform(on: Self.writes) {
                try LocalDecoder.customCover(data, folder: book.folder)
            }
            edit(book) { $0.customCover = data != nil }
            artworkVersion[book.id] = UUID()
            Haptics.success()
        } catch { issue = error.localizedDescription }
    }

    func remove(_ book: LocalVolume) async {
        do {
            try await StorageIO.perform(on: Self.writes) { try FileManager.default.removeItem(at: book.folder) }
            artworkVersion[book.id] = nil
            states[book.id] = nil
            volumes.removeAll { $0.id == book.id }
        } catch { issue = error.localizedDescription }
    }
}

enum LocalImport {
    static func index() throws -> ([(LocalVolume, LocalReading)], Bool) {
        let fm = FileManager.default
        try fm.createDirectory(at: LocalFiles.root, withIntermediateDirectories: true)
        var books = [(LocalVolume, LocalReading)]()
        var partial = false
        for url in try fm.contentsOfDirectory(at: LocalFiles.root, includingPropertiesForKeys: nil) {
            if url.lastPathComponent.hasPrefix(".import-") { try? fm.removeItem(at: url); continue }
            guard let id = UUID(uuidString: url.lastPathComponent) else { continue }
            do {
                let meta = url.appendingPathComponent("volume.json")
                let book = try JSONDecoder().decode(LocalVolume.self, from: Data(contentsOf: meta))
                guard book.id == id, (1...LocalFiles.maxPages).contains(book.pages) else { throw LocalIssue.invalid }
                let stateURL = url.appendingPathComponent("reading.json")
                var reading = LocalReading()
                if fm.fileExists(atPath: stateURL.path) {
                    reading = try JSONDecoder().decode(LocalReading.self, from: Data(contentsOf: stateURL))
                }
                reading.customCover = fm.fileExists(atPath: url.appendingPathComponent("custom.jpg").path)
                reading.page = min(book.pages - 1, max(0, reading.page))
                books.append((book,reading))
            } catch { partial = true }
        }
        return (books.sorted { $0.0.added > $1.0.added }, partial)
    }

    static func copy(_ input: URL) throws -> LocalVolume {
        guard input.isFileURL else { throw LocalIssue.unsupported }
        let scoped = input.startAccessingSecurityScopedResource()
        defer { if scoped { input.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let stage = LocalFiles.root.appendingPathComponent(".import-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        var error: NSError?
        var result: Result<LocalVolume, Error>?
        NSFileCoordinator().coordinate(readingItemAt: input, options: .withoutChanges, error: &error) { url in
            result = Result { try prepare(url, stage: stage) }
        }
        if let error { throw error }
        guard let result else { throw LocalIssue.invalid }
        var book = try result.get()
        guard (1...LocalFiles.maxPages).contains(book.pages) else { throw LocalIssue.missing }
        for item in try fm.contentsOfDirectory(at: stage, includingPropertiesForKeys: nil) {
            book.bytes += try LocalFiles.bytes(item, max: LocalFiles.maxSource)
            guard book.bytes <= LocalFiles.maxExpanded else { throw LocalIssue.limit }
        }
        try LocalFiles.save(book, at: stage.appendingPathComponent("volume.json"))
        try fm.moveItem(at: stage, to: book.folder)
        return book
    }

    private static func prepare(_ url: URL, stage: URL) throws -> LocalVolume {
        let ext = url.pathExtension.lowercased()
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isSymbolicLink != true else { throw LocalIssue.unsafe }
        if info.isDirectory != true { _ = try LocalFiles.bytes(url, max: LocalFiles.maxSource) }
        guard info.isDirectory == true || LocalFiles.formats.contains(ext) else { throw LocalIssue.unsupported }
        let name = info.isDirectory == true ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent
        return try LocalDecoder.decode(url, stage: stage, title: name, format: info.isDirectory == true ? "folder" : ext)
    }
}
