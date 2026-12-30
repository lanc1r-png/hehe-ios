import Foundation
#if canImport(YumeCore)
import YumeCore
#endif

/// Source position, independent of how a chapter is laid out.
enum NovelReadingAnchor: Codable, Equatable {
    case start
    case textOffset(Int)     // UTF-16 offset in the existing chapter text stream
    case block(Int)          // source block, useful in scroll mode
    case illustration(Int)   // source image block ID, not a rendered page index
    case end
}

/// Где остановился читатель: глава и место внутри неё (страница манги или смещение в тексте ранобэ).
struct ReadPos: Codable, Equatable {
    var c: Int      // id главы
    var p: Int      // манга: страница с нуля; ранобэ (страницы): смещение в тексте
    var b: Int      // ранобэ (прокрутка): номер блока
    var pct: Int    // прочитано в главе, %
    var t: Int      // когда, секунды
    var n: Int? = nil   // манга: всего страниц в главе
    var mangaFraction: Double? = nil // положение внутри исходной страницы ленты
    var mangaSourcePage: Int? = nil // номер страницы источника (post_page)
    var novelAnchor: NovelReadingAnchor? = nil // stable, optional for old saves and manga
}

/// Position relative to a source image, independent of screen width.
struct MangaStripPosition: Equatable {
    var page: Int = 0
    var fraction: Double = 0

    static func restore(_ saved: ReadPos, sourcePages: [Int]) -> Self {
        guard !sourcePages.isEmpty else { return Self() }
        let source = MediaContinuityPolicy.ordinalIndex(saved.mangaSourcePage, sourcePages: sourcePages.map { Optional($0) })
        return Self(page: MediaContinuityPolicy.page(index: source ?? saved.p, count: sourcePages.count),
                    fraction: clamp(saved.mangaFraction ?? 0))
    }

    private static func clamp(_ value: Double) -> Double {
        MediaContinuityPolicy.fraction(value)
    }

    func offset(start: CGFloat, height: CGFloat) -> CGFloat {
        start + max(height, 1) * CGFloat(min(Self.clamp(fraction), 0.999999))
    }

    static func measure(page: Int, offset: CGFloat, start: CGFloat, height: CGFloat) -> Self {
        Self(page: page, fraction: clamp(Double((offset - start) / max(height, 1))))
    }
}

struct Bookmark: Codable, Identifiable {
    var id = UUID()
    let titleKey: Int
    let chapterID: Int
    let chapterLabel: String
    /// Манга: номер страницы (с нуля). Ранобэ: смещение в тексте главы.
    let position: Int
    let isText: Bool
    let snippet: String
    var note: String
    let created: Date
    var mangaFraction: Double? = nil
    var mangaSourcePage: Int? = nil
    var novelSourceAnchor: NovelReadingAnchor? = nil
    var legacySourcePage: Int? = nil
}

