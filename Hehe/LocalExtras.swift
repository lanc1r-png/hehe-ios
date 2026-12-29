import UIKit
import ImageIO
import djvu
import libmobi

enum LocalExtras {
    static func kindle(_ url: URL, _ stage: URL, _ name: String, _ format: String) throws -> LocalVolume {
        _ = try LocalFiles.bytes(url, max: 256 * 1024 * 1024)
        let header = try Data(contentsOf: url, options: .mappedIfSafe)
        try LocalBookText.checkKindle(header)
        let work = stage.appendingPathComponent("kindle.epub")
        defer { try? FileManager.default.removeItem(at: work) }
        let mobi = try Mobi(url: url)
        try mobi.createEpub(dstEpub: work)
        _ = try LocalFiles.bytes(work, max: LocalFiles.maxSource)
        var book = try LocalDocument.read(work, stage: stage, title: name, format: "epub")
        book.format = format
        if let value = try? mobi.getTitle(), !value.isEmpty { book.title = value }
        if let value = try? mobi.getAuthor(), !value.isEmpty { book.author = value }
        if let data = try? mobi.getCover(), data.count <= LocalFiles.maxPage,
           let source = CGImageSourceCreateWithData(data as CFData, nil),
           let image = LocalDecoder.thumbnail(source, side: 640) {
            LocalDecoder.cover(image, stage)
        }
        return book
    }

    private static let lock = NSLock()
    private static func open<T>(_ folder: URL, body: (Djvu) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        let doc = try Djvu(url: folder.appendingPathComponent("source.djvu"))
        defer { doc.close() }
        return try body(doc)
    }

    static func djvuBook(_ url: URL, _ stage: URL, _ name: String, _ format: String) throws -> LocalVolume {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try LocalBookText.checkDjvu(handle.read(upToCount: 32) ?? Data())
        try FileManager.default.copyItem(at: url, to: stage.appendingPathComponent("source.djvu"))
        return try open(stage) { doc in
            guard (1...LocalFiles.maxPages).contains(doc.numberOfPages) else { throw LocalIssue.invalid }
            let image = try doc.getImage(page: 0, dpi: 120, maxSideSize: 640)
            LocalDecoder.cover(image, stage)
            return LocalVolume(title: name, format: format, kind: .djvu, pages: doc.numberOfPages)
        }
    }

    static func render(_ folder: URL, index: Int) throws -> UIImage {
        try open(folder) { doc in
            guard (0..<doc.numberOfPages).contains(index) else { throw LocalIssue.invalid }
            return try doc.getImage(page: index, dpi: 300, maxSideSize: 3000)
        }
    }
}
