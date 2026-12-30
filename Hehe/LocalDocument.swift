import UIKit
import ImageIO
import SwiftSoup

/// Converts untrusted markup into structured local text. No WebView, external
/// resources, script execution or resolution of XML external entities.
final class LocalDocument {
    private let stage: URL
    private var book: LocalVolume
    private var files = [String: URL]()
    private var binaries = [String: Element]()
    private var covered = false
    private var pending = [LocalInlineRun]()
    private var kind = LocalTextEntry.Kind.paragraph
    private var layout = LocalTextLayout()
    private var heading = ""
    private var spent = 0
    private var output = 0
    private var images = Set<Int>()

    private init(stage: URL, title: String, format: String) {
        self.stage = stage
        book = LocalVolume(title: title, format: format, kind: .text, pages: 0)
        book.textFragmentLengths = [:]
    }

    static func read(_ source: URL, stage: URL, title: String, format: String) throws -> LocalVolume {
        let doc = LocalDocument(stage: stage, title: title, format: format)
        switch format {
        case "epub": try doc.epub(source)
        case "fb2": try doc.fb2(source)
        case "txt":
            let value = try doc.readString(source)
            for line in value.components(separatedBy: .newlines) {
                let text = line.trimmingCharacters(in: .whitespaces)
                if text.isEmpty { try doc.flush(); continue }
                let prefix = text.lowercased()
                if text.count < 150, ["глава ", "часть ", "том ", "chapter ", "volume ", "пролог", "эпилог"].contains(where: { prefix.hasPrefix($0) }) {
                    try doc.flush()
                    doc.heading = text
                    doc.kind = .heading
                    doc.pending.append(LocalInlineRun(text: text))
                    try doc.flush()
                } else {
                    if !doc.pending.isEmpty { doc.pending.append(LocalInlineRun(text: "\n")) }
                    doc.pending.append(LocalInlineRun(text: text))
                    try doc.flush()
                }
            }
        default: try doc.html(source, key: "", standalone: true)
        }
        try doc.flush()
        guard doc.book.pages > 0 else { throw LocalIssue.missing }
        doc.book.textLayoutVersion = 2
        try LocalFiles.save(doc.layout, at: stage.appendingPathComponent(LocalTextLayout.filename))
        try FileManager.default.copyItem(at: source, to: stage.appendingPathComponent("source." + format))
        if doc.images.count == doc.book.pages { doc.book.kind = .pictures }
        else if !doc.images.isEmpty { doc.book.illustrations = doc.images }
        return doc.book
    }

    private func readString(_ url: URL) throws -> String {
        spent += try LocalFiles.bytes(url, max: 24 * 1024 * 1024)
        guard spent <= LocalFiles.maxPage else { throw LocalIssue.limit }
        return try LocalBookText.decode(Data(contentsOf: url))
    }

    private func xml(_ url: URL) throws -> Document {
        try SwiftSoup.parse(readString(url), "", Parser.xmlParser())
    }

    private func write(_ data: Data, isImage: Bool) throws {
        output += data.count
        guard book.pages < LocalFiles.maxPages, output <= LocalFiles.maxExpanded else { throw LocalIssue.limit }
        if !heading.isEmpty {
            book.chapters.append(.init(title: String(heading.prefix(180)), page: book.pages))
            heading = ""
        }
        if isImage { images.insert(book.pages) }
        try data.write(to: stage.appendingPathComponent("p-\(book.pages)"))
        book.pages += 1
    }

    private func flush() throws {
        let normalized = LocalTextLayout.normalize(pending)
        for fragment in LocalTextLayout.fragments(normalized) {
            let text = fragment.map(\.text).joined()
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let styled = fragment.contains { $0.bold || $0.italic }
            if kind != .paragraph || styled {
                layout.entries[book.pages] = LocalTextEntry(kind: kind, runs: styled ? fragment : nil)
            }
            book.textFragmentLengths?[book.pages] = text.utf16.count
            try write(Data(text.utf8), isImage: false)
        }
        pending = []
        kind = .paragraph
    }

    private func picture(_ data: Data?, artworkOnly: Bool = false) throws {
        guard let data, data.count <= LocalFiles.maxPage,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = LocalDecoder.thumbnail(source, side: covered ? 16 : 640) else { return }
        if !covered { LocalDecoder.cover(thumbnail, stage); covered = true }
        if !artworkOnly {
            try flush()
            try write(data, isImage: true)
        }
    }

    private func imageData(_ ref: String, key: String) throws -> Data? {
        if ref.hasPrefix("#"), let node = binaries[String(ref.dropFirst())] {
            return Data(base64Encoded: try node.text(), options: .ignoreUnknownCharacters)
        }
        if ref.hasPrefix("data:image/"), let comma = ref.firstIndex(of: ",") {
            return Data(base64Encoded: String(ref[ref.index(after: comma)...]), options: .ignoreUnknownCharacters)
        }
        if let path = LocalBookText.link(ref, from: key), let url = files[path] {
            return try Data(contentsOf: url, options: .mappedIfSafe)
        }
        return nil
    }

    private func walk(_ node: Node, key: String, depth: Int = 0,
                      inherited: LocalTextEntry.Kind = .paragraph,
                      bold: Bool = false, italic: Bool = false) throws {
        guard depth < 128 else { throw LocalIssue.limit }
        if let text = node as? TextNode {
            let value = text.getWholeText().replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            if !value.isEmpty {
                if pending.isEmpty { kind = inherited }
                pending.append(LocalInlineRun(text: value, bold: bold, italic: italic))
            }
            return
        }
        guard let element = node as? Element else { return }
        let tag = element.tagName().lowercased()
        switch tag {
        case "script","style","noscript","head","object","iframe","binary","description","nav","audio","video": return
        case "img","image":
            for attr in ["src","xlink:href","l:href","href"] {
                let ref = try element.attr(attr)
                if !ref.isEmpty { try picture(imageData(ref, key: key)); break }
            }
            return
        case "br","empty-line":
            pending.append(LocalInlineRun(text: "\n"))
            return
        case "hr":
            try flush()
            pending.append(LocalInlineRun(text: "* * *"))
            try flush()
            return
        default: break
        }
        let headings = ["h1","h2","h3","h4","h5","h6","title","subtitle"]
        let block = headings.contains(tag) || ["p","div","section","li","tr","blockquote","cite","poem","stanza","v","pre"].contains(tag)
        let role: LocalTextEntry.Kind = headings.contains(tag) ? .heading
            : (["blockquote","cite","poem","stanza","v"].contains(tag) ? .quote : inherited)
        if block { try flush() }
        if ["h1","h2","h3","title"].contains(tag) {
            let value = try element.text()
            if !value.isEmpty { heading = value }
        }
        let strong = bold || ["b","strong"].contains(tag)
        let emphasis = italic || ["i","em","emphasis"].contains(tag)
        if tag == "li" {
            kind = role
            pending.append(LocalInlineRun(text: "• "))
        }
        for child in element.getChildNodes() {
            try walk(child, key: key, depth: depth + 1, inherited: role, bold: strong, italic: emphasis)
        }
        if block { try flush() }
    }

    private func html(_ url: URL, key: String, standalone: Bool) throws {
        let doc = try SwiftSoup.parse(readString(url))
        let title = try doc.title()
        if standalone {
            if !title.isEmpty { book.title = title }
            book.author = try doc.select("meta[name=author]").attr("content")
        }
        if heading.isEmpty && !title.isEmpty && title != book.title { heading = title }
        if let body = doc.body() { try walk(body, key: key) }
        try flush()
        heading = ""
    }

    private func fb2(_ source: URL) throws {
        let doc = try xml(source)
        for node in try doc.select("binary").array() { binaries[try node.attr("id")] = node }
        if let info = try doc.select("title-info").first() {
            let name = try info.select("book-title").text()
            if !name.isEmpty { book.title = name }
            book.author = try info.select("author").array().map { author in
                try author.children().array().map { try $0.text() }.joined(separator: " ")
            }.joined(separator: ", ")
            if let art = try info.select("coverpage image").first() {
                for attr in ["l:href","xlink:href","href"] {
                    if let data = try imageData(art.attr(attr), key: "") {
                        try picture(data, artworkOnly: true)
                        break
                    }
                }
            }
        }
        for body in try doc.select("body").array() { try walk(body, key: "") }
    }

    private func epub(_ source: URL) throws {
        let temp = stage.appendingPathComponent("epub")
        defer { try? FileManager.default.removeItem(at: temp) }
        files = try LocalArchive.read(source, into: temp, picturesOnly: false)
        guard let container = files["META-INF/container.xml"] else { throw LocalIssue.invalid }
        let root = try xml(container).select("rootfile").attr("full-path")
        guard let path = LocalBookText.link(root, from: ""), let opf = files[path] else { throw LocalIssue.invalid }
        let doc = try xml(opf)
        if let metadata = try doc.select("metadata").first() {
            for node in metadata.children().array() {
                let tag = node.tagName().split(separator: ":").last
                let value = try node.text()
                if tag == "title" && !value.isEmpty { book.title = value }
                if tag == "creator" { book.author += (book.author.isEmpty ? "" : ", ") + value }
            }
        }
        let coverID = try doc.select("meta[name=cover]").attr("content")
        var manifest = [String: String]()
        var fallback: URL?
        var artwork: URL?
        var navKey: String?
        var ncxKey: String?
        for item in try doc.select("manifest item").array() {
            let id = try item.attr("id")
            guard let key = LocalBookText.link(try item.attr("href"), from: path), let file = files[key] else { continue }
            manifest[id] = key
            let roles = try item.attr("properties").split(separator: " ")
            if roles.contains("nav") { navKey = key }
            if try item.attr("media-type") == "application/x-dtbncx+xml" { ncxKey = key }
            if roles.contains("cover-image") || (!coverID.isEmpty && coverID == id) { artwork = file }
            if LocalDecoder.isPage(key), fallback == nil || key.lowercased().contains("cover") { fallback = file }
        }
        if let artwork { try picture(Data(contentsOf: artwork), artworkOnly: true) }
        // TOC links are resolved only against the extracted local manifest.
        var toc = [String: String]()
        if let navKey, let navURL = files[navKey],
           let nav = try? SwiftSoup.parse(readString(navURL)), let links = try? nav.select("nav a").array() {
            for link in links {
                guard let href = try? link.attr("href"), let target = LocalBookText.link(href, from: navKey),
                      files[target] != nil, let label = try? link.text(), !label.isEmpty else { continue }
                if toc[target] == nil { toc[target] = label }
            }
        }
        if let ncxKey, let ncxURL = files[ncxKey], let ncx = try? xml(ncxURL),
           let points = try? ncx.select("navPoint").array() {
            for point in points {
                guard let href = try? point.select("content").attr("src"),
                      let target = LocalBookText.link(href, from: ncxKey),
                      files[target] != nil, let label = try? point.select("navLabel text").text(), !label.isEmpty else { continue }
                if toc[target] == nil { toc[target] = label }
            }
        }
        for ref in try doc.select("spine itemref").array() {
            guard let key = manifest[try ref.attr("idref")], let file = files[key] else {
                if try ref.attr("linear") == "no" { continue }
                throw LocalIssue.invalid
            }
            try autoreleasepool {
                if let label = toc[key] { heading = label }
                if LocalDecoder.isPage(key) { try picture(Data(contentsOf: file)) }
                else { try html(file, key: key, standalone: false) }
            }
        }
        if !covered, let fallback { try picture(Data(contentsOf: fallback), artworkOnly: true) }
    }
}
