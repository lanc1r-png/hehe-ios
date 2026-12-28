import Foundation
import CoreGraphics

struct MangaPage: Identifiable, Hashable {
    let id: Int
    let urls: [URL]
    let width: CGFloat
    let height: CGFloat
    var sourcePage: Int? = nil
    var missingLocal = false

    var commentPage: Int { sourcePage ?? id + 1 }
    var url: URL { urls[0] }
    var ratio: CGFloat { width > 0 && height > 0 ? height / width : 0 }
    /// Страница должна занять по ширине экран, поэтому длинным полосам разрешаем больше пикселей.
    var maxPixel: CGFloat { min(4096, max(1300, 1300 * (ratio > 0 ? ratio : 1.5))) }
}

actor MangaImageServers {
    static let shared = MangaImageServers()
    private var cachedBy: [String: [String]] = [:]
    private let fallback = "https://img3.cdnlibs.org"

    func bases(site: LibSite? = nil) async -> [String] {
        let siteID = (site ?? LibSite.current).id
        if let c = cachedBy[siteID] { return c }
        var list: [String] = []
        let q = [URLQueryItem(name: "fields[]", value: "imageServers")]
        if let data = try? await AnimelibAPI.shared.rawData("/constants", query: q, site: site),
           let root = J.obj(data) as? [String: Any],
           let d = root["data"] as? [String: Any],
           let arr = d["imageServers"] as? [[String: Any]] {
            let matched = arr.filter { srv in
                guard let ids = srv["site_ids"] as? [Any], !ids.isEmpty else { return true }
                return ids.contains { J.int($0) == Int(siteID) }
            }
            let mine = matched.isEmpty ? arr : matched
            let main = mine.filter { ($0["id"] as? String) == "main" }
            let rest = mine.filter { ($0["id"] as? String) != "main" }
            list = (main + rest).compactMap { J.str($0["url"]) }
            if !list.isEmpty { cachedBy[siteID] = list + (list.contains(fallback) ? [] : [fallback]) }
        }
        if !list.contains(fallback) { list.append(fallback) }
        return list
    }

    /// Адрес «как есть»: сервер + путь без правок (так делают сайт и сторонние клиенты).
    static func raw(_ path: String, base: String) -> URL? {
        if !ReaderImageFetchPolicy.needsBase(path) { return nil }
        return URL(string: base + (path.hasPrefix("/") ? path : "/" + path))
    }

    static func resolve(_ path: String, base: String) -> URL? {
        // Путь страницы приходит как «//manga/…»: это часть адреса на сервере картинок, а не хост.
        if !ReaderImageFetchPolicy.needsBase(path) { return URL(string: path) }
        var b = base
        while b.hasSuffix("/") { b.removeLast() }
        var p = path
        while p.hasPrefix("/") { p.removeFirst() }
        return URL(string: b + "/" + p)
    }
}

enum MangaService {
    private static func num(_ v: Any?) -> CGFloat {
        if let x = v as? Double { return CGFloat(x) }
        return CGFloat(J.int(v) ?? 0)
    }

    /// Скачанная глава: страницы лежат файлами на телефоне, сеть не нужна.
    @MainActor
    static func localPages(novel: Int, chapter: Int, site: LibSite = .current, allowPartial: Bool = false) async -> [MangaPage]? {
        let store = OfflineStore.manga
        guard store.accepts(novel, site: site) else { return nil }
        return await store.readChapter(novel: novel, chapter: chapter) { data -> [MangaPage]? in
            guard let root = J.obj(data) as? [String: Any],
                  let d = root["data"] as? [String: Any] else { return nil }
            let parsed = parse(d, bases: ["https://img3.cdnlibs.org"])
            let expected = pagePaths(d).count
            guard !parsed.isEmpty, expected > 0, allowPartial || parsed.count == expected else { return nil }
            let bySource = Dictionary(parsed.map { ($0.commentPage, $0) }, uniquingKeysWith: { first, _ in first })
            var out: [MangaPage] = []
            var available = 0
            for ordinal in 1...expected {
                if let page = bySource[ordinal] {
                    let f = store.mangaPageFile(novel, chapter, page.id)
                    let present = OfflineChapterPolicy.hasLocalFile(f)
                    if present { available += 1 }
                    else if !allowPartial { return nil }
                    // Old manifests used compact filenames, but reader positions
                    // must continue to represent the original source ordinal.
                    out.append(MangaPage(id: ordinal - 1, urls: [f], width: page.width, height: page.height,
                                         sourcePage: ordinal, missingLocal: !present))
                } else {
                    let absent = store.folder(novel).appendingPathComponent("\(chapter)_missing_\(ordinal).img")
                    out.append(MangaPage(id: ordinal - 1, urls: [absent], width: 0, height: 0,
                                         sourcePage: ordinal, missingLocal: true))
                }
            }
            return available > 0 ? out : nil
        }
    }

    /// Source page order; used when deciding whether existing positional files
    /// are compatible with a refreshed chapter manifest.
    static func pagePaths(_ data: [String: Any]) -> [String] {
        (data["pages"] as? [[String: Any]] ?? []).map { J.str($0["url"]) ?? J.str($0["image"]) ?? "" }
    }

    static func pages(slug: String, chapter c: NovelChapter) async throws -> [MangaPage] {
        try Task.checkCancellation()
        let site = LibSite.current
        let data = try await AnimelibAPI.shared.rawData(NovelService.chapterPath(slug: slug),
                                                        query: NovelService.chapterQuery(c), site: site)
        guard let root = J.obj(data) as? [String: Any],
              let d = root["data"] as? [String: Any] else { throw APIError.badURL }
        return try await resolvedPages(d, site: site)
    }

    static func resolvedPages(_ d: [String: Any], site: LibSite) async throws -> [MangaPage] {
        try Task.checkCancellation()
        let rows = d["pages"] as? [[String: Any]] ?? []
        let needsBases = rows.contains { row in
            guard let path = J.str(row["url"]) ?? J.str(row["image"]) else { return false }
            return ReaderImageFetchPolicy.needsBase(path)
        }
        // Absolute sources ignore the base. Keep the parser's source-page
        // numbering even when some rows are missing or invalid.
        let bases = needsBases ? await MangaImageServers.shared.bases(site: site) : [""]
        try Task.checkCancellation()
        return parse(d, bases: bases)
    }

    static func parse(_ d: [String: Any], bases: [String]) -> [MangaPage] {
        let raw = (d["pages"] as? [[String: Any]]) ?? []
        var out: [MangaPage] = []
        for (ordinal, p) in raw.enumerated() {
            guard let path = J.str(p["url"]) ?? J.str(p["image"]) else { continue }
            var urls: [URL] = []
            for b in bases {
                for u in [MangaImageServers.resolve(path, base: b), MangaImageServers.raw(path, base: b)] {
                    if let u = u, !urls.contains(u) { urls.append(u) }
                }
            }
            if urls.isEmpty { continue }
            out.append(MangaPage(id: out.count, urls: urls, width: num(p["width"]), height: num(p["height"]), sourcePage: ordinal + 1))
        }
        return out
    }
}

/// Replace these together on every chapter transition, including seamless
/// entry. Only metadata and source addresses are retained here.
struct MangaChapterPages {
    let pages: [MangaPage]
    let local: Bool
    let layout: ReaderChapterLayout

    init(_ pages: [MangaPage]) {
        self.pages = pages
        local = pages.allSatisfy { $0.urls.allSatisfy(\.isFileURL) }
        layout = ReaderChapterLayout(pages.map(\.ratio))
    }
}
