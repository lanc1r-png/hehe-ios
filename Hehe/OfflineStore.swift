import Foundation
import Combine

// MARK: - Ранобэ: офлайн-хранилище
struct SavedChapter: Codable {
    let id: Int
    let volume: String
    let number: String
    let name: String
    var date: Date? = nil
}

struct OfflineEntry: Codable {
    var novel: Anime
    var chapters: [SavedChapter]
    var files: [Int: Int]
    var updated: Date
    // Optional on old manifests. Never guess a legacy shared manga source.
    var siteKey: String? = nil
}

/// Скачанные главы лежат в Application Support/Offline/<id тайтла>/:
/// <id главы>.json (ответ сайта как есть) и картинки <id главы>_<хэш>.img.
@MainActor
final class OfflineStore: ObservableObject {
    private typealias Seed = (URL, OfflineManifestPolicy.Load<[Int: OfflineEntry]>)
    private static var instances: [String: OfflineStore] = [:]
    static var shared: OfflineStore { instance("Offline") }
    static var manga: OfflineStore { instance("OfflineManga") }

    private static func instance(_ folder: String) -> OfflineStore {
        if let store = instances[folder] { return store }
        // Synchronous consumers must never see an empty provisional manifest.
        let store = OfflineStore(seed: readSeed(folder))
        instances[folder] = store
        return store
    }

    static func prepare(manga: Bool) async {
        let folder = manga ? "OfflineManga" : "Offline"
        guard instances[folder] == nil else { return }
        let seed = await StorageIO.run { readSeed(folder) }
        // A screen may have opened a newer instance while the read was pending.
        if instances[folder] == nil { instances[folder] = OfflineStore(seed: seed) }
    }
    static var current: OfflineStore { LibSite.current.isManga ? manga : shared }
    @Published private(set) var entries: [Int: OfflineEntry] = [:]
    @Published private(set) var storageIssue: String?
    @Published private(set) var writeBlocked = false
    nonisolated let root: URL
    private let gate = StorageGate()
    private(set) var revision: UInt64 = 0

    func readChapter<T>(novel: Int, chapter: Int, parse: @escaping @Sendable (Data) -> T?) async -> T? {
        await gate.enter()
        defer { gate.leave() }
        guard !Task.isCancelled, isDownloaded(novel, chapter) else { return nil }
        let url = chapterFile(novel, chapter)
        let result: T? = await StorageIO.run {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return parse(data)
        }
        return Task.isCancelled ? nil : result
    }

    private nonisolated static func readSeed(_ folder: String) -> Seed {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = base.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dir.setResourceValues(rv)
        return (dir, OfflineManifestPolicy.load(root: dir, empty: [Int: OfflineEntry]()))
    }

    private init(seed: Seed) {
        root = seed.0
        let loaded = seed.1
        entries = loaded.value
        writeBlocked = loaded.blocked
        if loaded.blocked {
            storageIssue = "Индекс загрузок повреждён или недоступен. Исходные файлы сохранены; запись заблокирована."
        }
    }

    nonisolated func folder(_ novel: Int) -> URL { root.appendingPathComponent(String(novel), isDirectory: true) }
    nonisolated func chapterFile(_ novel: Int, _ chapter: Int) -> URL { folder(novel).appendingPathComponent("\(chapter).json") }
    nonisolated func mangaPageFile(_ novel: Int, _ chapter: Int, _ index: Int) -> URL {
        folder(novel).appendingPathComponent("\(chapter)_\(index).img")
    }
    nonisolated func coverFile(_ novel: Int) -> URL { folder(novel).appendingPathComponent("cover.img") }
    nonisolated func imageFile(novel: Int, chapter: Int, url: URL) -> URL {
        var h: UInt64 = 5381
        for b in url.absoluteString.utf8 { h = (h &* 33) &+ UInt64(b) }
        return folder(novel).appendingPathComponent("\(chapter)_\(String(h, radix: 36)).img")
    }

    func ensureWritable() throws {
        if writeBlocked {
            throw NSError(domain: "offline", code: 5, userInfo: [
                NSLocalizedDescriptionKey: storageIssue ?? "Индекс загрузок недоступен"
            ])
        }
    }

    private func persist(_ proposed: [Int: OfflineEntry]) async throws {
        try ensureWritable()
        do {
            let directory = root
            try await StorageIO.perform { try OfflineManifestPolicy.commit(proposed, root: directory) }
            revision &+= 1
            entries = proposed
            storageIssue = nil
        } catch {
            writeBlocked = true
            storageIssue = "Не удалось записать индекс загрузок. Исходные файлы сохранены; запись заблокирована."
            throw error
        }
    }

    static var usedBytes: Int { shared.totalBytes + manga.totalBytes }
    static var limitBytes: Int { UserDefaults.standard.integer(forKey: "off.limitGB") * 1_000_000_000 }
    static var purgeMode: Bool { UserDefaults.standard.string(forKey: "off.overflow") == "purge" }

    var avgChapterBytes: Int? {
        let n = entries.values.reduce(0) { $0 + $1.files.count }
        return n > 0 ? totalBytes / n : nil
    }

    var allEntries: [OfflineEntry] { entries.values.sorted { $0.updated > $1.updated } }
    var totalBytes: Int { entries.values.reduce(0) { $0 + $1.files.values.reduce(0, +) } }
    func isDownloaded(_ novel: Int, _ chapter: Int) -> Bool { entries[novel]?.files[chapter] != nil }
    func downloadedCount(_ novel: Int) -> Int { entries[novel]?.files.count ?? 0 }
    func source(for novel: Int) -> LibSite? {
        guard let entry = entries[novel] else { return nil }
        switch OfflineChapterPolicy.sourceKey(storage: self === OfflineStore.manga ? "manga" : "ranobe", saved: entry.siteKey) {
        case "manga": return .manga
        case "hentai": return .hentai
        case "ranobe": return .ranobe
        default: return nil
        }
    }

    func accepts(_ novel: Int, site: LibSite) -> Bool {
        guard site.isBook, site.isManga == (self === OfflineStore.manga) else { return false }
        return source(for: novel).map { $0 == site } ?? true
    }

    func accepts(_ novel: Anime, site: LibSite) -> Bool {
        guard accepts(novel.id, site: site) else { return false }
        if source(for: novel.id) != nil { return true }
        return entries[novel.id].map { $0.novel.slugUrl == novel.slugUrl } ?? true
    }

    func assignSource(_ novel: Int, site: LibSite) async -> Bool {
        await gate.enter()
        defer { gate.leave() }
        guard accepts(novel, site: site), var entry = entries[novel] else { return false }
        if source(for: novel) != nil { return true }
        entry.siteKey = site.key
        var proposed = entries
        proposed[novel] = entry
        do { try await persist(proposed); return true }
        catch { return false }
    }

    func coverURL(_ novel: Int) -> URL? {
        let f = coverFile(novel)
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    /// Список глав, сохранённый вместе с тайтлом, только скачанные.
    func savedChapters(_ novel: Int) async -> [NovelChapter] {
        await gate.enter()
        defer { gate.leave() }
        guard !Task.isCancelled, let e = entries[novel] else { return [] }
        return await StorageIO.run { [self] in
            let metadata = Dictionary(e.chapters.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let ids = OfflineChapterPolicy.orderedIDs(metadata: e.chapters.map(\.id), downloaded: Set(e.files.keys))
            return ids.map { id in
                if let c = metadata[id] {
                    return NovelChapter(id: id, volume: c.volume, number: c.number, name: c.name, date: c.date)
                }
                let data = try? Data(contentsOf: self.chapterFile(novel, id))
                let root = data.flatMap { J.obj($0) as? [String: Any] }
                let d = root?["data"] as? [String: Any]
                return NovelChapter(id: id, volume: J.s(d?["volume"]) ?? "—",
                                    number: J.s(d?["number"]) ?? "ID \(id)", name: J.str(d?["name"]) ?? "")
            }
        }
    }

    /// Обновляем сохранённый список глав, пока есть сеть (чтобы офлайн было что показать).
    func refresh(novel: Anime, chapters: [NovelChapter], site: LibSite = .current) async {
        await gate.enter()
        defer { gate.leave() }
        guard !Task.isCancelled else { return }
        guard accepts(novel, site: site), var e = entries[novel.id] else { return }
        e.novel = novel
        e.chapters = OfflineChapterPolicy.mergeMetadata(incoming: chapters.map(\.saved), previous: e.chapters,
                                                        downloaded: Set(e.files.keys), id: { $0.id })
        var proposed = entries
        proposed[novel.id] = e
        do { try await persist(proposed) } catch { /* storageIssue remains visible */ }
    }

    func record(novel: Anime, chapters: [NovelChapter], chapter: NovelChapter, raw: Data, extraBytes: Int, site: LibSite, repair: Bool = false) async throws {
        await gate.enter()
        defer { gate.leave() }
        try Task.checkCancellation()
        try ensureWritable()
        guard accepts(novel, site: site) else {
            throw NSError(domain: "offline", code: 6, userInfo: [NSLocalizedDescriptionKey: "На устройстве уже есть тайтл с этим ID другого источника. Файлы сохранены."])
        }
        let file = chapterFile(novel.id, chapter.id)
        try await StorageIO.perform {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try raw.write(to: file, options: .atomic)
        }
        var e = entries[novel.id] ?? OfflineEntry(novel: novel, chapters: [], files: [:], updated: Date(), siteKey: site.key)
        e.novel = novel
        e.files[chapter.id] = raw.count + extraBytes
        var incoming = chapters.map(\.saved)
        if !incoming.contains(where: { $0.id == chapter.id }) { incoming.append(chapter.saved) }
        if repair {
            e.chapters = OfflineChapterPolicy.mergeRepair(incoming: incoming, previous: e.chapters, id: { $0.id })
        } else {
            e.chapters = OfflineChapterPolicy.mergeMetadata(incoming: incoming, previous: e.chapters,
                                                            downloaded: Set(e.files.keys), id: { $0.id })
        }
        e.updated = Date()
        var updatedEntries = entries
        updatedEntries[novel.id] = e
        try await persist(updatedEntries)
    }

    /// Commit the new index before removing media. If the manifest write
    /// fails, not a single chapter file is deleted. Leftover files from an
    /// interrupted cleanup are preserved; never sweep them automatically.
    @discardableResult
    func remove(novel: Int, chapter: Int) async -> Bool {
        await gate.enter()
        defer { gate.leave() }
        guard var e = entries[novel], e.files[chapter] != nil else { return false }
        if e.files.count == 1 { return await removeLocked(novel: novel) }
        e.files[chapter] = nil
        var proposed = entries
        proposed[novel] = e
        do {
            try await persist(proposed)
            let raw = chapterFile(novel, chapter)
            let directory = folder(novel)
            try await StorageIO.perform {
                let fm = FileManager.default
                if fm.fileExists(atPath: raw.path) { try fm.removeItem(at: raw) }
                let prefix = "\(chapter)_"
                for name in try fm.contentsOfDirectory(atPath: directory.path) where name.hasPrefix(prefix) {
                    try fm.removeItem(at: directory.appendingPathComponent(name))
                }
            }
            return true
        } catch {
            storageIssue = "Не удалось завершить удаление главы: \(error.localizedDescription). Оставшиеся файлы не удалены."
            return false
        }
    }

    func deleteSavedTitle(_ id: Int) async throws {
        await gate.enter()
        defer { gate.leave() }
        try await deleteLocked(id)
    }

    private func deleteLocked(_ id: Int) async throws {
        var proposed = entries
        proposed[id] = nil
        try await persist(proposed)
        let directory = folder(id)
        do {
            try await StorageIO.perform {
                if FileManager.default.fileExists(atPath: directory.path) {
                    try FileManager.default.removeItem(at: directory)
                }
            }
        } catch {
            storageIssue = "Индекс обновлён, но не удалось удалить все файлы тайтла."
            throw error
        }
    }

    @discardableResult
    func remove(novel: Int) async -> Bool {
        await gate.enter()
        defer { gate.leave() }
        return await removeLocked(novel: novel)
    }

    private func removeLocked(novel: Int) async -> Bool {
        do { try await deleteLocked(novel); return true }
        catch {
            if storageIssue == nil { storageIssue = error.localizedDescription }
            return false
        }
    }

    func removeAll() async {
        for id in Array(entries.keys) {
            if !(await remove(novel: id)) { break }
        }
    }

    /// Глава с телефона: картинки подменяются локальными файлами.
    func blocks(novel: Int, chapter: Int, localOnly: Bool = false) async -> [ReaderBlock]? {
        await readChapter(novel: novel, chapter: chapter) { [self] data -> [ReaderBlock]? in
            guard let root = J.obj(data) as? [String: Any],
                  let d = root["data"] as? [String: Any] else { return nil }
            let att = (d["attachments"] as? [[String: Any]]) ?? []
            let parsed = ReaderParser.parse(d["content"], attachments: att)
            if parsed.isEmpty { return nil }
            var result: [ReaderBlock] = []
            for b in parsed {
                if case .image(let i, let u) = b {
                    let f = self.imageFile(novel: novel, chapter: chapter, url: u)
                    if localOnly || OfflineChapterPolicy.hasLocalFile(f) { result.append(.image(i, f)); continue }
                }
                result.append(b)
            }
            return result
        }
    }
}
