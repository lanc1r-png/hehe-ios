import Foundation
import ImageIO

/// Read-only verification. It checks container structure, not every decoded
/// pixel. Run one chapter at a time away from the reader and write queues.
extension OfflineStore {
    @MainActor
    func verifyChapter(novel: Int, chapter: Int) async -> OfflineChapterPolicy.Integrity {
        guard isDownloaded(novel, chapter), !Task.isCancelled else { return .unreadable }
        let manga = self === OfflineStore.manga
        let chapterURL = chapterFile(novel, chapter)
        return await StorageIO.run(on: StorageIO.verification) { [self] () -> OfflineChapterPolicy.Integrity in
            guard let data = try? Data(contentsOf: chapterURL),
                  let root = J.obj(data) as? [String: Any],
                  let payload = root["data"] as? [String: Any] else { return .unreadable }
            var paths: [URL] = []
            if manga {
                let pages = MangaService.parse(payload, bases: ["https://img3.cdnlibs.org"])
                let expected = MangaService.pagePaths(payload).count
                guard expected > 0, pages.count == expected else { return .unreadable }
                paths = pages.map { self.mangaPageFile(novel, chapter, $0.id) }
            } else {
                let attachments = payload["attachments"] as? [[String: Any]] ?? []
                let blocks = ReaderParser.parse(payload["content"], attachments: attachments)
                guard !blocks.isEmpty else { return .unreadable }
                var seen = Set<URL>()
                for block in blocks {
                    if case .image(_, let url) = block, seen.insert(url).inserted {
                        paths.append(self.imageFile(novel: novel, chapter: chapter, url: url))
                    }
                }
            }
            var missing = 0
            var damaged = 0
            for file in paths {
                autoreleasepool {
                    guard OfflineChapterPolicy.hasLocalFile(file) else { missing += 1; return }
                    let options = [kCGImageSourceShouldCache: false] as CFDictionary
                    guard let image = CGImageSourceCreateWithURL(file as CFURL, options),
                          CGImageSourceGetCount(image) > 0,
                          CGImageSourceGetStatus(image) == .statusComplete else {
                        damaged += 1
                        return
                    }
                }
            }
            return OfflineChapterPolicy.Integrity.checked(total: paths.count, missing: missing, damaged: damaged)
        }
    }
}

/// A conservative eviction ledger, distinct from ReadStore's opened marker.
/// Only explicit chapter-end positions are ever added. Missing/corrupt legacy
/// information can never authorize automatic deletion.
@MainActor
enum OfflineReadCompletion {
    private static let key = "off.completed.v1"
    private static var finished: Set<DownloadKey> = {
        guard let data = UserDefaults.standard.data(forKey: OfflineReadCompletion.key),
              let value = try? JSONDecoder().decode(Set<DownloadKey>.self, from: data) else { return [] }
        return value
    }()

    static func mark(title: Int, chapter: Int, site: LibSite) {
        guard site.isBook,
              (site.isManga ? OfflineStore.manga : OfflineStore.shared).isDownloaded(title, chapter),
              finished.insert(.init(site: site.key, title: title, chapter: chapter)).inserted else { return }
        if let data = try? JSONEncoder().encode(finished) { UserDefaults.standard.set(data, forKey: key) }
    }

    static func contains(title: Int, chapter: Int, site: LibSite) -> Bool {
        finished.contains(.init(site: site.key, title: title, chapter: chapter))
    }

    static func clear() {
        finished.removeAll()
        UserDefaults.standard.removeObject(forKey: key)
    }
}
