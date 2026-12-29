import UIKit
import ImageIO
import PDFKit

enum LocalDecoder {
    static let renderQueue = DispatchQueue(label: "yume.local.render", qos: .userInitiated)
    static func decode(_ url: URL, stage: URL, title: String, format: String) throws -> LocalVolume {
        if format == "pdf" { return try pdf(url, stage, title) }
        let temp = stage.appendingPathComponent("parts")
        defer { try? FileManager.default.removeItem(at: temp) }
        let files: [String: URL]
        var move = false
        switch format {
        case "epub", "fb2", "txt", "html", "htm", "xhtml":
            return try LocalDocument.read(url, stage: stage, title: title, format: format)
        case "folder": files = try folder(url)
        case "mobi", "azw3": return try LocalExtras.kindle(url, stage, title, format)
        case "djvu", "djv": return try LocalExtras.djvuBook(url, stage, title, format)
        case "zip", "cbz", "rar", "cbr", "7z", "cb7":
            files = try LocalArchive.read(url, into: temp, picturesOnly: true)
            move = true
        default:
            guard LocalFiles.images.contains(format) else { throw LocalIssue.unsupported }
            files = [url.lastPathComponent: url]
        }
        guard !files.isEmpty, files.count <= LocalFiles.maxPages else { throw LocalIssue.missing }
        var book = LocalVolume(title: title, format: format, kind: .pictures, pages: 0)
        var previous = ""
        for key in files.keys.sorted(by: LocalFiles.ordered) {
            guard let file = files[key] else { continue }
            _ = try LocalFiles.bytes(file, max: LocalFiles.maxPage)
            try autoreleasepool {
                guard let image = thumbnail(file, side: book.pages == 0 ? 640 : 16) else { throw LocalIssue.invalid }
                if book.pages == 0 { cover(image, stage) }
            }
            let group = (key as NSString).deletingLastPathComponent
            if !group.isEmpty && previous != group {
                book.chapters.append(.init(title: group, page: book.pages))
            }
            previous = group
            let dest = stage.appendingPathComponent("p-\(book.pages)")
            if move { try FileManager.default.moveItem(at: file, to: dest) }
            else { try FileManager.default.copyItem(at: file, to: dest) }
            book.pages += 1
        }
        return book
    }

    static func isPage(_ key: String) -> Bool {
        LocalFiles.images.contains((key as NSString).pathExtension.lowercased()) &&
            !key.split(separator: "/").contains { $0.hasPrefix(".") || $0 == "__MACOSX" }
    }

    private static func folder(_ root: URL) throws -> [String: URL] {
        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey]
        var failure: Error?
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, error in failure = error; return false })
        else { throw LocalIssue.invalid }
        var files = [String: URL]()
        var total = 0
        var visited = 0
        for case let file as URL in enumerator {
            visited += 1
            guard visited <= 24000 else { throw LocalIssue.limit }
            let info = try file.resourceValues(forKeys: Set(keys))
            if info.isSymbolicLink == true { throw LocalIssue.unsafe }
            if info.isDirectory == true { continue }
            let key = try LocalFiles.safePath(file.pathComponents.dropFirst(root.pathComponents.count).joined(separator: "/"))
            guard isPage(key) else { continue }
            total += try LocalFiles.bytes(file, max: LocalFiles.maxPage)
            guard total <= LocalFiles.maxExpanded, files.count < LocalFiles.maxPages else { throw LocalIssue.limit }
            files[key] = file
        }
        if let failure { throw failure }
        return files
    }

    private static func pdf(_ url: URL, _ stage: URL, _ name: String) throws -> LocalVolume {
        let target = stage.appendingPathComponent("source.pdf")
        try FileManager.default.copyItem(at: url, to: target)
        guard let doc = PDFDocument(url: target) else { throw LocalIssue.invalid }
        guard !doc.isLocked else { throw LocalIssue.protected }
        guard (1...LocalFiles.maxPages).contains(doc.pageCount) else { throw LocalIssue.limit }
        let meta = doc.documentAttributes
        let title = meta?[PDFDocumentAttribute.titleAttribute] as? String
        let author = meta?[PDFDocumentAttribute.authorAttribute] as? String
        var book = LocalVolume(title: title?.isEmpty == false ? title ?? name : name,
                               author: author ?? "", format: "pdf", kind: .pdf, pages: doc.pageCount)
        if let first = doc.page(at: 0) { cover(first.thumbnail(of: CGSize(width: 440, height: 640), for: .cropBox), stage) }
        func add(_ node: PDFOutline, depth: Int) {
            guard depth < 12 else { return }
            for i in 0..<min(node.numberOfChildren, 1000) {
                guard book.chapters.count < 1500, let item = node.child(at: i) else { break }
                if let label = item.label, let page = item.destination?.page {
                    let index = doc.index(for: page)
                    if index < doc.pageCount { book.chapters.append(.init(title: label, page: index)) }
                }
                add(item, depth: depth + 1)
            }
        }
        if let root = doc.outlineRoot { add(root, depth: 0) }
        return book
    }

    static func customCover(_ data: Data?, folder: URL) throws {
        let target = folder.appendingPathComponent("custom.jpg")
        guard let data else {
            if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
            return
        }
        guard data.count <= LocalFiles.maxPage,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = thumbnail(source, side: 1000),
              let jpeg = image.jpegData(compressionQuality: 0.9) else { throw LocalIssue.invalid }
        try jpeg.write(to: target, options: .atomic)
    }

    static func cover(_ image: UIImage, _ stage: URL) {
        try? image.jpegData(compressionQuality: 0.85)?.write(to: stage.appendingPathComponent("cover.jpg"), options: .atomic)
    }

    static func thumbnail(_ url: URL, side: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return thumbnail(source, side: side)
    }

    static func thumbnail(_ source: CGImageSource, side: Int) -> UIImage? {
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 150_000_000 / h else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true]
        guard let value = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: value)
    }

    static func page(_ book: LocalVolume, _ index: Int) -> UIImage? {
        if book.kind == .djvu { return try? LocalExtras.render(book.folder, index: index) }
        if book.kind == .pdf {
            let doc = PDFDocument(url: book.folder.appendingPathComponent("source.pdf"))
            return doc?.page(at: index)?.thumbnail(of: CGSize(width: 1900, height: 2700), for: .cropBox)
        }
        return thumbnail(book.pageURL(index), side: 3400)
    }
}
