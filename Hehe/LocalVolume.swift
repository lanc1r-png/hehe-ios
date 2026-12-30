import Foundation

struct LocalVolume: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case pictures, pdf, text, djvu }
    struct Chapter: Codable, Equatable, Sendable {
        var title: String
        var page: Int
    }
    var id = UUID()
    var title: String
    var author = ""
    var format: String
    var kind: Kind
    var pages: Int
    var chapters: [Chapter] = []
    var illustrations: Set<Int>?
    var textLayoutVersion: Int?
    var textFragmentLengths: [Int: Int]?
    var added = Date()
    var bytes = 0
    var folder: URL { LocalFiles.root.appendingPathComponent(id.uuidString, isDirectory: true) }
    func pageURL(_ index: Int) -> URL { folder.appendingPathComponent("p-\(index)") }
}

struct LocalReading: Codable, Equatable, Sendable {
    var page = 0
    var opened: Date?
    var bookmarks = Set<Int>()
    var notes = [Int: String]()
    var collection = ""
    var customCover = false
    var rtl = false
    var mode = "pages"
    var spread = false
    var title: String?
    var author: String?
    var novelSection: Int?
    var novelAnchorData: Data?
    var pdfFit: String?
    var pdfCrop: String?
    var pdfMargin: Double?
    var pdfReadMode: String?
    var pdfSlice: Int?
    var migratedLegacyMarks: Set<Int>?
}

struct LocalNovelSection: Equatable {
    let start: Int
    let end: Int
    let label: String
    static func sections(for book: LocalVolume, limit: Int? = nil) -> [Self] {
        guard book.pages > 0 else { return [] }
        var labels = [Int: String]()
        for ch in book.chapters where (0..<book.pages).contains(ch.page) {
            if labels[ch.page] == nil { labels[ch.page] = ch.title }
        }
        let boundaries = Set(labels.keys).union([0, book.pages]).sorted()
        var result = [Self]()
        for (start, end) in zip(boundaries, boundaries.dropFirst()) {
            var p = start
            while p < end {
                let cap = min(end, p + max(1, limit ?? (book.kind == .pdf ? 6 : (book.textLayoutVersion == 2 ? 160 : 48))))
                var next = p
                var characters = 0
                while next < cap {
                    let length = book.textFragmentLengths?[next] ?? 1100
                    if next > p && characters + length > 60_000 { break }
                    characters += length
                    next += 1
                }
                result.append(Self(start: p, end: next, label: labels[p] ?? "Часть \(result.count + 1)"))
                p = next
            }
        }
        return result
    }
    static func index(containing page: Int, in sections: [Self]) -> Int {
        sections.firstIndex { $0.start <= page && page < $0.end } ?? 0
    }
}

enum LocalIssue: LocalizedError {
    case unsupported, invalid, protected, limit, missing, unsafe, partial
    var errorDescription: String? {
        switch self {
        case .unsupported: return "Этот формат пока не поддерживается."
        case .invalid: return "Не удалось прочитать книгу. Проверьте формат и целостность файла."
        case .protected: return "Для импорта нужна книга без пароля и DRM."
        case .limit: return "Превышен лимит размера, страниц или вложений. Попробуйте разделить книгу на тома."
        case .missing: return "Нет доступных страниц или текста."
        case .unsafe: return "Недопустимый путь, ссылка или повтор имени в архиве."
        case .partial: return "Часть библиотеки не прочитана. Исходные данные сохранены."
        }
    }
}

enum LocalFiles {
    static let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("LocalBooks-v1", isDirectory: true)
    static let images: Set<String> = ["jpg","jpeg","png","webp","heic","heif","gif","bmp","tif","tiff","avif"]
    static let formats = images.union(["pdf","cbz","zip","cbr","rar","cb7","7z","epub","fb2","txt","htm","html","xhtml","mobi","azw3","djvu","djv"])
    static let maxSource = 1024 * 1024 * 1024
    static let maxExpanded = 2 * maxSource
    static let maxPage = 64 * 1024 * 1024
    static let maxPages = 12000
    static func safePath(_ name: String) throws -> String {
        let path = name.replacingOccurrences(of: "\\", with: "/")
        let parts = path.split(separator: "/")
        guard !path.hasPrefix("/"), !path.contains(":"), !path.contains("\u{0}"),
              !parts.isEmpty, parts.count <= 64, path.utf8.count <= 1024,
              !parts.contains("..") else { throw LocalIssue.unsafe }
        let result = parts.filter { $0 != "." }.joined(separator: "/")
        guard !result.isEmpty else { throw LocalIssue.unsafe }
        return result
    }
    static func ordered(_ lhs: String, _ rhs: String) -> Bool {
        let order = lhs.compare(rhs, options: [.numeric, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return order == .orderedSame ? lhs < rhs : order == .orderedAscending
    }
    static func bytes(_ url: URL, max: Int) throws -> Int {
        let info = try url.resourceValues(forKeys: [.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isSymbolicLink != true, info.isRegularFile == true, let size = info.fileSize else { throw LocalIssue.unsafe }
        guard size <= max else { throw LocalIssue.limit }
        return size
    }
    static func save<T: Encodable>(_ value: T, at url: URL) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
