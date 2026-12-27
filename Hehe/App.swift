import SwiftUI
import AVKit
import AVFoundation
import Foundation
import WebKit
import Security
import Network
import Combine
import ImageIO
import CoreImage
import UniformTypeIdentifiers
import PhotosUI

// MARK: - Тема и общие элементы дизайна

enum Theme {
    static let defaultAccentHex = "A87AFF"
    /// Акцентный цвет берётся из настроек и меняется на лету.
    private static var cachedHex = ""
    private static var cachedColor = Color(hex: defaultAccentHex)
    private static var cachedSecondary = Color(hex: defaultAccentHex)
    private static var dirty = true
    private static let observer: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in Theme.dirty = true }

    /// Второй цвет фона: тот же акцент, сдвинутый по оттенку. Меняется вместе с акцентом.
    private static func shifted(_ hex: String) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(Color(hex: hex)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let nh = (h + 0.07).truncatingRemainder(dividingBy: 1)
        return Color(hue: Double(nh), saturation: Double(s), brightness: Double(b))
    }

    private static func refresh() {
        _ = observer
        let hex = UserDefaults.standard.string(forKey: "accent.hex") ?? defaultAccentHex
        guard dirty || hex != cachedHex else { return }
        dirty = false
        if hex != cachedHex {
            cachedHex = hex
            cachedColor = Color(hex: hex)
            cachedSecondary = shifted(hex)
            rebuildPalette(UIColor(Color(hex: hex)))
        }
    }

    /// Смешивает два цвета: t = доля второго.
    static func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    private static var cachedBase = Color(uiColor: .systemBackground)
    private static var cachedCard = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.08) : UIColor(white: 0, alpha: 0.06) })
    private static var cachedChip = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(white: 1, alpha: 0.10) : UIColor(white: 0, alpha: 0.08) })
    /// «Серый с оттенком акцента» — для неактивных иконок и подписей
    private(set) static var mutedUI: UIColor = .secondaryLabel

    /// Палитра из акцента: светлый фон — белый с 5% акцента, тёмный — почти чёрный с оттенком акцента,
    /// плашки и чипы в светлой теме — с лёгким оттенком акцента вместо серого.
    private static func rebuildPalette(_ acc: UIColor) {
        let lightBase = mix(.white, acc, 0.05)
        let darkBase = mix(UIColor(red: 0.04, green: 0.035, blue: 0.06, alpha: 1), acc, 0.07)
        cachedBase = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkBase : lightBase })
        let lightCard = acc.withAlphaComponent(0.07)
        cachedCard = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.08) : lightCard })
        let lightChip = acc.withAlphaComponent(0.11)
        cachedChip = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.10) : lightChip })
        let lightMuted = mix(UIColor(white: 0.45, alpha: 1), acc, 0.25)
        mutedUI = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.55) : lightMuted }
    }

    static var accent2: Color { refresh(); return cachedSecondary }

    /// Цвета, которые сами подстраиваются под светлую и тёмную тему.
    static var card: Color { refresh(); return cachedCard }
    static var chip: Color { refresh(); return cachedChip }
    static var base: Color { refresh(); return cachedBase }
    static var muted: Color { refresh(); return Color(uiColor: mutedUI) }

    static var accent: Color { refresh(); return cachedColor }

    // Preserve the chosen accent while choosing readable text on solid fills.
    static var onAccent: Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(accent).getRed(&r, green: &g, blue: &b, alpha: &a) else { return .primary }
        func linear(_ x: CGFloat) -> CGFloat { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        return luminance > 0.179 ? .black : .white
    }
}

/// Сайт сети Lib, с которым сейчас работает приложение (аниме или ранобэ).
struct LibSite: Hashable {
    let key: String
    let id: String
    let referer: String
    let origin: String
    let apiPath: String
    let postType: String
    let title: String

    var isRanobe: Bool { key == "ranobe" }
    var isManga: Bool { key == "manga" || key == "hentai" }
    var isHentai: Bool { key == "hentai" }
    /// Ранобэ и манга устроены одинаково: тайтл, тома и главы.
    var isBook: Bool { key != "anime" }

    static let anime = LibSite(key: "anime", id: "5", referer: "https://v5.animelib.org/",
                               origin: "https://v5.animelib.org", apiPath: "/anime",
                               postType: "anime", title: "Аниме")
    static let ranobe = LibSite(key: "ranobe", id: "3", referer: "https://ranobelib.me/",
                                origin: "https://ranobelib.me", apiPath: "/manga",
                                postType: "manga", title: "Ранобэ")

    static let manga = LibSite(key: "manga", id: "1", referer: "https://mangalib.me/",
                               origin: "https://mangalib.me", apiPath: "/manga",
                               postType: "manga", title: "Манга")

    static let hentai = LibSite(key: "hentai", id: "4", referer: "https://kz.hentailib.me/",
                                origin: "https://kz.hentailib.me", apiPath: "/manga",
                                postType: "manga", title: "Хентай")

    static var current: LibSite {
        switch UserDefaults.standard.string(forKey: "set.platform") {
        case "ranobe": return .ranobe
        case "manga": return .manga
        case "hentai": return .hentai
        default: return .anime
        }
    }
}

enum Settings {
    static func bool(_ key: String, _ def: Bool) -> Bool {
        (UserDefaults.standard.object(forKey: key) as? Bool) ?? def
    }
}

extension Color {
    init(hex: String) {
        let t = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var v: UInt64 = 0
        Scanner(string: t).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 255) / 255,
                  green: Double((v >> 8) & 255) / 255,
                  blue: Double(v & 255) / 255)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        ZStack {
            // светлая: белый с 5% акцента; тёмная: почти чёрный с оттенком акцента (не чистый чёрный)
            Theme.base
            // мягкое пятно акцента слева сверху
            RadialGradient(colors: [Theme.accent.opacity(dark ? 0.32 : 0.16), .clear],
                           center: UnitPoint(x: 0.05, y: 0.0), startRadius: 10, endRadius: 380)
            // соседний оттенок справа
            RadialGradient(colors: [Theme.accent2.opacity(dark ? 0.22 : 0.13), .clear],
                           center: UnitPoint(x: 1.0, y: 0.18), startRadius: 10, endRadius: 340)
            // слабое свечение у таб-бара, чтобы стеклу было что преломлять
            RadialGradient(colors: [Theme.accent.opacity(dark ? 0.16 : 0.07), .clear],
                           center: UnitPoint(x: 0.5, y: 1.02), startRadius: 10, endRadius: 300)
            // зерно 2–3%: убирает полосы на плавных переходах
            Image(uiImage: Grain.tile)
                .resizable(resizingMode: .tile)
                .opacity(dark ? 0.10 : 0.08)
                .blendMode(.softLight)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// Маленькая текстура шума, генерируется один раз.
enum Grain {
    static let tile: UIImage = {
        let n = 96
        var px = [UInt8](repeating: 0, count: n * n * 4)
        var seed: UInt32 = 0x9E3779B9
        for i in 0..<(n * n) {
            seed = seed &* 1664525 &+ 1013904223
            let v = UInt8(truncatingIfNeeded: seed >> 24)
            px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v; px[i * 4 + 3] = 255
        }
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else { return UIImage() }
        return UIImage(cgImage: cg, scale: 2, orientation: .up)
    }()
}

struct Chip: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button { Haptics.select(); action() } label: {
            Text(title)
                .font(.subheadline)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? Theme.onAccent : Color.primary)
                .frame(minHeight: 44)
                .background(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.chip), in: Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct Pill: View {
    let icon: String
    let text: String
    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.chip, in: Capsule())
    }
}

// MARK: - Страница тайтла: общие детали оформления
struct GlassPill: View {
    let icon: String
    let text: String
    var tint: Color? = nil
    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint ?? Color.primary)
            .padding(.horizontal, 11).padding(.vertical, 6)
            .glassCapsule()
    }
}

struct TitleHero: View {
    let cover: URL?
    let title: String
    let subtitle: String?
    let pills: [(String, String)]
    var alternateCovers: [URL] = []
    @State private var showCover = false

    private func openCover() {
        guard cover != nil || !alternateCovers.isEmpty else { return }
        Haptics.tap()
        showCover = true
    }

    var body: some View {
        VStack(spacing: 14) {
            RemoteImage(url: cover, maxPixel: 700)
                .frame(width: 156, height: 234)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.28), radius: 12, y: 6)
                .onTapGesture(count: 2) { openCover() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Обложка: \(title)")
                .accessibilityHint("Открыть в полном размере")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { openCover() }
                .accessibilityHidden(cover == nil && alternateCovers.isEmpty)
            VStack(spacing: 5) {
                Text(title)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 8)
            if !pills.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(Array(pills.enumerated()), id: \.offset) { _, p in
                        GlassPill(icon: p.0, text: p.1, tint: p.0 == "star.fill" ? .yellow : nil)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .fullScreenCover(isPresented: $showCover) {
            TitleCoverViewer(title: title, urls: alternateCovers + [cover].compactMap { $0 },
                             referer: LibSite.current.referer)
        }
    }
}

struct PrimaryActionButton: View {
    let icon: String
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.headline)
                Text(title).font(.headline).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing),
                        in: Capsule())
            .shadow(color: Theme.accent.opacity(0.15), radius: 6, y: 3)
        }
        .buttonStyle(.pressable)
    }
}

struct GenreStrip: View {
    let genres: [NamedItem]
    var tags: [NamedItem] = []
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(genres.enumerated()), id: \.offset) { _, g in
                    Button {
                        guard let id = g.id else { return }
                        Haptics.tap()
                        AppRouter.shared.openCatalog(genre: id)
                    } label: {
                        Text(g.title)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Theme.accent.opacity(0.2), in: Capsule())
                            .overlay(Capsule().stroke(Theme.accent.opacity(0.35), lineWidth: 0.6))
                    }
                    .buttonStyle(.pressable)
                }
                ForEach(Array(tags.enumerated()), id: \.offset) { _, t in
                    Button {
                        guard let id = t.id else { return }
                        Haptics.tap()
                        AppRouter.shared.openCatalog(tag: id)
                    } label: {
                        Text("#" + t.title)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Theme.chip, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.horizontal, -16)
    }
}

struct SummaryCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let text: String
    @Binding var expanded: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Описание").font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).font(.callout).lineSpacing(3).lineLimit(expanded ? nil : 5)
            if text.count > 220 {
                Button(expanded ? "Свернуть" : "Читать полностью") {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { expanded.toggle() }
                }
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.accent)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 0.5))
    }
}

/// Раскладка «теги в несколько строк».
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW && x > 0 { y += rowH + spacing; x = 0; rowH = 0 }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            width = max(width, x - spacing)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX && x > bounds.minX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}

// MARK: - Models

struct Envelope<T: Decodable>: Decodable {
    let data: T
    let meta: PageMeta?
}

struct PageMeta: Decodable {
    let hasNextPage: Bool?
    let currentPage: Int?

    enum CodingKeys: String, CodingKey {
        case hasNextPage = "has_next_page"
        case currentPage = "current_page"
    }
}

struct NamedItem: Codable, Hashable {
    let id: Int?
    let name: String?
    let label: String?
    let slug: String?
    var title: String { name ?? label ?? "" }

    enum CodingKeys: String, CodingKey { case id, name, label, slug = "slug_url" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(Int.self, forKey: .id))
            ?? (try? c.decode(String.self, forKey: .id)).flatMap { Int($0) }
        name = try? c.decode(String.self, forKey: .name)
        label = try? c.decode(String.self, forKey: .label)
        slug = try? c.decode(String.self, forKey: .slug)
    }
}

struct RichNode: Decodable {
    let type: String?
    let text: String?
    let content: [RichNode]?

    var plainText: String {
        if type == "text" { return text ?? "" }
        let inner = (content ?? []).map { $0.plainText }.joined()
        switch type {
        case "paragraph", "heading": return inner + "\n"
        case "hardBreak": return "\n"
        default: return inner
        }
    }
}

struct RichText: Decodable {
    let text: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) {
            text = s
        } else if let node = try? c.decode(RichNode.self) {
            text = node.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            text = ""
        }
    }
}

struct Cover: Codable, Hashable {
    let thumbnail: String?
    let `default`: String?
    let md: String?
    var original: String? = nil
    var large: String? = nil
    var xl: String? = nil

    enum CodingKeys: String, CodingKey { case thumbnail, `default`, md, original, large, xl }
    init(thumbnail: String?, `default`: String?, md: String?) {
        self.thumbnail = thumbnail
        self.default = `default`
        self.md = md
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        thumbnail = try? c.decode(String.self, forKey: .thumbnail)
        self.default = try? c.decode(String.self, forKey: .default)
        md = try? c.decode(String.self, forKey: .md)
        original = try? c.decode(String.self, forKey: .original)
        large = try? c.decode(String.self, forKey: .large)
        xl = try? c.decode(String.self, forKey: .xl)
    }
}

struct RatingBox: Decodable {
    let average: String?
    let votes: Int?
    enum K: String, CodingKey { case average, votes }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: K.self)
        if let v = try? c.decode(Int.self, forKey: .votes) { votes = v }
        else if let sv = try? c.decode(String.self, forKey: .votes), let v = Int(sv) { votes = v }
        else { votes = nil }
        if let s = try? c.decode(String.self, forKey: .average) { average = s }
        else if let x = try? c.decode(Double.self, forKey: .average) { average = String(format: "%.1f", x) }
        else { average = nil }
    }
}

extension String {
    /// Без переносов внутри слов: iOS сама ставит «примор-ского» в коротких названиях.
    /// Между буквами одного слова — невидимый «соединитель слов» (U+2060): строка переносится только между словами.
    var noHyphens: String {
        var out = ""
        out.reserveCapacity(count * 2)
        var prevLetter = false
        for ch in self {
            let letter = ch.isLetter || ch.isNumber
            if letter && prevLetter { out.append("\u{2060}") }
            out.append(ch)
            prevLetter = letter
        }
        return out
    }
}

struct Anime: Codable, Identifiable, Hashable {
    private enum RatingKeys: String, CodingKey { case rating, rate }

    let id: Int
    let name: String?
    let rusName: String?
    let engName: String?
    let slugUrl: String?
    let cover: Cover?
    let summary: String?
    let genres: [NamedItem]?
    let tags: [NamedItem]?
    let authors: [NamedItem]?
    let otherNames: [String]?
    let episodesCount: Int?
    let rateAvg: String?
    let rateVotes: Int?
    let status: NamedItem?
    let type: NamedItem?
    let ageRestriction: NamedItem?
    let releaseDateString: String?

    var displayTitle: String {
        if let r = rusName, !r.isEmpty { return r }
        return name ?? engName ?? "Без названия"
    }
    /// Название для карточек: без переносов внутри слов
    var cardTitle: String { displayTitle.noHyphens }
    /// Для карточек. У манги и ранобэ миниатюра слишком мелкая и выглядит пиксельной, берём средний размер.
    var imageURL: URL? {
        let s = LibSite.current.isBook
            ? (cover?.md ?? cover?.default ?? cover?.thumbnail)
            : (cover?.thumbnail ?? cover?.md ?? cover?.default)
        return s.flatMap(URL.init(string:))
    }
    /// Для крупных карточек на главной: средний размер, чтобы не мылилось.
    var posterURL: URL? {
        (cover?.md ?? cover?.default ?? cover?.thumbnail).flatMap(URL.init(string:))
    }
    /// Для крупной обложки на странице тайтла.
    var largeImageURL: URL? {
        (cover?.default ?? cover?.md ?? cover?.thumbnail).flatMap(URL.init(string:))
    }

    /// Only URLs supplied by the source; never construct a guessed CDN path.
    var fullSizeCoverURLs: [URL] {
        let candidates = [cover?.original, cover?.large, cover?.xl, cover?.default, cover?.md, cover?.thumbnail]
        return AnimePlaybackPolicy.uniqueURLs(candidates.compactMap { $0 }.compactMap { URL(string: $0) }
            .filter { $0.isFileURL || $0.scheme?.lowercased() == "https" || $0.scheme?.lowercased() == "http" })
    }

    enum CodingKeys: String, CodingKey {
        case id, name, summary, genres, tags, authors, cover, status, type
        case rusName = "rus_name"
        case engName = "eng_name"
        case slugUrl = "slug_url"
        case otherNames
        case episodesCount = "episodes_count"
        case rateAvg = "rate_avg"
        case ageRestriction
        case releaseDateString
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try? c.decode(String.self, forKey: .name)
        rusName = try? c.decode(String.self, forKey: .rusName)
        engName = try? c.decode(String.self, forKey: .engName)
        slugUrl = try? c.decode(String.self, forKey: .slugUrl)
        cover = try? c.decode(Cover.self, forKey: .cover)
        summary = (try? c.decode(RichText.self, forKey: .summary))?.text
        genres = try? c.decode([NamedItem].self, forKey: .genres)
        tags = try? c.decode([NamedItem].self, forKey: .tags)
        authors = try? c.decode([NamedItem].self, forKey: .authors)
        otherNames = try? c.decode([String].self, forKey: .otherNames)
        episodesCount = try? c.decode(Int.self, forKey: .episodesCount)
        status = try? c.decode(NamedItem.self, forKey: .status)
        type = try? c.decode(NamedItem.self, forKey: .type)
        ageRestriction = try? c.decode(NamedItem.self, forKey: .ageRestriction)
        releaseDateString = try? c.decode(String.self, forKey: .releaseDateString)
        let rk = try? decoder.container(keyedBy: RatingKeys.self)
        var votes = rk.flatMap { try? $0.decode(RatingBox.self, forKey: .rating) }?.votes
        // у манги число оценок может лежать в поле rate
        if votes == nil, let rk {
            if let n = try? rk.decode(Int.self, forKey: .rate) { votes = n }
            else if let sn = try? rk.decode(String.self, forKey: .rate), let n = Int(sn) { votes = n }
        }
        rateVotes = votes
        var ra: String?
        if let s = try? c.decode(String.self, forKey: .rateAvg) { ra = s }
        else if let d = try? c.decode(Double.self, forKey: .rateAvg) { ra = String(format: "%.1f", d) }
        else if let rk, let rb = try? rk.decode(RatingBox.self, forKey: .rating), let av = rb.average { ra = av }
        // «★ 0» у тайтла без оценок не показываем
        if let r = ra, let d = Double(r.replacingOccurrences(of: ",", with: ".")), d <= 0 { ra = nil }
        rateAvg = ra
    }
}

struct AnimeTitleDetail: Decodable {
    let anime: Anime
    let metadata: AnimeTitleMetadata
    init(from decoder: Decoder) throws {
        anime = try Anime(from: decoder)
        metadata = try AnimeTitleMetadata(from: decoder)
    }
}

struct EpisodeShort: Decodable, Identifiable, Hashable {
    let id: Int
    let name: String?
    let number: String?
    let season: String?
    let date: String?

    var title: String {
        let n = number.map { "Серия \($0)" } ?? "Серия"
        if let name, !name.isEmpty { return "\(n) · \(name)" }
        return n
    }

    enum CodingKeys: String, CodingKey { case id, name, number, season, date = "created_at" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try? c.decode(String.self, forKey: .name)
        season = (try? c.decode(String.self, forKey: .season))
            ?? (try? c.decode(Int.self, forKey: .season)).map(String.init)
        number = (try? c.decode(String.self, forKey: .number))
            ?? (try? c.decode(Int.self, forKey: .number)).map(String.init)
        date = try? c.decode(String.self, forKey: .date)
    }
}

struct VideoQuality: Decodable, Hashable {
    let href: String?
    let quality: Int?
}

struct VideoInfo: Decodable, Hashable {
    let quality: [VideoQuality]?
}

struct SubtitleInfo: Decodable, Hashable {
    let src: String?
    let format: String?
}

struct Team: Decodable, Hashable {
    let name: String?
}

struct EpisodePlayer: Decodable, Hashable {
    let id: Int?
    let player: String?
    let team: Team?
    let translationType: NamedItem?
    let video: VideoInfo?
    let subtitles: [SubtitleInfo]?
    let src: String?

    var isNative: Bool { (player ?? "").lowercased() == "animelib" }
    var label: String {
        let t = team?.name ?? "—"
        let k = translationType?.title ?? ""
        return k.isEmpty ? t : "\(t) (\(k))"
    }

    enum CodingKeys: String, CodingKey {
        case id, player, team, video, subtitles, src
        case translationType = "translation_type"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try? c.decode(Int.self, forKey: .id)
        player = try? c.decode(String.self, forKey: .player)
        team = try? c.decode(Team.self, forKey: .team)
        translationType = try? c.decode(NamedItem.self, forKey: .translationType)
        video = try? c.decode(VideoInfo.self, forKey: .video)
        subtitles = try? c.decode([SubtitleInfo].self, forKey: .subtitles)
        src = try? c.decode(String.self, forKey: .src)
    }
}

struct EpisodeDetail: Decodable {
    let id: Int
    let players: [EpisodePlayer]?
}

struct VideoServer: Decodable, Hashable {
    let id: String?
    let label: String?
    let url: String?
}

struct Constants: Decodable {
    let videoServers: [VideoServer]?
}

struct PlayableVariant: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let url: URL
    let subtitle: URL?
    var isWeb = false
    var kodik = false
    var player = ""
    var options: [PlayableVariant] = []
    var alts: [URL] = []
}

struct FilterOptions {
    var genres: [NamedItem] = []
    var tags: [NamedItem] = []
    var types: [NamedItem] = []
    var statuses: [NamedItem] = []
    var isEmpty: Bool { genres.isEmpty && tags.isEmpty && types.isEmpty && statuses.isEmpty }
}

// MARK: - API
enum APIError: LocalizedError {
    case badURL, http(Int, String), noVideo
    var errorDescription: String? {
        switch self {
        case .badURL: return "Некорректный адрес запроса"
        case .http(let c, let body):
            if c == 429 { return "Сайт временно ограничил запросы. Повторите позже." }
            if c >= 500 || body.lowercased().contains("<!doctype html") {
                return "Сайт сейчас не отвечает (ошибка \(c)). Это сбой на стороне сайта, обычно проходит сам — попробуйте позже."
            }
            // ответ сайта — JSON с \u-кодами: достаём из него читаемые сообщения
            if let d = body.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) {
                var msgs: [String] = []
                func walk(_ v: Any) {
                    if let s = v as? String { msgs.append(s) }
                    else if let a = v as? [Any] { a.forEach(walk) }
                    else if let o = v as? [String: Any] { o.keys.sorted().forEach { walk(o[$0]!) } }
                }
                walk(obj)
                if !msgs.isEmpty { return "Ошибка \(c): " + msgs.joined(separator: "; ") }
            }
            return "Сервер вернул ошибку \(c): \(body.prefix(200))"
        case .noVideo: return "Для этой серии нет доступного видео"
        }
    }
}

struct CatalogFilter: Equatable, Codable {
    var query: String = ""
    var sortBy: SortOption = .views
    var genres: Set<Int> = []
    var tags: Set<Int> = []
    var types: Set<Int> = []
    var statuses: Set<Int> = []
    var yearFrom: Int? = nil
    var yearTo: Int? = nil

    var hasYear: Bool { yearFrom != nil || yearTo != nil }
    var yearLabel: String { CatalogFilterPolicy.yearLabel(from: yearFrom, to: yearTo) }
    var activeCount: Int { genres.count + tags.count + types.count + statuses.count + (hasYear ? 1 : 0) }

    enum SortOption: String, CaseIterable, Identifiable, Codable {
        case rating = "rate_avg"
        case views = "views"
        case newest = "created_at"
        case lastEpisode = "last_episode_at"
        case name = "name"
        var id: String { rawValue }

        /// Названия полей сортировки у разных сайтов отличаются, пробуем по очереди.
        func aliases(_ site: LibSite) -> [String] {
            guard site.isBook else { return [rawValue] }
            switch self {
            case .rating: return ["rate_avg", "rating_score"]
            case .views: return ["views"]
            case .newest: return ["created_at"]
            case .lastEpisode: return ["last_chapter_at", "last_episode_at"]
            case .name: return ["name", "rus_name"]
            }
        }

        func label(_ ranobe: Bool) -> String {
            if ranobe && self == .lastEpisode { return "Последние обновления" }
            if ranobe && self == .views { return "По чтению" }
            return title
        }
        var title: String {
            switch self {
            case .rating: return "По рейтингу"
            case .views: return "По просмотрам"
            case .newest: return "Новинки"
            case .lastEpisode: return "Свежие серии"
            case .name: return "По названию"
            }
        }
    }
}

/// Native network scheduler; the API host is shared across Lib platforms.
enum RequestGate {
    @TaskLocal static var background = false
    @TaskLocal static var refreshMetadata = false
    static let engine = SmartNetworkEngine { host, until in
        if host == "api.cdnlibs.org" {
            Task { @MainActor in RateLimitState.shared.pause(until: until) }
        }
    }

    static func inBackground<T>(_ work: () async throws -> T) async rethrows -> T {
        try await $background.withValue(true) { try await work() }
    }
}

/// Informational only: the scheduler resumes queued requests itself.
@MainActor
final class RateLimitState: ObservableObject {
    static let shared = RateLimitState()
    @Published private(set) var until: Date?

    private var resumeTask: Task<Void, Never>?

    func pause(until d: Date) {
        guard d > Date() else { return }
        if let current = until, current >= d { return }
        until = d
        resumeTask?.cancel()
        resumeTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let remaining = d.timeIntervalSinceNow
                if remaining <= 0 { break }
                do {
                    try await Task.sleep(nanoseconds: UInt64(min(remaining, 60) * 1_000_000_000))
                } catch { return }
            }
            guard !Task.isCancelled, let self, self.until == d else { return }
            self.until = nil
            self.resumeTask = nil
        }
    }
}

struct RateLimitBanner: View {
    @ObservedObject private var state = RateLimitState.shared
    var body: some View {
        if let u = state.until {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let left = max(0, Int(min(86400 * 365, u.timeIntervalSince(ctx.date).rounded(.up))))
                HStack(spacing: 8) {
                    Image(systemName: "hourglass").font(.footnote.weight(.semibold))
                    Text("Lib API · пауза \(left) с")
                        .font(.footnote.weight(.semibold).monospacedDigit())
                }
                .accessibilityLabel("Общий API временно ограничил запросы. Осталось \(left) секунд.")
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Capsule().fill(Color.black.opacity(0.75)))
                .glassCapsule()
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
            }
            .transition(.move(edge: .top).combined(with: .opacity))
            .padding(.top, 6)
            .allowsHitTesting(false)
        }
    }
}

actor AnimelibAPI {
    static let shared = AnimelibAPI()

    private func send(_ req: URLRequest, metadata: Bool = false) async throws -> (Data, URLResponse) {
        try await RequestGate.engine.data(for: req, session: session,
                                          background: RequestGate.background, coalesce: true,
                                          cacheMetadata: metadata, refresh: RequestGate.refreshMetadata)
    }

    private let apiURL = "https://api.cdnlibs.org/api"
    private let session: URLSession
    private let decoder = JSONDecoder()
    private var cachedServers: [VideoServer]?

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.httpMaximumConnectionsPerHost = 2
        // Metadata cache is private to the scheduler and scoped to site and auth.
        // Avoid URLCache reusing JSON across Site-Id headers if the server omits Vary.
        cfg.urlCache = nil
        session = URLSession(configuration: cfg)
    }

    nonisolated var siteHeaders: [String: String] { headers(for: LibSite.current) }

    nonisolated func headers(for site: LibSite) -> [String: String] {
        ["Referer": site.referer, "Origin": site.origin, "Site-Id": site.id]
    }

    nonisolated var playbackHeaders: [String: String] {
        ["Referer": "https://v5.animelib.org/", "Origin": "https://v5.animelib.org"]
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], as type: T.Type, site: LibSite? = nil, authSnapshot: LibraryAuthSnapshot = .current) async throws -> T {
        guard var comps = URLComponents(string: apiURL + path) else { throw APIError.badURL }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError.badURL }
        var req = URLRequest(url: url)
        for (k, v) in headers(for: site ?? LibSite.current) { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        // вошедшему пользователю сайт показывает и тайтлы 18+ (гостям они скрыты)
        let tok = authSnapshot.resolve(Keychain.get("lib.token"))
        if let t = tok { req.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        var (data, resp) = try await send(req, metadata: true)
        if tok != nil, let http = resp as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
            req.setValue(nil, forHTTPHeaderField: "Authorization")   // токен устарел: пробуем как гость
            (data, resp) = try await send(req, metadata: true)
        }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let body = String(data: data.prefix(1500), encoding: .utf8) ?? ""
            throw APIError.http(http.statusCode, body)
        }
        return try decoder.decode(T.self, from: data)
    }

    // Explicit source headers and site filters: do not mutate the active platform to search.
    func universalTitles(site: LibSite, query: String, page: Int, authorID: Int?) async throws -> (items: [Anime], hasNext: Bool) {
        var q: [URLQueryItem] = [.init(name: "site_id[]", value: site.id),
            .init(name: "page", value: String(page)), .init(name: "limit", value: "30")]
        if let authorID {
            q += [.init(name: "target_id", value: String(authorID)), .init(name: "target_model", value: "people"),
                  .init(name: "fields[]", value: "authors")]
        } else { q.append(.init(name: "q", value: query)) }
        let r = try await get(site.apiPath, query: q, as: Envelope<[Anime]>.self, site: site)
        let items = r.data.filter { a in
            guard a.id > 0 else { return false }
            if let authorID, let authors = a.authors { return authors.contains { $0.id == authorID } }
            return true
        }
        return (items, r.meta?.hasNextPage ?? !r.data.isEmpty)
    }

    func universalPeople(query: String, page: Int) async throws -> (items: [UniversalPerson], hasNext: Bool) {
        let q: [URLQueryItem] = [.init(name: "q", value: query), .init(name: "page", value: String(page)),
            .init(name: "limit", value: "35")]
        let r = try await get("/people", query: q, as: Envelope<[UniversalPerson]>.self, site: .anime)
        return (r.data.filter { $0.id > 0 && !$0.name.isEmpty }, r.meta?.hasNextPage ?? !r.data.isEmpty)
    }

    func catalog(filter: CatalogFilter, page: Int, site: LibSite = .current) async throws -> (items: [Anime], hasNext: Bool) {
        var lastError: Error = APIError.badURL
        for sort in filter.sortBy.aliases(site) {
            for withSite in [true, false] {
                do {
                    return try await fetchCatalog(filter: filter, page: page, withSite: withSite, sort: sort, site: site)
                } catch APIError.http(let code, let body) where code == 422 || code == 400 {
                    lastError = APIError.http(code, body)
                }
            }
        }
        throw lastError
    }

    /// «По рейтингу» без тайтлов с парой оценок: иначе наверх попадает всё, что оценили один-два человека на десятку.
    func catalogRated(filter: CatalogFilter, startPage: Int, site: LibSite = .current) async throws -> (items: [Anime], hasNext: Bool, next: Int) {
        // мало оценок — не «лучшее»: иначе наверху тайтлы с парой десяток
        let minVotes = site.isBook ? 300 : 500
        var page = startPage
        var out: [Anime] = []
        var firstRaw: [Anime] = []
        var hasNext = true
        var lastError: Error?
        // Limit speculative scanning to six pages per user action, rather than
        // four concurrent requests × six batches.
        for _ in 0..<6 {
            try Task.checkCancellation()
            do {
                let r = try await catalog(filter: filter, page: page, site: site)
                if firstRaw.isEmpty { firstRaw = r.items }
                out += r.items.filter { ($0.rateVotes ?? 0) >= minVotes }
                hasNext = r.hasNext
                page += 1
                if !hasNext || out.count >= 18 { break }
                if startPage == 1 && firstRaw.allSatisfy({ $0.rateVotes == nil }) { break }
            } catch {
                if error is CancellationError { throw error }
                lastError = error
                break
            }
        }
        if out.isEmpty {
            if firstRaw.isEmpty, let e = lastError { throw e }
            // Сайт не прислал число оценок: берём самые популярные (у них оценок много) и сортируем по рейтингу —
            // иначе наверху одни «десятки» от пары человек.
            if lastError == nil, startPage == 1, firstRaw.allSatisfy({ $0.rateVotes == nil }) {
                var f = filter
                f.sortBy = .views
                var pool: [Anime] = []
                var seen = Set<Int>()
                for pg in 1...3 {
                    guard let r = try? await catalog(filter: f, page: pg, site: site) else { break }
                    pool += r.items.filter { seen.insert($0.id).inserted }
                    if !r.hasNext { break }
                }
                func val(_ a: Anime) -> Double { Double((a.rateAvg ?? "0").replacingOccurrences(of: ",", with: ".")) ?? 0 }
                if !pool.isEmpty { return (pool.sorted { val($0) > val($1) }, false, page) }
            }
            out = firstRaw
        }
        return (out, hasNext, page)
    }

    private func fetchCatalog(filter: CatalogFilter, page: Int, withSite: Bool, sort: String, site: LibSite) async throws -> (items: [Anime], hasNext: Bool) {
        var q: [URLQueryItem] = [
            .init(name: "page", value: String(page)),
            .init(name: "sort_by", value: sort),
            .init(name: "sort_type", value: "desc"),
        ]
        if withSite { q.append(.init(name: "site_id[]", value: site.id)) }
        let text = filter.query.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { q.append(.init(name: "q", value: text)) }
        for id in filter.genres.sorted() { q.append(.init(name: "genres[]", value: String(id))) }
        for id in filter.tags.sorted() { q.append(.init(name: "tags[]", value: String(id))) }
        for id in filter.types.sorted() { q.append(.init(name: "types[]", value: String(id))) }
        for id in filter.statuses.sorted() { q.append(.init(name: "status[]", value: String(id))) }
        q += CatalogFilterPolicy.yearQuery(from: filter.yearFrom, to: filter.yearTo)
        let r = try await get(site.apiPath, query: q, as: Envelope<[Anime]>.self, site: site)
        // Do not silently present an unfiltered catalog if the source ignores year bounds.
        if filter.hasYear, r.data.contains(where: {
            guard let year = CatalogFilterPolicy.releaseYear($0.releaseDateString) else { return false }
            return !CatalogFilterPolicy.contains(year, from: filter.yearFrom, to: filter.yearTo)
        }) { throw CatalogFilterPolicy.UnsupportedYearFilter() }
        let hasNext = r.meta?.hasNextPage ?? !r.data.isEmpty
        return (r.data, hasNext)
    }

    private var authorParam: [String: String] = [:]

    /// Все тайтлы одного автора. Имя параметра фильтра сайт нигде не описывает,
    /// поэтому пробуем варианты (по id и по slug) и принимаем тот, что реально меняет выдачу.
    func byAuthor(_ id: Int, slug: String?, page: Int, site: LibSite, session: AccountSessionStamp) async throws -> (items: [Anime], hasNext: Bool) {
        func run(_ extra: [URLQueryItem]) async throws -> (items: [Anime], hasNext: Bool) {
            for withSite in [true, false] {
                try Task.checkCancellation()
                guard await AuthStore.shared.matches(session) else { throw CancellationError() }
                var q: [URLQueryItem] = [
                    .init(name: "page", value: String(page)),
                    .init(name: "sort_by", value: "rate_avg"),
                    .init(name: "sort_type", value: "desc")
                ] + extra
                if withSite { q.append(.init(name: "site_id[]", value: site.id)) }
                do {
                    let r = try await get(site.apiPath, query: q, as: Envelope<[Anime]>.self, site: site, authSnapshot: .captured(session.token))
                    try Task.checkCancellation()
                    guard await AuthStore.shared.matches(session) else { throw CancellationError() }
                    return (r.data, r.meta?.hasNextPage ?? !r.data.isEmpty)
                } catch APIError.http(let code, _) where (code == 422 || code == 400) && withSite {
                    continue
                }
            }
            throw APIError.badURL
        }
        // Настоящий запрос сайта: тайтлы автора = каталог с target_id и target_model=people.
        do {
            return try await run([.init(name: "target_id", value: String(id)),
                                  .init(name: "target_model", value: "people")])
        } catch APIError.http(let code, _) where [400, 404, 422].contains(code) {
        } catch APIError.badURL { }
        // Уже найденный параметр: имя и вид значения («id» или «slug»).
        if let known = authorParam[site.key] {
            let parts = known.split(separator: "|").map(String.init)
            let value = (parts.count > 1 && parts[1] == "slug") ? (slug ?? String(id)) : String(id)
            return try await run([.init(name: parts[0], value: value)])
        }
        let baseline = try await run([]).items.map { $0.id }
        let names = ["authors[]", "people[]", "author[]", "peoples[]", "persons[]", "authors", "people",
                     "author", "person", "artists[]", "creators[]", "staff[]", "people_id", "author_id"]
        var values: [(String, String)] = [("id", String(id))]
        if let sl = slug, !sl.isEmpty { values.append(("slug", sl)) }
        var log: [String] = []
        for (kind, value) in values {
            for name in names.prefix(8) {
                try Task.checkCancellation()
                do {
                    let r = try await run([.init(name: name, value: value)])
                    let ids = r.items.map { $0.id }
                    if !ids.isEmpty && ids != baseline {
                        authorParam[site.key] = "\(name)|\(kind)"
                        return r
                    }
                    log.append("\(name)=\(kind): \(ids.isEmpty ? "пусто" : "как в общем списке")")
                } catch APIError.http(let code, _) where [400, 404, 422].contains(code) {
                    log.append("\(name)=\(kind): \(code)")
                } catch APIError.badURL {
                    log.append("\(name)=\(kind): сбой")
                }
            }
        }
        // Запасной путь: страница автора сама может отдавать список его работ.
        let key = (slug?.isEmpty == false) ? slug! : String(id)
        var tryLog: [String] = []
        if page == 1 {
            let tail = site.apiPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            var tries: [(String, [URLQueryItem])] = [("/people/\(key)", [])]
            for f in ["titles", "manga", "anime", "ranobe", "works", "books", "comics", "projects"] {
                tries.append(("/people/\(key)", [.init(name: "fields[]", value: f)]))
            }
            for sub in ["titles", "works", tail, "books", "projects"] {
                tries.append(("/people/\(key)/\(sub)", []))
            }
            for (path, q) in tries.prefix(6) {
                try Task.checkCancellation()
                let label = path + (q.isEmpty ? "" : "?" + q.map { $0.name + "=" + ($0.value ?? "") }.joined(separator: "&"))
                do {
                    guard await AuthStore.shared.matches(session) else { throw CancellationError() }
                    let data = try await rawData(path, query: q, site: site, authSnapshot: .captured(session.token))
                    try Task.checkCancellation()
                    guard await AuthStore.shared.matches(session) else { throw CancellationError() }
                    guard let root = J.obj(data) else { tryLog.append("\(label): не JSON"); continue }
                    let found = titlesIn(root, site: site)
                    if !found.isEmpty { return (found, false) }
                    tryLog.append("\(label): ответ есть, тайтлов нет")
                } catch APIError.http(let code, _) where [400, 404, 422].contains(code) {
                    tryLog.append("\(label): HTTP \(code)")
                } catch APIError.badURL {
                    tryLog.append("\(label): сбой")
                }
            }
        }
        throw APIError.http(404, "Фильтр по автору не сработал (параметры каталога не меняют выдачу).\n"
                            + tryLog.joined(separator: "\n"))
    }

    /// Собирает тайтлы из любого ответа: объекты с id и slug_url (авторов, людей и команды пропускаем).
    private func titlesIn(_ root: Any, onlyAnime: Bool = false, site: LibSite = LibSite.current) -> [Anime] {
        var out: [Anime] = []
        var seen = Set<Int>()
        let siteKey = site.key
        func walk(_ v: Any) {
            if let d = v as? [String: Any] {
                let model = (d["model"] as? String)?.lowercased() ?? ""
                let isTitleLike = J.int(d["id"]) != nil && d["slug_url"] != nil
                    && !["people", "user", "team"].contains(model)
                let sameSite = !["anime", "manga", "ranobe", "hentai"].contains(model) || model == siteKey
                let wanted = onlyAnime ? (model == "anime" && isTitleLike) : sameSite
                if isTitleLike, wanted,
                   let data = try? JSONSerialization.data(withJSONObject: d),
                   let a = try? decoder.decode(Anime.self, from: data) {
                    if seen.insert(a.id).inserted { out.append(a) }
                    return
                }
                for x in d.values { walk(x) }
            } else if let arr = v as? [Any] {
                for x in arr { walk(x) }
            }
        }
        walk(root)
        return out
    }

    /// «Похожие» и «Связанное» для карточки тайтла (формат ответа разбираем мягко).
    func similarTitles(slug: String) async -> (similar: [Anime], related: [Anime], adapt: [Anime], note: String) {
        let base = LibSite.current.apiPath + "/" + slug
        var notes: [String] = []
        var lists: [[Anime]] = []
        var adapt: [Anime] = []
        for sub in ["similar", "relations"] {
            do {
                let data = try await rawData(base + "/" + sub)
                if let root = J.obj(data) {
                    lists.append(titlesIn(root).filter { $0.slugUrl != slug })
                    if sub == "relations", LibSite.current.isBook { adapt = titlesIn(root, onlyAnime: true) }
                } else {
                    lists.append([])
                    notes.append("\(sub): не JSON")
                }
            } catch {
                lists.append([])
                notes.append("\(sub): \(error.localizedDescription)")
            }
        }
        let sim = lists[0]
        let simIDs = Set(sim.map { $0.id })
        let rel = lists[1].filter { !simIDs.contains($0.id) }
        return (sim, rel, adapt, notes.joined(separator: "; "))
    }

    /// Constants are network-wide. Keep the site's declared membership rather than mixing formats.
    private struct ScopedConstant: Decodable {
        let item: NamedItem
        let sites: [Int]?
        private enum CodingKeys: String, CodingKey { case sites = "site_ids" }
        init(from decoder: Decoder) throws {
            item = try NamedItem(from: decoder)
            let c = try decoder.container(keyedBy: CodingKeys.self)
            sites = (try? c.decode([Int].self, forKey: .sites))
                ?? (try? c.decode([String].self, forKey: .sites)).map { $0.compactMap(Int.init) }
        }
    }

    func filterOptions(for site: LibSite) async -> FilterOptions {
        var o = FilterOptions()
        o.genres = await constantList("genres", keys: ["genres"], site: site)
        o.tags = await constantList("tags", keys: ["tags"], site: site)
        o.types = await constantList("types", keys: ["types", "type"], site: site)
        o.statuses = await constantList("status", keys: ["status", "statuses"], site: site)
        return o
    }

    private func constantList(_ field: String, keys: [String], site: LibSite) async -> [NamedItem] {
        let q = [URLQueryItem(name: "fields[]", value: field)]
        guard let dict = try? await get("/constants", query: q, as: Envelope<[String: [ScopedConstant]]>.self, site: site).data else {
            return []
        }
        let list = keys.compactMap { dict[$0] }.first ?? []
        var seen = Set<Int>()
        return list.compactMap { entry in
            guard let id = entry.item.id, !entry.item.title.isEmpty,
                  CatalogFilterPolicy.includesSite(entry.sites, siteID: Int(site.id) ?? -1),
                  seen.insert(id).inserted else { return nil }
            return entry.item
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// `site` — для фоновых задач (загрузки): запрос идёт к сайту задачи, даже если ты переключил вкладку.
    func rawData(_ path: String, query: [URLQueryItem] = [], token: String? = nil,
                 method: String = "GET", json: [String: Any]? = nil, site: LibSite? = nil, wifiOnly: Bool = false,
                 authSnapshot: LibraryAuthSnapshot = .current) async throws -> Data {
        guard var comps = URLComponents(string: apiURL + path) else { throw APIError.badURL }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw APIError.badURL }
        var req = URLRequest(url: url)
        req.allowsCellularAccess = !wifiOnly
        for (k, v) in headers(for: site ?? LibSite.current) { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        // у HentaiLib контент закрыт для гостей: отправляем токен вошедшего пользователя
        let auth = token ?? authSnapshot.resolve(Keychain.get("lib.token"))
        if let t = auth { req.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        req.httpMethod = method
        if let j = json {
            req.httpBody = try JSONSerialization.data(withJSONObject: j)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        var (data, resp) = try await send(req)
        if token == nil, auth != nil, let http = resp as? HTTPURLResponse, http.statusCode == 401 || http.statusCode == 403 {
            req.setValue(nil, forHTTPHeaderField: "Authorization")
            (data, resp) = try await send(req)
        }
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.http(http.statusCode, String(data: data.prefix(1500), encoding: .utf8) ?? "")
        }
        return data
    }

    func rawText(_ path: String, query: [URLQueryItem] = [], token: String? = nil) async -> String {
        guard var comps = URLComponents(string: apiURL + path) else { return "bad url" }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { return "bad url" }
        var req = URLRequest(url: url)
        for (k, v) in siteHeaders { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let t = token { req.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        do {
            let (data, resp) = try await send(req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            return "HTTP \(code)\n" + (String(data: data.prefix(1800), encoding: .utf8) ?? "")
        } catch {
            return "Ошибка: \(error.localizedDescription)"
        }
    }

    func details(slug: String) async throws -> Anime {
        let base = ["summary", "genres", "authors", "otherNames"]
        func query(_ f: [String]) -> [URLQueryItem] { f.map { URLQueryItem(name: "fields[]", value: $0) } }
        let path = LibSite.current.apiPath + "/" + slug
        do {
            return try await get(path, query: query(base + ["tags", "rate_avg"]), as: Envelope<Anime>.self).data
        } catch APIError.http(let code, _) where code == 400 || code == 422 { }
        do {
            return try await get(path, query: query(base + ["rate_avg"]), as: Envelope<Anime>.self).data
        } catch APIError.http(let code, _) where code == 400 || code == 422 {
            return try await get(path, query: query(base), as: Envelope<Anime>.self).data
        }
    }

    /// AnimeLib detail metadata is optional and does not change book detail requests.
    func animeTitleDetails(slug: String) async throws -> AnimeTitleDetail {
        let base = ["summary", "genres", "authors", "otherNames"]
        let extra = ["releaseDate", "time", "episodes_count", "episodesSchedule", "publisher"]
        let variants = [
            base + ["tags", "rate_avg", "country"] + extra,
            base + ["tags", "rate_avg"] + extra,
            base + ["rate_avg"] + extra,
            base + ["tags", "rate_avg"], base + ["rate_avg"], base
        ]
        for (i, fields) in variants.enumerated() {
            try Task.checkCancellation()
            do {
                return try await get("/anime/" + slug,
                                     query: fields.map { URLQueryItem(name: "fields[]", value: $0) },
                                     as: Envelope<AnimeTitleDetail>.self, site: .anime).data
            } catch APIError.http(let code, _) where (code == 400 || code == 422) && i + 1 < variants.count {
                continue
            }
        }
        throw APIError.badURL
    }

    /// Сколько серий/глав у тайтла и когда вышла последняя (если сайт сообщает дату).
    func updateInfo(slug: String?, site: LibSite, session: AccountSessionStamp) async -> (count: Int?, date: String?) {
        guard let slug, !slug.isEmpty, !Task.isCancelled, await AuthStore.shared.matches(session) else { return (nil, nil) }
        let path = site.apiPath + "/" + slug
        guard let data = try? await rawData(path, site: site, authSnapshot: .captured(session.token)),
              !Task.isCancelled, await AuthStore.shared.matches(session), let root = J.obj(data) else { return (nil, nil) }
        return FavUpdate.parse(root)
    }

    func episodes(animeID: Int) async throws -> [EpisodeShort] {
        let q = [URLQueryItem(name: "anime_id", value: String(animeID))]
        return try await get("/episodes", query: q, as: Envelope<[EpisodeShort]>.self).data
    }

    func episodeDetail(id: Int) async throws -> EpisodeDetail {
        try await get("/episodes/\(id)", as: Envelope<EpisodeDetail>.self).data
    }

    private func videoServers(session: AccountSessionStamp) async throws -> [VideoServer] {
        if let c = cachedServers, !c.isEmpty { return c }
        let q = [URLQueryItem(name: "fields[]", value: "videoServers")]
        let data = try await rawData("/constants", query: q, site: .anime, authSnapshot: .captured(session.token))
        try Task.checkCancellation()
        guard await AuthStore.shared.matches(session) else { throw CancellationError() }
        guard let root = J.obj(data) as? [String: Any] else { return [] }
        let d = (root["data"] as? [String: Any]) ?? root
        let arr = (d["videoServers"] as? [[String: Any]]) ?? []
        let list = arr.compactMap { e -> VideoServer? in
            guard let u = J.str(e["url"]) else { return nil }
            return VideoServer(id: J.str(e["id"]), label: J.str(e["label"]), url: u)
        }
        if !list.isEmpty { cachedServers = list }
        return list
    }

    func variants(episodeID: Int, session: AccountSessionStamp) async throws -> (variants: [PlayableVariant], note: String) {
        try Task.checkCancellation()
        guard await AuthStore.shared.matches(session) else { throw CancellationError() }
        async let dataTask = rawData("/episodes/\(episodeID)", token: session.token, site: .anime, authSnapshot: .captured(session.token))
        async let serversTask = videoServers(session: session)
        let data = try await dataTask
        let servers = (try? await serversTask) ?? []
        try Task.checkCancellation()
        guard await AuthStore.shared.matches(session) else { throw CancellationError() }
        let mainServer = servers.first { ($0.id ?? "").lowercased().contains("main") } ?? servers.first
        let base: String? = mainServer?.url
        let otherBases: [String] = servers.compactMap { $0.url }.filter { $0 != base }

        guard let root = J.obj(data) as? [String: Any] else { throw APIError.badURL }
        let d = (root["data"] as? [String: Any]) ?? root
        let players = (d["players"] as? [[String: Any]]) ?? []

        var native: [PlayableVariant] = []
        var web: [PlayableVariant] = []
        var seen: [String: Int] = [:]
        for p in players {
            let name = J.str(p["player"]) ?? ""
            seen[name, default: 0] += 1
            let team = J.str((p["team"] as? [String: Any])?["name"]) ?? "—"
            let tt = p["translation_type"] as? [String: Any]
            let kind = J.str(tt?["label"]) ?? J.str(tt?["title"]) ?? J.str(tt?["name"]) ?? ""
            let label = kind.isEmpty ? team : "\(team) (\(kind))"

            if name.lowercased() == "animelib" {
                guard let base = base else { continue }
                let video = p["video"] as? [String: Any]
                let list = (video?["quality"] as? [[String: Any]]) ?? []
                let sub: URL? = ((p["subtitles"] as? [[String: Any]])?.first).flatMap { J.str($0["src"]) }
                    .flatMap { URL(string: absolute($0, base: base)) }
                var options: [PlayableVariant] = []
                for q in list.sorted(by: { (J.int($0["quality"]) ?? 0) > (J.int($1["quality"]) ?? 0) }) {
                    guard let href = J.str(q["href"]), let url = URL(string: absolute(href, base: base)) else { continue }
                    let h = J.int(q["quality"]).map { "\($0)p" } ?? "—"
                    var opt = PlayableVariant(title: h, url: url, subtitle: sub)
                    opt.alts = otherBases.compactMap { URL(string: absolute(href, base: $0)) }
                    options.append(opt)
                }
                guard let best = options.first else { continue }
                var v = PlayableVariant(title: label, url: best.url, subtitle: sub)
                v.player = "Animelib"
                v.options = options
                native.append(v)
            } else if let src = J.str(p["src"]) {
                let full = src.hasPrefix("//") ? "https:" + src : src
                if let url = URL(string: full) {
                    let isK = full.contains("kodik")
                    var v = PlayableVariant(title: "\(label) · \(name.isEmpty ? "Плеер" : name)", url: url,
                                            subtitle: nil, isWeb: true, kodik: isK)
                    v.player = name.isEmpty ? "Плеер" : name
                    web.append(v)
                }
            }
        }

        var note = ""
        if native.isEmpty {
            let list = seen.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: ", ")
            if seen.keys.contains(where: { $0.lowercased() == "animelib" }) {
                note = base == nil
                    ? "Animelib: адрес видео-сервера не получен (в ответе: \(list))"
                    : "Animelib: в ответе есть плеер, но без ссылок на видео"
            } else {
                note = "Animelib: сервер не отдал этот плеер (в ответе: \(list.isEmpty ? "пусто" : list))"
            }
        }
        let result = native + web
        if result.isEmpty { throw APIError.noVideo }
        return (result, note)
    }

    private func absolute(_ href: String, base: String) -> String {
        if href.hasPrefix("http") { return href }
        if href.hasPrefix("//") { return "https:" + href }
        let b = base.hasSuffix("/") ? String(base.dropLast()) : base
        let h = href.hasPrefix("/") ? href : "/" + href
        return b + "/" + h
    }
}

enum Haptics {
    private static var on: Bool { Settings.bool("set.haptics", true) }
    static func tap() { if on { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func select() { if on { UISelectionFeedbackGenerator().selectionChanged() } }
    static func success() { if on { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
    static func bump() { if on { UIImpactFeedbackGenerator(style: .medium).impactOccurred() } }
    /// Мягкий удар заданной силы — для анимаций (смена платформы)
    static func soft(_ intensity: CGFloat = 0.7) {
        if on { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: intensity) }
    }
    static func rigid(_ intensity: CGFloat = 0.8) {
        if on { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: intensity) }
    }
}

/// Смена платформы. Поверх окна кладётся системный снимок экрана (только в памяти, никуда не сохраняется),
/// под ним приложение перестраивается, затем снимок растворяется, а по центру всплывает карточка с живой иконкой.
/// Всё рисуется прямо в окне — снимок встаёт пиксель в пиксель, без сдвигов. Всего ≈0,6 с.
@MainActor
final class PlatformSwitcher: ObservableObject {
    static let shared = PlatformSwitcher()
    struct Splash: Hashable { let id: String; let title: String; let site: String; let icon: String; let hex: String }
    @Published var splash: Splash?
    /// карточка на экране
    @Published var card = false
    /// иконка играет свою анимацию
    @Published var play = false
    /// карточка уходит
    @Published var leaving = false
    private var busy = false
    private var snap: UIView?
    private var host: UIViewController?

    /// Цвет раздела по умолчанию (свой выбор в настройках запоминается отдельно для каждого раздела)
    static func defaultHex(_ id: String) -> String {
        switch id {
        case "ranobe": return "5BD16A"
        case "manga": return "4F9DFF"
        case "hentai": return "FF6FA8"
        default: return Theme.defaultAccentHex
        }
    }

    static func applyAccent(_ hex: String, platform: String) {
        let ud = UserDefaults.standard
        ud.set(hex, forKey: "accent.hex.\(platform)")
        ud.set(hex, forKey: "accent.hex")
    }

    private func wait(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

    func switchTo(_ id: String, title: String, site: String, icon: String) {
        let ud = UserDefaults.standard
        let old = ud.string(forKey: "set.platform") ?? "anime"
        guard UniversalSearchPolicy.sites.contains(id), old != id, !busy else { return }
        busy = true
        // запоминаем цвет уходящего раздела и берём цвет нового
        let curHex = ud.string(forKey: "accent.hex") ?? Theme.defaultAccentHex
        ud.set(curHex, forKey: "accent.hex.\(old)")
        let newHex = ud.string(forKey: "accent.hex.\(id)") ?? Self.defaultHex(id)
        Haptics.soft(0.5)

        // Respect system Reduce Motion.
        if UIAccessibility.isReduceMotionEnabled {
            Self.applyAccent(newHex, platform: id)
            ud.set(id, forKey: "set.platform")
            busy = false
            return
        }

        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        // 1. снимок экрана как он есть — системный, ровно на своё место
        if let w = window, let v = w.snapshotView(afterScreenUpdates: false) {
            v.frame = w.bounds
            v.isUserInteractionEnabled = true   // нажатия во время перехода не проходят
            w.addSubview(v)
            snap = v
        }
        // 2. приложение перестраивается сразу, под снимком — пока ничего не анимируется, рывков нет
        Self.applyAccent(newHex, platform: id)
        ud.set(id, forKey: "set.platform")

        // 3. карточка — отдельным слоем поверх снимка
        play = false; leaving = false; card = false
        splash = Splash(id: id, title: title, site: site, icon: icon, hex: newHex)
        if let w = window {
            let h = UIHostingController(rootView: PlatformCardOverlay())
            h.view.backgroundColor = .clear
            h.view.frame = w.bounds
            h.view.isUserInteractionEnabled = false
            w.addSubview(h.view)
            host = h
        }

        Task { @MainActor in
            // даём приложению дорисоваться под снимком
            await wait(30)
            withAnimation(.spring(response: 0.22, dampingFraction: 0.74)) { card = true }
            await wait(50)
            play = true
            await wait(70)
            // старый экран растворяется в новый (анимация системы, не грузит приложение)
            if let v = snap {
                UIView.animate(withDuration: 0.26, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                    v.alpha = 0
                } completion: { _ in v.removeFromSuperview() }
                snap = nil
            }
            await wait(110)
            Haptics.rigid(0.75)   // иконка «встала на место»
            await wait(190)
            withAnimation(.easeIn(duration: 0.15)) { leaving = true }
            await wait(170)
            host?.view.removeFromSuperview()
            host = nil
            splash = nil; card = false; play = false; leaving = false
            busy = false
        }
    }
}

/// Карточка смены платформы: стекло с живой иконкой и мягким свечением цвета раздела
struct PlatformCardOverlay: View {
    @ObservedObject var sw = PlatformSwitcher.shared

    var body: some View {
        ZStack {
            if let sp = sw.splash {
                let c = Color(hex: sp.hex)
                let on = sw.card && !sw.leaving
                RadialGradient(colors: [c.opacity(0.36), c.opacity(0.1), .clear], center: .center, startRadius: 20, endRadius: 250)
                    .opacity(on ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: on)
                VStack(spacing: 14) {
                    LivePlatformIcon(id: sp.id, icon: sp.icon, color: c, play: sw.play)
                        .id(sp)
                    VStack(spacing: 3) {
                        Text(sp.title).font(.title2.bold()).foregroundStyle(.primary)
                        Text(sp.site).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 220, height: 220)
                .glassShape(RoundedRectangle(cornerRadius: 46, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 46, style: .continuous).stroke(Color.white.opacity(0.25), lineWidth: 0.6))
                .shadow(color: .black.opacity(0.22), radius: 26, y: 12)
                .scaleEffect(sw.play && !sw.leaving ? 1.03 : 1)
                .animation(.easeInOut(duration: 0.3), value: sw.play)
                .scaleEffect(sw.card ? (sw.leaving ? 0.9 : 1) : 0.6)
                .opacity(on ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}

/// Иконка раздела со своей короткой анимацией (запускается, когда карточка уже видна)
struct LivePlatformIcon: View {
    let id: String
    let icon: String
    let color: Color
    let play: Bool
    @State private var flicker = false

    var body: some View {
        ZStack {
            // две волны от иконки
            ForEach(0..<2) { i in
                Circle()
                    .stroke(color.opacity(0.55), lineWidth: 2.5)
                    .scaleEffect(play ? 1.9 : 0.9)
                    .opacity(play ? 0 : 0.85)
                    .animation(.easeOut(duration: 0.55).delay(Double(i) * 0.14), value: play)
            }
            Circle()
                .fill(LinearGradient(colors: [color, Color(uiColor: Theme.mix(UIColor(color), .black, 0.3))],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: color.opacity(0.55), radius: 14, y: 6)
                .scaleEffect(play ? 1 : 0.82)
                .animation(.spring(response: 0.3, dampingFraction: 0.55), value: play)
            symbol
        }
        .frame(width: 100, height: 100)
        .onChange(of: play) { on in
            if on && id == "hentai" {
                withAnimation(.easeInOut(duration: 0.1).repeatCount(5, autoreverses: true).delay(0.12)) { flicker = true }
            }
        }
    }

    @ViewBuilder private var symbol: some View {
        switch id {
        case "manga":
            // книжки падают на полку по одной
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(.white)
                        .frame(width: i == 1 ? 12 : 10, height: [34, 42, 36][i])
                        .rotationEffect(.degrees(i == 2 ? 10 : 0), anchor: .bottomLeading)
                        .offset(y: play ? 0 : -56)
                        .opacity(play ? 1 : 0)
                        .animation(.spring(response: 0.26, dampingFraction: 0.6).delay(Double(i) * 0.07), value: play)
                }
            }
            .offset(y: 2)
        case "ranobe":
            // книга перелистывается целиком
            Image(systemName: icon).font(.system(size: 42, weight: .semibold)).foregroundStyle(.white)
                .rotation3DEffect(.degrees(play ? 0 : -180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .animation(.spring(response: 0.42, dampingFraction: 0.7), value: play)
        case "hentai":
            // огонёк вспыхивает и колышется
            Image(systemName: icon).font(.system(size: 42, weight: .semibold)).foregroundStyle(.white)
                .scaleEffect(x: flicker ? 0.9 : 1, y: flicker ? 1.12 : 1, anchor: .bottom)
                .rotationEffect(.degrees(flicker ? 6 : -4), anchor: .bottom)
                .scaleEffect(play ? 1 : 0.3, anchor: .bottom)
                .animation(.spring(response: 0.3, dampingFraction: 0.45), value: play)
        default:
            // ▶ «нажимается»
            Image(systemName: icon).font(.system(size: 42, weight: .semibold)).foregroundStyle(.white)
                .scaleEffect(play ? 1 : 1.7)
                .opacity(play ? 1 : 0)
                .animation(.spring(response: 0.3, dampingFraction: 0.5), value: play)
        }
    }
}

/// Адрес тайтла на сайте (для «Поделиться»).
func titleURL(_ a: Anime) -> URL? {
    guard let slug = a.slugUrl else { return nil }
    switch LibSite.current.key {
    case "ranobe": return URL(string: "https://ranobelib.me/ru/book/\(slug)")
    case "manga": return URL(string: "https://mangalib.me/ru/manga/\(slug)")
    case "hentai": return URL(string: "https://kz.hentailib.me/ru/manga/\(slug)")
    default: return URL(string: "https://animelib.org/ru/anime/\(slug)")
    }
}

struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let reduced = reduceMotion
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduced ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == PressableStyle {
    static var pressable: PressableStyle { PressableStyle() }
}

// MARK: - Images (с заголовком Referer)
final class ImageCache {
    static let shared: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 260 * 1024 * 1024
        c.countLimit = 500
        return c
    }()

    static func key(_ url: URL, _ px: CGFloat) -> NSString { "\(url.absoluteString)#\(Int(px))" as NSString }

    static func store(_ img: UIImage, _ key: NSString) {
        let cost = Int(img.size.width * img.scale * img.size.height * img.scale * 4)
        shared.setObject(img, forKey: key, cost: cost)
    }
}

/// Загрузка картинок: общий дисковый кэш, один запрос на один адрес,
/// декодирование и уменьшение вне главного потока.
actor ImageLoader {
    static let shared = ImageLoader()
    private let session: URLSession
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = ImageLoader.diskCache
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.timeoutIntervalForRequest = 20
        session = URLSession(configuration: cfg)
    }

    func clearDisk() { session.configuration.urlCache?.removeAllCachedResponses() }

    /// Дисковый кэш обложек (до 500 МБ).
    nonisolated static let diskCache = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 500 * 1024 * 1024, diskPath: "hehe-images")

    /// Сколько занимают оба временных кэша картинок: обложки и просмотренные страницы манги (не скачанные главы).
    nonisolated static var cachesBytes: Int { diskCache.currentDiskUsage + MangaImageStore.diskCache.currentDiskUsage }

    /// Очищает оба кэша картинок: в памяти и на диске. Скачанные главы не трогаются.
    nonisolated static func clearAllCaches() {
        ImageCache.shared.removeAllObjects()
        ReaderPageCache.clear()
        diskCache.removeAllCachedResponses()
        MangaImageStore.diskCache.removeAllCachedResponses()
    }

    func image(_ url: URL, referer: String, maxPixel: CGFloat, background: Bool = false) async -> UIImage? {
        let key = "\(url.absoluteString)#\(Int(maxPixel))"
        if let t = inflight[key] { return await t.value }
        let session = self.session
        let t = Task.detached(priority: .userInitiated) { () -> UIImage? in
            for attempt in 0..<3 {
                if Task.isCancelled { return nil }
                var req = URLRequest(url: url)
                req.setValue(referer, forHTTPHeaderField: "Referer")
                req.setValue("image/*", forHTTPHeaderField: "Accept")
                if let (data, resp) = try? await RequestGate.engine.data(for: req, session: session, background: background, coalesce: true) {
                    if (resp as? HTTPURLResponse)?.statusCode == 429 { return nil }
                    if (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
                   let img = ImageLoader.downsample(data, maxPixel: maxPixel) {
                    return img
                    }
                }
                try? await Task.sleep(nanoseconds: UInt64(500_000_000 * (attempt + 1)))
            }
            return nil
        }
        inflight[key] = t
        let r = await t.value
        inflight[key] = nil
        return r
    }

    /// Для страниц манги: уменьшаем по ширине (не больше width пикселей), а длинным лентам разрешаем большую высоту.
    nonisolated static func downsampleWidth(_ data: Data, width: CGFloat, maxSide: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        guard let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let pw = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let ph = props[kCGImagePropertyPixelHeight] as? CGFloat, pw > 0, ph > 0 else {
            return downsample(data, maxPixel: 4096)
        }
        // Обычные страницы держим крупнее, чтобы при зуме не мылились; длинные ленты — как было.
        let target = ph / pw <= 2.2 ? width * 1.7 : width
        let scale = min(1, target / pw)
        let side = min(max(pw, ph) * scale, maxSide)
        return downsample(data, maxPixel: max(side, 64))
    }

    nonisolated static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, srcOpts) else { return nil }
        let opts = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts) else { return nil }
        return UIImage(cgImage: cg)
    }
}

extension ImageLoader {
    /// Заранее подгружает обложки, которые ещё не показаны на экране.
    nonisolated static func prefetch(_ urls: [URL], maxPixel: CGFloat = 480) {
        let list = Array(urls.prefix(12))
        guard !list.isEmpty else { return }
        let referer = LibSite.current.referer
        Task.detached(priority: .utility) {
            var start = 0
            while start < list.count {
                let chunk = Array(list[start..<min(start + 4, list.count)])
                start += 4
                await withTaskGroup(of: Void.self) { group in
                    for u in chunk {
                        group.addTask {
                            let key = ImageCache.key(u, maxPixel)
                            if ImageCache.shared.object(forKey: key) != nil { return }
                            if let img = await ImageLoader.shared.image(u, referer: referer, maxPixel: maxPixel, background: true) {
                                ImageCache.store(img, key)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Анимированные картинки (GIF, WebP, APNG)
enum AnimatedLoader {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.totalCostLimit = 60_000_000
        return c
    }()

    static func cached(_ url: URL, _ px: CGFloat) -> UIImage? {
        cache.object(forKey: "\(url.absoluteString)#\(Int(px))" as NSString)
    }

    static func load(_ url: URL, maxPixel: CGFloat, referer: String) async -> UIImage? {
        let key = "\(url.absoluteString)#\(Int(maxPixel))" as NSString
        if let c = cache.object(forKey: key) { return c }
        let img = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            var req = URLRequest(url: url)
            req.setValue(referer, forHTTPHeaderField: "Referer")
            req.setValue("image/*", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await RequestGate.engine.data(for: req, session: .shared),
                  (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true
            else { return nil }
            return AnimatedLoader.decode(data, maxPixel: maxPixel)
        }.value
        if let img {
            let frames = max(1, img.images?.count ?? 1)
            cache.setObject(img, forKey: key, cost: Int(img.size.width * img.size.height * 4) * frames)
        }
        return img
    }

    nonisolated static func decode(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let n = CGImageSourceGetCount(src)
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        if n <= 1 {
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return UIImage(cgImage: cg)
        }
        // Ключи ImageIO для GIF, WebP и APNG записаны строками: так они есть во всех версиях SDK.
        let dicts = ["{GIF}", "{WebP}", "{PNG}"]
        func delay(_ i: Int) -> Double {
            guard let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [String: Any] else { return 0.1 }
            for name in dicts {
                if let d = props[name] as? [String: Any] {
                    let v = (d["UnclampedDelayTime"] as? Double) ?? (d["DelayTime"] as? Double) ?? 0
                    if v > 0 || d["DelayTime"] != nil || d["UnclampedDelayTime"] != nil {
                        return v < 0.02 ? 0.1 : v
                    }
                }
            }
            return 0.1
        }
        // Слишком длинные анимации прореживаем, чтобы не съесть память.
        let step = Int((Double(n) / 90).rounded(.up))
        var frames: [UIImage] = []
        var total = 0.0
        var i = 0
        while i < n {
            if let cg = CGImageSourceCreateThumbnailAtIndex(src, i, opts as CFDictionary) {
                frames.append(UIImage(cgImage: cg))
            }
            for j in i..<min(i + step, n) { total += delay(j) }
            i += step
        }
        if frames.isEmpty { return nil }
        if frames.count == 1 { return frames[0] }
        return UIImage.animatedImage(with: frames, duration: max(total, 0.4))
    }
}

struct AnimatedImageView: UIViewRepresentable {
    let image: UIImage
    var fit = false

    func makeUIView(context: Context) -> UIImageView {
        let v = UIImageView()
        v.contentMode = fit ? .scaleAspectFit : .scaleAspectFill
        v.clipsToBounds = true
        v.setContentHuggingPriority(.defaultLow, for: .horizontal)
        v.setContentHuggingPriority(.defaultLow, for: .vertical)
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        v.image = image
        return v
    }

    func updateUIView(_ v: UIImageView, context: Context) {
        if v.image !== image { v.image = image }
    }
}

/// Как RemoteImage, но GIF и другие анимации воспроизводятся.
struct AnimatedRemoteImage: View {
    let url: URL?
    var maxPixel: CGFloat = 400
    /// Показать целиком (без обрезки), для просмотра на весь экран
    var fit = false
    @State private var image: UIImage?

    var body: some View {
        Rectangle().fill(fit ? AnyShapeStyle(Color.clear) : AnyShapeStyle(.quaternary))
            .overlay {
                if let image { AnimatedImageView(image: image, fit: fit).transition(.opacity) }
            }
            .clipped()
            .task(id: url) {
                guard !Task.isCancelled else { return }
                guard let url else { image = nil; return }
                if let c = AnimatedLoader.cached(url, maxPixel) { image = c; return }
                image = nil
                if let img = await AnimatedLoader.load(url, maxPixel: maxPixel, referer: LibSite.current.referer), !Task.isCancelled {
                    withAnimation(.easeOut(duration: 0.25)) { image = img }
                }
            }
    }
}

struct RemoteImage: View {
    let url: URL?
    var maxPixel: CGFloat = 480
    var sourceReferer: String? = nil
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Rectangle().fill(.quaternary)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().transition(.opacity).allowsHitTesting(false)
                } else if failed {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: url) { await load() }
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        guard let url else { image = nil; failed = true; return }
        if url.isFileURL {
            // Скачанная обложка: читаем и уменьшаем в фоне, а не целиком на главном потоке.
            let key = ImageCache.key(url, maxPixel)
            if let cached = ImageCache.shared.object(forKey: key) { image = cached; failed = false; return }
            image = nil
            failed = false
            let px = maxPixel
            let img = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let d = try? Data(contentsOf: url) else { return nil }
                return ImageLoader.downsample(d, maxPixel: px)
            }.value
            guard !Task.isCancelled else { return }
            if let img { ImageCache.store(img, key); image = img } else { failed = true }
            return
        }
        let key = ImageCache.key(url, maxPixel)
        if let cached = ImageCache.shared.object(forKey: key) { image = cached; failed = false; return }
        image = nil
        failed = false
        if let img = await ImageLoader.shared.image(url, referer: sourceReferer ?? LibSite.current.referer, maxPixel: maxPixel) {
            ImageCache.store(img, key)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { image = img }
        } else if !Task.isCancelled {
            failed = true
        }
    }
}

// MARK: - Favorites
@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore(key: "favorites.v1")
    static let novels = FavoritesStore(key: "favorites.novels.v1")
    static let manga = FavoritesStore(key: "favorites.manga.v1")
    static let hentai = FavoritesStore(key: "favorites.hentai.v1")
    static var current: FavoritesStore { store(for: LibSite.current) }

    static func store(for site: LibSite) -> FavoritesStore {
        if site.isHentai { return hentai }
        return site.isManga ? manga : (site.isRanobe ? novels : shared)
    }
    @Published private(set) var items: [Anime] = []
    private let key: String

    init(key: String) {
        self.key = key
        if let d = UserDefaults.standard.data(forKey: key),
           let a = try? JSONDecoder().decode([Anime].self, from: d) {
            items = a
        }
    }

    func contains(_ a: Anime) -> Bool { items.contains { $0.id == a.id } }

    /// Тайтлы из списков на сайте: новые добавляются в конец, а те, что раньше пришли с сайта
    /// и оттуда убраны, — убираются и здесь. Добавленное только в приложении не трогаем.
    func mergeFromSite(_ list: [Anime], siteKey: String) {
        let idsKey = "sitelists.ids.\(siteKey)"
        let before = Set((UserDefaults.standard.array(forKey: idsKey) as? [Int]) ?? [])
        let now = Set(list.map { $0.id })
        var out = items.filter { !(before.contains($0.id) && !now.contains($0.id)) }
        var have = Set(out.map { $0.id })
        for a in list where have.insert(a.id).inserted { out.append(a) }
        if out.map({ $0.id }) != items.map({ $0.id }) {
            items = out
            if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
        }
        UserDefaults.standard.set(Array(now), forKey: idsKey)
    }

    func clear() {
        items = []
        UserDefaults.standard.removeObject(forKey: key)
    }

    func toggle(_ a: Anime) {
        Haptics.tap()
        if let i = items.firstIndex(where: { $0.id == a.id }) {
            items.remove(at: i)
        } else {
            items.insert(a, at: 0)
        }
        if let d = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }
}

// MARK: - Списки избранного: статусы, сортировка, «Продолжить»
/// Свои названия для папок избранного («Читаю», «В планах»…): хранятся отдельно, уходят в бэкап.
enum FavNames {
    private static let key = "fav.names.v1"
    private static var cache: [String: String]?
    private static func all() -> [String: String] {
        if let c = cache { return c }
        var v: [String: String] = [:]
        if let d = UserDefaults.standard.string(forKey: key)?.data(using: .utf8),
           let dec = try? JSONDecoder().decode([String: String].self, from: d) { v = dec }
        cache = v
        return v
    }
    private static func k(_ st: ListStatus, _ book: Bool) -> String { st.rawValue + (book ? ".b" : ".a") }
    static func get(_ st: ListStatus, book: Bool) -> String? {
        let v = all()[k(st, book)]
        return (v?.isEmpty ?? true) ? nil : v
    }
    static func set(_ st: ListStatus, book: Bool, _ name: String?) {
        var v = all()
        let t = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if t.isEmpty { v.removeValue(forKey: k(st, book)) } else { v[k(st, book)] = String(t.prefix(24)) }
        cache = v
        if let d = try? JSONEncoder().encode(v), let str = String(data: d, encoding: .utf8) {
            UserDefaults.standard.set(str, forKey: key)
        }
    }
}

/// Главный цвет обложки: фон страницы и карточек слегка подкрашивается им.
enum CoverTint {
    @MainActor private static var cache: [String: Color] = [:]

    @MainActor
    static func color(_ url: URL?) async -> Color? {
        guard let url else { return nil }
        if let c = cache[url.absoluteString] { return c }
        guard let img = await ImageLoader.shared.image(url, referer: LibSite.current.referer, maxPixel: 40),
              let cg = img.cgImage else { return nil }
        let w = 8, h = 8
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        for i in 0..<(w * h) {
            let rr = Double(px[i * 4]) / 255, gg = Double(px[i * 4 + 1]) / 255, bb = Double(px[i * 4 + 2]) / 255
            let mx = max(rr, gg, bb), mn = min(rr, gg, bb)
            let wgt = 0.15 + (mx - mn) * 2          // яркие, цветные пиксели весомее серых
            r += rr * wgt; g += gg * wgt; b += bb * wgt; n += wgt
        }
        guard n > 0 else { return nil }
        var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, al: CGFloat = 0
        UIColor(red: r / n, green: g / n, blue: b / n, alpha: 1).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &al)
        let c = Color(hue: Double(hue), saturation: Double(min(1, max(sat, 0.4) * 1.15)), brightness: Double(min(0.85, max(bri, 0.55))))
        cache[url.absoluteString] = c
        return c
    }
}

struct CoverTintLayer: View {
    let url: URL?
    var strength: Double = 0.5
    var horizontal = false
    @State private var color: Color?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        // в светлой теме цвет обложки сильно разбавляется белым (светлота ~90%) — только лёгкий оттенок, без мути
        let base = color ?? .clear
        let c = scheme == .dark || color == nil ? base : Color(uiColor: Theme.mix(UIColor(base), .white, 0.72))
        LinearGradient(colors: [c.opacity(strength), c.opacity(0)],
                       startPoint: horizontal ? .leading : .top, endPoint: horizontal ? .trailing : .bottom)
            .opacity(color == nil ? 0 : 1)
            .animation(.easeOut(duration: 0.6), value: color != nil)
            .allowsHitTesting(false)
            .task(id: url) { color = await CoverTint.color(url) }
    }
}

enum ListStatus: String, CaseIterable, Codable {
    case active, planned, done, dropped

    func title(book: Bool) -> String {
        if let custom = FavNames.get(self, book: book) { return custom }
        return defaultTitle(book: book)
    }

    func defaultTitle(book: Bool) -> String {
        switch self {
        case .active: return book ? "Читаю" : "Смотрю"
        case .planned: return "В планах"
        case .done: return book ? "Прочитано" : "Просмотрено"
        case .dropped: return "Брошено"
        }
    }

    /// Единый значок статуса для всех экранов: «Читаю» — открытая книга, «Смотрю» — глаз, «В планах» — календарь,
    /// «Прочитано/Просмотрено» — галочка, «Брошено» — крестик. Закладка — только у своих списков.
    func icon(book: Bool) -> String {
        switch self {
        case .active: return book ? "book.fill" : "eye.fill"
        case .planned: return "calendar"
        case .done: return "checkmark.circle.fill"
        case .dropped: return "xmark.circle.fill"
        }
    }

    /// Значок для маленькой круглой метки на обложке (без своего круга — круг рисует метка)
    func badgeIcon(book: Bool) -> String {
        switch self {
        case .active: return book ? "book.fill" : "eye.fill"
        case .planned: return "calendar"
        case .done: return "checkmark"
        case .dropped: return "xmark"
        }
    }

    /// Статус по названию папки сайта («Читаю», «В планах»…) — чтобы и в профиле были те же значки и цвета
    static func fromFolderName(_ name: String) -> ListStatus? {
        let n = name.lowercased()
        if n.contains("смотрю") || n.contains("читаю") { return .active }
        if n.contains("план") { return .planned }
        if n.contains("просмотр") || n.contains("прочитан") { return .done }
        if n.contains("брош") { return .dropped }
        return nil
    }

    /// Цвета статусов в одной палитре: «в процессе» — акцент, остальные — мягкие соседние тона.
    var color: Color {
        switch self {
        case .active: return Color(red: 0.25, green: 0.80, blue: 0.48)
        case .planned: return Color(red: 1.0, green: 0.70, blue: 0.30)
        case .done: return Color(red: 0.35, green: 0.62, blue: 1.0)
        case .dropped: return Color(red: 1.0, green: 0.40, blue: 0.48)
        }
    }
}

enum FavSort: String, CaseIterable {
    case added, updated, opened, title, rating, personalRating

    var title: String {
        switch self {
        case .added: return "По добавлению"
        case .updated: return "По обновлению (новые серии и главы)"
        case .opened: return "Недавно открытые"
        case .title: return "По названию"
        case .rating: return "По рейтингу"
        case .personalRating: return "По личной оценке"
        }
    }
}

struct FavMeta: Codable {
    var status: String?
    /// Статус по спискам сайта при прошлой синхронизации: меняем свой, только когда на сайте он сменился
    var site: String?
    var count: Int?
    var release: Date?
    var changed: Date?
    var checked: Date?
    var seen: Int?
}

enum FavUpdate {
    /// Достаёт из ответа сайта число серий/глав и дату последнего выхода (поля ищем по смыслу имени).
    static func parse(_ root: Any) -> (count: Int?, date: String?) {
        var count: Int?
        var date: String?
        func walk(_ v: Any, _ depth: Int) {
            guard depth < 3 else { return }
            if let o = v as? [String: Any] {
                for (k, x) in o {
                    let lk = k.lowercased()
                    if count == nil, ["episodes_count", "chapters_count", "items_count"].contains(lk), let n = J.int(x) {
                        count = n
                    }
                    if date == nil, lk.contains("last"), lk.contains("episode") || lk.contains("chapter"),
                       let str = x as? String, str.count >= 10, str.first?.isNumber == true {
                        date = str
                    }
                    if x is [String: Any] || x is [Any] { walk(x, depth + 1) }
                }
            } else if let arr = v as? [Any] {
                for x in arr.prefix(5) { walk(x, depth + 1) }
            }
        }
        walk(root, 0)
        return (count, date)
    }
}

private func makeLibFmt(_ pattern: String) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = pattern
    return f
}
private let libLongFmt = makeLibFmt("yyyy-MM-dd HH:mm:ss")
private let libShortFmt = makeLibFmt("yyyy-MM-dd")

func parseLibDate(_ s: String) -> Date? {
    let t = s.replacingOccurrences(of: "T", with: " ")
    let long = t.count >= 19
    let f = long ? libLongFmt : libShortFmt
    return f.date(from: String(t.prefix(long ? 19 : 10)))
}

@MainActor
final class FavMetaStore: ObservableObject {
    static let shared = FavMetaStore()
    @Published private(set) var items: [String: FavMeta] = [:]
    private let key = "favmeta.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([String: FavMeta].self, from: d) { items = v }
    }

    static func key(_ a: Anime, site: LibSite = LibSite.current) -> String { "\(site.key)-\(a.id)" }

    func status(_ a: Anime, site: LibSite = LibSite.current) -> ListStatus? {
        items[Self.key(a, site: site)]?.status.flatMap { ListStatus(rawValue: $0) }
    }

    func setStatus(_ a: Anime, _ s: ListStatus?) {
        var m = items[Self.key(a)] ?? FavMeta()
        m.status = s?.rawValue
        items[Self.key(a)] = m
        save()
    }

    func setStatuses(_ list: [Anime], _ status: ListStatus?, site: LibSite) {
        var updated = items
        for anime in list {
            let key = "\(site.key)-\(anime.id)"
            var m = updated[key] ?? FavMeta()
            m.status = status?.rawValue
            updated[key] = m
        }
        items = updated
        save()
    }

    func applySiteStatuses(_ list: [(Anime, ListStatus?)], site: String) {
        var all = items
        var changed = false
        for (a, st) in list {
            let k = "\(site)-\(a.id)"
            var m = all[k] ?? FavMeta()
            let s = st?.rawValue
            guard m.site != s else { continue }
            if let s { m.status = s }
            m.site = s
            all[k] = m
            changed = true
        }
        if changed { items = all; save() }
    }

    func updateDate(_ a: Anime) -> Date? {
        guard let m = items[Self.key(a)] else { return nil }
        return m.release ?? m.changed
    }

    /// Сколько серий или глав вышло с тех пор, как ты в последний раз заглядывал в тайтл.
    func newCount(_ a: Anime) -> Int {
        guard let m = items[Self.key(a)], let c = m.count, let s = m.seen else { return 0 }
        return max(0, c - s)
    }

    func totalNew(_ list: [Anime]) -> Int { list.filter { newCount($0) > 0 }.count }

    func markSeen(_ a: Anime) {
        let k = Self.key(a)
        guard var m = items[k], let c = m.count, m.seen != c else { return }
        m.seen = c
        items[k] = m
        save()
    }

    func markAllSeen(_ list: [Anime]) {
        for a in list {
            let k = Self.key(a)
            if var m = items[k], let c = m.count { m.seen = c; items[k] = m }
        }
        UserDefaults.standard.set(Date(), forKey: "new.lastVisit")
        save()
    }

    func needsCheck(_ a: Anime, site: LibSite = LibSite.current) -> Bool {
        guard let c = items[Self.key(a, site: site)]?.checked else { return true }
        return Date().timeIntervalSince(c) > 1800
    }

    func apply(_ a: Anime, count: Int?, date: String?) {
        applyBatch([(a, count, date)])
    }

    /// Применяет сразу пачку результатов: одна запись на диск и одна перерисовка вместо десятков.
    func applyBatch(_ results: [(Anime, Int?, String?)], site: LibSite = LibSite.current) {
        let valid = results.filter { $0.1 != nil || $0.2 != nil }
        guard !valid.isEmpty else { return }
        var all = items
        for (a, count, date) in valid {
            let key = Self.key(a, site: site)
            var m = all[key] ?? FavMeta()
            if m.seen == nil, let n = count { m.seen = m.count ?? n }
            if let old = m.count, let n = count, n > old { m.changed = Date() }
            if let n = count { m.count = n }
            if let d = date, let parsed = parseLibDate(d) { m.release = parsed }
            m.checked = Date()
            all[key] = m
        }
        items = all
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

/// Статистика по жанрам из профиля на сайте (`/user/{id}/stats`) — отдельно для каждой платформы.
@MainActor
final class UserGenreStats: ObservableObject {
    static let shared = UserGenreStats()
    struct Genre: Codable, Hashable {
        let name: String
        let count: Int
        var id: Int?
    }
    @Published private(set) var version = 0
    /// Сырой ответ, если разобрать не получилось (покажем, чтобы прислать разработчику)
    @Published private(set) var debug: [String: String] = [:]
    private var cache: [String: [Genre]] = [:]
    private var loadedAt: [String: Date] = [:]

    private func key(_ s: String) -> String { "userstats.genres.\(s)" }

    func genres(_ site: String = LibSite.current.key) -> [Genre] {
        if let c = cache[site] { return c }
        var v: [Genre] = []
        if let d = UserDefaults.standard.data(forKey: key(site)),
           let dec = try? JSONDecoder().decode([Genre].self, from: d) { v = dec }
        cache[site] = v
        return v
    }

    func load(userID: Int, token: String) async {
        let site = LibSite.current.key
        if let t = loadedAt[site], Date().timeIntervalSince(t) < 1800 { return }
        loadedAt[site] = Date()
        guard let data = try? await RequestGate.inBackground({
                  try await AnimelibAPI.shared.rawData("/user/\(userID)/stats", token: token)
              }),
              let root = J.obj(data) else { loadedAt[site] = nil; return }
        guard LibSite.current.key == site else { return }
        let list = Self.parse(root)
        if list.isEmpty {
            debug[site] = String((String(data: data, encoding: .utf8) ?? "").prefix(700))
        } else {
            debug[site] = nil
            cache[site] = list
            if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key(site)) }
        }
        version += 1
    }

    /// Ищем в ответе список «название — число»; список под ключом с «genre» важнее остальных.
    static func parse(_ root: Any) -> [Genre] {
        let nameKeys = ["rus_name", "name", "title", "label"]
        let countKeys = ["count", "value", "total", "cnt", "items_count", "chapters_count", "titles_count", "amount"]
        func item(_ d: [String: Any]) -> Genre? {
            var src = d
            for k in ["genre", "item", "model"] { if let sub = d[k] as? [String: Any] { src.merge(sub) { a, _ in a } } }
            guard let name = nameKeys.lazy.compactMap({ J.str(src[$0]) }).first(where: { !$0.isEmpty }),
                  let n = countKeys.lazy.compactMap({ J.int(d[$0]) ?? J.int(src[$0]) }).first else { return nil }
            return Genre(name: name, count: n, id: J.int(src["id"]))
        }
        var best: (score: Int, list: [Genre]) = (0, [])
        func walk(_ v: Any, _ path: String, _ depth: Int) {
            guard depth < 6 else { return }
            if let arr = v as? [[String: Any]], !arr.isEmpty {
                let got = arr.compactMap(item)
                if got.count >= max(2, arr.count / 2) {
                    let score = got.count + (path.contains("genre") ? 1000 : 0) - (path.contains("tag") ? 500 : 0)
                    if score > best.score { best = (score, got) }
                }
                for x in arr.prefix(3) { walk(x, path, depth + 1) }
            } else if let o = v as? [String: Any] {
                // вид «{"Романтика": 383, …}» под ключом с genre
                if path.contains("genre") {
                    let pairs = o.compactMap { k, x -> Genre? in J.int(x).map { Genre(name: k, count: $0) } }
                    if pairs.count >= 2, pairs.count + 900 > best.score { best = (pairs.count + 900, pairs) }
                }
                for (k, x) in o { walk(x, path + "/" + k.lowercased(), depth + 1) }
            }
        }
        walk(root, "", 0)
        return best.list.filter { $0.count > 0 }.sorted { $0.count > $1.count }
    }
}

/// Свои папки на сайте («Любимые», «Геншин»…) и какие тайтлы в них лежат — для чипов в «Избранном» и подборок в профиле.
@MainActor
final class SiteFolders: ObservableObject {
    static let shared = SiteFolders()
    struct Folder: Codable, Identifiable, Equatable {
        let id: Int
        let name: String
        var ids: [Int]
    }
    /// Меняется при каждой записи — чтобы экраны перерисовались
    @Published private(set) var version = 0
    private var cache: [String: [Folder]] = [:]

    private func key(_ s: String) -> String { "sitelists.folders.\(s)" }

    /// Папки текущей платформы
    var current: [Folder] {
        let s = LibSite.current.key
        if let c = cache[s] { return c }
        var v: [Folder] = []
        if let d = UserDefaults.standard.data(forKey: key(s)),
           let dec = try? JSONDecoder().decode([Folder].self, from: d) { v = dec }
        cache[s] = v
        return v
    }

    func set(_ list: [Folder], site s: String) {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: key(s)) }
        cache[s] = list
        version += 1
    }

    var favorite: Folder? { current.first { $0.name.lowercased().contains("любим") } }
}

/// Списки на сайте → «Избранное» и значки статусов в «Каталоге». Не чаще раза в полчаса (по свайпу — сразу).
@MainActor
enum SiteListSync {
    /// Идущая синхронизация по платформе. Отдельная задача, а не задача экрана: экран может пересоздаться
    /// (смена платформы) или закрыться — раньше из-за этого синхронизация обрывалась с «cancelled».
    private static var tasks: [String: Task<Void, Never>] = [:]
    /// Последняя ошибка синхронизации по платформе — покажем в «Избранном»
    static var lastError: [String: String] = [:]

    static func syncIfDue(force: Bool = false, site: LibSite = LibSite.current) async {
        let auth = AuthStore.shared
        let session = auth.sessionStamp
        guard let uid = auth.user?.id, session.token != nil, !Task.isCancelled else { return }
        let key = "\(site.key).\(session.generation.uuidString)"
        if let task = tasks[key] { await task.value; return }
        let task = Task { @MainActor in
            await RequestGate.inBackground { await sync(site, force: force, session: session, uid: uid) }
        }
        tasks[key] = task
        await task.value
        tasks[key] = nil
    }

    /// Синхронизация конкретной платформы: результат пишется в её хранилища, даже если ты уже переключился
    private static func sync(_ site: LibSite, force: Bool, session: AccountSessionStamp, uid: Int) async {
        let auth = AuthStore.shared
        func isCurrent() -> Bool { auth.matches(session) && auth.user?.id == uid && !Task.isCancelled }
        guard let t = session.token, isCurrent() else { return }
        let lastKey = "sitelists.last.\(site.key).\(uid)"
        if !force, let d = UserDefaults.standard.object(forKey: lastKey) as? Date, Date().timeIntervalSince(d) < 1800 { return }
        func fail(_ e: Error?) {
            guard isCurrent() else { return }
            // отмена — не ошибка сайта: просто повторим в следующий раз
            if let e, e is CancellationError || (e as? URLError)?.code == .cancelled { return }
            lastError[site.key] = e.map { "\($0.localizedDescription)" } ?? "неожиданный ответ сайта"
        }
        let data: Data
        do { data = try await AnimelibAPI.shared.rawData("/bookmarks/folder/\(uid)", token: t, site: site) }
        catch { fail(error); return }
        guard isCurrent() else { return }
        guard let root = J.obj(data) as? [String: Any],
              let arr = root["data"] as? [[String: Any]] else { fail(nil); return }
        let folders: [(Int, String)] = arr.compactMap { d in
            guard let id = J.int(d["id"]) else { return nil }
            return (id, J.str(d["name"]) ?? J.str(d["title"]) ?? "")
        }
        var titles: [Anime] = []
        var status: [Int: ListStatus] = [:]
        var seenAll = Set<Int>()
        var custom: [SiteFolders.Folder] = []
        for (fid, name) in folders {
            let st = ListStatus.fromFolderName(name)
            var members: [Int] = []
            var seen = Set<Int>()
            var page = 1
            while page <= 40 {
                guard isCurrent() else { return }
                let q = [URLQueryItem(name: "user_id", value: String(uid)),
                         URLQueryItem(name: "page", value: String(page)),
                         URLQueryItem(name: "status", value: String(fid))]
                // ошибка посреди — ничего не меняем, чтобы не убрать лишнего
                let d: Data
                do { d = try await AnimelibAPI.shared.rawData("/bookmarks", query: q, token: t, site: site) }
                catch { fail(error); return }
                guard isCurrent() else { return }
                guard let r = J.obj(d) as? [String: Any],
                      let list = r["data"] as? [[String: Any]] else { fail(nil); return }
                let got = list.compactMap { ProfileViewModel.anime(from: $0) }.filter { seen.insert($0.id).inserted }
                if got.isEmpty { break }
                for a in got {
                    if seenAll.insert(a.id).inserted { titles.append(a) }
                    if let st { status[a.id] = st }
                    members.append(a.id)
                }
                page += 1
            }
            if st == nil { custom.append(.init(id: fid, name: name, ids: members)) }
        }
        guard isCurrent(), !folders.isEmpty else { return }
        FavoritesStore.store(for: site).mergeFromSite(titles, siteKey: site.key)
        FavMetaStore.shared.applySiteStatuses(titles.map { ($0, status[$0.id]) }, site: site.key)
        SiteFolders.shared.set(custom, site: site.key)
        lastError[site.key] = nil
        UserDefaults.standard.set(Date(), forKey: lastKey)
    }
}

/// Плановая проверка обновлений избранного: при запуске и возвращении в приложение, не чаще раза в час.
@MainActor
enum FavUpdater {
    static func refresh(_ list: [Anime], force: Bool, site: LibSite, session supplied: AccountSessionStamp? = nil) async {
        let auth = AuthStore.shared
        let session = supplied ?? auth.sessionStamp
        guard auth.matches(session), !Task.isCancelled else { return }
        let meta = FavMetaStore.shared
        // Keep the source captured across awaits; UI platform switches do not alter this batch.
        let todo = list.filter { a in
            let st = meta.status(a, site: site)
            return (st == nil || st == .active) && (force || meta.needsCheck(a, site: site))
        }.prefix(80).map { $0 }
        var results: [(Anime, Int?, String?)] = []
        var i = 0
        while i < todo.count {
            guard auth.matches(session), !Task.isCancelled else { return }
            let chunk = Array(todo[i..<min(i + 4, todo.count)])
            let got = await withTaskGroup(of: (Anime, Int?, String?).self) { group in
                for a in chunk {
                    group.addTask {
                        let r = await RequestGate.inBackground {
                            await AnimelibAPI.shared.updateInfo(slug: a.slugUrl, site: site, session: session)
                        }
                        return (a, r.count, r.date)
                    }
                }
                var values: [(Anime, Int?, String?)] = []
                for await r in group { values.append(r) }
                return values
            }
            guard auth.matches(session), !Task.isCancelled else { return }
            results += got
            i += 4
            if results.count >= 20 || i >= todo.count {
                meta.applyBatch(results, site: site)
                results.removeAll()
            }
        }
    }

    static func refreshIfDue() async {
        let site = LibSite.current
        let session = AuthStore.shared.sessionStamp
        let key = "new.lastRun.\(site.key)"
        let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 3600 else { return }
        UserDefaults.standard.set(Date(), forKey: key)
        await refresh(FavoritesStore.store(for: site).items, force: false, site: site, session: session)
    }
}

struct NewInFavoritesView: View {
    @ObservedObject private var favorites: FavoritesStore = FavoritesStore.current
    @ObservedObject private var meta = FavMetaStore.shared
    @State private var refreshing = false
    private let source = LibSite.current
    private let unit = LibSite.current.isBook ? "гл." : "сер."

    private var fresh: [Anime] {
        favorites.items.filter { meta.newCount($0) > 0 }
            .sorted { (meta.updateDate($0) ?? .distantPast) > (meta.updateDate($1) ?? .distantPast) }
    }

    private var recent: [Anime] {
        favorites.items.filter { a in
            meta.newCount(a) == 0 && (meta.updateDate(a).map { Date().timeIntervalSince($0) < 14 * 86400 } ?? false)
        }
        .sorted { (meta.updateDate($0) ?? .distantPast) > (meta.updateDate($1) ?? .distantPast) }
    }

    private func row(_ a: Anime) -> some View {
        let n = meta.newCount(a)
        return TitleLink(anime: a) {
            HStack(spacing: 12) {
                RemoteImage(url: a.imageURL, maxPixel: 200)
                    .frame(width: 56, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Text(a.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 8) {
                        if n > 0 {
                            Text("+\(n) \(unit)")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Theme.accent, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        if let d = meta.updateDate(a) {
                            Text(ChapterAge.ago(d)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .foregroundStyle(.primary)
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.chip))
        }
        .buttonStyle(.pressable)
        .simultaneousGesture(TapGesture().onEnded { meta.markSeen(a) })
    }

    private func header(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.caption.weight(.bold)).tracking(1.1)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                let f = fresh
                HStack(spacing: 12) {
                    Image(systemName: f.isEmpty ? "checkmark.seal.fill" : "bell.badge.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.isEmpty ? "Всё прочитано" : "Новое в \(f.count) тайтлах").font(.headline)
                        if let d = UserDefaults.standard.object(forKey: "new.lastVisit") as? Date {
                            Text("Отмечено: " + ChapterAge.ago(d)).font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(refreshing ? "Проверяю…" : "Избранное проверяется само").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(14)
                .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 20))

                if !f.isEmpty {
                    Button {
                        Haptics.success()
                        withAnimation { meta.markAllSeen(favorites.items) }
                    } label: {
                        Label("Отметить всё просмотренным", systemImage: "checkmark.circle")
                            .font(.footnote.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.chip, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                    header("Новое")
                    ForEach(f) { row($0) }
                }
                let r = recent
                if !r.isEmpty {
                    header("Недавно обновлялись")
                    ForEach(r) { row($0) }
                }
                if f.isEmpty && r.isEmpty {
                    Text("Пока ничего нового. Потяни вниз, чтобы проверить сейчас.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .padding(.top, 30)
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle("Новое")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            refreshing = true
            await FavUpdater.refresh(FavoritesStore.store(for: source).items, force: true, site: source)
            refreshing = false
        }
        .task {
            refreshing = true
            await FavUpdater.refresh(FavoritesStore.store(for: source).items, force: false, site: source)
            refreshing = false
        }
    }
}

/// Маленький значок статуса на обложке (тот же вид, что в «Избранном»).
struct StatusBadge: View {
    let status: ListStatus
    let book: Bool
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: status.badgeIcon(book: book))
            .font(.system(size: size * 0.42, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background {
                ZStack {
                    Circle().fill(.ultraThinMaterial)
                    Circle().fill(status.color.opacity(0.85))
                }
            }
            .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .padding(size < 24 ? 4 : 6)
            .allowsHitTesting(false)
    }
}

/// Склонение по числу: ruPlural(2, "день", "дня", "дней") → «дня»
func ruPlural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
    let a = abs(n) % 100, b = a % 10
    if a > 10 && a < 20 { return many }
    if b == 1 { return one }
    if b >= 2 && b <= 4 { return few }
    return many
}

/// «12 тыс.», «1,2 млн», «850»
func fmtVotes(_ n: Int) -> String {
    if n >= 1_000_000 { return String(format: "%.1f млн", Double(n) / 1_000_000).replacingOccurrences(of: ".", with: ",") }
    if n >= 10_000 { return "\(n / 1000) тыс." }
    if n >= 1000 { return String(format: "%.1f тыс.", Double(n) / 1000).replacingOccurrences(of: ".", with: ",") }
    return "\(n)"
}

struct FavCard: View {
    let anime: Anime
    let status: ListStatus?
    let book: Bool
    var newCount: Int = 0
    var subtitle: String? = nil
    var progress: Double? = nil
    /// Открыта вкладка этого же статуса: значок ничего не сообщает, делаем его незаметным
    var muted = false
    /// ▶ только у начатых тайтлов
    var canContinue = true
    let onStatus: (ListStatus?) -> Void
    let onContinue: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            TitleLink(anime: anime) { AnimeCard(anime: anime, showRating: false, subtitle: subtitle, progress: progress) }
                .buttonStyle(.pressable)
            GeometryReader { geo in
                ZStack {
                    Menu {
                        ForEach(ListStatus.allCases, id: \.self) { st in
                            Button { onStatus(st) } label: { Label(st.title(book: book), systemImage: st.icon(book: book)) }
                        }
                        if status != nil {
                            Button(role: .destructive) { onStatus(nil) } label: {
                                Label("Без статуса", systemImage: "tag.slash")
                            }
                        }
                    } label: {
                        // стеклянная подложка + цвет статуса из общей палитры
                        Image(systemName: muted ? "ellipsis" : (status?.badgeIcon(book: book) ?? "tag"))
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white)
                            .frame(width: muted ? 24 : 26, height: muted ? 24 : 26)
                            .background {
                                ZStack {
                                    Circle().fill(.ultraThinMaterial)
                                    Circle().fill((muted ? Color.black : (status?.color ?? Color.black))
                                        .opacity(muted ? 0.35 : (status == nil ? 0.25 : 0.82)))
                                }
                            }
                            .overlay(Circle().stroke(Color.white.opacity(muted ? 0.2 : 0.35), lineWidth: 0.6))
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    }
                    .position(x: 22, y: 22)

                    if canContinue {
                    Button(action: onContinue) {
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.6))
                            .shadow(color: Theme.accent.opacity(0.45), radius: 4, y: 1)
                    }
                    .buttonStyle(.plain)
                    .position(x: geo.size.width - 22, y: geo.size.width * 1.5 - 22)
                    }
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if newCount > 0 {
                Text("+\(newCount)")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Theme.accent, in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.5), lineWidth: 0.8))
                    .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                    .padding(7)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct FavoritesView: View {
    @ObservedObject private var favorites: FavoritesStore = FavoritesStore.current
    @ObservedObject private var meta = FavMetaStore.shared
    @ObservedObject private var history: HistoryStore = HistoryStore.current
    @ObservedObject private var readStore = ReadStore.shared
    @AppStorage("fav.sort") private var sortRaw = FavSort.added.rawValue
    @AppStorage("set.favorites.list") private var listMode = false
    @State private var query = ""
    @State private var showCollections = false
    @State private var showBulk = false
    @State private var personalAnime: Anime?
    @State private var savedFilter: LibraryCollection?
    @ObservedObject private var library = LibraryCollectionsStore.shared
    private let librarySite = LibSite.current
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var filter: ListStatus?
    /// Своя папка сайта («Любимые»…) — вместо статуса
    @State private var folderFilter: Int?
    @ObservedObject private var siteFolders = SiteFolders.shared
    @ObservedObject private var favRouter = AppRouter.shared
    @ObservedObject private var folderStyles = FolderStyles.shared
    @State private var continueAnime: Anime?
    @State private var pushContinue = false
    @State private var refreshing = false
    @State private var showNew = false
    @State private var renaming: ListStatus?
    @State private var renameText = ""
    @State private var namesTick = 0
    private let book = LibSite.current.isBook
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 160 : 110), spacing: 14, alignment: .top)]
    }

    private var sort: FavSort { FavSort(rawValue: sortRaw) ?? .added }

    private func opened(_ a: Anime) -> Date {
        history.items.first(where: { $0.anime.id == a.id })?.updated ?? Date.distantPast
    }

    private var visible: [Anime] {
        var list = favorites.items
        if let f = filter { list = list.filter { meta.status($0) == f } }
        if let fid = folderFilter, let folder = siteFolders.current.first(where: { $0.id == fid }) {
            let ids = Set(folder.ids)
            list = list.filter { ids.contains($0.id) }
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty {
            list = list.filter { a in
                a.displayTitle.localizedStandardContains(term) ||
                ([a.name, a.engName].compactMap { $0 } + (a.otherNames ?? [])).contains { $0.localizedStandardContains(term) } ||
                library.personal(a.id, site: librarySite).tags.contains { $0.localizedStandardContains(term) }
            }
        }
        switch sort {
        case .added:
            break
        case .updated:
            list.sort { (meta.updateDate($0) ?? Date.distantPast) > (meta.updateDate($1) ?? Date.distantPast) }
        case .opened:
            list.sort { opened($0) > opened($1) }
        case .title:
            list.sort { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        case .rating:
            list.sort { (Double($0.rateAvg ?? "") ?? 0) > (Double($1.rateAvg ?? "") ?? 0) }
        case .personalRating:
            list.sort { (library.personal($0.id, site: librarySite).rating ?? 0) > (library.personal($1.id, site: librarySite).rating ?? 0) }
        }
        return list
    }

    private func chip(_ title: String, _ count: Int, _ on: Bool, dot: Color? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // цветная точка статуса
                if let dot {
                    Circle().fill(on ? Color.white : dot).frame(width: 8, height: 8)
                }
                Text("\(title) \(count)")
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(on ? Theme.accent : Theme.chip, in: Capsule())
            .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.pressable)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Все", favorites.items.count, filter == nil && folderFilter == nil) { filter = nil; folderFilter = nil }
                // пустые списки не показываем (кроме выбранного)
                ForEach(ListStatus.allCases.filter { st in filter == st || favorites.items.contains { meta.status($0) == st } }, id: \.self) { st in
                    chip(st.title(book: book), favorites.items.filter { meta.status($0) == st }.count, filter == st, dot: st.color) {
                        filter = st
                        folderFilter = nil
                    }
                    .contextMenu {
                        Button {
                            renameText = st.title(book: book)
                            renaming = st
                        } label: { Label("Переименовать", systemImage: "pencil") }
                        if FavNames.get(st, book: book) != nil {
                            Button {
                                FavNames.set(st, book: book, nil)
                                namesTick += 1
                            } label: { Label("Вернуть название", systemImage: "arrow.uturn.backward") }
                        }
                    }
                }
                // свои папки с сайта — после статусов
                ForEach(siteFolders.current.filter { !$0.ids.isEmpty || folderFilter == $0.id }) { f in
                    let have = Set(favorites.items.map { $0.id })
                    chip(f.name, f.ids.filter { have.contains($0) }.count, folderFilter == f.id,
                         dot: folderStyles.style(f.id)?.color ?? (f.name.lowercased().contains("любим") ? Color(red: 1, green: 0.42, blue: 0.62) : Theme.accent)) {
                        folderFilter = f.id
                        filter = nil
                    }
                }
            }
            .padding(.horizontal, 14)
        }
    }

    /// Пришли из профиля по нажатию на плитку списка
    private func applyPending() {
        if favRouter.pendingFavStatus != nil || favRouter.pendingFavFolder != nil {
            showCollections = false
            filter = favRouter.pendingFavStatus
            folderFilter = favRouter.pendingFavFolder
            favRouter.pendingFavStatus = nil
            favRouter.pendingFavFolder = nil
        }
    }

    private func refresh(force: Bool) async {
        refreshing = true
        defer { refreshing = false }
        let site = librarySite
        let session = AuthStore.shared.sessionStamp
        await SiteListSync.syncIfDue(force: force, site: site)
        guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
        await FavUpdater.refresh(FavoritesStore.store(for: site).items, force: force, site: site, session: session)
    }

    /// Где остановился: последняя открытая глава/серия, иначе сколько всего вышло
    private func cardSubtitle(_ a: Anime) -> String? {
        if let h = history.items.first(where: { $0.anime.id == a.id }), !h.episodeTitle.isEmpty { return h.episodeTitle }
        if let n = meta.items[FavMetaStore.key(a)]?.count, n > 0 { return book ? "\(n) гл." : "\(n) эп." }
        return nil
    }

    /// Прочитано глав из вышедших (для манги и ранобэ)
    private func cardProgress(_ a: Anime) -> Double? {
        guard book, let total = meta.items[FavMetaStore.key(a)]?.count, total > 0 else { return nil }
        let done = readStore.read[String(a.readKey)]?.count ?? 0
        return done > 0 ? min(1, Double(done) / Double(total)) : nil
    }

    private func headerButton(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.headline)
            .foregroundStyle(Theme.accent)
            .frame(width: 44, height: 44)
            .glassShape(Circle())
    }

    /// Шапка как в «Каталоге»: заголовок слева, кнопки на той же строке
    private var header: some View {
        HStack(spacing: 10) {
            Text("Избранное").font(.largeTitle.bold())
            Spacer()
            Button { showNew = true } label: {
                headerButton(meta.totalNew(favorites.items) > 0 ? "bell.badge.fill" : "bell")
            }
            .buttonStyle(.pressable)
            Menu {
                Picker("Сортировка", selection: $sortRaw) {
                    ForEach(FavSort.allCases, id: \.rawValue) { o in
                        Text(o.title).tag(o.rawValue)
                    }
                }
                if folderFilter == nil && !showCollections {
                    Button {
                        var rule = LibraryRule()
                        rule.query = query
                        rule.status = filter?.rawValue ?? ""
                        savedFilter = LibraryCollection(site: librarySite.key, name: "", rule: rule)
                    } label: { Label("Сохранить текущий фильтр", systemImage: "bookmark") }
                }
            } label: { headerButton("arrow.up.arrow.down") }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var continueDestination: some View {
        if let a = continueAnime {
            if book {
                NovelDetailView(novel: Novel(a), autoContinue: true)
            } else {
                DetailView(anime: a, autoContinue: true)
            }
        }
    }

    private func favoriteRow(_ anime: Anime) -> some View {
        HStack(spacing: 12) {
            TitleLink(anime: anime) {
                HStack(spacing: 12) {
                    RemoteImage(url: anime.posterURL ?? anime.imageURL, maxPixel: 240)
                        .frame(width: 60, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(anime.displayTitle).font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary).lineLimit(3)
                        Text(cardSubtitle(anime) ?? "Не начато")
                            .font(.caption).foregroundStyle(.secondary)
                        if let rating = library.personal(anime.id, site: librarySite).rating {
                            Label("\(rating)/10", systemImage: "star.fill").font(.caption).foregroundStyle(Theme.accent)
                        }
                        if let progress = cardProgress(anime) {
                            ProgressView(value: progress).tint(Theme.accent)
                        }
                        if meta.newCount(anime) > 0 {
                            Text("+\(meta.newCount(anime)) новых").font(.caption).foregroundStyle(Theme.accent)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }.buttonStyle(.plain)
            VStack(spacing: 4) {
                Menu {
                    ForEach(ListStatus.allCases, id: \.self) { st in
                        Button { meta.setStatus(anime, st); Haptics.select() } label: {
                            Label(st.title(book: book), systemImage: st.icon(book: book))
                        }
                    }
                    Button("Без статуса") { meta.setStatus(anime, nil) }
                } label: {
                    headerButton(meta.status(anime)?.badgeIcon(book: book) ?? "tag")
                }.accessibilityLabel("Статус произведения")
                if history.items.contains(where: { $0.anime.id == anime.id }) {
                    Button {
                        continueAnime = anime
                        pushContinue = true
                        Haptics.tap()
                    } label: { headerButton(book ? "book.fill" : "play.fill") }
                    .accessibilityLabel(book ? "Продолжить чтение" : "Продолжить просмотр")
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    header
                    Picker("Раздел избранного", selection: $showCollections) {
                        Text("Библиотека").tag(false)
                        Text("Коллекции").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)
                    if showCollections {
                        LibraryCollectionsPanel(site: librarySite, favorites: favorites.items, history: history.items,
                                                meta: meta, read: readStore)
                    } else {
                    if !favorites.items.isEmpty {
                        SearchBar(text: $query) {}.padding(.horizontal, 14)
                    }
                    if !favorites.items.isEmpty {
                        chips
                        HStack {
                            Text("\(visible.count) · " + sort.title).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button { showBulk = true } label: { headerButton("checklist") }
                                .accessibilityLabel("Выбрать произведения")
                                .disabled(visible.isEmpty)
                            Button { listMode.toggle(); Haptics.select() } label: {
                                headerButton(listMode ? "square.grid.2x2" : "list.bullet")
                            }
                            .accessibilityLabel(listMode ? "Показать сетку" : "Показать список")
                        }.padding(.horizontal, 14)
                    }
                    if let e = SiteListSync.lastError[LibSite.current.key], !refreshing {
                        Label("Списки с сайта не подтянулись: \(e). Потяни вниз, чтобы повторить.", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 18)
                    }
                    if sort == .updated, !favorites.items.isEmpty,
                       favorites.items.allSatisfy({ meta.updateDate($0) == nil }) {
                        Text(refreshing ? "Проверяю обновления…"
                             : "Сайт не сообщил даты выхода: порядок по обновлению появится, когда приложение заметит новые серии или главы.")
                            .font(.caption2).foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                    }
                    if favorites.items.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "heart.slash").font(.largeTitle).foregroundStyle(.secondary)
                            Text("Пока пусто.\nОткройте тайтл и нажмите сердечко.")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 100)
                    } else if visible.isEmpty {
                        Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "В этом списке пока пусто.\nНажми значок ярлыка на обложке, чтобы задать статус." : "Ничего не найдено")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 60)
                    }
                    if listMode {
                        LazyVStack(spacing: 12) {
                            ForEach(visible) { anime in
                                favoriteRow(anime)
                                    .contextMenu { Button { personalAnime = anime } label: { Label("Личные данные и коллекции", systemImage: "tag") } }
                            }
                        }.padding(.horizontal, 14)
                    } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(visible) { anime in
                            FavCard(anime: anime, status: meta.status(anime), book: book, newCount: meta.newCount(anime),
                                    subtitle: cardSubtitle(anime) ?? "Не начато", progress: cardProgress(anime),
                                    muted: filter != nil && filter == meta.status(anime),
                                    canContinue: history.items.contains { $0.anime.id == anime.id },
                                    onStatus: { st in
                                        meta.setStatus(anime, st)
                                        Haptics.select()
                                    },
                                    onContinue: {
                                        Haptics.tap()
                                        continueAnime = anime
                                        pushContinue = true
                                    })
                                .contextMenu { Button { personalAnime = anime } label: { Label("Личные данные и коллекции", systemImage: "tag") } }
                        }
                    }
                    .padding(.horizontal, 14)
                    }
                    }
                    Color.clear.frame(height: 24)
                }
                .padding(.top, 6)
            }
            .refreshable { await refresh(force: true) }
            .statusBarBlur()
            .task { await refresh(force: false) }
            .onAppear { applyPending() }
            .onChange(of: favRouter.tab) { _ in applyPending() }
            .background(AppBackground())
            .alert("Название папки", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Название", text: $renameText)
                Button("Сохранить") {
                    if let st = renaming { FavNames.set(st, book: book, renameText); namesTick += 1 }
                    renaming = nil
                }
                Button("Отмена", role: .cancel) { renaming = nil }
            } message: {
                Text("Папка «\(renaming?.defaultTitle(book: book) ?? "")» будет называться так. Фильтр и статус не изменятся.")
            }
            .sheet(isPresented: $showBulk) { LibraryBulkView(items: visible, site: librarySite) }
            .sheet(item: $personalAnime) { anime in LibraryPersonalEditor(anime: anime, site: librarySite) }
            .sheet(item: $savedFilter) { value in LibraryCollectionEditor(collection: value, favorites: favorites.items, site: librarySite) }
            .id(namesTick)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
            .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            .navigationDestination(isPresented: $pushContinue) { continueDestination }
            .navigationDestination(isPresented: $showNew) { NewInFavoritesView() }
        }
    }
}

// MARK: - Резервная копия (прогресс, избранное, история, настройки)
enum BackupManager {
    private static let prefixes = ["favorites", "history", "progress", "read", "search.", "set.",
                                   "accent.", "reader.", "manga.", "novel.", "off.",
                                   "activity", "bookmarks", "highlights", "favmeta", "fav.", "friends", "profile."]
    private static let lock = NSRecursiveLock()
    private static let mineKey = "backup.mine"
    private static let mineMTimeKey = "backup.mine.mtime"
    private static let pendingKey = "backup.pendingRestoreID"
    private static var pendingFailed = false

    private static func allowed(_ key: String) -> Bool {
        if key.hasPrefix("friends.cache") { return false }
        return prefixes.contains { key.hasPrefix($0) }
    }

    static var autoURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Yume-backup.plist")
    }

    private static func pendingURL(_ id: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Yume-pending-restore-\(id).plist")
    }

    static var hasPendingRestore: Bool {
        lock.lock(); defer { lock.unlock() }
        return UserDefaults.standard.string(forKey: pendingKey) != nil
    }

    static var restoreNeedsAttention: Bool {
        lock.lock(); defer { lock.unlock() }
        return pendingFailed
    }

    static func snapshot() -> [String: Any] {
        let all = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
        return all.filter { allowed($0.key) }
    }

    static func data(date: Date = Date()) -> Data? {
        var root: [String: Any] = ["app": "Yume", "version": 1, "date": date, "defaults": snapshot()]
        let files = ProfileLook.backupFiles()
        if !files.isEmpty { root["files"] = files }
        return try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0)
    }

    private static func fileMTime() -> Double? {
        (try? FileManager.default.attributesOfItem(atPath: autoURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970
    }

    private static func isOwnCopy(_ m: Double) -> Bool {
        guard let mine = UserDefaults.standard.object(forKey: mineMTimeKey) as? Double else { return false }
        return abs(m - mine) < 0.001
    }

    static func externalCopyDate() -> Date? {
        lock.lock(); defer { lock.unlock() }
        guard let m = fileMTime(), !isOwnCopy(m),
              let d = try? Data(contentsOf: autoURL) else { return nil }
        return BackupSafetyPolicy.decode(d)?.date
    }

    private static func markOwnCopy(_ date: Date) {
        UserDefaults.standard.set(date, forKey: mineKey)
        if let m = fileMTime() { UserDefaults.standard.set(m, forKey: mineMTimeKey) }
    }

    /// Declining a valid external copy preserves it under another filename
    /// before ordinary autosaving may replace the active backup.
    static func acceptExternal() {
        lock.lock(); defer { lock.unlock() }
        guard let d = try? Data(contentsOf: autoURL), let doc = BackupSafetyPolicy.decode(d) else { return }
        let preserved = autoURL.deletingLastPathComponent()
            .appendingPathComponent("Yume-external-\(UUID().uuidString).plist")
        do {
            try d.write(to: preserved, options: .atomic)
            if let current = try? Data(contentsOf: autoURL), current == d { markOwnCopy(doc.date) }
        } catch { return }
    }

    /// Stage a validated copy. Never mutate the live stores while they can
    /// still flush old data: the selected snapshot is applied before they
    /// are initialized on the next launch.
    static func restore(_ bytes: Data) -> Int? {
        lock.lock(); defer { lock.unlock() }
        guard !hasPendingRestore, let doc = BackupSafetyPolicy.decode(bytes),
              validProfileMedia(doc) else { return nil }
        let id = UUID().uuidString
        let url = pendingURL(id)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url, options: .atomic)
            UserDefaults.standard.set(id, forKey: pendingKey)
            UserDefaults.standard.synchronize()
            pendingFailed = false
            return doc.defaults.keys.filter(allowed).count
        } catch { return nil }
    }

    /// Leave failed staged bytes intact; cancelling only clears the request.
    static func cancelPendingRestore() {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.removeObject(forKey: pendingKey)
        pendingFailed = false
    }

    private static func validProfileMedia(_ doc: BackupSafetyPolicy.Document) -> Bool {
        for key in ["profile.header", "profile.avatar"] {
            guard let value = doc.defaults[key] else { continue }
            guard let data = value as? Data,
                  let m = try? JSONDecoder().decode(ProfileMedia.self, from: data),
                  BackupSafetyPolicy.safeLeaf(m.file) else { return false }
        }
        return true
    }

    /// Apply only on launch. Persist the current snapshot before changing
    /// anything. Incoming files may be added, never overwrite different
    /// existing media bytes. Missing media was not included in v1 copies.
    private static func apply(_ doc: BackupSafetyPolicy.Document) -> Bool {
        guard validProfileMedia(doc), let bid = Bundle.main.bundleIdentifier else { return false }
        let currentDefaults = UserDefaults.standard.persistentDomain(forName: bid) ?? [:]
        if !snapshot().isEmpty {
            guard let old = data() else { return false }
            let rollback = autoURL.deletingLastPathComponent()
                .appendingPathComponent("Yume-before-restore-\(UUID().uuidString).plist")
            do { try old.write(to: rollback, options: .atomic) } catch { return false }
        }

        let fm = FileManager.default
        do {
            for (file, bytes) in doc.files {
                let target = ProfileLook.dir.appendingPathComponent(file)
                if fm.fileExists(atPath: target.path) {
                    guard try Data(contentsOf: target) == bytes else { return false }
                } else {
                    let temporary = target.deletingLastPathComponent().appendingPathComponent(".restore-\(UUID().uuidString)")
                    defer { try? fm.removeItem(at: temporary) }
                    try bytes.write(to: temporary, options: .atomic)
                    try fm.moveItem(at: temporary, to: target)
                }
            }
        } catch { return false }

        var incoming = doc.defaults.filter { allowed($0.key) }
        for key in ["profile.header", "profile.avatar"] {
            if let bytes = incoming[key] as? Data,
               let m = try? JSONDecoder().decode(ProfileMedia.self, from: bytes),
               !fm.fileExists(atPath: ProfileLook.url(m).path) {
                // Videos/large GIFs were deliberately omitted from v1.
                incoming.removeValue(forKey: key)
                incoming.removeValue(forKey: key + ".on")
            }
        }
        var merged = currentDefaults
        for (key, value) in incoming { merged[key] = value }
        merged.removeValue(forKey: pendingKey)
        UserDefaults.standard.setPersistentDomain(merged, forName: bid)
        UserDefaults.standard.synchronize()
        return true
    }

    @discardableResult
    static func restoreOnLaunch() -> Bool {
        lock.lock(); defer { lock.unlock() }
        UserDefaults.standard.removeObject(forKey: "backup.folder.bookmark")
        if let id = UserDefaults.standard.string(forKey: pendingKey) {
            guard UUID(uuidString: id) != nil else { pendingFailed = true; return false }
            let staged = pendingURL(id)
            guard let bytes = try? Data(contentsOf: staged),
                  let doc = BackupSafetyPolicy.decode(bytes), apply(doc) else {
                pendingFailed = true
                return false
            }
            // The request was consumed in the persistent-domain update.
            try? FileManager.default.removeItem(at: staged)
            if let external = try? Data(contentsOf: autoURL), external == bytes { markOwnCopy(doc.date) }
            return true
        }
        // Fresh installs can restore automatically. Existing data requires
        // the confirmation dialog, regardless of the incoming file date.
        guard BackupSafetyPolicy.allowsAutomaticRestore(hasLocalData: !snapshot().isEmpty),
              let m = fileMTime(), !isOwnCopy(m), let bytes = try? Data(contentsOf: autoURL),
              let doc = BackupSafetyPolicy.decode(bytes), apply(doc) else { return false }
        if fileMTime() == m { markOwnCopy(doc.date) }
        return true
    }

    @discardableResult
    static func writeAuto() -> URL? {
        lock.lock(); defer { lock.unlock() }
        guard !hasPendingRestore else { return nil }
        let fm = FileManager.default
        // Do not overwrite any unrecognized file, even if it is corrupt.
        let hadFile = fm.fileExists(atPath: autoURL.path)
        let before = fileMTime()
        if hadFile {
            guard let m = before, isOwnCopy(m),
                  let existing = try? Data(contentsOf: autoURL), BackupSafetyPolicy.decode(existing) != nil else { return nil }
        }
        let stamp = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        guard let bytes = data(date: stamp) else { return nil }
        do {
            // Recheck identity after serializing profile files.
            guard fm.fileExists(atPath: autoURL.path) == hadFile, fileMTime() == before else { return nil }
            try bytes.write(to: autoURL, options: .atomic)
            markOwnCopy(stamp)
            return autoURL
        } catch { return nil }
    }

    static func shareURL() -> URL? {
        lock.lock(); defer { lock.unlock() }
        if let u = writeAuto() { return u }
        // Export today's local state without replacing an external/blocked copy.
        guard let d = data() else { return nil }
        let export = autoURL.deletingLastPathComponent()
            .appendingPathComponent("Yume-export-\(UUID().uuidString).plist")
        do { try d.write(to: export, options: .atomic); return export } catch { return nil }
    }

    static var lastAuto: Date? {
        (try? FileManager.default.attributesOfItem(atPath: autoURL.path))?[.modificationDate] as? Date
    }

    static func readAppFolderCopy() -> (Data?, String) {
        lock.lock(); defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: autoURL.path) else {
            return (nil, "в папке приложения нет файла Yume-backup.plist")
        }
        guard let d = try? Data(contentsOf: autoURL), BackupSafetyPolicy.decode(d) != nil else {
            return (nil, "копия повреждена или её формат не поддерживается; исходный файл сохранён")
        }
        return (d, "")
    }

    /// Что лежит в копии: для сообщения после восстановления.
    static func summary(_ data: Data) -> String {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let defs = root["defaults"] as? [String: Any] else { return "" }
        func count(_ keys: [String]) -> Int {
            keys.reduce(0) { sum, k in
                guard let d = defs[k] as? Data, let a = (try? JSONSerialization.jsonObject(with: d)) as? [Any] else { return sum }
                return sum + a.count
            }
        }
        let fav = count(["favorites.v1", "favorites.novels.v1", "favorites.manga.v1", "favorites.hentai.v1"])
        let hist = count(["history.v1", "history.novels.v1", "history.manga.v1", "history.hentai.v1"])
        var s = "В копии: избранное \(fav), история \(hist)"
        if let d = root["date"] as? Date { s += ", сохранена \(ruDate(d))" }
        return s + "."
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.propertyList] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

// MARK: - Журнал запросов сайта (чтобы найти, как сайт хранит прогресс)
@MainActor
final class SiteLog: ObservableObject {
    @Published var lines: [String] = []

    private var seen = Set<String>()

    func add(_ s: String) {
        if lines.count > 1500 { lines.removeFirst(300) }
        lines.append(s)
    }

    /// Ресурсы страницы (скрипты, плееры, видео) — каждый адрес один раз
    func addOnce(_ key: String, _ s: String) {
        guard seen.insert(key).inserted else { return }
        add(s)
    }

    func clear() { lines = []; seen = [] }
}

/// Управление встроенным браузером журнала: адрес, назад/вперёд
@MainActor
final class WebBox: ObservableObject {
    weak var view: WKWebView?
    @Published var url = ""
    @Published var canBack = false
    @Published var canForward = false
}

struct SiteWebView: UIViewRepresentable {
    let url: URL
    let log: SiteLog
    /// Любой сайт: пишем все запросы, iframe-ы, видео и переходы, а не только API Lib-сайтов
    var everything = false
    var box: WebBox? = nil

    static func script(everything: Bool) -> String { """
    (function(){
      if (window.__heheLog) return; window.__heheLog = true;
      var EVERY = \(everything ? "true" : "false");
      function want(m, u){
        if (EVERY) return true;
        if (m !== 'GET') return true;
        return /cdnlibs\\.org|\\/api\\//i.test(String(u));
      }
      function host(){ try { return location.host; } catch (e) { return ''; } }
      function send(m, u, b, s, r){
        try {
          window.webkit.messageHandlers.hlog.postMessage(JSON.stringify({
            m: m, u: String(u), b: b ? String(b).slice(0, 400) : '', s: s || 0, f: host(), r: r || ''
          }));
        } catch (e) {}
      }
      // ответы пишем только для «любого сайта», без рекламы, картинок и кусков видео
      var noBody = /alloviewroll|prestreamnos|s2517\\.com|google|yandex|gnezdo|sape\\.ru|hybrid\\.ai|kimberlite|skcrtxr|kdmttk|cdn-cgi|\\.(m4s|ts|mp4|aac|jpe?g|png|webp|gif|woff2?)(\\?|#|$)/i;
      function wantBody(u){ return EVERY && !noBody.test(String(u)); }
      function cut(t){ t = String(t || ''); return t.length > 6000 ? t.slice(0, 6000) + ' …[обрезано, всего ' + t.length + ']' : t; }
      if (EVERY) {
        // HTML страницы и встроенных окон (в плеере обычно лежит список серий и озвучек)
        // страница без стилей, svg и больших скриптов — чтобы содержимое (карточки, подборки) влезло целиком;
        // маленькие встроенные скрипты оставляем: в них часто лежат данные (как fileList у плеера)
        function cleanHTML(){
          var d = document.documentElement.cloneNode(true);
          d.querySelectorAll('style, svg, noscript, link[rel="stylesheet"]').forEach(function(n){ n.remove(); });
          d.querySelectorAll('script').forEach(function(n){
            if (n.src || (n.textContent || '').length > 20000) n.remove();
          });
          d.querySelectorAll('[style]').forEach(function(n){ n.removeAttribute('style'); });
          return d.outerHTML.replace(/\\s{2,}/g, ' ');
        }
        function dumpHTML(tag){
          try {
            var top = (window === window.top);
            var h = cleanHTML();
            var lim = 200000;
            send((top ? 'HTML' : 'FRAME-HTML') + (tag || ''), location.href, '', 0, h.length > lim ? h.slice(0, lim) + ' …[обрезано, всего ' + h.length + ']' : h);
          } catch (e) {}
        }
        document.addEventListener('DOMContentLoaded', function(){ dumpHTML(''); });
        // и ещё раз после догрузки (подборки, ленивые карточки)
        window.addEventListener('load', function(){ setTimeout(function(){ dumpHTML('-LOADED'); }, 2500); });
      }
      if (EVERY) {
        var skip = /\\.(png|jpe?g|webp|gif|svg|ico|avif|woff2?|ttf|otf|css|ts|m4s|aac)(\\?|#|$)/i;
        try {
          new PerformanceObserver(function(l){
            l.getEntries().forEach(function(e){
              if (e.initiatorType === 'fetch' || e.initiatorType === 'xmlhttprequest') return;
              if (skip.test(e.name)) return;
              send('RES:' + e.initiatorType, e.name, '', 0);
            });
          }).observe({ type: 'resource', buffered: true });
        } catch (e) {}
        function frames(root){
          try { root.querySelectorAll('iframe').forEach(function(f){
            send('IFRAME', f.src || f.getAttribute('data-src') || f.getAttribute('data-lazy-src') || '(пусто)', '', 0);
          }); } catch (e) {}
        }
        document.addEventListener('DOMContentLoaded', function(){ frames(document); });
        try {
          new MutationObserver(function(ms){ ms.forEach(function(m){ m.addedNodes.forEach(function(n){
            if (n.tagName === 'IFRAME') send('IFRAME', n.src || n.getAttribute('data-src') || '(пусто)', '', 0);
            else if (n.querySelectorAll) frames(n);
          }); }); }).observe(document.documentElement, { childList: true, subtree: true });
        } catch (e) {}
        document.addEventListener('play', function(ev){
          var v = ev.target; if (v && (v.currentSrc || v.src)) send('VIDEO', v.currentSrc || v.src, '', 0);
        }, true);
      }
    """ + scriptTail }

    private static let scriptTail = """
      var of = window.fetch;
      if (of) window.fetch = function(a, o){
        var u = typeof a === 'string' ? a : (a && a.url);
        var m = ((o && o.method) || (a && a.method) || 'GET').toUpperCase();
        var b = o && o.body;
        var p = of.apply(this, arguments);
        p.then(function(r){
          if (!want(m, u)) return;
          if (wantBody(u)) {
            try { r.clone().text().then(function(t){ send(m, u, b, r.status, cut(t)); }).catch(function(){ send(m, u, b, r.status); }); }
            catch (e) { send(m, u, b, r.status); }
          } else { send(m, u, b, r.status); }
        }).catch(function(){});
        return p;
      };
      var oo = XMLHttpRequest.prototype.open, os = XMLHttpRequest.prototype.send;
      XMLHttpRequest.prototype.open = function(m, u){ this.__m = String(m).toUpperCase(); this.__u = u; return oo.apply(this, arguments); };
      XMLHttpRequest.prototype.send = function(b){
        var x = this;
        this.addEventListener('loadend', function(){
          if (!want(x.__m, x.__u)) return;
          var t = '';
          try { if (wantBody(x.__u) && (x.responseType === '' || x.responseType === 'text')) t = cut(x.responseText); } catch (e) {}
          send(x.__m, x.__u, b, x.status, t);
        });
        return os.apply(this, arguments);
      };
    })();
    """

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        let log: SiteLog
        let everything: Bool
        let box: WebBox?
        init(_ l: SiteLog, everything: Bool, box: WebBox?) { log = l; self.everything = everything; self.box = box }

        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let t = m.body as? String,
                  let d = t.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
            let method = o["m"] as? String ?? "?"
            let u = o["u"] as? String ?? ""
            let frame = (o["f"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let status = o["s"] as? Int ?? 0
            let line = "\(method) \(u)" + (status != 0 || !method.hasPrefix("RES") && method != "IFRAME" && method != "VIDEO" ? " [\(status)]" : "")
                + (everything ? (frame.map { "  ← \($0)" } ?? "") : "")
                + ((o["b"] as? String).flatMap { $0.isEmpty ? nil : "\n    тело: " + SiteWebView.mask($0) } ?? "")
            let resp = (o["r"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let full = line + (resp.map { "\n    ответ: " + SiteWebView.mask($0) } ?? "")
            let once = method.hasPrefix("RES") || method == "IFRAME" || method == "VIDEO" || method.hasSuffix("HTML")
            Task { @MainActor in
                if once { self.log.addOnce(method + u, full) } else { self.log.add(full) }
            }
        }

        // переходы страницы и встроенных окон (iframe)
        func webView(_ v: WKWebView, decidePolicyFor a: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            if everything, let u = a.request.url?.absoluteString, u != "about:blank" {
                let main = a.targetFrame?.isMainFrame ?? true
                Task { @MainActor in self.log.addOnce((main ? "PAGE" : "FRAME") + u, (main ? "PAGE " : "FRAME ") + u) }
            }
            decisionHandler(.allow)
        }

        func webView(_ v: WKWebView, didFinish n: WKNavigation!) {
            Task { @MainActor in
                self.box?.url = v.url?.absoluteString ?? ""
                self.box?.canBack = v.canGoBack
                self.box?.canForward = v.canGoForward
            }
        }

        // всплывающие окна (часто реклама) не открываем, только записываем
        func webView(_ v: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let u = a.request.url?.absoluteString {
                Task { @MainActor in self.log.add("POPUP " + u + " (не открыто)") }
            }
            return nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(log, everything: everything, box: box) }

    /// Прячет секреты входа в теле запроса, чтобы журнал можно было спокойно пересылать.
    nonisolated static func mask(_ s: String) -> String {
        let pattern = #"("(?:code|code_verifier|access_token|refresh_token|token|password)"\s*:\s*")[^"]*"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
        return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "$1•••")
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.userContentController.add(context.coordinator, name: "hlog")
        cfg.userContentController.addUserScript(
            WKUserScript(source: Self.script(everything: everything), injectionTime: .atDocumentStart, forMainFrameOnly: false))
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.customUserAgent = Kodik.ua
        v.navigationDelegate = context.coordinator
        v.uiDelegate = context.coordinator
        v.allowsBackForwardNavigationGestures = true
        box?.view = v
        v.load(URLRequest(url: url))
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {}

    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) {
        v.configuration.userContentController.removeScriptMessageHandler(forName: "hlog")
        v.stopLoading()
        v.loadHTMLString("", baseURL: nil)
    }
}

struct SiteLogView: View {
    var path: String = ""
    @StateObject private var log = SiteLog()
    @State private var showLog = false

    private var start: URL {
        let base: String
        switch LibSite.current.key {
        case "ranobe": base = "https://ranobelib.me/ru/"
        case "manga": base = "https://mangalib.me/ru/"
        case "hentai": base = "https://kz.hentailib.me/ru/"
        default: base = "https://animelib.org/ru/"
        }
        return URL(string: base + path) ?? URL(string: base)!
    }

    var body: some View {
        VStack(spacing: 0) {
            SiteWebView(url: start, log: log)
            Button { showLog = true } label: {
                Label("Журнал запросов: \(log.lines.count)", systemImage: "list.bullet.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
                    .padding(12)
            }
        }
        .navigationTitle("Сайт")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showLog) {
            NavigationStack {
                ScrollView {
                    Text(log.lines.isEmpty ? "Пока пусто. Открой на сайте главу или серию, отметь прочитанное и вернись сюда." : log.lines.joined(separator: "\n"))
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .navigationTitle("Журнал")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { showLog = false } }
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack {
                            Button("Очистить") { log.clear() }
                            Button("Копировать") { UIPasteboard.general.string = log.lines.joined(separator: "\n") }
                        }
                    }
                }
            }
        }
    }
}

/// Журнал запросов для любого сайта: адресная строка, назад/вперёд, все запросы, iframe-ы плееров и видео
struct AnySiteLogView: View {
    @AppStorage("sitelog.lastURL") private var lastURL = "https://animelib.org/"
    @StateObject private var log = SiteLog()
    @StateObject private var box = WebBox()
    @State private var address = ""
    @State private var showLog = false
    @State private var started: URL?
    @FocusState private var editing: Bool

    private func normalized(_ t: String) -> URL? {
        var s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        return URL(string: s)
    }

    private func go() {
        guard let u = normalized(address) else { return }
        lastURL = u.absoluteString
        editing = false
        if let v = box.view { v.load(URLRequest(url: u)) } else { started = u }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { box.view?.goBack() } label: { Image(systemName: "chevron.left") }
                    .disabled(!box.canBack)
                Button { box.view?.goForward() } label: { Image(systemName: "chevron.right") }
                    .disabled(!box.canForward)
                TextField("Адрес сайта", text: $address)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .focused($editing)
                    .onSubmit { go() }
                    .font(.subheadline)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.chip, in: Capsule())
                Button { box.view?.reload() } label: { Image(systemName: "arrow.clockwise") }
            }
            .font(.headline)
            .padding(.horizontal, 12).padding(.vertical, 8)
            if let u = started {
                SiteWebView(url: u, log: log, everything: true, box: box)
            } else {
                Spacer()
            }
            Button { showLog = true } label: {
                Label("Журнал запросов: \(log.lines.count)", systemImage: "list.bullet.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12))
                    .foregroundStyle(.white)
                    .padding(12)
            }
        }
        .navigationTitle("Любой сайт")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if started == nil {
                address = lastURL
                started = normalized(lastURL)
            }
        }
        .onChange(of: box.url) { u in if !editing, !u.isEmpty { address = u; lastURL = u } }
        .sheet(isPresented: $showLog) {
            NavigationStack {
                ScrollView {
                    Text(log.lines.isEmpty
                         ? "Пока пусто. Открой страницу, запусти видео, покликай по сайту и вернись сюда."
                         : log.lines.joined(separator: "\n"))
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .navigationTitle("Журнал")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { showLog = false } }
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack {
                            Button("Очистить") { log.clear() }
                            Button("Копировать") { UIPasteboard.general.string = log.lines.joined(separator: "\n") }
                        }
                    }
                }
            }
        }
    }
}

private struct SectionTintKey: EnvironmentKey { static let defaultValue = Color(hex: "8E8E93") }
extension EnvironmentValues {
    var sectionTint: Color {
        get { self[SectionTintKey.self] }
        set { self[SectionTintKey.self] = newValue }
    }
}

/// Значок строки в настройках: цвет задаёт раздел, а не случай
struct SettingsIcon: View {
    let name: String
    @Environment(\.sectionTint) private var tint
    var body: some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Цвета разделов настроек
enum SettingsTint {
    static let feel = Color(hex: "64D2FF")
    static let reading = Color(hex: "FF9F0A")
    static let playback = Color(hex: "FF375F")
    static let downloads = Color(hex: "0A84FF")
    static let data = Color(hex: "5E5CE6")
    static let profile = Color(hex: "BF5AF2")
    static let backup = Color(hex: "30D158")
    static let dev = Color(hex: "8E8E93")
    static let danger = Color(hex: "FF453A")
}

struct SettingsView: View {
    @State private var imageCacheBytes = 0
    @State private var showDeveloper = false
    @AppStorage("accent.hex") private var accentHex = Theme.defaultAccentHex
    @AppStorage("set.autoNative") private var autoNative = true
    @AppStorage("set.resume") private var resume = true
    @AppStorage("set.autoNext") private var autoNext = true
    @AppStorage("set.kodikDirect") private var kodikDirect = false
    @AppStorage("set.theme") private var appTheme = "system"
    @AppStorage("set.platform") private var platform = "anime"
    @AppStorage("set.haptics") private var haptics = true
    @AppStorage("set.keepAwake") private var keepAwake = true
    @AppStorage("manga.mode.default") private var mangaMode = "auto"
    @AppStorage("manga.tapzones") private var tapZones = true
    @AppStorage("manga.anim") private var mangaAnim = "slide"
    @AppStorage("manga.autobg") private var mangaAutoBG = false
    @AppStorage("novel.mode") private var novelMode = "pages"
    @AppStorage("novel.anim") private var novelAnim = "book"
    @AppStorage("off.wifi") private var offWifi = false
    @AppStorage("off.prefetch") private var offPrefetch = false
    @AppStorage("off.limitGB") private var offLimit = 0
    @AppStorage("off.overflow") private var offOverflow = "refuse"
    @ObservedObject private var offline = OfflineStore.current
    @State private var confirmOffline = false
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var heroLook = ProfileLook.shared
    @State private var custom: Color = Theme.accent
    @State private var info: String?
    @State private var shareItem: ShareItem?
    @State private var showImporter = false
    @State private var showExporter = false
    @State private var restored = false
    @State private var showRestartAlert = false
    @State private var confirmBackupRestore = false
    @State private var showFolderImporter = false
    @State private var backupInfo = ""
    @State private var confirmSignOut = false
    @State private var confirmHistory = false
    @State private var confirmFavorites = false
    @AppStorage("backup.sent") private var backupSent: Double = 0

    private func finishRestore(_ d: Data?, _ reason: String) {
        guard let d else {
            backupInfo = "Файл не прочитался: \(reason)."
            return
        }
        let sum = BackupManager.summary(d)
        if let n = BackupManager.restore(d) {
            backupInfo = "Копия подготовлена (\(n) записей). Применится при следующем запуске. \(sum)"
            restored = true
            showRestartAlert = true
            Haptics.success()
        } else {
            backupInfo = "Не удалось подготовить копию. Действующие данные сохранены. Проверьте формат, свободное место и незавершённое восстановление."
        }
    }

    private let presets: [(String, String)] = [
        ("Фиолетовый", "A87AFF"), ("Розовый", "FF6FA8"), ("Синий", "4F9DFF"),
        ("Бирюзовый", "2EC4B6"), ("Зелёный", "5BD16A"), ("Оранжевый", "FF9F43"), ("Красный", "FF5A5F")
    ]
    private let platforms: [(String, String, String, Bool)] = [
        ("anime", "Аниме", "AnimeLib", true),
        ("ranobe", "Ранобэ", "RanobeLib", true),
        ("manga", "Манга", "MangaLib", true),
        ("hentai", "Хентай", "HentaiLib", true)
    ]

    private func platformIcon(_ id: String) -> String {
        switch id {
        case "ranobe": return "text.book.closed.fill"
        case "manga": return "books.vertical.fill"
        case "hentai": return "flame.fill"
        default: return "play.rectangle.fill"
        }
    }

    private var platformHint: String {
        switch platform {
        case "ranobe": return "Читалка с темами и шрифтами, главы без сети"
        case "manga": return "Страницы или лента, комментарии к главам"
        case "hentai": return "18+, отдельные избранное и история"
        default: return "Плеер с озвучкой и субтитрами, автопереход"
        }
    }

    private func choosePlatform(_ id: String) {
        guard platform != id else { return }
        let p = platforms.first { $0.0 == id }
        PlatformSwitcher.shared.switchTo(id, title: p?.1 ?? "", site: p?.2 ?? "", icon: platformIcon(id))
    }

    private func card<Content: View>(_ title: String, icon: String = "gearshape.fill", tint: Color = Theme.accent,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func groupTitle(_ t: String) -> some View {
        Text(t.uppercased())
            .font(.caption.weight(.bold))
            .tracking(1.2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 10)
            .padding(.leading, 6)
    }

    /// Версия — внизу экрана, здесь только сайт
    private var heroSubtitle: String {
        let pl = platforms.first { $0.0 == platform }?.2 ?? "AnimeLib"
        return auth.user == nil ? pl + " · вход не выполнен" : pl
    }

    private var hero: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                // твоя аватарка (своя из галереи или с сайта); без входа — значок приложения
                Group {
                    if heroLook.useAvatar, let a = heroLook.avatar {
                        ProfileMediaView(media: a, maxPixel: 300)
                    } else if let av = auth.user?.avatar {
                        AnimatedRemoteImage(url: av, maxPixel: 300)
                    } else {
                        Image(systemName: "sparkles.tv.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(auth.user?.username ?? "Yume").font(.title3.weight(.bold)).lineLimit(1)
                    Text(heroSubtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if !offline.allEntries.isEmpty {
            HStack(spacing: 8) {
                heroStat("arrow.down.circle.fill", "\(offline.allEntries.count)", "скачано")
                heroStat("internaldrive.fill", offline.totalBytes == 0 ? "0 МБ" : fmtBytes(offline.totalBytes), "занято")
            }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 0.5))
    }

    private func heroStat(_ icon: String, _ value: String, _ title: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
            Text(value).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: ряды в стиле «Настроек» iOS

    private func iconBadge(_ name: String) -> some View { SettingsIcon(name: name) }

    private var rowDivider: some View { Divider().padding(.leading, 42) }

    private func listCard<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 0.5))
    }

    private func section<C: View>(_ title: String, tint: Color = SettingsTint.dev, footer: String? = nil,
                                  @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase).padding(.horizontal, 18)
            listCard { content() }
                .environment(\.sectionTint, tint)
            if let footer {
                Text(footer.noHyphens).font(.footnote).foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Короткое название в одну строку и, если нужно, серая подпись под ним
    private func rowText(_ title: String, _ subtitle: String?, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.body).foregroundStyle(tint).fixedSize(horizontal: false, vertical: true)
            if let subtitle {
                Text(subtitle.noHyphens).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func toggleRow(_ icon: String, _ title: String, _ subtitle: String? = nil, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            iconBadge(icon)
            rowText(title, subtitle)
            Spacer(minLength: 8)
            Toggle(title, isOn: on).labelsHidden().tint(Theme.accent)
        }
        .padding(.vertical, subtitle == nil ? 9 : 8)
    }

    private func actionRow(_ icon: String, _ title: String, _ subtitle: String? = nil, tint: Color = .primary,
                           _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                iconBadge(icon)
                rowText(title, subtitle, tint: tint)
                Spacer(minLength: 0)
            }
            .padding(.vertical, subtitle == nil ? 12 : 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }

    private func linkRow<D: View>(_ icon: String, _ title: String, _ subtitle: String? = nil, value: String? = nil,
                                  @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink {
            dest()
        } label: {
            HStack(spacing: 12) {
                iconBadge(icon)
                rowText(title, subtitle)
                Spacer(minLength: 8)
                if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.vertical, subtitle == nil ? 12 : 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }

    private func textRow(_ t: String) -> some View {
        Text(t.noHyphens).font(.subheadline).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
    }

    private func segRow(_ title: String, _ sel: Binding<String>, _ options: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Picker(title, selection: sel) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
        }
        .padding(.vertical, 12)
    }

    // MARK: внешний вид

    private func themePreview(_ id: String) -> some View {
        let darkBG = Color(white: 0.11), lightBG = Color(white: 0.96)
        func screen(_ bg: Color, _ fg: Color) -> some View {
            ZStack(alignment: .topLeading) {
                bg
                VStack(alignment: .leading, spacing: 4) {
                    RoundedRectangle(cornerRadius: 2).fill(fg.opacity(0.5)).frame(width: 22, height: 4)
                    RoundedRectangle(cornerRadius: 3).fill(fg.opacity(0.18)).frame(height: 10)
                    RoundedRectangle(cornerRadius: 3).fill(fg.opacity(0.18)).frame(height: 10)
                }
                .padding(7)
            }
        }
        return ZStack {
            if id == "dark" { screen(darkBG, .white) }
            else if id == "light" { screen(lightBG, .black) }
            else { HStack(spacing: 0) { screen(lightBG, .black); screen(darkBG, .white) } }
        }
        .frame(height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.18), lineWidth: 0.5))
    }

    private var platformSwitch: some View {
        VStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(platforms, id: \.0) { pl in
                    let on = platform == pl.0
                    Button { choosePlatform(pl.0) } label: {
                        VStack(spacing: 4) {
                            Image(systemName: platformIcon(pl.0)).font(.system(size: 19, weight: .semibold))
                                .frame(height: 24)
                            Text(pl.1).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background {
                            if on { RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.accent) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(5)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 27, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 27, style: .continuous).stroke(Color.white.opacity(0.07), lineWidth: 0.5))
            Text(platformHint.noHyphens)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
        }
    }

    private var appearanceBlock: some View {
        section("Внешний вид") {
            HStack(spacing: 10) {
                ForEach([("system", "Системная"), ("dark", "Тёмная"), ("light", "Светлая")], id: \.0) { t in
                    let on = appTheme == t.0
                    Button { Haptics.select(); appTheme = t.0 } label: {
                        VStack(spacing: 8) {
                            themePreview(t.0)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.accent, lineWidth: on ? 2.5 : 0))
                            Text(t.1).font(.footnote.weight(on ? .semibold : .regular))
                                .foregroundStyle(on ? Theme.accent : Color.primary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 14)
            rowDivider
            HStack {
                Text("Цвет раздела: " + LibSite.current.title).font(.subheadline.weight(.semibold))
                Spacer()
                Button("Сбросить") {
                    Haptics.select()
                    PlatformSwitcher.applyAccent(PlatformSwitcher.defaultHex(platform), platform: platform)
                }.font(.footnote)
            }
            Text("Цвет сохраняется отдельно для каждой платформы.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 0) {
                ForEach(presets, id: \.1) { p in
                    let on = accentHex.uppercased() == p.1
                    Circle()
                        .fill(Color(hex: p.1))
                        .frame(width: 30, height: 30)
                        .overlay { if on { Image(systemName: "checkmark").font(.caption2.bold()).foregroundStyle(.white) } }
                        .padding(3)
                        .overlay(Circle().stroke(Color(hex: p.1), lineWidth: on ? 2 : 0))
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            Haptics.select()
                            PlatformSwitcher.applyAccent(p.1, platform: platform)
                        }
                }
                ColorPicker("Свой цвет", selection: $custom, supportsOpacity: false)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                    .onChange(of: custom) { c in
                        PlatformSwitcher.applyAccent(c.hexString, platform: platform)
                    }
            }
            .padding(.vertical, 14)
        }
    }

    // MARK: чтение и просмотр

    private var feelBlock: some View {
        section("Отклик", tint: SettingsTint.feel) {
            toggleRow("hand.tap.fill", "Вибрация", "при нажатиях", $haptics)
                .onChange(of: haptics) { on in if on { Haptics.bump() } }
            rowDivider
            toggleRow("sun.max.fill", "Не гасить экран", "пока читаешь или смотришь", $keepAwake)
        }
    }

    private var ranobeBlock: some View {
        section("Чтение ранобэ", tint: SettingsTint.reading,
                footer: "В режиме «Страницы» глава режется на страницы по размеру экрана. Шрифт и тему можно менять в самой читалке.") {
            segRow("Режим", $novelMode, [("pages", "Страницы"), ("scroll", "Прокрутка")])
            rowDivider
            segRow("Листание", $novelAnim, [("slide", "Сдвиг"), ("fade", "Плавно"), ("book", "Как в книге")])
        }
    }

    private var mangaBlock: some View {
        section("Чтение манги", tint: SettingsTint.reading,
                footer: "Режим можно поменять для каждого тайтла прямо в читалке, он запомнится.") {
            segRow("Режим по умолчанию", $mangaMode, [("auto", "Авто"), ("pages", "Страницы"), ("scroll", "Лента")])
            rowDivider
            segRow("Листание", $mangaAnim, [("slide", "Сдвиг"), ("fade", "Плавно"), ("book", "Как в книге")])
            rowDivider
            toggleRow("hand.point.up.left.fill", "Тап по краям", "листает страницы", $tapZones)
            rowDivider
            toggleRow("rectangle.inset.filled", "Фон под страницу", "белый или чёрный по краям", $mangaAutoBG)
        }
    }

    private var playbackBlock: some View {
        section("Воспроизведение", tint: SettingsTint.playback,
                footer: "Kodik открывается в веб-плеере: выбери качество и нажми «на весь экран» — включится родной плеер iOS.") {
            toggleRow("play.rectangle.fill", "Родной плеер iOS", "на весь экран", $autoNative)
            rowDivider
            toggleRow("bolt.fill", "Kodik без веб-плеера", "сразу родной плеер", $kodikDirect)
            rowDivider
            toggleRow("gobackward", "С места остановки", "продолжать серию, где закончил", $resume)
            rowDivider
            toggleRow("forward.end.fill", "Автопереход", "следующая серия после конца", $autoNext)
        }
    }

    // MARK: данные

    private var downloadsBlock: some View {
        section("Загрузки", tint: SettingsTint.downloads) {
            NavigationLink(value: OfflineRoute.downloads) {
                HStack { iconBadge("tray.and.arrow.down.fill"); rowText("Центр загрузок", nil); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary) }
                    .padding(.vertical, 12)
            }
            .buttonStyle(.pressable)
            rowDivider
            NavigationLink(value: OfflineRoute.library) {
                HStack(spacing: 12) {
                    iconBadge("arrow.down.circle.fill")
                    rowText("Скачанное", nil)
                    Spacer(minLength: 8)
                    Text(offline.allEntries.isEmpty ? "пусто" : "\(offline.allEntries.count) · \(fmtBytes(offline.totalBytes))")
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 12).contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            rowDivider
            HStack(spacing: 12) {
                iconBadge("externaldrive.fill")
                rowText("Лимит места", nil)
                Spacer(minLength: 8)
                Picker("Лимит места", selection: $offLimit) {
                    Text("Без лимита").tag(0)
                    ForEach([1, 2, 3, 5, 10, 20, 50], id: \.self) { Text("\($0) ГБ").tag($0) }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .tint(.secondary)
            }
            .padding(.vertical, 6)
            if offLimit > 0 {
                rowDivider
                segRow("При превышении", $offOverflow, [("refuse", "Отказаться"), ("purge", "Удалять прочитанное")])
                textRow("Занято \(fmtBytes(OfflineStore.usedBytes)) из \(offLimit) ГБ. «Отказаться» — загрузка встанет на лимите, «Удалять прочитанное» — сначала сотрутся самые давние прочитанные главы.")
            }
            rowDivider
            toggleRow("wifi", "Только по Wi‑Fi", nil, $offWifi)
                .onChange(of: offWifi) { _ in DownloadManager.shared.refreshScheduling() }
            rowDivider
            toggleRow("arrow.down.to.line", "Докачивать вперёд", "3 следующие главы при чтении", $offPrefetch)
            if offline.totalBytes > 0 {
                rowDivider
                actionRow("trash.fill", "Удалить все загрузки", tint: .red) { confirmOffline = true }
            }
        }
        .confirmationDialog("Удалить все скачанные главы?", isPresented: $confirmOffline, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                let storage: OfflineTitleStorage = offline === OfflineStore.manga ? .manga : .ranobe
                let keys = Set(offline.entries.keys.map { OfflineTitleKey(storage: storage, title: $0) })
                Task {
                    let errors = await DownloadManager.shared.deleteSavedTitles(keys)
                    if !errors.isEmpty { DownloadManager.shared.notice = errors.joined(separator: "\n") }
                }
            }
        }
    }

    private var dataBlock: some View {
        section("Данные", tint: SettingsTint.data, footer: info) {
            HStack(spacing: 12) {
                iconBadge("photo.stack.fill")
                rowText("Кэш картинок", fmtBytes(imageCacheBytes) + " · обложки и страницы")
                Spacer(minLength: 8)
                Button("Очистить") {
                    Haptics.tap()
                    ImageLoader.clearAllCaches()
                    imageCacheBytes = ImageLoader.cachesBytes
                    info = "Кэш картинок очищен. Скачанные главы на месте."
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .buttonStyle(.pressable)
                .disabled(imageCacheBytes == 0)
                .accessibilityLabel("Очистить кэш картинок")
            }
            .padding(.vertical, 9)
            .onAppear { imageCacheBytes = ImageLoader.cachesBytes }
            rowDivider
            linkRow("network", "Сеть и запросы", "Очередь, ограничения, кэш") { NetworkStatusView() }
        }
    }

    /// Шапка, аватарка и статистика — одним разделом
    private var profileLookBlock: some View {
        section("Профиль", tint: SettingsTint.profile) {
            linkRow("paintbrush.fill", "Шапка и аватарка", "фото, GIF или видео — видны только тебе") { ProfileAppearanceView() }
            rowDivider
            linkRow("chart.bar.xaxis", "Моя активность", "серия дней, сколько прочитано и просмотрено") { StatsView() }
        }
    }

    /// Сбросы отдельно от обычных пунктов, каждый — с подтверждением
    private var resetBlock: some View {
        section("Сброс", tint: SettingsTint.danger,
                footer: auth.user != nil ? "Тайтлы из твоих списков на сайте вернутся в «Избранное» при следующей синхронизации." : nil) {
            actionRow("clock.arrow.circlepath", "Сбросить историю", "прогресс чтения и просмотра", tint: .red) { confirmHistory = true }
            rowDivider
            actionRow("heart.slash.fill", "Очистить избранное", "на всех платформах", tint: .red) { confirmFavorites = true }
        }
        .confirmationDialog("Сбросить историю просмотра и чтения?", isPresented: $confirmHistory, titleVisibility: .visible) {
            Button("Сбросить", role: .destructive) {
                ProgressStore.shared.clear(); HistoryStore.shared.clear()
                HistoryStore.novels.clear(); HistoryStore.manga.clear(); HistoryStore.hentai.clear(); ReadStore.shared.clear(); ReadPosStore.shared.clear()
                info = "История просмотра и чтения сброшена"
            }
        }
        .confirmationDialog("Очистить избранное?", isPresented: $confirmFavorites, titleVisibility: .visible) {
            Button("Очистить", role: .destructive) {
                FavoritesStore.shared.clear(); FavoritesStore.novels.clear(); FavoritesStore.manga.clear(); FavoritesStore.hentai.clear()
                info = "Избранное очищено"
            }
        }
    }

    private var hasDataToLose: Bool {
        !(FavoritesStore.shared.items.isEmpty && FavoritesStore.novels.items.isEmpty
          && FavoritesStore.manga.items.isEmpty && FavoritesStore.hentai.items.isEmpty
          && HistoryStore.shared.items.isEmpty && HistoryStore.novels.items.isEmpty
          && HistoryStore.manga.items.isEmpty && HistoryStore.hentai.items.isEmpty)
    }

    @ViewBuilder
    private var backupWarning: some View {
        let days = backupSent == 0 ? nil : Int((Date().timeIntervalSince1970 - backupSent) / 86400)
        if hasDataToLose, days == nil || days! >= 7 {
            Button {
                if let u = BackupManager.shareURL() { backupSent = Date().timeIntervalSince1970; shareItem = ShareItem(url: u) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.icloud.fill").font(.title3).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(days.map { "Копия не отправлялась \($0) дн." } ?? "Копия ещё не отправлялась")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text("Отправь файл в Telegram или Файлы: при переустановке данные не пропадут.".noHyphens)
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "square.and.arrow.up").foregroundStyle(Theme.accent)
                }
                .padding(14)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.orange.opacity(0.35), lineWidth: 0.5))
            }
            .buttonStyle(.pressable)
        }
    }

    /// Внутри только действия, пояснение — подписью под карточкой
    private var backupBlock: some View {
        section("Резервная копия", tint: SettingsTint.backup,
                footer: "Прогресс, избранное, история и настройки. Скачанные главы и видео профиля не входят в копию. Перед удалением приложения экспортируй её. Восстановление существующих данных требует подтверждения и перезапуска.") {
            HStack(spacing: 12) {
                iconBadge("folder.fill")
                rowText("Файл копии",
                        "Файлы → На iPhone → Yume" + (BackupManager.lastAuto.map { " · \(ruDate($0))" } ?? ""))
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
            rowDivider
            actionRow("arrow.down.doc.fill", "Загрузить копию", "из папки приложения") {
                confirmBackupRestore = true
            }
            rowDivider
            actionRow("square.and.arrow.up.fill", "Отправить копию", "в Telegram, Файлы и т. п.") {
                if let u = BackupManager.shareURL() { backupSent = Date().timeIntervalSince1970; shareItem = ShareItem(url: u) }
                else { backupInfo = "Не удалось подготовить файл." }
            }
            if restored {
                rowDivider
                actionRow("power", "Закрыть приложение", "чтобы применить копию") { exit(0) }
            }
            if BackupManager.restoreNeedsAttention {
                rowDivider
                textRow("Не удалось применить отложенную копию. Исходные данные и файл копии сохранены.")
                actionRow("xmark.circle", "Отменить отложенное восстановление", "не удалять исходный файл") {
                    BackupManager.cancelPendingRestore()
                    backupInfo = "Восстановление отменено. Файл сохранён."
                    restored = false
                }
            }
            if !backupInfo.isEmpty {
                rowDivider
                textRow(backupInfo)
            }
        }
        .sheet(item: $shareItem) { item in ShareSheet(url: item.url) }
    }

    private var devBlock: some View {
        section("Для разработчика", tint: SettingsTint.dev) {
            linkRow("waveform.path.ecg", "Журнал запросов сайта", "чтобы настроить синхронизацию с сайтом") { SiteLogView() }
            rowDivider
            linkRow("globe", "Любой сайт", "открыть адрес и записать все его запросы") { AnySiteLogView() }
        }
    }

    @ViewBuilder
    private var accountBlock: some View {
        if let u = auth.user {
            listCard {
                Button { confirmSignOut = true } label: {
                    Text("Выйти из аккаунта \(u.username)")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.red)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
            }
        } else {
            Text("Вход — во вкладке «Профиль».")
                .font(.footnote).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var versionFooter: some View {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let host = URL(string: LibSite.current.origin)?.host ?? "animelib.org"
        return VStack(spacing: 2) {
            Text("Yume \(v)").font(.footnote.weight(.semibold))
            Text("Данные: \(host) · неофициальное приложение")
                .font(.caption)
        }
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // заголовок как на остальных вкладках: на той же высоте, без пустой полосы сверху
                    Text("Настройки")
                        .font(.largeTitle.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, -4)
                        .padding(.bottom, -10)
                    backupWarning
                    hero
                    groupTitle("Платформа и оформление")
                    platformSwitch
                    appearanceBlock
                    groupTitle("Чтение и просмотр")
                    feelBlock
                    if platform == "ranobe" { ranobeBlock }
                    if platform == "manga" || platform == "hentai" { mangaBlock }
                    // каждый раздел — только там, где он работает
                    if platform == "anime" { playbackBlock } else { downloadsBlock }
                    groupTitle("Память и данные")
                    dataBlock
                    backupBlock
                    WidgetSettingsPanel()
                    groupTitle("Личный профиль")
                    profileLookBlock
                    DisclosureGroup("Для разработчика", isExpanded: $showDeveloper) {
                        devBlock
                    }
                    .padding(16)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
                    groupTitle("Управление аккаунтом и сброс")
                    resetBlock
                    accountBlock
                    versionFooter
                }
                .padding(14)
                .padding(.bottom, 24)
            }
            .statusBarBlur()
            .background(AppBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: OfflineRoute.self) { route in
                switch route {
                case .library: OfflineLibraryView(store: offline)
                case .downloads: DownloadCenterView()
                case .title(let id): OfflineTitleView(store: offline, novelID: id)
                }
            }
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { auth.signOut() }
                Button("Отмена", role: .cancel) {}
            }
            .confirmationDialog("Применить резервную копию?", isPresented: $confirmBackupRestore, titleVisibility: .visible) {
                Button("Подготовить восстановление", role: .destructive) {
                    let r = BackupManager.readAppFolderCopy()
                    finishRestore(r.0, r.1)
                }
                Button("Отмена", role: .cancel) {}
            } message: {
                Text("Копия заменит соответствующие записи при следующем запуске. Перед изменениями текущие данные сохранятся отдельным файлом.")
            }
            .alert("Копия подготовлена", isPresented: $showRestartAlert) {
                Button("Закрыть приложение") { UserDefaults.standard.synchronize(); exit(0) }
            } message: {
                Text("Чтобы всё подхватилось, приложение закроется. Открой Yume снова.")
            }
        }
    }
}

// MARK: - Навигация между вкладками
@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var tab = 0
    @Published var universalSearchRequest: UUID?
    func openUniversalSearch() { universalSearchRequest = UUID() }
    @Published var pendingQuery: String?
    @Published var pendingSort: CatalogFilter.SortOption?
    @Published var pendingGenres: Set<Int>?
    @Published var pendingTags: Set<Int>?
    @Published var toast: String?
    /// Избранное с фильтром: статус («Читаю»…) или своя папка сайта («Любимые»…)
    @Published var pendingFavStatus: ListStatus?
    @Published var pendingFavFolder: Int?

    func openFavorites(status: ListStatus? = nil, folder: Int? = nil) {
        pendingFavStatus = status
        pendingFavFolder = folder
        tab = 2
    }

    /// Каталог с одним выбранным жанром или тегом (по нажатию на него на странице тайтла).
    func openCatalog(genre: Int? = nil, tag: Int? = nil) {
        pendingQuery = ""
        pendingSort = .views
        pendingGenres = genre.map { [$0] } ?? []
        pendingTags = tag.map { [$0] } ?? []
        tab = 1
    }

    func openCatalog(query: String = "", sort: CatalogFilter.SortOption? = nil) {
        pendingQuery = query
        pendingSort = sort ?? .views
        tab = 1
    }
}

// MARK: - История просмотра («Продолжить смотреть»)
struct HistoryItem: Codable, Identifiable {
    let anime: Anime
    var episodeID: Int
    var episodeTitle: String
    var updated: Date
    var id: Int { anime.id }
}

@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore(key: "history.v1")
    static let novels = HistoryStore(key: "history.novels.v1")
    static let manga = HistoryStore(key: "history.manga.v1")
    static let hentai = HistoryStore(key: "history.hentai.v1")
    static var current: HistoryStore {
        let site = LibSite.current
        if site.isHentai { return hentai }
        return site.isManga ? manga : (site.isRanobe ? novels : shared)
    }
    @Published private(set) var items: [HistoryItem] = []
    private let key: String

    init(key: String) {
        self.key = key
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([HistoryItem].self, from: d) {
            items = v
        }
    }

    func recordChapter(anime: Anime, chapterID: Int, title: String) {
        FavMetaStore.shared.markSeen(anime)
        items.removeAll { $0.anime.id == anime.id }
        items.insert(HistoryItem(anime: anime, episodeID: chapterID, episodeTitle: title, updated: Date()), at: 0)
        if items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    func record(anime: Anime, episode: EpisodeShort) {
        FavMetaStore.shared.markSeen(anime)
        items.removeAll { $0.anime.id == anime.id }
        items.insert(HistoryItem(anime: anime, episodeID: episode.id,
                                 episodeTitle: episode.title, updated: Date()), at: 0)
        if items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    func remove(_ animeID: Int) {
        items.removeAll { $0.anime.id == animeID }
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
        WidgetBridge.shared.refresh()
    }
}

// MARK: - Главная
@MainActor
final class HomeViewModel: ObservableObject {
    private let networkSite = LibSite.current
    @Published var fresh: [Anime] = []
    @Published var popular: [Anime] = []
    @Published var newest: [Anime] = []
    @Published var top: [Anime] = []
    @Published var isLoading = false
    @Published var loadingMore = false
    @Published var error: String?
    private var popularPage = 1
    private var popularHasNext = true
    /// последняя причина неудачи — показываем под ошибкой, чтобы было понятно, что случилось
    private var lastFail: String?

    var canLoadMorePopular: Bool { popularHasNext && !popular.isEmpty }

    private func fetch(_ sort: CatalogFilter.SortOption, page: Int = 1) async -> (items: [Anime], hasNext: Bool)? {
        var f = CatalogFilter()
        f.sortBy = sort
        if sort == .rating {
            guard let r = try? await RequestGate.inBackground({
                try await AnimelibAPI.shared.catalogRated(filter: f, startPage: page, site: networkSite)
            }) else { return nil }
            return (r.items, r.hasNext)
        }
        do { return try await AnimelibAPI.shared.catalog(filter: f, page: page, site: networkSite) } catch {
            if !(error is CancellationError) { lastFail = error.localizedDescription }
            return nil
        }
    }

    func load(force: Bool = false) async {
        guard !isLoading else { return }
        if !force && !fresh.isEmpty { return }
        isLoading = true
        defer { isLoading = false }
        func uniq(_ l: [Anime]) -> [Anime] { var seen = Set<Int>(); return l.filter { seen.insert($0.id).inserted } }
        // Каждая лента показывается, как только пришла: «Лучшее по рейтингу» перебирает много страниц
        // и раньше задерживало весь экран.
        enum Part { case fresh, popular, newest, top }
        var gotAny = false
        await withTaskGroup(of: (Part, (items: [Anime], hasNext: Bool)?).self) { group in
            group.addTask { (.fresh, await self.fetch(.lastEpisode)) }
            group.addTask { (.popular, await self.fetch(.views)) }
            group.addTask { (.newest, await self.fetch(.newest)) }
            group.addTask { (.top, await self.fetch(.rating)) }
            for await (part, res) in group {
                guard let r = res else { continue }
                gotAny = true
                let list = uniq(r.items)
                switch part {
                case .fresh: fresh = list
                case .popular: popular = list; popularPage = 1; popularHasNext = r.hasNext
                case .newest: newest = list
                case .top: top = list
                }
                // Обложки тех же размеров, что берут карточки, иначе подгрузка уходит впустую.
                switch part {
                case .fresh:
                    ImageLoader.prefetch(list.prefix(14).compactMap { $0.imageURL }, maxPixel: 480)
                case .newest:
                    ImageLoader.prefetch(list.prefix(10).compactMap { $0.posterURL ?? $0.imageURL }, maxPixel: 420)
                case .popular:
                    ImageLoader.prefetch(list.prefix(1).compactMap { $0.posterURL }, maxPixel: 720)
                    ImageLoader.prefetch(list.dropFirst().prefix(14).compactMap { $0.posterURL }, maxPixel: AnimeRow.thumbPixels)
                case .top:
                    ImageLoader.prefetch(list.prefix(10).compactMap { $0.imageURL }, maxPixel: 480)
                }
            }
        }
        error = gotAny ? nil : (RateLimitState.shared.until != nil
                                ? "Сайт ограничил запросы. Повторите после окончания ожидания."
                                : "Не удалось загрузить данные." + (lastFail.map { "\n\($0)" } ?? " Проверьте соединение."))
        lastFail = nil
    }

    func morePopular() async {
        guard !loadingMore, popularHasNext else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let r = await fetch(.views, page: popularPage + 1) {
            let known = Set(popular.map { $0.id })
            popular += r.items.filter { !known.contains($0.id) }
            popularPage += 1
            popularHasNext = r.hasNext && !r.items.isEmpty
        } else {
            popularHasNext = false
        }
    }
}

struct ProfileScrollKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

extension View {
    /// Мягкое размытие под часами: содержимое уезжает под строку состояния, как в системных приложениях
    func statusBarBlur(opacity: Double = 1) -> some View {
        overlay(alignment: .top) {
            GeometryReader { g in
                StatusBarFill(height: g.safeAreaInsets.top)
            }
            .ignoresSafeArea(edges: .top)
            .opacity(opacity)
            .allowsHitTesting(false)
        }
    }
}

struct TopBlur: View {
    let inset: CGFloat
    var body: some View {
        StatusBarFill(height: inset)
            .offset(y: -inset)
    }
}

/// Полоса под часами: плотное размытие и лёгкое затемнение фоном, чтобы текст под ней не читался поверх часов.
struct StatusBarFill: View {
    let height: CGFloat
    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            Color(uiColor: .systemBackground).opacity(0.35)
        }
        .frame(height: height + 22)
        .mask(LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: 0.7),
            .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom))
        .allowsHitTesting(false)
    }
}

extension View {
    /// Маленькая стеклянная капсула для бейджей и кнопок (на iOS 26 настоящее стекло, ниже — блюр).
    @ViewBuilder func glassCapsule() -> some View {
        glassShape(Capsule())
    }

    /// Настоящее стекло iOS 26 (подчиняется системным настройкам прозрачности), ниже — обычный блюр.
    @ViewBuilder func glassShape<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

struct SectionHeader: View {
    let title: String
    var action: (() -> Void)? = nil
    var actionTitle: String? = nil

    var body: some View {
        HStack {
            if let action, actionTitle == nil {
                Button(action: action) {
                    HStack(spacing: 4) {
                        Text(title).font(.title3.bold())
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.pressable)
            } else {
                Text(title).font(.title3.bold())
            }
            Spacer()
            if let action, let t = actionTitle {
                Button(t, action: action).font(.footnote).foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 14)
    }
}

/// Компактная иконка-пометка на обложке: «НОВОЕ» — искра, «НОВАЯ ГЛАВА» — плюс главы. Почти не закрывает обложку.
struct UpdateMark: View {
    let text: String
    private var isNew: Bool { text == "НОВОЕ" }
    var body: some View {
        Image(systemName: isNew ? "sparkles" : "plus")
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background {
                if isNew {
                    Circle().fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Circle().fill(Color.black.opacity(0.55))
                }
            }
            .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.6))
            .padding(6)
            .accessibilityLabel(text)
    }
}

/// Сколько глав/серий и когда вышла последняя — для подписи в «Свежих главах». Один запрос на тайтл, с кэшем.
@MainActor
final class FreshInfo: ObservableObject {
    struct Info { var count: Int?; var date: Date?; var num: String? }
    static let shared = FreshInfo()
    @Published private(set) var items: [String: Info] = [:]
    private var loading = Set<String>()
    private func key(_ a: Anime) -> String { "\(LibSite.current.key)-\(a.id)" }
    func get(_ a: Anime) -> Info? { items[key(a)] }
    private struct Saved: Codable { var count: Int?; var date: Date?; var num: String?; var at: Date }
    private var disk: [String: Saved] = {
        guard let d = UserDefaults.standard.data(forKey: "freshinfo.v2"),
              let v = try? JSONDecoder().decode([String: Saved].self, from: d) else { return [:] }
        return v.filter { Date().timeIntervalSince($0.value.at) < 6 * 3600 }
    }()

    func load(_ a: Anime) async {
        let site = LibSite.current
        let session = AuthStore.shared.sessionStamp
        let k = "\(site.key)-\(a.id)"
        guard !Task.isCancelled, items[k] == nil, !loading.contains(k) else { return }
        if let s = disk[k], Date().timeIntervalSince(s.at) < 6 * 3600 {
            items[k] = Info(count: s.count, date: s.date, num: s.num)
            return
        }
        loading.insert(k)
        defer { loading.remove(k) }
        let r = await RequestGate.inBackground { await AnimelibAPI.shared.updateInfo(slug: a.slugUrl, site: site, session: session) }
        guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
        var v = Info(count: r.count, date: r.date.flatMap(parseLibDate), num: nil)
        // манга и ранобэ: номер и дата последней главы — из списка глав
        if site.isBook, let slug = a.slugUrl, !slug.isEmpty,
           let list = try? await RequestGate.inBackground({ try await NovelService.chapters(slug: slug, site: site, authSnapshot: .captured(session.token)) }),
           let last = list.last {
            v.num = last.number
            if let d = list.compactMap({ $0.date }).max() { v.date = d }
            if v.count == nil { v.count = list.count }
        }
        guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
        items[k] = v
        if v.count != nil || v.date != nil || v.num != nil {
            disk[k] = Saved(count: v.count, date: v.date, num: v.num, at: Date())
            if let d = try? JSONEncoder().encode(disk) { UserDefaults.standard.set(d, forKey: "freshinfo.v2") }
        }
    }
}

struct PosterCard: View {
    let anime: Anime
    var width: CGFloat = 124
    /// Необязательная пометка в правом верхнем углу («Новое» и т. п.)
    var mark: String? = nil
    /// Подпись под названием: тип и что вышло («Манхва · 87 гл. · сегодня»)
    var showFresh = false
    /// Число оценок под названием (в «Лучшем по рейтингу»)
    var showVotes = false
    @ObservedObject private var fresh = FreshInfo.shared

    private var subtitle: String {
        var parts: [String] = []
        let book = LibSite.current.isBook
        if showFresh, let f = fresh.get(anime) {
            // в «Свежих главах» главное — что вышло и когда
            if book, let n = f.num, !n.isEmpty { parts.append("Гл. \(n)") }
            else if let n = f.count, n > 0 { parts.append(book ? "\(n) гл." : "\(n) эп.") }
            if let d = f.date { parts.append(ChapterAge.ago(d)) }
        }
        if parts.isEmpty, let t = anime.type?.title, !t.isEmpty { parts.append(t) }
        if showVotes, let v = anime.rateVotes, v > 0 { parts.append("\(fmtVotes(v)) оц.") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RemoteImage(url: width > 140 ? anime.posterURL : anime.imageURL, maxPixel: width > 140 ? 720 : 480)
                .frame(width: width, height: width * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.chip, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if let mark { UpdateMark(text: mark) }
                }
                .overlay(alignment: .bottomLeading) {
                    if let r = anime.rateAvg { RatingBadge(text: r, compact: true).padding(6) }
                }
            Text(anime.cardTitle)
                .font(width > 140 ? .subheadline.weight(.medium) : .footnote.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)
            }
        }
        .contentShape(Rectangle())
        .task(id: anime.id) { if showFresh { await fresh.load(anime) } }
    }
}

struct AnimeRow: View {
    /// Миниатюра 62×93 pt — это 279 пикселей экрана по длинной стороне; 300 хватает без потери резкости.
    static let thumbPixels: CGFloat = 300
    let anime: Anime
    var rank: Int? = nil
    /// Лёгкий вид без плашки: обложка, название, рейтинг.
    var light = false
    /// Статус из твоих списков — маленький значок на обложке
    var status: ListStatus? = nil
    /// Показать число оценок рядом с рейтингом
    var showVotes = false

    private var subtitle: String {
        [anime.type?.title, anime.status?.title, LibSite.current.isBook ? nil : anime.episodesCount.map { "\($0) эп." }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            if let rank {
                if light {
                    Text("\(rank)")
                        .font(.system(size: rank >= 10 ? 22 : 28, weight: .heavy, design: .rounded))
                        .foregroundStyle(rank <= 3
                                         ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accent2],
                                                                        startPoint: .top, endPoint: .bottom))
                                         : AnyShapeStyle(Color.secondary.opacity(0.55)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 38)
                } else {
                    Text("\(rank)")
                        .font(.headline.bold())
                        .foregroundStyle(rank <= 3 ? Theme.accent : Color.secondary)
                        .frame(width: 22)
                }
            }
            RemoteImage(url: light ? anime.posterURL : anime.imageURL, maxPixel: AnimeRow.thumbPixels)
                .frame(width: 52, height: 78)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topLeading) {
                    if let status { StatusBadge(status: status, book: LibSite.current.isBook, size: 18) }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(anime.cardTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if let r = anime.rateAvg {
                if light {
                    // в списке — просто звезда и цифра: капсула нужна только поверх пёстрой обложки
                    VStack(alignment: .trailing, spacing: 1) {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.accent)
                            Text(r).font(.subheadline.weight(.semibold).monospacedDigit())
                        }
                        if showVotes, let v = anime.rateVotes, v > 0 {
                            Text(fmtVotes(v)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize()
                } else {
                    RatingBadge(text: r)
                }
            }
        }
        .padding(light ? EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0) : EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
        .background {
            if !light { RoundedRectangle(cornerRadius: 16).fill(Theme.card) }
        }
        .overlay(alignment: .bottom) {
            if light { Divider().opacity(0.5).padding(.leading, 50) }
        }
        .contentShape(Rectangle())
    }
}

/// Первое место списка «Сейчас смотрят/читают»: крупная карточка с размытым фоном из обложки.
struct PopularHero: View {
    let anime: Anime
    @State private var tint: Color?

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            BlurredCover(url: anime.posterURL, radius: 28, scale: 1.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // окрашиваем цветом обложки, как «Выбор дня», а не серым затемнением
                .overlay(LinearGradient(colors: [(tint ?? Theme.accent).opacity(0.5), .black.opacity(0.62)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing))
            HStack(alignment: .bottom, spacing: 16) {
                RemoteImage(url: anime.posterURL, maxPixel: 720)
                    .frame(width: 112, height: 168)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
                VStack(alignment: .leading, spacing: 8) {
                    Label("№1 сейчас", systemImage: "flame.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .glassCapsule()
                    Text(anime.cardTitle)
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Text([anime.type?.title, LibSite.current.isBook ? nil : anime.episodesCount.map { "\($0) эп." }]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                    if let r = anime.rateAvg {
                        RatingBadge(text: r)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .task(id: anime.id) { tint = await CoverTint.color(anime.posterURL ?? anime.imageURL) }
    }
}

struct ContinueCard: View {
    let item: HistoryItem
    @ObservedObject private var progress = ProgressStore.shared

    var body: some View {
        let p = LibSite.current.isBook ? nil : progress.get(item.episodeID)
        HStack(spacing: 12) {
            RemoteImage(url: item.anime.imageURL)
                .frame(width: 44, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 5) {
                Text(item.anime.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.episodeTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let p, p.position > 5 {
                    Text(p.duration > 0 ? "\(formatTime(p.position)) из \(formatTime(p.duration))" : formatTime(p.position))
                        .font(.caption2)
                        .foregroundStyle(Theme.accent)
                    if p.duration > 0 {
                        ProgressView(value: min(p.position / p.duration, 1))
                            .tint(Theme.accent)
                    }
                }
                if LibSite.current.isBook, let rp = ReadPosStore.shared.get(item.anime.readKey),
                   rp.c == item.episodeID, rp.pct > 0 {
                    Text("Прочитано \(rp.pct)%").font(.caption2).foregroundStyle(Theme.accent)
                    ProgressView(value: Double(rp.pct) / 100).tint(Theme.accent)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(width: 240)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .background {
            CoverTintLayer(url: item.anime.imageURL, strength: 0.4, horizontal: true)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5))
    }
}

/// Единая плашка рейтинга: белая звезда на тёмной капсуле, как на обложках в каталоге.
struct RatingBadge: View {
    let text: String
    /// Плотность тёмной подложки: плотная, чтобы читалась и на светлых обложках
    var opacity: Double = 0.74
    /// Маленькая — для обложек в сетке и лентах
    var compact = false
    var body: some View {
        HStack(spacing: 4) {
            // звезда цветом акцента — как в списках без плашки
            Image(systemName: "star.fill").foregroundStyle(Theme.accent)
            Text(text).foregroundStyle(.white).monospacedDigit()
        }
            .font(compact ? .caption2.bold() : .caption.bold())
            .padding(.horizontal, compact ? 8 : 9).padding(.vertical, 4)
            .background(Color.black.opacity(opacity), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.5))
    }
}

/// Размытая обложка для фона. Размытие делается один раз в фоне по маленькой картинке и кэшируется,
/// а не пересчитывается видеочипом в каждом кадре прокрутки (как `.blur`). На вид то же, заряда тратит меньше.
/// Общий контекст Core Image для размытия обложек (вне View, чтобы использовать из фоновых задач).
enum BlurContext {
    static let ci = CIContext(options: [.cacheIntermediates: false])
}

struct BlurredCover: View {
    let url: URL?
    /// Радиус в точках экрана, как у `.blur(radius:)`
    var radius: CGFloat
    var scale: CGFloat = 1
    @State private var image: UIImage?

    private static let source: CGFloat = 160

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .scaleEffect(scale)
                        .transition(.opacity)
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .task(id: url) { await load() }
    }

    private func load() async {
        guard let url else { image = nil; return }
        let key = "\(url.absoluteString)#blur\(Int(radius))" as NSString
        if let c = ImageCache.shared.object(forKey: key) { image = c; return }
        guard let src = await ImageLoader.shared.image(url, referer: LibSite.current.referer, maxPixel: Self.source) else { return }
        // Радиус в пикселях маленькой картинки: экран ~390 pt по ширине.
        let r = radius * Self.source / 390
        let out = await Task.detached(priority: .utility) { BlurredCover.blur(src, r) }.value
        guard let out else { return }
        ImageCache.store(out, key)
        withAnimation(.easeOut(duration: 0.2)) { image = out }
    }

    nonisolated private static func blur(_ img: UIImage, _ r: CGFloat) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        let input = CIImage(cgImage: cg)
        guard let f = CIFilter(name: "CIGaussianBlur") else { return nil }
        f.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        f.setValue(max(r, 1), forKey: kCIInputRadiusKey)
        guard let o = f.outputImage?.cropped(to: input.extent),
              let res = BlurContext.ci.createCGImage(o, from: input.extent) else { return nil }
        return UIImage(cgImage: res)
    }
}

struct TodayHero: View {
    let anime: Anime
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var fresh = FreshInfo.shared
    /// Строка в пустом месте карточки: описание, а без него — тип, сколько глав и когда обновлялось
    private var blurb: String {
        if let s = anime.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        var parts: [String] = []
        if let t = anime.type?.title, !t.isEmpty { parts.append(t) }
        let book = LibSite.current.isBook
        if let f = fresh.get(anime) {
            if let n = f.count, n > 0 { parts.append(book ? "\(n) гл." : "\(n) эп.") }
            if let d = f.date { parts.append("обновлено " + ChapterAge.ago(d)) }
        } else if !book, let n = anime.episodesCount, n > 0 { parts.append("\(n) эп.") }
        return parts.joined(separator: " · ")
    }
    private var todayMeta: String {
        let g = (anime.genres ?? []).map { $0.title }.filter { !$0.isEmpty }.prefix(2)
        if !g.isEmpty { return g.joined(separator: " · ") }
        return [anime.status?.title, LibSite.current.isBook ? nil : anime.episodesCount.map { "\($0) эп." }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    /// Доминантный цвет обложки — им окрашена карточка (как в Apple Music)
    @State private var tint: Color?

    var body: some View {
        let dark = scheme == .dark
        let c = tint ?? Theme.accent
        // светлая тема: светлая пастельная карточка с тёмным текстом; тёмная — насыщенная с белым
        let pastel = Color(uiColor: Theme.mix(UIColor(c), .white, 0.78))
        let fg: Color = dark ? .white : .primary
        ZStack {
            BlurredCover(url: anime.posterURL ?? anime.imageURL, radius: 30, scale: 1.5)
            if dark {
                LinearGradient(colors: [c.opacity(0.55), c.opacity(0.8)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .allowsHitTesting(false)
                LinearGradient(colors: [.black.opacity(0), .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                    .allowsHitTesting(false)
            } else {
                LinearGradient(colors: [pastel.opacity(0.86), pastel.opacity(0.94)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .allowsHitTesting(false)
            }
            HStack(spacing: 16) {
                // обложка целиком, без обрезки
                RemoteImage(url: anime.posterURL ?? anime.imageURL, maxPixel: 600)
                    .frame(width: 108, height: 162)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                        Text("ВЫБОР ДНЯ").tracking(1.2)
                    }
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing),
                                in: Capsule())
                    Text(anime.cardTitle)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(fg)
                        .lineLimit(4)
                        .minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 8) {
                        if let r = anime.rateAvg { RatingBadge(text: r) }
                        // вместо типа (он и так в заголовке экрана) — жанры, а если их нет — статус выпуска
                        if !todayMeta.isEmpty { Text(todayMeta).foregroundStyle(fg.opacity(0.75)).lineLimit(1) }
                    }
                    .font(.footnote.weight(.semibold))
                    if !blurb.isEmpty {
                        Text(blurb.noHyphens)
                            .font(.caption)
                            .foregroundStyle(fg.opacity(0.7))
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        // ▶ и для чтения: книга — это значок статуса «Читаю»
                        Image(systemName: LibSite.current.isBook ? "book.fill" : "play.fill")
                        Text(LibSite.current.isBook ? "Читать" : "Смотреть")
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 9)
                    .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing), in: Capsule())
                    
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 162)
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 0.6))
        .shadow(color: c.opacity(dark ? 0.15 : 0.08), radius: 8, y: 4)
        .padding(.horizontal, 14)
        .task(id: anime.id) {
            async let t = CoverTint.color(anime.posterURL ?? anime.imageURL)
            await fresh.load(anime)
            tint = await t
        }
    }
}

/// Последний тайтл крупно: прогресс и кнопка «Продолжить».
struct ContinueHero: View {
    let item: HistoryItem
    @ObservedObject private var progress = ProgressStore.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let book = LibSite.current.isBook
        let p = book ? nil : progress.get(item.episodeID)
        let rp = book ? ReadPosStore.shared.get(item.anime.readKey) : nil
        let here = rp.flatMap { $0.c == item.episodeID ? $0 : nil }
        let frac: Double? = {
            if let p, p.duration > 0, p.position > 5 { return min(p.position / p.duration, 1) }
            // манга: известно число страниц — полоска сразу; ранобэ — только с 1%, чтобы не было «0%»
            if let r = here, let total = r.n, total > 0 { return Double(min(r.p + 1, total)) / Double(total) }
            if let r = here, r.pct > 0 { return Double(min(r.pct, 100)) / 100 }
            return nil
        }()
        let progressText: String? = {
            if let r = here, let total = r.n, total > 0 { return "стр. \(min(r.p + 1, total)) из \(total)" }
            return frac.map { "\(Int($0 * 100))%" }
        }()
        HStack(spacing: 14) {
            RemoteImage(url: item.anime.posterURL ?? item.anime.imageURL, maxPixel: 480)
                .frame(width: 68, height: 102)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 8) {
                Text(item.anime.displayTitle)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(item.episodeTitle)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                if let frac {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(progressText ?? "").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.accent)
                            .lineLimit(1)
                        // тонкая полоска прогресса цветом акцента, во всю ширину текста
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.12))
                                Capsule()
                                    .fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(4, g.size.width * frac))
                            }
                        }
                        .frame(height: 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: book ? "book.fill" : "play.fill")
                .font(.headline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 126)
        .background {
            // за стеклом — размытая обложка тайтла
            ZStack {
                BlurredCover(url: item.anime.posterURL ?? item.anime.imageURL, radius: 24, scale: 1.4)
                // тёмная тема — затемняем обложку, светлая — осветляем: текст читается на любой картинке
                if scheme == .dark {
                    Color.black.opacity(0.5)
                } else {
                    Rectangle().fill(.ultraThinMaterial)
                    Color.white.opacity(0.45)
                    // лёгкий пастельный оттенок обложки, как у «Выбора дня»
                    CoverTintLayer(url: item.anime.posterURL ?? item.anime.imageURL, strength: 0.6, horizontal: true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.5))
    }
}

/// Широкая карточка: обложка слева, данные справа.
struct WideCard: View {
    let anime: Anime
    var mark: String? = nil
    @ObservedObject private var fresh = FreshInfo.shared

    private var meta: String {
        let g = (anime.genres ?? []).map { $0.title }.filter { !$0.isEmpty }.prefix(2)
        var parts: [String] = g.isEmpty ? [anime.status?.title].compactMap { $0 }.filter { !$0.isEmpty } : Array(g)
        if let n = fresh.get(anime)?.count, n > 0 { parts.append(LibSite.current.isBook ? "\(n) гл." : "\(n) эп.") }
        return parts.joined(separator: " · ")
    }
    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: anime.posterURL ?? anime.imageURL, maxPixel: 420)
                .frame(width: 92, height: 138)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(anime.cardTitle)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                if let t = anime.type?.title {
                    Text(t).font(.caption).foregroundStyle(.secondary)
                }
                if !meta.isEmpty {
                    Text(meta).font(.caption).foregroundStyle(Theme.accent).lineLimit(2)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    if let r = anime.rateAvg { RatingBadge(text: r) }
                    if let mark {
                        Text(mark == "НОВОЕ" ? "Новое" : "Глава")
                            .font(.system(size: 11, weight: .heavy))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .foregroundStyle(.white)
                            .background(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing), in: Capsule())
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 290, height: 162)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background {
            CoverTintLayer(url: anime.imageURL, strength: 0.35, horizontal: true)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5))
        .task(id: anime.id) { await fresh.load(anime) }
    }
}

struct HomeView: View {
    @StateObject private var vm = HomeViewModel()
    @ObservedObject private var favMeta = FavMetaStore.shared
    private func favStatus(_ a: Anime) -> ListStatus? {
        FavoritesStore.current.contains(a) ? favMeta.status(a) : nil
    }

    /// «Лучшее по рейтингу»: лента обложек с местом, чтобы не сливалось со списком «Сейчас читают»
    private func rankedRail(_ list: [Anime]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, a in
                    TitleLink(anime: a) {
                        PosterCard(anime: a, width: 128, showVotes: true)
                            .overlay(alignment: .topLeading) {
                                Text("\(i + 1)")
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                                    .frame(minWidth: 28, minHeight: 28)
                                    .background {
                                        if i < 3 {
                                            Circle().fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .top, endPoint: .bottom))
                                        } else {
                                            Circle().fill(Color.black.opacity(0.7))
                                        }
                                    }
                                    .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 0.6))
                                    .padding(6)
                            }
                            .overlay(alignment: .topTrailing) {
                                if let st = favStatus(a) { StatusBadge(status: st, book: LibSite.current.isBook) }
                            }
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 14)
        }
    }
    @ObservedObject private var history: HistoryStore = HistoryStore.current
    @ObservedObject private var router = AppRouter.shared
    @State private var confirmClear = false
    /// «Продолжить»: открываем тайтл и сразу читалку/плеер на нужной главе или серии
    @State private var continueAnime: Anime?
    @State private var pushContinue = false
    private let ranobe = LibSite.current.isBook

    /// «Выбор дня»: из лучших и популярных, один и тот же в течение суток.
    private var todayPick: Anime? {
        var seen = Set<Int>()
        let solid = vm.top.filter { ($0.rateVotes ?? 0) >= 300 }.prefix(10)
        let pool = (Array(vm.popular.prefix(15)) + solid).filter { seen.insert($0.id).inserted }
        guard !pool.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        return pool[day % pool.count]
    }

    private func wideRail(_ list: [Anime], newIDs: Set<Int>? = nil) -> some View {
        var seen = Set<Int>()
        let unique = list.filter { seen.insert($0.id).inserted }
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(unique) { a in
                    TitleLink(anime: a) { WideCard(anime: a, mark: newIDs.map { $0.contains(a.id) ? "НОВОЕ" : "НОВАЯ ГЛАВА" }) }
                        .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    /// Открывает тайтл и сразу читалку (или плеер) на главе/серии, где ты остановился.
    private func openContinue(_ a: Anime) {
        Haptics.tap()
        continueAnime = a
        pushContinue = true
    }

    private func poster(_ list: [Anime], newIDs: Set<Int> = []) -> some View {
        // повторяющиеся id ломают ленивую ленту: карточки перестают нажиматься и листаться
        var seen = Set<Int>()
        let unique = list.filter { seen.insert($0.id).inserted }
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(unique) { a in
                    // поменьше, чтобы было видно 3+ карточки и что лента листается
                    TitleLink(anime: a) { PosterCard(anime: a, width: 128, mark: newIDs.contains(a.id) ? "НОВОЕ" : nil, showFresh: true) }
                        .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 14)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // заголовок и поиск как в «Каталоге»: крупно слева
                        VStack(alignment: .leading, spacing: 10) {
                            Menu {
                                ForEach(["anime", "manga", "ranobe", "hentai"], id: \.self) { id in
                                    let title = id == "anime" ? "Аниме" : id == "manga" ? "Манга" : id == "ranobe" ? "Ранобэ" : "Хентай"
                                    let site = id == "anime" ? "AnimeLib" : id == "manga" ? "MangaLib" : id == "ranobe" ? "RanobeLib" : "HentaiLib"
                                    let icon = id == "anime" ? "play.rectangle.fill" : id == "manga" ? "books.vertical.fill" : id == "ranobe" ? "text.book.closed.fill" : "flame.fill"
                                    Button {
                                        PlatformSwitcher.shared.switchTo(id, title: title, site: site, icon: icon)
                                    } label: {
                                        Label(title, systemImage: icon)
                                    }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Text(LibSite.current.title).font(.largeTitle.bold()).foregroundStyle(Color.primary)
                                    Image(systemName: "chevron.down").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                                }
                            }
                            .accessibilityLabel("Выбрать раздел: " + LibSite.current.title)
                            UniversalSearchLauncher { router.openUniversalSearch() }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 4)

                        if let e = vm.error, vm.fresh.isEmpty {
                            VStack(spacing: 12) {
                                Text(e).foregroundStyle(.secondary).multilineTextAlignment(.center)
                                Button("Повторить") { Task { await vm.load(force: true) } }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                        }

                        if !history.items.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: ranobe ? "Продолжить читать" : "Продолжить смотреть",
                                              action: { confirmClear = true }, actionTitle: "Очистить")
                                // все карточки одинаковые, в карусели; следующая выглядывает краешком
                                let list = Array(history.items.prefix(12))
                                let w = ((UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds.width ?? 390) - 28
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 12) {
                                        ForEach(list) { h in
                                            // крестик — на углу обложки, подальше от кнопки «Читать»
                                            ZStack(alignment: .topLeading) {
                                                Button { openContinue(h.anime) } label: { ContinueHero(item: h) }
                                                    .buttonStyle(.pressable)
                                                Button {
                                                    Haptics.tap()
                                                    withAnimation(.easeInOut(duration: 0.25)) { history.remove(h.anime.id) }
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 11, weight: .bold))
                                                        .foregroundStyle(.white)
                                                        .frame(width: 24, height: 24)
                                                        .background(Color.black.opacity(0.55), in: Circle())
                                                        .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.6))
                                                        .padding(4)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            .frame(width: list.count == 1 ? w : w * 0.88)
                                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                                            .contextMenu {
                                                Button(role: .destructive) { history.remove(h.anime.id) } label: {
                                                    Label("Убрать из списка", systemImage: "trash")
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                }
                            }
                            .confirmationDialog("Очистить список?", isPresented: $confirmClear, titleVisibility: .visible) {
                                Button("Очистить всё", role: .destructive) {
                                    withAnimation { history.clear() }
                                }
                                Button("Отмена", role: .cancel) {}
                            }
                        }

                        if let pick = todayPick {
                            TitleLink(anime: pick) { TodayHero(anime: pick) }
                                .buttonStyle(.pressable)
                        }

                        if !vm.fresh.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: ranobe ? "Свежие главы" : "Свежие серии") { router.openCatalog(sort: .lastEpisode) }
                                poster(Array(vm.fresh.prefix(14)))
                            }
                        }

                        if !vm.popular.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: ranobe ? "Сейчас читают" : "Сейчас смотрят") { router.openCatalog(sort: .views) }
                                LazyVStack(spacing: 0) {
                                    if let first = vm.popular.first {
                                        TitleLink(anime: first) { PopularHero(anime: first) }
                                            .buttonStyle(.pressable)
                                            .padding(.bottom, 8)
                                    }
                                    // на главной — только первая пятёрка, весь список открывается в Каталоге
                                    ForEach(Array(vm.popular.prefix(5).enumerated()).dropFirst(), id: \.element.id) { i, a in
                                        TitleLink(anime: a) { AnimeRow(anime: a, rank: i + 1, light: true, status: favStatus(a)) }
                                            .buttonStyle(.pressable)
                                    }
                                    Button { router.openCatalog(sort: .views) } label: {
                                        HStack(spacing: 6) {
                                            Text("Весь список")
                                            Image(systemName: "chevron.right").font(.caption.weight(.bold))
                                        }
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.accent)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                                    }
                                    .buttonStyle(.pressable)
                                    .padding(.top, 10)
                                }
                                .padding(.horizontal, 14)
                            }
                        }

                        // только новые тайтлы: вышедшие главы уже в «Свежих главах» наверху
                        if !vm.newest.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: "Новинки") { router.openCatalog(sort: .newest) }
                                wideRail(vm.newest)
                            }
                        }

                        if !vm.top.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: "Лучшее по рейтингу") { router.openCatalog(sort: .rating) }
                                rankedRail(Array(vm.top.prefix(10)))
                            }
                        }

                        if !LibSite.current.isHentai {
                            DiscoveryPanel(site: LibSite.current, candidates: vm.popular + vm.top + vm.fresh + vm.newest)
                            ReleaseCalendarPanel(site: LibSite.current, fresh: vm.fresh, newest: vm.newest, popular: vm.popular)
                        }
                        if vm.isLoading && vm.fresh.isEmpty { ProgressView().frame(maxWidth: .infinity).padding(.top, 30) }
                        Color.clear.frame(height: 24)
                    }
                    .padding(.top, 6)
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable { await RequestGate.$refreshMetadata.withValue(true) { await vm.load(force: true) } }
                .statusBarBlur()

            }
            .background {
                ZStack(alignment: .top) {
                    AppBackground()
                    if let pick = todayPick {
                        CoverTintLayer(url: pick.posterURL ?? pick.imageURL, strength: 0.3)
                            .frame(height: 560)
                            .ignoresSafeArea()
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
            .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            .navigationDestination(isPresented: $pushContinue) {
                if let a = continueAnime {
                    if ranobe {
                        NovelDetailView(novel: Novel(a), autoContinue: true)
                    } else {
                        DetailView(anime: a, autoContinue: true)
                    }
                }
            }
            .task { await vm.load() }
        }
    }
}

/// В основных разделах панель остаётся доступной; кино сохраняет прежнее поведение.
struct TabBarMinimize: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.tabBarMinimizeBehavior(.never)
        } else {
            content
        }
    }
}

struct RootView: View {
    @AppStorage("accent.hex") private var accentHex = Theme.defaultAccentHex
    @AppStorage("set.platform") private var platform = "anime"
    @AppStorage("set.theme") private var appTheme = "system"
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var router = AppRouter.shared
    @State private var newBadge = 0
    @State private var showFound = false
    @State private var showDone = false
    @State private var foundText = ""
    @State private var widgetDestination: WidgetDestination?
    @State private var showUniversalSearch = false
    @State private var pendingUniversalTitle: UniversalTitle?

    private func finishUniversalSearch() {
        guard let hit = pendingUniversalTitle else { return }
        pendingUniversalTitle = nil
        let key = hit.site.key
        if platform != key {
            UserDefaults.standard.set(accentHex, forKey: "accent.hex.\(platform)")
            PlatformSwitcher.applyAccent(UserDefaults.standard.string(forKey: "accent.hex.\(key)") ?? PlatformSwitcher.defaultHex(key), platform: key)
            platform = key
            router.tab = 0
        }
        widgetDestination = WidgetDestination(target: hit.downloaded ? .offline(hit) : .title(hit.anime, resume: false))
    }

    private func applyFound() {
        let r = BackupManager.readAppFolderCopy()
        if let d = r.0, BackupManager.restore(d) != nil {
            Haptics.success()
            showDone = true
        }
    }

    private var scheme: ColorScheme? {
        switch appTheme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    private func openWidget(_ url: URL) {
        guard let route = YumeWidgetRoute(url: url) else { return }
        switch route {
        case .settings:
            widgetDestination = nil
            router.tab = 4
        case .downloads:
            widgetDestination = WidgetDestination(target: .downloads)
        case .resume(let key, let id), .release(let key, let id):
            // Resolve an ID only from known local history/calendar; no arbitrary slug or network URL.
            let site: LibSite = key == "manga" ? .manga : key == "ranobe" ? .ranobe : .anime
            let history: HistoryStore = site.isManga ? .manga : site.isRanobe ? .novels : .shared
            let anime: Anime?
            let resume: Bool
            if case .resume = route {
                resume = true
                anime = history.items.first { $0.anime.id == id }?.anime
            } else {
                resume = false
                anime = ReleaseCalendarStore.shared.snapshots["\(key):\(id)"]?.title.anime
            }
            guard UserDefaults.standard.bool(forKey: WidgetBridge.enabledKey), let anime else {
                router.tab = 0
                router.toast = "Данные виджета больше не актуальны."
                return
            }
            if platform != key {
                UserDefaults.standard.set(accentHex, forKey: "accent.hex.\(platform)")
                PlatformSwitcher.applyAccent(UserDefaults.standard.string(forKey: "accent.hex.\(key)") ?? PlatformSwitcher.defaultHex(key), platform: key)
                platform = key
            }
            router.tab = 0
            widgetDestination = WidgetDestination(target: .title(anime, resume: resume))
        }
    }

    var body: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Главная", systemImage: "house.fill") }
                .tag(0)
            CatalogView()
                .tabItem { Label("Каталог", systemImage: "square.grid.2x2") }
                .tag(1)
            FavoritesView()
                .badge(newBadge)
                .tabItem { Label("Избранное", systemImage: "heart") }
                .tag(2)
            ProfileView()
                .tabItem { Label("Профиль", systemImage: "person.crop.circle") }
                .tag(3)
            SettingsView()
                .tabItem { Label("Настройки", systemImage: "gearshape") }
                .tag(4)
        }
        .id(platform)
        .modifier(TabBarMinimize())
        .overlay(alignment: .top) { RateLimitBanner() }
        .transition(.opacity)
        .tint(Color(hex: accentHex))
        .preferredColorScheme(scheme)
        .onChange(of: router.tab) { _ in Haptics.select() }
        .onChange(of: scenePhase) { phase in
            if phase != .active { ProgressStore.shared.flush(); ReadPosStore.shared.flush(); ActivityStore.shared.flush(); WidgetBridge.shared.refresh() }
            if phase == .background { BackupManager.writeAuto() }
            if phase == .active { WidgetBridge.shared.refresh(); Task { await FavUpdater.refreshIfDue() } }
            if phase == .active, !BackupManager.hasPendingRestore, let d = BackupManager.externalCopyDate() {
                foundText = ruDate(d)
                showFound = true
            }
        }
        .onOpenURL { openWidget($0) }
        .onChange(of: router.universalSearchRequest) { _ in showUniversalSearch = true }
        .sheet(isPresented: $showUniversalSearch, onDismiss: finishUniversalSearch) {
            UniversalSearchView { hit in
                pendingUniversalTitle = hit
                showUniversalSearch = false
            }
        }
        .sheet(item: $widgetDestination) { WidgetDestinationView(destination: $0) }
        .task {
            WidgetBridge.shared.refresh()
            if !BackupManager.hasPendingRestore, let d = BackupManager.externalCopyDate() {
                foundText = ruDate(d)
                showFound = true
            }
            // Копия при запуске пишется в фоне: сборка и запись всего хранилища не задерживают первый экран.
            Task.detached(priority: .utility) { BackupManager.writeAuto() }
            newBadge = FavMetaStore.shared.totalNew(FavoritesStore.current.items)
            await FavUpdater.refreshIfDue()
        }
        .onReceive(FavMetaStore.shared.$items.debounce(for: .seconds(1), scheduler: RunLoop.main)) { _ in
            newBadge = FavMetaStore.shared.totalNew(FavoritesStore.current.items)
        }
        .alert("Найдена копия в папке приложения", isPresented: $showFound) {
            Button("Загрузить") { applyFound() }
            Button("Не нужно", role: .cancel) { BackupManager.acceptExternal() }
        } message: {
            Text("Файл Yume-backup от \(foundText). Загрузить из него прогресс, избранное и настройки?")
        }
        .overlay {
            Color.clear.allowsHitTesting(false)
                .alert("Готово", isPresented: $showDone) {
                    Button("Закрыть приложение") { exit(0) }
                } message: {
                    Text("Открой Yume заново, чтобы всё применилось.")
                }
        }
        .overlay(alignment: .top) {
            if let t = router.toast {
                Text(t)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(nanoseconds: 1_800_000_000)
                        if router.toast == t { router.toast = nil }
                    }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: router.toast)
    }
}

@MainActor
final class SearchHistory: ObservableObject {
    static let shared = SearchHistory()
    @Published private(set) var items: [String] = []

    init() { items = UserDefaults.standard.stringArray(forKey: "search.history") ?? [] }

    func add(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        items.removeAll { $0.lowercased() == t.lowercased() }
        items.insert(t, at: 0)
        items = Array(items.prefix(8))
        UserDefaults.standard.set(items, forKey: "search.history")
    }

    func clear() {
        items = []
        UserDefaults.standard.removeObject(forKey: "search.history")
    }
}

// MARK: - Catalog
@MainActor
final class CatalogViewModel: ObservableObject {
    @Published var items: [Anime] = []
    @Published var filter: CatalogFilter
    private let site = LibSite.current
    @Published var isLoading = false
    @Published var error: String?
    @Published var options = FilterOptions()
    @Published var optionsLoading = false

    private var page = 1
    private var hasNext = true
    private var generation = 0
    private(set) var loadedQuery = ""
    private var displayedFilter: CatalogFilter?
    /// id недавно добавленных тайтлов: нужны только для пометок в списке «Последние обновления»
    @Published private(set) var newIDs: Set<Int> = []
    private var newIDsLoaded = false

    init() {
        let key = "catalog.filters.v1." + LibSite.current.key
        if let data = UserDefaults.standard.data(forKey: key),
           var saved = try? JSONDecoder().decode(CatalogFilter.self, from: data) {
            saved.query = ""
            if !CatalogFilterPolicy.valid(from: saved.yearFrom, to: saved.yearTo) {
                saved.yearFrom = nil; saved.yearTo = nil
            }
            filter = saved
        } else { filter = CatalogFilter() }
    }

    func persistFilters() {
        var saved = filter
        saved.query = ""
        if let data = try? JSONEncoder().encode(saved) {
            UserDefaults.standard.set(data, forKey: "catalog.filters.v1." + site.key)
        }
    }

    var showsUpdateMarks: Bool { site.isBook && filter.sortBy == .lastEpisode }

    func loadNewIDs() async {
        guard showsUpdateMarks, !newIDsLoaded else { return }
        newIDsLoaded = true
        var f = CatalogFilter()
        f.sortBy = .newest
        var ids = Set<Int>()
        for pg in 1...3 {
            guard let r = try? await RequestGate.inBackground({ try await AnimelibAPI.shared.catalog(filter: f, page: pg, site: site) }) else { break }
            ids.formUnion(r.items.map { $0.id })
            if !r.hasNext { break }
        }
        newIDs = ids
    }

    func reload() async {
        generation += 1
        loadedQuery = filter.query
        page = 1; hasNext = true; error = nil
        if displayedFilter != filter { items = [] }
        isLoading = false
        await loadMore()
    }

    func loadMore() async {
        guard hasNext, !isLoading else { return }
        isLoading = true
        error = nil
        let gen = generation
        let requestedFilter = filter
        defer { if gen == generation { isLoading = false } }
        do {
            let r: (items: [Anime], hasNext: Bool, next: Int)
            if filter.sortBy == .rating {
                r = try await AnimelibAPI.shared.catalogRated(filter: requestedFilter, startPage: page, site: site)
            } else {
                let x = try await AnimelibAPI.shared.catalog(filter: requestedFilter, page: page, site: site)
                r = (x.items, x.hasNext, page + 1)
            }
            guard gen == generation, !Task.isCancelled else { return }
            if page == 1 { items = []; displayedFilter = requestedFilter }
            let known = Set(items.map(\.id))
            let fresh = r.items.filter { !known.contains($0.id) }
            items += fresh
            ImageLoader.prefetch(fresh.compactMap { $0.posterURL ?? $0.imageURL }, maxPixel: 520)
            hasNext = r.hasNext
            page = r.next
        } catch {
            guard gen == generation, !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }

    func toggle(_ kp: WritableKeyPath<CatalogFilter, Set<Int>>, _ id: Int) {
        if filter[keyPath: kp].contains(id) {
            filter[keyPath: kp].remove(id)
        } else {
            filter[keyPath: kp].insert(id)
        }
    }

    func resetFilters() {
        filter.genres = []; filter.tags = []; filter.types = []; filter.statuses = []
        filter.yearFrom = nil; filter.yearTo = nil
    }

    func loadOptionsIfNeeded(force: Bool = false) async {
        guard !optionsLoading, force || options.isEmpty else { return }
        optionsLoading = true
        let loaded = await AnimelibAPI.shared.filterOptions(for: site)
        // Keep a previously loaded category if a retry temporarily fails.
        if !loaded.genres.isEmpty { options.genres = loaded.genres }
        if !loaded.tags.isEmpty { options.tags = loaded.tags }
        if !loaded.types.isEmpty { options.types = loaded.types }
        if !loaded.statuses.isEmpty { options.statuses = loaded.statuses }
        optionsLoading = false
    }
}

struct SearchBar: View {
    @Binding var text: String
    var onFocusChange: ((Bool) -> Void)? = nil
    var onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Поиск по названию", text: $text)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { onSubmit(); focused = false }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button {
                    text = ""
                    onSubmit()
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.pressable)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassShape(Capsule())
        .onChange(of: focused) { onFocusChange?($0) }
    }
}

/// Searchable, alphabetized options; selections remain visible independently of search.
private struct CatalogOptionPicker: View {
    let title: String
    let items: [NamedItem]
    @Binding var selected: Set<Int>
    @State private var search = ""

    private var chosen: [NamedItem] { items.filter { $0.id.map(selected.contains) ?? false } }
    private var available: [NamedItem] {
        items.filter { item in
            !(item.id.map(selected.contains) ?? false) &&
            (search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
             item.title.localizedStandardContains(search.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
    }

    private func option(_ item: NamedItem) -> some View {
        let checked = item.id.map(selected.contains) ?? false
        return Button {
            guard let id = item.id else { return }
            if checked { selected.remove(id) } else { selected.insert(id) }
            Haptics.select()
        } label: {
            HStack(spacing: 12) {
                Text(item.title).foregroundStyle(.primary)
                Spacer(minLength: 4)
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(checked ? Theme.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }

    var body: some View {
        List {
            if !selected.isEmpty {
                Section("Выбрано · \(selected.count)") {
                    ForEach(chosen, id: \.id) { option($0) }
                    if chosen.count < selected.count {
                        Text("Часть выбранных параметров недоступна в справочнике.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Очистить выбор") { selected.removeAll() }
                }
            }
            Section("Все параметры") {
                if available.isEmpty {
                    Text(search.isEmpty ? "Нет доступных параметров" : "Ничего не найдено")
                        .foregroundStyle(.secondary)
                }
                ForEach(available, id: \.id) { option($0) }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск")
    }
}

private struct CatalogYearPicker: View {
    @Binding var from: String
    @Binding var to: String

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }
    private var valid: Bool { CatalogFilterPolicy.validInput(from: from, to: to) }

    private func set(_ lower: Int?, _ upper: Int?) {
        from = lower.map(String.init) ?? ""
        to = upper.map(String.init) ?? ""
    }

    var body: some View {
        Form {
            Section("Период") {
                HStack {
                    Text("От")
                    TextField("Любой год", text: $from)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Год выпуска от")
                }
                HStack {
                    Text("До")
                    TextField("Любой год", text: $to)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .accessibilityLabel("Год выпуска до")
                }
                if !valid {
                    Text("Введите годы от 1800 до \(currentYear + 10). Начало не может быть позже конца.")
                        .font(.footnote).foregroundStyle(.red)
                }
            }
            Section("Быстрый выбор") {
                Button(String(currentYear)) { set(currentYear, currentYear) }
                Button(String(currentYear - 1)) { set(currentYear - 1, currentYear - 1) }
                ForEach([2020, 2010, 2000, 1990, 1980], id: \.self) { decade in
                    Button("\(decade)-е") { set(decade, decade + 9) }
                }
                Button("Любой год") { set(nil, nil) }
            }
        }
        .navigationTitle("Год выпуска")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
    }
}

struct FilterSheet: View {
    @ObservedObject var vm: CatalogViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CatalogFilter
    @State private var fromYear: String
    @State private var toYear: String

    init(vm: CatalogViewModel) {
        self.vm = vm
        _draft = State(initialValue: vm.filter)
        _fromYear = State(initialValue: vm.filter.yearFrom.map(String.init) ?? "")
        _toYear = State(initialValue: vm.filter.yearTo.map(String.init) ?? "")
    }

    private var validYears: Bool { CatalogFilterPolicy.validInput(from: fromYear, to: toYear) }
    private var yearSummary: String {
        validYears ? CatalogFilterPolicy.yearLabel(from: CatalogFilterPolicy.parseInput(fromYear), to: CatalogFilterPolicy.parseInput(toYear)) : "Проверьте период"
    }

    private func category(_ title: String, icon: String, items: [NamedItem],
                          key: WritableKeyPath<CatalogFilter, Set<Int>>) -> some View {
        let value = draft[keyPath: key]
        let names = items.filter { $0.id.map(value.contains) ?? false }.map(\.title)
        let summary = value.isEmpty ? "Любые" : (names.count == value.count && names.count <= 2 ? names.joined(separator: ", ") : "Выбрано: \(value.count)")
        let selection = Binding<Set<Int>>(get: { draft[keyPath: key] }, set: { draft[keyPath: key] = $0 })
        return NavigationLink {
            CatalogOptionPicker(title: title, items: items, selected: selection)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label(title, systemImage: icon)
                    .foregroundStyle(.primary)
                Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
    }

    private func apply() {
        guard validYears else { return }
        draft.yearFrom = CatalogFilterPolicy.parseInput(fromYear)
        draft.yearTo = CatalogFilterPolicy.parseInput(toYear)
        draft.query = draft.query.trimmingCharacters(in: .whitespacesAndNewlines)
        vm.filter = draft
        vm.persistFilters()
        dismiss()
        Task { await vm.reload() }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Поиск в текущем каталоге") {
                    TextField("Название тайтла", text: $draft.query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.done)
                }
                Section("Основные") {
                    Picker("Сортировка", selection: $draft.sortBy) {
                        ForEach(CatalogFilter.SortOption.allCases) { opt in
                            Text(opt.label(LibSite.current.isBook)).tag(opt)
                        }
                    }
                    category(LibSite.current.isRanobe ? "Тип / происхождение" : "Тип произведения",
                             icon: "square.grid.2x2", items: vm.options.types, key: \.types)
                    category("Статус", icon: "circle.dotted", items: vm.options.statuses, key: \.statuses)
                    NavigationLink {
                        CatalogYearPicker(from: $fromYear, to: $toYear)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("Год выпуска", systemImage: "calendar").foregroundStyle(.primary)
                            Text(yearSummary).font(.subheadline).foregroundStyle(validYears ? Color.secondary : Color.red)
                        }
                        .padding(.vertical, 4)
                        .frame(minHeight: 44, alignment: .leading)
                    }
                }
                Section("Содержание") {
                    category("Жанры", icon: "square.stack", items: vm.options.genres, key: \.genres)
                    category("Темы и теги", icon: "tag", items: vm.options.tags, key: \.tags)
                }
                if vm.optionsLoading {
                    Section {
                        HStack { ProgressView(); Text("Загружаю параметры…").foregroundStyle(.secondary) }
                    }
                } else if vm.options.genres.isEmpty || vm.options.tags.isEmpty || vm.options.types.isEmpty || vm.options.statuses.isEmpty {
                    Section {
                        Text("Некоторые параметры недоступны у источника.").foregroundStyle(.secondary)
                        Button("Обновить справочники") { Task { await vm.loadOptionsIfNeeded(force: true) } }
                    }
                }
            }
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Сбросить") {
                        draft = CatalogFilter()
                        fromYear = ""; toYear = ""
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Закрыть без применения")
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: apply) {
                    Text("Показать результаты")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Theme.accent)
                .disabled(!validYears)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(.regularMaterial)
            }
        }
        .task { await vm.loadOptionsIfNeeded() }
    }
}

struct CatalogView: View {
    @ObservedObject private var favMeta = FavMetaStore.shared
    /// Статус тайтла из твоих списков — показываем маленьким значком на обложке
    private func favStatus(_ a: Anime) -> ListStatus? {
        FavoritesStore.current.contains(a) ? favMeta.status(a) : nil
    }
    @StateObject private var vm = CatalogViewModel()
    @ObservedObject private var router = AppRouter.shared
    @State private var showFilters = false
    @State private var randomTarget: Anime?
    @State private var showRandom = false
    @State private var rolling = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 160 : 110), spacing: 14, alignment: .top)]
    }

    private func roll() {
        guard !rolling else { return }
        rolling = true
        Haptics.tap()
        let filter = vm.filter
        Task { @MainActor in
            var pick: Anime?
            for _ in 0..<3 where pick == nil {
                if let r = try? await AnimelibAPI.shared.catalog(filter: filter, page: Int.random(in: 1...25)) {
                    pick = r.items.randomElement()
                }
            }
            if pick == nil, let r = try? await AnimelibAPI.shared.catalog(filter: filter, page: 1) {
                pick = r.items.randomElement()
            }
            rolling = false
            if let a = pick {
                randomTarget = a
                showRandom = true
                Haptics.success()
            }
        }
    }

    @ViewBuilder
    private var randomDestination: some View {
        if let a = randomTarget {
            if LibSite.current.isBook { NovelDetailView(novel: Novel(a)) } else { DetailView(anime: a) }
        }
    }

    private var randomButton: some View {
        Button { roll() } label: {
            Group {
                if rolling { ProgressView() } else { Image(systemName: "dice.fill").font(.headline) }
            }
            .frame(width: 44, height: 44)
            .glassShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Случайный тайтл")
    }

    private var filterButton: some View {
        Button { showFilters = true } label: {
            Group {
                if vm.filter.activeCount > 0 {
                    Image(systemName: "slider.horizontal.3").font(.headline)
                        .frame(width: 44, height: 44)
                        .background(Theme.accent, in: Circle())
                } else {
                    Image(systemName: "slider.horizontal.3").font(.headline)
                        .frame(width: 44, height: 44)
                        .glassShape(Circle())
                }
            }
                .overlay(alignment: .topTrailing) {
                    if vm.filter.activeCount > 0 {
                        Text("\(vm.filter.activeCount)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Color.pink, in: Circle())
                            .offset(x: 4, y: -4)
                    }
                }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Фильтры: \(vm.filter.activeCount)")
    }

    private struct ActiveItem: Identifiable {
        let id: String
        let title: String
        let remove: () -> Void
    }

    /// Что сейчас выбрано в фильтрах — чипами с крестиком
    private var activeItems: [ActiveItem] {
        func name(_ list: [NamedItem], _ id: Int, _ fallback: String) -> String {
            let t = list.first { $0.id == id }?.title ?? ""
            return t.isEmpty ? fallback : t
        }
        var out: [ActiveItem] = []
        let f = vm.filter, o = vm.options
        for id in f.types.sorted() { out.append(.init(id: "t\(id)", title: name(o.types, id, "Тип")) { vm.filter.types.remove(id) }) }
        for id in f.statuses.sorted() { out.append(.init(id: "s\(id)", title: name(o.statuses, id, "Статус")) { vm.filter.statuses.remove(id) }) }
        for id in f.genres.sorted() { out.append(.init(id: "g\(id)", title: name(o.genres, id, "Жанр")) { vm.filter.genres.remove(id) }) }
        for id in f.tags.sorted() { out.append(.init(id: "k\(id)", title: name(o.tags, id, "Тег")) { vm.filter.tags.remove(id) }) }
        if f.hasYear { out.append(.init(id: "year", title: f.yearLabel) { vm.filter.yearFrom = nil; vm.filter.yearTo = nil }) }
        return out
    }

    /// Строка под поиском: текущая сортировка (меню) и выбранные фильтры
    private var activeRow: some View {
        let book = LibSite.current.isBook
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(CatalogFilter.SortOption.allCases) { so in
                        Button {
                            vm.filter.sortBy = so
                            Task { await vm.reload() }
                        } label: {
                            if so == vm.filter.sortBy { Label(so.label(book), systemImage: "checkmark") } else { Text(so.label(book)) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.arrow.down").font(.caption.weight(.bold))
                        Text(vm.filter.sortBy.label(book))
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Theme.chip, in: Capsule())
                }
                ForEach(activeItems) { it in
                    Button {
                        Haptics.select()
                        it.remove()
                        Task { await vm.reload() }
                    } label: {
                        HStack(spacing: 5) {
                            Text(it.title).lineLimit(1)
                            Image(systemName: "xmark").font(.caption2.weight(.bold))
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Theme.accent, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                }
                if !activeItems.isEmpty {
                    Button("Сбросить") {
                        Haptics.select()
                        vm.resetFilters()
                        Task { await vm.reload() }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .task { if vm.filter.activeCount > 0 { await vm.loadOptionsIfNeeded() } }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
            ScrollView {
                VStack(spacing: 10) {
                    HStack {
                        Text(LibSite.current.title)
                            .font(.largeTitle.bold())
                        Spacer()
                        randomButton
                    }
                    UniversalSearchLauncher { router.openUniversalSearch() }
                    if !vm.filter.query.isEmpty {
                        Button {
                            vm.filter.query = ""
                            Task { await vm.reload() }
                        } label: {
                            Label(vm.filter.query, systemImage: "xmark.circle")
                                .lineLimit(1)
                        }.buttonStyle(.bordered)
                    }
                    HStack(spacing: 10) {
                        activeRow
                        filterButton
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, geo.safeAreaInsets.top + 4)
                .padding(.bottom, 10)

                if let e = vm.error, vm.items.isEmpty {
                    VStack(spacing: 12) {
                        Text(e).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Button("Повторить") { Task { await vm.reload() } }
                    }
                    .padding(.top, 60).padding(.horizontal)
                } else if vm.items.isEmpty && !vm.isLoading {
                    Text("Ничего не найдено")
                        .foregroundStyle(.secondary)
                        .padding(.top, 80)
                }
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(vm.items) { anime in
                        TitleLink(anime: anime) { AnimeCard(anime: anime, status: favStatus(anime), mark: vm.showsUpdateMarks ? (vm.newIDs.contains(anime.id) ? "НОВОЕ" : "НОВАЯ ГЛАВА") : nil) }
                            .buttonStyle(.pressable)
                            .task { await vm.loadNewIDs() }
                            .onAppear {
                                if vm.items.suffix(8).contains(where: { $0.id == anime.id }) { Task { await vm.loadMore() } }
                            }
                    }
                }
                .padding(.horizontal, 14)
                if vm.isLoading { ProgressView().padding() }
                else if let error = vm.error, !vm.items.isEmpty {
                    VStack(spacing: 8) {
                        Text(error).font(.footnote).foregroundStyle(.secondary)
                        Button("Повторить") { Task { await vm.loadMore() } }
                    }
                    .padding()
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .refreshable { await RequestGate.$refreshMetadata.withValue(true) { await vm.reload() } }
            .ignoresSafeArea(edges: .top)
            .overlay(alignment: .top) {
                // мягкое размытие под строкой состояния: обложки заезжают под неё, как в системных приложениях
                StatusBarFill(height: geo.safeAreaInsets.top)
                    .offset(y: -geo.safeAreaInsets.top)
            }
            }
            .background(AppBackground())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
            .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            .navigationDestination(isPresented: $showRandom) { randomDestination }
            .sheet(isPresented: $showFilters) { FilterSheet(vm: vm) }
            .onChange(of: vm.filter) { _ in vm.persistFilters() }
            .task { if vm.items.isEmpty { await vm.reload() } }
            .task { await SiteListSync.syncIfDue() }

            .task(id: vm.filter.query) {
                // живой поиск: ждём, пока вы закончите печатать
                guard vm.filter.query != vm.loadedQuery else { return }
                try? await Task.sleep(nanoseconds: 450_000_000)
                if Task.isCancelled || vm.filter.query == vm.loadedQuery { return }
                await vm.reload()
            }
            .onAppear {
                var changed = false
                if let q = router.pendingQuery { vm.filter.query = q; router.pendingQuery = nil; changed = true }
                if let so = router.pendingSort { vm.filter.sortBy = so; router.pendingSort = nil; changed = true }
                if let g = router.pendingGenres, let t = router.pendingTags {
                    vm.resetFilters()
                    vm.filter.genres = g; vm.filter.tags = t
                    router.pendingGenres = nil; router.pendingTags = nil; changed = true
                }
                if changed { Task { await vm.reload() } }
            }
        }
    }
}

struct AnimeCard: View {
    let anime: Anime
    /// Статус, если тайтл есть в твоих списках (значок слева сверху)
    var status: ListStatus? = nil
    /// Пометка в правом верхнем углу («НОВОЕ» / «НОВАЯ ГЛАВА») — только в списке по последним обновлениям
    var mark: String? = nil
    /// В «Избранном» рейтинг не нужен — вместо него прогресс и где остановился
    var showRating = true
    var subtitle: String? = nil
    var progress: Double? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RemoteImage(url: anime.posterURL ?? anime.imageURL, maxPixel: 520)
                .aspectRatio(2/3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.5))
                .overlay(alignment: .topTrailing) {
                    if let mark { UpdateMark(text: mark) }
                }
                .overlay(alignment: .topLeading) {
                    if let status { StatusBadge(status: status, book: LibSite.current.isBook) }
                }
                .overlay(alignment: .bottomLeading) {
                    if showRating, let r = anime.rateAvg { RatingBadge(text: r, compact: true).padding(7) }
                }
            if let progress {
                // тонкая полоска прогресса под обложкой
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.12))
                        Capsule().fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, g.size.width * min(max(progress, 0), 1)))
                    }
                }
                .frame(height: 3)
                .padding(.horizontal, 4)
                .padding(.top, -2)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(anime.cardTitle)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                }
            }
        }
    }
}

// MARK: - Автор: все его тайтлы
struct AuthorRef: Hashable {
    let id: Int
    let name: String
    var slug: String? = nil
}

@MainActor
final class AuthorViewModel: ObservableObject {
    @Published var items: [Anime] = []
    @Published var isLoading = false
    @Published var error: String?
    private var page = 1
    private var finished = false
    let authorID: Int
    let slug: String?
    private let site: LibSite
    private let session: AccountSessionStamp

    init(authorID: Int, slug: String?) {
        self.authorID = authorID
        self.slug = slug
        self.site = LibSite.current
        self.session = AuthStore.shared.sessionStamp
    }

    func loadMore() async {
        guard !isLoading, !finished, !Task.isCancelled, AuthStore.shared.matches(session) else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let r = try await AnimelibAPI.shared.byAuthor(authorID, slug: slug, page: page, site: site, session: session)
            guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
            let known = Set(items.map { $0.id })
            let fresh = r.items.filter { !known.contains($0.id) }
            items += fresh
            ImageLoader.prefetch(fresh.compactMap { $0.posterURL ?? $0.imageURL }, maxPixel: 520)
            page += 1
            if fresh.isEmpty || !r.hasNext { finished = true }
            error = nil
        } catch {
            guard !(error is CancellationError), !Task.isCancelled, AuthStore.shared.matches(session) else { return }
            if items.isEmpty { self.error = error.localizedDescription } else { finished = true }
        }
    }
}

struct AuthorView: View {
    let author: AuthorRef
    @StateObject private var vm: AuthorViewModel
    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 14, alignment: .top)]

    init(author: AuthorRef) {
        self.author = author
        _vm = StateObject(wrappedValue: AuthorViewModel(authorID: author.id, slug: author.slug))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(author.name).font(.title3.bold())
                        Text("Все тайтлы автора").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))

                if let e = vm.error {
                    Text(e).font(.footnote).foregroundStyle(.red).textSelection(.enabled)
                    HStack(spacing: 16) {
                        Button("Повторить") { Task { await vm.loadMore() } }
                        Button("Скопировать текст ошибки") { UIPasteboard.general.string = e }
                    }
                    .font(.footnote)
                    NavigationLink {
                        SiteLogView(path: "people/\(author.slug ?? String(author.id))")
                    } label: {
                        Label("Открыть страницу автора на сайте и записать запросы", systemImage: "waveform.path.ecg")
                            .font(.footnote.weight(.semibold))
                    }
                }
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(vm.items) { a in
                        TitleLink(anime: a) { AnimeCard(anime: a) }
                            .buttonStyle(.pressable)
                            .onAppear {
                                if vm.items.suffix(8).contains(where: { $0.id == a.id }) { Task { await vm.loadMore() } }
                            }
                    }
                }
                if vm.isLoading { ProgressView().frame(maxWidth: .infinity) }
                if vm.items.isEmpty && !vm.isLoading && vm.error == nil {
                    Text("Тайтлов не найдено").foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle(author.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await vm.loadMore() }
    }
}

// MARK: - Detail
@MainActor
final class DetailViewModel: ObservableObject {
    @Published var anime: Anime
    @Published private(set) var metadata: AnimeTitleMetadata?
    @Published var episodes: [EpisodeShort] = []
    @Published var isLoading = true
    @Published var error: String?

    init(anime: Anime) { self.anime = anime }

    func load() async {
        isLoading = true; error = nil
        do {
            if let slug = anime.slugUrl {
                async let d = AnimelibAPI.shared.animeTitleDetails(slug: slug)
                async let e = AnimelibAPI.shared.episodes(animeID: anime.id)
                if let full = try? await d, !Task.isCancelled {
                    anime = full.anime
                    metadata = full.metadata
                } else if !Task.isCancelled, let basic = try? await AnimelibAPI.shared.details(slug: slug) {
                    anime = basic
                }
                episodes = try await e
            } else {
                episodes = try await AnimelibAPI.shared.episodes(animeID: anime.id)
            }
        } catch { self.error = error.localizedDescription }
        isLoading = false
    }
}

struct DetailView: View {
    @StateObject private var vm: DetailViewModel
    @State private var selected: EpisodeShort?
    @State private var episodeQuery = ""
    @State private var showComments = false
    @State private var showBookmark = false
    @ObservedObject private var progress = ProgressStore.shared
    @State private var expanded = false
    @ObservedObject private var favorites = FavoritesStore.shared
    private let autoContinue: Bool
    @State private var didAutoContinue = false

    init(anime: Anime, autoContinue: Bool = false) {
        _vm = StateObject(wrappedValue: DetailViewModel(anime: anime))
        self.autoContinue = autoContinue
    }

    /// Открывает серию, на которой остановились (или следующую, если она досмотрена).
    private func openContinue() {
        guard !vm.episodes.isEmpty else { return }
        var idx = 0
        if let h = HistoryStore.shared.items.first(where: { $0.anime.id == vm.anime.id }),
           let i = vm.episodes.firstIndex(where: { $0.id == h.episodeID }) {
            idx = i
            if progress.get(h.episodeID)?.finished == true, i + 1 < vm.episodes.count { idx = i + 1 }
        }
        selected = vm.episodes[idx]
    }

    private var animePills: [(String, String)] {
        var p: [(String, String)] = []
        if let r = vm.anime.rateAvg { p.append(("star.fill", r)) }
        if let s = vm.anime.status?.title, !s.isEmpty { p.append(("dot.radiowaves.left.and.right", s)) }
        if let t = vm.anime.type?.title, !t.isEmpty { p.append(("tv", t)) }
        if let a = vm.anime.ageRestriction?.title, !a.isEmpty { p.append(("exclamationmark.shield", a)) }
        let loadedCount = !vm.isLoading && vm.error == nil ? Set(vm.episodes.map(\.id)).count : nil
        if let count = vm.metadata?.episodeText(loadedCount: loadedCount) {
            p.append(("list.bullet", count))
        } else if let n = vm.anime.episodesCount, n > 0 {
            p.append(("list.bullet", "\(n) эп."))
        }
        if let date = vm.metadata?.premiere ?? vm.anime.releaseDateString, !date.isEmpty { p.append(("calendar", date)) }
        if let time = vm.metadata?.duration { p.append(("clock", time)) }
        if let country = vm.metadata?.country { p.append(("globe", country)) }
        return p
    }

    private var continueTitle: String {
        if let h = HistoryStore.shared.items.first(where: { $0.anime.id == vm.anime.id }),
           let i = vm.episodes.firstIndex(where: { $0.id == h.episodeID }) {
            let next = progress.get(h.episodeID)?.finished == true && i + 1 < vm.episodes.count ? i + 1 : i
            return "Продолжить: серия \(vm.episodes[next].number ?? "")"
        }
        return "Смотреть"
    }

    private var backdrop: some View {
        ZStack {
            Theme.base
            BlurredCover(url: vm.anime.imageURL, radius: 16)
                .opacity(0.55)
            CoverTintLayer(url: vm.anime.imageURL, strength: 0.4)
            LinearGradient(colors: [.clear, Theme.base.opacity(0.85), Theme.base], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TitleHero(cover: vm.anime.largeImageURL ?? vm.anime.imageURL, title: vm.anime.displayTitle,
                          subtitle: (vm.anime.name != nil && vm.anime.name != vm.anime.displayTitle) ? vm.anime.name : nil,
                          pills: animePills,
                          alternateCovers: vm.anime.fullSizeCoverURLs)

                if !vm.episodes.isEmpty {
                    PrimaryActionButton(icon: "play.fill", title: continueTitle) { openContinue() }
                }

                if let metadata = vm.metadata {
                    AnimeReleaseCard(metadata: metadata, status: vm.anime.status?.title,
                                     sourceURL: vm.anime.slugUrl.flatMap { URL(string: "https://animelib.org/ru/anime/" + $0) })
                }

                if !(vm.anime.genres ?? []).isEmpty || !(vm.anime.tags ?? []).isEmpty {
                    GenreStrip(genres: vm.anime.genres ?? [], tags: vm.anime.tags ?? [])
                }

                if let s = vm.anime.summary, !s.isEmpty { SummaryCard(text: s, expanded: $expanded) }

                TitleActionsRow(anime: vm.anime) { showComments = true }

                HStack(alignment: .firstTextBaseline) {
                    Text("Серии").font(.title2.bold())
                    if !vm.episodes.isEmpty { Text("\(vm.episodes.count)").font(.subheadline).foregroundStyle(.secondary) }
                }
                if !vm.episodes.isEmpty { SearchBar(text: $episodeQuery) {} }
                if vm.isLoading { ProgressView() }
                if let e = vm.error { Text(e).foregroundStyle(.red).font(.footnote) }
                if !vm.isLoading && vm.episodes.isEmpty && vm.error == nil {
                    Text("Серий пока нет").foregroundStyle(.secondary)
                }
                LazyVStack(spacing: 8) {
                    ForEach(vm.episodes.filter { ep in
                        let term = episodeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        return term.isEmpty || (ep.number ?? "").localizedStandardContains(term) || (ep.name ?? "").localizedStandardContains(term)
                    }) { ep in
                        let pr = progress.get(ep.id)
                        Button { selected = ep } label: {
                            HStack(spacing: 12) {
                                Text(ep.number ?? "–")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(pr?.finished == true ? Color.secondary : Color.primary)
                                    .frame(width: 44, height: 44)
                                    .background(pr?.finished == true ? Color.gray.opacity(0.22) : Theme.accent.opacity(0.28), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((ep.name?.isEmpty == false ? ep.name! : "Серия \(ep.number ?? "")"))
                                        .font(.subheadline)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    if let s = ep.season, s != "1" {
                                        Text("Сезон \(s)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    if let pr = pr {
                                        Text(pr.finished ? "Просмотрено"
                                             : pr.position > 5 ? "Остановились на \(formatTime(pr.position))"
                                             : "Открывали")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .foregroundStyle(pr?.finished == true ? Color.secondary : Color.primary)
                                Spacer()
                                Image(systemName: (pr?.finished ?? false) ? "checkmark.circle.fill" : "play.fill")
                                    .foregroundStyle(pr?.finished == true ? Color.gray : Theme.accent)
                            }
                            .padding(8)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.06), lineWidth: 0.5))
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .padding(16)
        }
        .background(backdrop)
        .navigationTitle(vm.anime.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationDestination(for: AuthorRef.self) { AuthorView(author: $0) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let u = titleURL(vm.anime) {
                    Link(destination: u) { Image(systemName: "safari") }
                    ShareLink(item: u) { Image(systemName: "square.and.arrow.up") }
                }
                Button { showBookmark = true } label: { Image(systemName: "bookmark") }
                    .accessibilityLabel("Статус в библиотеке")
                Button { favorites.toggle(vm.anime) } label: {
                    Image(systemName: favorites.contains(vm.anime) ? "heart.fill" : "heart")
                        .foregroundStyle(favorites.contains(vm.anime) ? Color.pink : Color.primary)
                }
            }
        }
        .task {
            await vm.load()
            if autoContinue, !didAutoContinue {
                didAutoContinue = true
                openContinue()
            }
        }
        .sheet(isPresented: $showComments) { CommentsView(anime: vm.anime) }
        .sheet(isPresented: $showBookmark) { BookmarkSheet(anime: vm.anime) }
        .fullScreenCover(item: $selected) { ep in
            PlayerScreen(episode: ep, animeTitle: vm.anime.displayTitle, anime: vm.anime, episodes: vm.episodes)
        }
    }
}

// MARK: - Прогресс просмотра
struct WatchProgress: Codable {
    var position: Double
    var duration: Double
    var updated: Date
    var finished: Bool { duration > 0 && position / duration > 0.92 }
}

@MainActor
final class ProgressStore: ObservableObject {
    static let shared = ProgressStore()
    private(set) var items: [String: WatchProgress] = [:]
    private let key = "progress.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([String: WatchProgress].self, from: d) {
            items = v
        }
        prune()
    }

    /// Убирает брошенный прогресс: недосмотренные серии, которые не открывались больше года.
    /// Досмотренные остаются — по ним рисуются галочки «Просмотрено» и считается статистика.
    private func prune() {
        let cutoff = Date().addingTimeInterval(-365 * 24 * 3600)
        let before = items.count
        items = items.filter { $0.value.finished || $0.value.updated > cutoff }
        if items.count != before, let d = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    func clear() {
        objectWillChange.send()
        items = [:]
        UserDefaults.standard.removeObject(forKey: key)
    }

    func get(_ id: Int) -> WatchProgress? { items[String(id)] }
    func position(_ id: Int) -> Double { items[String(id)]?.position ?? 0 }

    func opened(_ id: Int) {
        if items[String(id)] == nil {
            objectWillChange.send()
            items[String(id)] = WatchProgress(position: 0, duration: 0, updated: Date())
            save()
        }
    }

    func update(_ id: Int, position: Double, duration: Double) {
        guard position.isFinite, position >= 0 else { return }
        let old = items[String(id)]
        let knownDuration = AnimePlaybackPolicy.normalizedDuration(duration, previous: old?.duration)
        let new = WatchProgress(position: position, duration: knownDuration, updated: Date())
        // перерисовываем экраны только при заметных изменениях, а не каждые 5 секунд
        if old == nil || old?.finished != new.finished || abs((old?.position ?? 0) - position) >= 30 {
            objectWillChange.send()
        }
        items[String(id)] = new
        if new.finished && !(old?.finished ?? false) { ActivityStore.shared.addEpisode() }
        save()
    }

    private var dirty = false
    private var lastSave = Date.distantPast

    private func save() {
        dirty = true
        if Date().timeIntervalSince(lastSave) >= 20 { flush() }
    }

    /// Записывает накопленное на диск (вызывается при сворачивании и выходе из плеера).
    func flush() {
        guard dirty else { return }
        dirty = false
        lastSave = Date()
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

func formatTime(_ t: Double) -> String {
    let s = Int(t)
    let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
}

// MARK: - Kodik (прямое получение потока)
enum KodikError: LocalizedError {
    case page, params, noLinks, decode
    case server(String)
    var errorDescription: String? {
        switch self {
        case .page: return "не открылась страница плеера"
        case .params: return "не найдены параметры плеера"
        case .noLinks: return "плеер не вернул ссылки на видео"
        case .decode: return "не удалось расшифровать ссылку"
        case .server(let t): return "ответ Kodik: " + t
        }
    }
}

enum Kodik {
    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func match(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    static func fetch(_ url: URL, referer: String) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let t = String(data: data, encoding: .utf8) else { throw KodikError.page }
        return t
    }

    static func resolve(_ pageURL: URL) async throws -> [(Int, URL)] {
        let html = try await fetch(pageURL, referer: "https://animelib.org/")
        // параметры подписи: ищем каждое поле отдельно, формат страницы может меняться
        var params: [String: Any] = [:]
        for k in ["d", "d_sign", "pd", "pd_sign", "ref", "ref_sign"] {
            if let v = match("\\\\?[\"']" + k + "\\\\?[\"']\\s*:\\s*\\\\?[\"']([^\"'\\\\]*)", in: html) { params[k] = v }
        }
        if params["d_sign"] == nil || params["pd_sign"] == nil {
            let hasKey = html.contains("urlParams")
            let head = String(html.prefix(70)).replacingOccurrences(of: "\n", with: " ")
            throw KodikError.server("нет параметров (страница \(html.count) симв., urlParams: \(hasKey ? "есть" : "нет"), начало: \(head))")
        }

        let parts = pageURL.pathComponents.filter { $0 != "/" }
        let type = match("videoInfo\\.type\\s*=\\s*'([^']+)'", in: html) ?? (parts.count > 0 ? parts[0] : "")
        let id = match("videoInfo\\.id\\s*=\\s*'?([0-9]+)'?", in: html) ?? (parts.count > 1 ? parts[1] : "")
        let hash = match("videoInfo\\.hash\\s*=\\s*'([^']+)'", in: html) ?? (parts.count > 2 ? parts[2] : "")
        guard !type.isEmpty, !id.isEmpty, !hash.isEmpty else { throw KodikError.params }

        // путь запроса прячется в скрипте плеера, по умолчанию /ftor
        var path = "/ftor"
        if let script = match("<script[^>]+src=\"(/assets/js/app\\.player[^\"]+)\"", in: html),
           let su = URL(string: "https://" + (pageURL.host ?? "kodikplayer.com") + script),
           let js = try? await fetch(su, referer: pageURL.absoluteString),
           let b64 = match("url:\\s*atob\\(\\s*[\"']([^\"']+)[\"']\\s*\\)", in: js),
           let d = Data(base64Encoded: b64), let p = String(data: d, encoding: .utf8), p.hasPrefix("/") {
            path = p
        }

        var fields: [(String, String)] = []
        for k in ["d", "d_sign", "pd", "pd_sign", "ref", "ref_sign"] {
            fields.append((k, (params[k] as? String) ?? ""))
        }
        fields += [("bad_user", "true"), ("cdn_is_working", "true"),
                   ("type", type), ("hash", hash), ("id", id), ("info", "{}")]
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let body = fields.map { k, v in
            k + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.joined(separator: "&")

        guard let ftor = URL(string: "https://" + (pageURL.host ?? "kodikplayer.com") + path) else { throw KodikError.page }
        var req = URLRequest(url: ftor)
        req.httpMethod = "POST"
        req.httpBody = body.data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.setValue("https://" + (pageURL.host ?? "kodikplayer.com"), forHTTPHeaderField: "Origin")
        req.setValue(pageURL.absoluteString, forHTTPHeaderField: "Referer")
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let links = obj["links"] as? [String: Any] else {
            let t = String(data: data.prefix(140), encoding: .utf8) ?? ""
            throw KodikError.server(t)
        }

        var result: [(Int, URL)] = []
        for (q, v) in links {
            guard let arr = v as? [[String: Any]], let src = arr.first?["src"] as? String,
                  let quality = Int(q) else { continue }
            guard var text = decode(src) else { throw KodikError.decode }
            if text.hasPrefix("//") { text = "https:" + text }
            if let u = URL(string: text) { result.append((quality, u)) }
        }
        if result.isEmpty { throw KodikError.noLinks }
        return result.sorted { $0.0 > $1.0 }
    }

    /// Ссылка зашифрована сдвигом букв (ROT-N) и base64; перебираем сдвиг.
    static func decode(_ s: String) -> String? {
        if s.hasPrefix("http") || s.hasPrefix("//") { return s }
        for shift in 0..<26 {
            var out = ""
            for c in s.unicodeScalars {
                let v = c.value
                if v >= 65 && v <= 90 {
                    if let u = UnicodeScalar((v - 65 + UInt32(shift)) % 26 + 65) { out.unicodeScalars.append(u) }
                } else if v >= 97 && v <= 122 {
                    if let u = UnicodeScalar((v - 97 + UInt32(shift)) % 26 + 97) { out.unicodeScalars.append(u) }
                } else {
                    out.unicodeScalars.append(c)
                }
            }
            var b = out.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while b.count % 4 != 0 { b += "=" }
            if let d = Data(base64Encoded: b), let t = String(data: d, encoding: .utf8),
               t.hasPrefix("http") || t.hasPrefix("//") {
                return t
            }
        }
        return nil
    }
}

// MARK: - Player
/// Страница плеера Kodik встраивается как iframe на «странице сайта» (baseURL),
/// так же, как это делает сам сайт.
struct WebPlayerView: UIViewRepresentable {
    let url: URL
    var onStream: ((URL) -> Void)? = nil
    var onFullscreen: ((Double, URL?) -> Void)? = nil
    var interceptFS = false

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var loaded: URL?
        var onStream: ((URL) -> Void)?
        var onFullscreen: ((Double, URL?) -> Void)?
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let t = m.body as? String else { return }
            if t.hasPrefix("FS|") {
                let parts = t.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
                let time = parts.count > 1 ? (Double(parts[1]) ?? 0) : 0
                var link: URL?
                if parts.count > 2, parts[2].hasPrefix("http") { link = URL(string: String(parts[2])) }
                DispatchQueue.main.async { self.onFullscreen?(time, link) }
                return
            }
            guard t.hasPrefix("http"), let u = URL(string: t) else { return }
            DispatchQueue.main.async { self.onStream?(u) }
        }
    }

    /// Кнопка «на весь экран» в веб-плеере вместо этого открывает родной плеер iOS.
    static let fsHook = """
    (function(){
      if (window.__heheFS) return; window.__heheFS = true;
      function fs(el){
        try {
          var v = (el && el.tagName === 'VIDEO') ? el : document.getElementsByTagName('video')[0];
          var u = v ? (v.currentSrc || v.src || '') : '';
          var t = v ? (v.currentTime || 0) : 0;
          if (v) { try { v.pause(); } catch (e) {} }
          window.webkit.messageHandlers.hehe.postMessage('FS|' + t + '|' + u);
        } catch (e) {}
      }
      try {
        HTMLVideoElement.prototype.webkitEnterFullscreen = function(){ fs(this); };
        HTMLVideoElement.prototype.webkitEnterFullScreen = function(){ fs(this); };
        var rf = function(){ fs(null); return Promise.resolve(); };
        Element.prototype.requestFullscreen = rf;
        Element.prototype.webkitRequestFullscreen = rf;
        Element.prototype.webkitRequestFullScreen = rf;
        Object.defineProperty(document, 'fullscreenEnabled', { get: function(){ return true; } });
        Object.defineProperty(document, 'webkitFullscreenEnabled', { get: function(){ return true; } });
      } catch (e) {}
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) {
        coordinator.onStream = nil
        coordinator.onFullscreen = nil
        v.configuration.userContentController.removeScriptMessageHandler(forName: "hehe")
        v.stopLoading()
        v.loadHTMLString("", baseURL: nil)
    }

    static let sniffer = """
    (function(){
      if (window.__heheSniff) return; window.__heheSniff = true;
      var sent = {};
      function post(u){
        try { if (!sent[u]) { sent[u] = 1; window.webkit.messageHandlers.hehe.postMessage(u); } } catch (e) {}
      }
      function report(u){
        try {
          if (!u) return;
          var a = new URL(String(u), location.href).href;
          if (/\\.m3u8|\\.mp4/.test(a)) post(a);
        } catch (e) {}
      }
      var oo = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(m, u){ report(u); return oo.apply(this, arguments); };
      var of = window.fetch;
      if (of) window.fetch = function(a){ report(typeof a === 'string' ? a : (a && a.url)); return of.apply(this, arguments); };
      setInterval(function(){
        var vs = document.getElementsByTagName('video');
        for (var i = 0; i < vs.length; i++) {
          var u = vs[i].currentSrc || vs[i].src;
          if (u && u.indexOf('http') === 0) report(u);
        }
      }, 700);
    })();
    """

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsAirPlayForMediaPlayback = true
        cfg.userContentController.add(context.coordinator, name: "hehe")
        cfg.userContentController.addUserScript(
            WKUserScript(source: Self.sniffer, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if interceptFS {
            cfg.userContentController.addUserScript(
                WKUserScript(source: Self.fsHook, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.customUserAgent = Kodik.ua
        v.isOpaque = false
        v.backgroundColor = .black
        v.scrollView.isScrollEnabled = false
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {
        context.coordinator.onStream = onStream
        context.coordinator.onFullscreen = onFullscreen
        guard context.coordinator.loaded != url else { return }
        context.coordinator.loaded = url
        let html = """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>html,body{margin:0;height:100%;background:#000}
        iframe{position:absolute;top:0;left:0;width:100%;height:100%;border:0}</style>
        </head><body>
        <iframe src="\(url.absoluteString)" allow="autoplay; fullscreen; picture-in-picture" allowfullscreen></iframe>
        </body></html>
        """
        v.loadHTMLString(html, baseURL: URL(string: "https://animelib.org/"))
    }
}

struct FullscreenPlayer: UIViewControllerRepresentable {
    let player: AVPlayer?
    var onPiPStart: () -> Void = {}
    var onPiPStop: () -> Void = {}
    var onRestore: () -> Bool = { false }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        var parent: FullscreenPlayer
        init(_ p: FullscreenPlayer) { parent = p }

        func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_ pvc: AVPlayerViewController) -> Bool {
            parent.onPiPStart()
            return true
        }

        func playerViewControllerWillStartPictureInPicture(_ pvc: AVPlayerViewController) {
            parent.onPiPStart()
        }

        func playerViewControllerDidStopPictureInPicture(_ pvc: AVPlayerViewController) {
            parent.onPiPStop()
        }

        func playerViewController(_ pvc: AVPlayerViewController, failedToStartPictureInPictureWithError error: Error) {
            parent.onPiPStop()
        }

        func playerViewController(_ pvc: AVPlayerViewController,
                                  restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
            completionHandler(parent.onRestore())
        }
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let c = AVPlayerViewController()
        c.player = player
        c.allowsPictureInPicturePlayback = true
        c.canStartPictureInPictureAutomaticallyFromInline = true
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: AVPlayerViewController, context: Context) {
        context.coordinator.parent = self
        if c.player !== player { c.player = player }
    }
}

@MainActor
final class PlayerViewModel: ObservableObject {
    @Published var variants: [PlayableVariant] = []
    @Published var current: PlayableVariant?
    @Published var player: AVPlayer?
    @Published var qualities: [PlayableVariant] = []
    @Published var currentQuality: UUID?
    @Published var showWeb = false
    @Published var isResolving = false
    @Published var note: String?
    @Published var error: String?
    @Published var isLoading = true
    @Published var debug = ""
    @Published var sourceNote = ""
    @Published var playbackError: String?
    @Published var showNative = false
    @Published private(set) var externalPlayback = false
    @Published private(set) var usesLegacyPlaybackHeaders = false
    @Published private(set) var mirrorScreen = false
    @Published private(set) var airPlayWarning: String?
    private var airPlayWatch: Task<Void, Never>?
    var fsPlayer: AVPlayer?
    /// Наблюдатель прерываний звука (звонок, будильник): после них видео продолжается само, если iOS это разрешает.
    private var interruptObs: NSObjectProtocol?
    private var rateObs: NSObjectProtocol?
    /// Видео поставила на паузу сама система из-за прерывания (а не ты): только тогда продолжаем.
    private var pausedByInterruption = false
    private var lastWebStream: URL?
    private var attempts: [(URL, [String: String])] = []
    private var attemptIndex = 0
    private var attemptLog: [String] = []
    private var statusObs: NSKeyValueObservation?
    private var routeObs: NSKeyValueObservation?
    private var fsStatusObs: NSKeyValueObservation?
    private var failureObserver: NSObjectProtocol?
    private var lastQualityTitle: String?
    var autoNative = true
    var onEnd: (() -> Void)?
    var onWatched: (() -> Void)?
    private var watchedFired = false
    private var endObserver: NSObjectProtocol?
    var episodeID = 0
    var lastPosition: Double = 0
    private var timeObserver: Any?
    private var observedPlayer: AVPlayer?
    private var stopped = false
    private var loadGeneration = UUID()
    private var playbackSession: AccountSessionStamp?
    private var selectionGate = PlaybackCallbackGate()
    private var fullscreenGate = PlaybackCallbackGate()
    private var resolveTask: Task<Void, Never>?
    private var resumeSeekPending = false
    private var fullscreenSeekPending = false
    var selectionTicket: UUID { selectionGate.ticket }
    var fullscreenTicket: UUID { fullscreenGate.ticket }

    private var sessionIsCurrent: Bool {
        guard let playbackSession else { return false }
        return AuthStore.shared.matches(playbackSession)
    }

    private func invalidateSelection() {
        selectionGate.invalidate()
        resolveTask?.cancel()
        resolveTask = nil
        isResolving = false
        lastWebStream = nil
    }

    private func clearFullscreen(save: Bool) {
        if let p = fsPlayer, p !== player {
            if save { saveFullscreenProgress(p) }
            p.pause()
        }
        fullscreenGate.invalidate()
        fullscreenSeekPending = false
        fsStatusObs = nil
        fsPlayer = nil
        pipActive = false
        showNative = false
    }

    private func saveFullscreenProgress(_ p: AVPlayer) {
        guard !stopped, sessionIsCurrent, !fullscreenSeekPending,
              p.currentItem?.status == .readyToPlay, episodeID != 0 else { return }
        let t = p.currentTime().seconds
        let d = p.currentItem?.duration.seconds ?? 0
        guard d.isFinite, d > 0, AnimePlaybackPolicy.validProgress(position: t, duration: d) else { return }
        lastPosition = t
        ProgressStore.shared.update(episodeID, position: t, duration: d)
        markWatched(t)
    }

    var usesWeb: Bool {
        guard let v = current, v.isWeb else { return false }
        return !v.kodik || showWeb
    }

    func load(episodeID: Int) async {
        guard !Task.isCancelled else { return }
        let generation = UUID()
        loadGeneration = generation
        let prevTitle = current?.title
        let session = AuthStore.shared.sessionStamp
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        playbackSession = session
        isLoading = true; error = nil
        defer { if loadGeneration == generation { isLoading = false } }
        detachObserver(); player?.pause(); player = nil
        resumeSeekPending = false
        variants = []; current = nil; qualities = []; currentQuality = nil
        showWeb = false; note = nil; debug = ""; sourceNote = ""
        playbackError = nil; lastWebStream = nil; statusObs = nil
        externalPlayback = false; usesLegacyPlaybackHeaders = false
        airPlayWarning = nil
        stopped = false
        watchedFired = false
        self.episodeID = episodeID
        ProgressStore.shared.opened(episodeID)
        ActivityStore.shared.episodeOpened()
        lastPosition = Settings.bool("set.resume", true) ? ProgressStore.shared.position(episodeID) : 0
        do {
            let result = try await AnimelibAPI.shared.variants(episodeID: episodeID, session: session)
            guard !Task.isCancelled, !stopped, loadGeneration == generation, sessionIsCurrent else { return }
            variants = result.variants
            sourceNote = result.note
            if let first = variants.first { select(variants.first(where: { $0.title == prevTitle }) ?? first) }
        } catch {
            guard !Task.isCancelled, !stopped, loadGeneration == generation, sessionIsCurrent else { return }
            self.error = error.localizedDescription
            let a = await AnimelibAPI.shared.rawText("/episodes/\(episodeID)")
            guard !Task.isCancelled, !stopped, loadGeneration == generation, sessionIsCurrent else { return }
            debug = a
        }
    }

    func select(_ v: PlayableVariant) {
        guard !stopped, sessionIsCurrent, variants.contains(where: { $0.id == v.id }) else { return }
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        note = nil
        playbackError = nil
        statusObs = nil
        showWeb = false
        autoNative = Settings.bool("set.autoNative", true)
        qualities = []; currentQuality = nil
        current = v
        if v.kodik {
            savePosition(); detachObserver()
            player?.pause(); player = nil
            // Сначала веб-плеер Kodik: качество выбирается в нём, а родной плеер открывается по кнопке «на весь экран».
            if Settings.bool("set.kodikDirect", false) {
                let ticket = selectionTicket
                resolveTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.playKodik(v, ticket: ticket)
                }
            } else { showWeb = true }
        } else if v.isWeb {
            savePosition(); detachObserver()
            player?.pause(); player = nil
            showWeb = true
        } else if !v.options.isEmpty {
            qualities = v.options
            // Сначала не выше 1080p: 2160p часто в формате, который iPhone не показывает (звук есть, картинки нет).
            let q = v.options.first(where: { $0.title == lastQualityTitle })
                ?? v.options.first(where: { (Int($0.title.dropLast()) ?? 0) <= 1080 })
                ?? v.options[0]
            pickQuality(q)
        } else {
            playNative(v)
        }
    }

    private func playKodik(_ v: PlayableVariant, ticket: UUID) async {
        guard !stopped, sessionIsCurrent, !Task.isCancelled, selectionGate.matches(ticket), current?.id == v.id else { return }
        isResolving = true
        defer { if selectionGate.matches(ticket) { isResolving = false; resolveTask = nil } }
        do {
            let links = try await Kodik.resolve(v.url)
            guard !stopped, sessionIsCurrent, !Task.isCancelled, selectionGate.matches(ticket), current?.id == v.id else { return }
            qualities = links.map { PlayableVariant(title: "\($0.0)p", url: $0.1, subtitle: nil) }
            if let best = qualities.first(where: { $0.title == lastQualityTitle }) ?? qualities.first { pickQuality(best) }
        } catch {
            guard !stopped, sessionIsCurrent, !Task.isCancelled, selectionGate.matches(ticket), current?.id == v.id else { return }
            note = "Прямой поток не получен (\(error.localizedDescription)). Пробую получить его через веб-плеер."
            showWeb = true
        }
    }

    func pickQuality(_ q: PlayableVariant) {
        guard !stopped, sessionIsCurrent, qualities.contains(where: { $0.id == q.id }) else { return }
        currentQuality = q.id
        lastQualityTitle = q.title
        if current?.isWeb == true {
            playNative(q, fallbackHeaders: [["Referer": "https://kodikplayer.com/", "Origin": "https://kodikplayer.com", "User-Agent": Kodik.ua]])
        } else {
            playNative(q)
        }
    }

    /// Родной плеер Animelib: пробуем разные серверы и заголовки, пока видео не откроется.
    private func playNative(_ q: PlayableVariant, fallbackHeaders: [[String: String]]? = nil) {
        let sets = fallbackHeaders ?? [
            AnimelibAPI.shared.playbackHeaders,
            ["Referer": "https://animelib.org/", "Origin": "https://animelib.org"]
        ]
        // Prefer URLs that AVFoundation can hand off without private header
        // options. Preserve the existing source-specific local fallback.
        attempts = AnimePlaybackPolicy.attempts(urls: [q.url] + q.alts, fallbackHeaders: sets)
            .map { ($0.url, $0.headers) }
        attemptIndex = 0
        attemptLog = []
        playbackError = nil
        runAttempt()
    }

    func retryNative() {
        guard !stopped, sessionIsCurrent, !usesWeb, let current else { return }
        if let quality = qualities.first(where: { $0.id == currentQuality }) {
            pickQuality(quality)
        } else if !current.isWeb {
            playNative(current)
        }
    }

    /// The system's screen-mirroring route keeps the source connection on iPhone.
    /// This does not start mirroring automatically: Control Center remains the route selector.
    func setScreenMirroring(_ enabled: Bool) {
        guard !stopped, sessionIsCurrent, mirrorScreen != enabled else { return }
        mirrorScreen = enabled
        airPlayWarning = nil
        airPlayWatch?.cancel()
        airPlayWatch = nil
        let p = player
        p?.allowsExternalPlayback = !enabled
        p?.usesExternalPlaybackWhileExternalScreenIsActive = !enabled
        if fsPlayer !== p {
            fsPlayer?.allowsExternalPlayback = !enabled
            fsPlayer?.usesExternalPlaybackWhileExternalScreenIsActive = !enabled
        }
        if enabled {
            // Recreate a stalled remote item locally, preserving playback position/quality.
            retryNative()
        }
    }

    private func observeExternalRoute(_ p: AVPlayer) {
        externalPlayback = p.isExternalPlaybackActive
        airPlayWatch?.cancel()
        airPlayWatch = nil
        airPlayWarning = nil
        guard externalPlayback, !mirrorScreen else { return }
        airPlayWatch = Task { @MainActor [weak self, weak p] in
            var watch = AirPlayProgressWatch(position: p?.currentTime().seconds ?? 0)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled, let self, let p, self.player === p,
                      p.isExternalPlaybackActive, !self.stopped, self.sessionIsCurrent else { return }
                let stalled = watch.sample(position: p.currentTime().seconds, paused: p.timeControlStatus == .paused)
                self.airPlayWarning = stalled
                    ? "Внешний экран подключён, но воспроизведение не продвигается. Попробуй повтор экрана."
                    : nil
            }
        }
    }

    private func runAttempt() {
        guard !stopped, sessionIsCurrent, attemptIndex < attempts.count else { return }
        let (u, h) = attempts[attemptIndex]
        startAV(u, headers: h)
        guard let item = player?.currentItem else { return }
        statusObs = item.observe(\.status, options: [.initial, .new]) { [weak self] it, _ in
            Task { @MainActor in self?.itemStatus(it) }
        }
    }

    private func itemStatus(_ item: AVPlayerItem) {
        guard !stopped, sessionIsCurrent, item === player?.currentItem, attemptIndex < attempts.count else { return }
        if item.status == .readyToPlay {
            playbackError = nil
            checkVideo(item)
            return
        }
        guard item.status == .failed else { return }
        itemFailed(item, reason: item.error?.localizedDescription)
    }

    private func itemFailed(_ item: AVPlayerItem, reason: String?) {
        guard !stopped, sessionIsCurrent, item === player?.currentItem, attemptIndex < attempts.count else { return }
        let code = item.errorLog()?.events.last?.errorStatusCode ?? 0
        let msg = reason ?? "неизвестная ошибка"
        let host = attempts[attemptIndex].0.host ?? "?"
        attemptLog.append("\(host): \(code > 0 ? "HTTP \(code)" : msg)")
        attemptIndex += 1
        if attemptIndex < attempts.count {
            runAttempt()
        } else {
            var seen: [String] = []
            for l in attemptLog where !seen.contains(l) { seen.append(l) }
            playbackError = (externalPlayback
                ? "Не удалось воспроизвести на AirPlay. Попробуй другую озвучку или отключи AirPlay и включи повтор экрана."
                : "Видео не открылось.") + "\n" + seen.joined(separator: "\n")
        }
    }

    /// A size of zero during buffering or presentation changes is not proof of
    /// an unsupported format. Warn only after real local progress, never silently change quality.
    private func checkVideo(_ item: AVPlayerItem) {
        let position = player?.currentTime().seconds ?? 0
        Task { @MainActor [weak self, weak item] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self, let item, !self.stopped, self.sessionIsCurrent,
                  item === self.player?.currentItem, item.status == .readyToPlay,
                  let p = self.player, !p.isExternalPlaybackActive, p.timeControlStatus == .playing,
                  item.presentationSize == .zero,
                  AnimePlaybackPolicy.realAdvancement(from: position, to: p.currentTime().seconds) else { return }
            self.playbackError = "Видео ещё не показывает картинку. Выбери другое качество или озвучку, если проблема сохраняется."
        }
    }

    /// Веб-плеер Kodik просит весь экран: открываем родной плеер с тем же потоком и временем.
    func webFullscreen(time: Double, url: URL?, ticket: UUID) {
        guard !stopped, sessionIsCurrent, selectionGate.matches(ticket), usesWeb, current?.kodik == true, !showNative, !pipActive else { return }
        guard let stream = url ?? lastWebStream else {
            note = "Видео ещё не запущено. Нажми ▶ в плеере, затем «на весь экран»."
            return
        }
        clearFullscreen(save: true)
        let coverTicket = fullscreenTicket
        let headers = ["Referer": "https://kodikplayer.com/", "Origin": "https://kodikplayer.com", "User-Agent": Kodik.ua]
        let direct = AVPlayerItem(url: stream)
        let p = AVPlayer(playerItem: direct)
        p.allowsExternalPlayback = !mirrorScreen
        p.usesExternalPlaybackWhileExternalScreenIsActive = !mirrorScreen
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        fsPlayer = p
        seekFullscreen(p, item: direct, position: time, ticket: coverTicket)
        // Same direct-first handoff for a web player's native fullscreen.
        // Fall back once to the existing custom-header source if required.
        fsStatusObs = direct.observe(\.status, options: [.initial, .new]) { [weak self, weak p, weak direct] _, _ in
            Task { @MainActor in
                guard let self, let p, let direct, !self.stopped, self.sessionIsCurrent,
                      self.fullscreenGate.matches(coverTicket), self.fsPlayer === p,
                      p.currentItem === direct, direct.status == .failed else { return }
                self.fsStatusObs = nil
                let asset = AVURLAsset(url: stream, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                let replacement = AVPlayerItem(asset: asset)
                let currentPosition = p.currentTime().seconds
                let resume = self.fullscreenSeekPending || !currentPosition.isFinite || currentPosition <= 1 ? time : currentPosition
                p.replaceCurrentItem(with: replacement)
                self.seekFullscreen(p, item: replacement, position: resume, ticket: coverTicket)
                p.play()
            }
        }
        showNative = true
        Haptics.tap()
        p.play()
    }

    private func seekFullscreen(_ p: AVPlayer, item: AVPlayerItem, position: Double, ticket: UUID) {
        fullscreenSeekPending = position.isFinite && position > 1
        guard fullscreenSeekPending else { return }
        p.seek(to: CMTime(seconds: position, preferredTimescale: 600)) { [weak self, weak p, weak item] _ in
            Task { @MainActor in
                guard let self, let p, let item, self.fullscreenGate.matches(ticket), self.fsPlayer === p,
                      p.currentItem === item else { return }
                self.fullscreenSeekPending = false
            }
        }
    }

    /// Родной полноэкранный режим для уже играющего видео.
    func openFullscreen() {
        guard !stopped, sessionIsCurrent, let p = player, !showNative, !pipActive else { return }
        clearFullscreen(save: true)
        fsPlayer = p
        showNative = true
        Haptics.tap()
    }

    var pipActive = false

    func pipStarted(ticket: UUID) {
        guard !stopped, fullscreenGate.matches(ticket), fsPlayer != nil else { return }
        pipActive = true
    }

    func pipRestored(ticket: UUID) -> Bool {
        guard !stopped, sessionIsCurrent, fullscreenGate.matches(ticket), fsPlayer != nil else { return false }
        pipActive = false
        showNative = true
        return true
    }

    /// Ignore delegate callbacks from a previous fullscreen/PiP session.
    func pipStopped(ticket: UUID) {
        guard !stopped, fullscreenGate.matches(ticket), fsPlayer != nil else { return }
        pipActive = false
        guard !showNative else { return }
        if fsPlayer === player { savePosition() }
        clearFullscreen(save: true)
    }

    func closeNative(ticket: UUID) {
        guard fullscreenGate.matches(ticket), !stopped else { return }
        if pipActive {
            showNative = false
            return
        }
        if fsPlayer === player { savePosition() }
        clearFullscreen(save: true)
    }

    func nativeDismissed() {
        // A delayed dismissal must not close a newly presented controller.
        guard !showNative else { return }
        closeNative(ticket: fullscreenTicket)
    }

    func forceWeb() {
        guard !stopped, sessionIsCurrent, current?.isWeb == true else { return }
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        detachObserver()
        statusObs = nil
        player?.pause(); player = nil
        resumeSeekPending = false
        externalPlayback = false; usesLegacyPlaybackHeaders = false
        playbackError = nil
        qualities = []; currentQuality = nil
        autoNative = false; showWeb = true; note = nil
    }

    /// Only the currently selected web source may provide a stream.
    func webStream(_ u: URL, ticket: UUID) {
        guard !stopped, sessionIsCurrent, selectionGate.matches(ticket), usesWeb, current?.kodik == true else { return }
        lastWebStream = u
    }

    private func startAV(_ url: URL, headers: [String: String]) {
        guard !stopped, sessionIsCurrent else { return }
        if interruptObs == nil {
            interruptObs = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
                guard let info = n.userInfo,
                      let t = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      AVAudioSession.InterruptionType(rawValue: t) == .ended,
                      let o = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                      AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) else { return }
                Task { @MainActor [weak self] in
                    guard let self, !self.stopped, self.sessionIsCurrent, self.pausedByInterruption else { return }
                    self.pausedByInterruption = false
                    (self.fsPlayer ?? self.player)?.play()
                }
            }
            rateObs = NotificationCenter.default.addObserver(
                forName: AVPlayer.rateDidChangeNotification, object: nil, queue: .main) { [weak self] n in
                let reason = n.userInfo?[AVPlayer.rateDidChangeReasonKey] as? AVPlayer.RateDidChangeReason
                let rate = (n.object as? AVPlayer)?.rate ?? 0
                let obj = n.object as AnyObject?
                Task { @MainActor [weak self] in
                    guard let self, !self.stopped, self.sessionIsCurrent, obj === self.player || obj === self.fsPlayer else { return }
                    if reason == .audioSessionInterrupted, rate == 0 { self.pausedByInterruption = true }
                    else if rate > 0 { self.pausedByInterruption = false }
                }
            }
        }
        savePosition()
        pausedByInterruption = false
        let asset = headers.isEmpty ? AVURLAsset(url: url)
            : AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        // Keep the same AVPlayer while changing quality or retrying a server:
        // a new player would lose the selected external playback route.
        let p: AVPlayer
        if let existing = player, existing.status != .failed { p = existing }
        else { p = AVPlayer() }
        detachObserver()
        player?.pause()
        p.pause()
        p.allowsExternalPlayback = !mirrorScreen
        p.usesExternalPlaybackWhileExternalScreenIsActive = !mirrorScreen
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        p.replaceCurrentItem(with: item)
        if let fullscreen = fsPlayer, fullscreen === player { fsPlayer = p }
        player = p
        let resume = lastPosition
        resumeSeekPending = resume.isFinite && resume > 1
        if resumeSeekPending {
            p.seek(to: CMTime(seconds: resume, preferredTimescale: 600)) { [weak self, weak p, weak item] _ in
                Task { @MainActor in
                    guard let self, let p, let item, self.player === p, p.currentItem === item else { return }
                    self.resumeSeekPending = false
                }
            }
        }
        usesLegacyPlaybackHeaders = !headers.isEmpty
        observeExternalRoute(p)
        routeObs = p.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self, weak p] _, _ in
            Task { @MainActor in
                guard let self, let p, self.player === p, !self.stopped, self.sessionIsCurrent else { return }
                self.observeExternalRoute(p)
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self, weak item] notification in
            let reason = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            Task { @MainActor in
                guard let self, let item else { return }
                self.itemFailed(item, reason: reason)
            }
        }
        let id = episodeID
        timeObserver = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 1), queue: .main) { [weak self, weak p, weak item] t in
            let dur = item?.duration.seconds ?? 0
            let pos = t.seconds
            Task { @MainActor in
                guard let self, let p, let item, !self.stopped, self.sessionIsCurrent, !self.resumeSeekPending,
                      self.player === p, p.currentItem === item, self.episodeID == id,
                      item.status == .readyToPlay, AnimePlaybackPolicy.validProgress(position: pos, duration: dur) else { return }
                self.lastPosition = pos
                ProgressStore.shared.update(id, position: pos, duration: dur.isFinite ? dur : 0)
                self.markWatched(pos)
            }
        }
        observedPlayer = p
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self, weak p, weak item] _ in
            Task { @MainActor in
                guard let self, let p, let item, self.sessionIsCurrent, self.player === p,
                      p.currentItem === item, self.episodeID == id else { return }
                self.finishedPlaying()
            }
        }
        p.play()
    }

    private func finishedPlaying() {
        guard !stopped, sessionIsCurrent else { return }
        if let d = player?.currentItem?.duration.seconds, d.isFinite, d > 0 {
            ProgressStore.shared.update(episodeID, position: d, duration: d)
        }
        if Settings.bool("set.autoNext", true) { onEnd?() }
    }

    private func detachObserver() {
        if let o = timeObserver, let p = observedPlayer { p.removeTimeObserver(o) }
        timeObserver = nil; observedPlayer = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        if let o = failureObserver { NotificationCenter.default.removeObserver(o); failureObserver = nil }
        routeObs = nil
        airPlayWatch?.cancel()
        airPlayWatch = nil
        airPlayWarning = nil
        externalPlayback = false
    }

    private func savePosition() {
        guard sessionIsCurrent, !resumeSeekPending, let p = player, p.currentItem?.status == .readyToPlay else { return }
        let pos = p.currentTime().seconds
        let dur = p.currentItem?.duration.seconds ?? 0
        if episodeID != 0, AnimePlaybackPolicy.validProgress(position: pos, duration: dur) {
            lastPosition = pos
            ProgressStore.shared.update(episodeID, position: pos, duration: dur.isFinite ? dur : 0)
        }
    }

    /// Серия считается начатой после 20 секунд просмотра, а не после простого открытия.
    func markWatched(_ pos: Double) {
        guard !stopped, sessionIsCurrent, !watchedFired, pos.isFinite, pos >= 20 else { return }
        watchedFired = true
        onWatched?()
    }

    func stop() {
        loadGeneration = UUID()
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        stopped = true
        detachObserver(); statusObs = nil; player?.pause(); player = nil
        resumeSeekPending = false
        playbackSession = nil
        if let o = interruptObs { NotificationCenter.default.removeObserver(o); interruptObs = nil }
        if let o = rateObs { NotificationCenter.default.removeObserver(o); rateObs = nil }
        pausedByInterruption = false
        usesLegacyPlaybackHeaders = false
        // Замыкания держат экран серии, а экран держит этот объект: разрываем кольцо, иначе он не освобождается.
        onEnd = nil
        onWatched = nil
        ProgressStore.shared.flush()
    }
}

struct PlayerScreen: View {
    let animeTitle: String
    var anime: Anime? = nil
    let episodes: [EpisodeShort]
    @State private var current: EpisodeShort
    @StateObject private var vm = PlayerViewModel()
    @Environment(\.dismiss) private var dismiss

    init(episode: EpisodeShort, animeTitle: String, anime: Anime? = nil, episodes: [EpisodeShort] = []) {
        self.animeTitle = animeTitle
        self.anime = anime
        self.episodes = episodes
        _current = State(initialValue: episode)
    }

    private var index: Int? { episodes.firstIndex(where: { $0.id == current.id }) }
    private var prevEpisode: EpisodeShort? {
        guard let i = index, i > 0 else { return nil }
        return episodes[i - 1]
    }
    private var nextEpisode: EpisodeShort? {
        guard let i = index, i < episodes.count - 1 else { return nil }
        return episodes[i + 1]
    }

    private func go(_ ep: EpisodeShort?) {
        guard let ep = ep else { return }
        Haptics.tap()
        vm.stop()
        current = ep
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private func selectorLabel(_ title: String, value: String, icon: String, selectable: Bool = true) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if selectable {
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func episodeArrow(_ icon: String, _ ep: EpisodeShort?, label: String) -> some View {
        Button { go(ep) } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(.primary)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.pressable)
        .disabled(ep == nil)
        .opacity(ep == nil ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityHint(ep?.title ?? "")
    }

    private var episodeNavigation: some View {
        HStack(spacing: 10) {
            episodeArrow("chevron.left", prevEpisode, label: "Предыдущая серия")
            if !episodes.isEmpty {
                Menu {
                    ForEach(episodes) { ep in
                        Button { if ep.id != current.id { go(ep) } } label: {
                            if ep.id == current.id { Label(ep.title, systemImage: "checkmark") }
                            else { Text(ep.title) }
                        }
                    }
                } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 5) {
                            Text(current.number.map { "Серия \($0)" } ?? current.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        if let index { Text("\(index + 1) из \(episodes.count)").font(.caption).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityLabel("Выбрать серию")
                .accessibilityValue(current.title)
            } else {
                Text(current.title).font(.headline).frame(maxWidth: .infinity)
            }
            episodeArrow("chevron.right", nextEpisode, label: "Следующая серия")
        }
    }

    private var voiceMenu: some View {
        Menu {
            ForEach(sourceNames, id: \.self) { n in
                Section(n) {
                    ForEach(vm.variants.filter { ($0.player.isEmpty ? "Другие" : $0.player) == n }) { v in
                        Button { Haptics.select(); vm.select(v) } label: {
                            if v.id == vm.current?.id { Label(v.title, systemImage: "checkmark") }
                            else { Text(v.title) }
                        }
                    }
                }
            }
            if let v = vm.current, v.isWeb {
                Divider()
                if v.kodik && !vm.showWeb {
                    Button { vm.forceWeb() } label: { Label("Веб-плеер вместо прямого", systemImage: "globe") }
                }
                Link(destination: v.url) { Label("Открыть в Safari", systemImage: "safari") }
            }
        } label: {
            selectorLabel("Озвучка", value: vm.current?.title ?? (vm.isLoading ? "Загрузка…" : "Нет вариантов"),
                          icon: "waveform", selectable: !vm.variants.isEmpty)
        }
        .disabled(vm.variants.isEmpty)
        .accessibilityLabel("Озвучка")
        .accessibilityValue(vm.current?.title ?? "Не выбрана")
    }

    @ViewBuilder private var qualityMenu: some View {
        let value = vm.qualities.first(where: { $0.id == vm.currentQuality })?.title
            ?? (vm.usesWeb ? "В плеере" : "Авто")
        if vm.qualities.count > 1 {
            Menu {
                ForEach(vm.qualities) { q in
                    Button { Haptics.select(); vm.pickQuality(q) } label: {
                        if q.id == vm.currentQuality { Label(q.title, systemImage: "checkmark") }
                        else { Text(q.title) }
                    }
                }
            } label: {
                selectorLabel("Качество", value: value, icon: "display")
            }
            .accessibilityLabel("Качество")
            .accessibilityValue(value)
        } else {
            selectorLabel("Качество", value: value, icon: "display", selectable: false)
        }
    }

    private var sourceNames: [String] {
        var out: [String] = []
        for v in vm.variants {
            let n = v.player.isEmpty ? "Другие" : v.player
            if !out.contains(n) { out.append(n) }
        }
        return out
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            episodeNavigation
            Divider()
            // Independent full-width rows: even long localization and Dynamic Type
            // cannot squeeze the quality value to a zero-width column.
            VStack(spacing: 8) {
                voiceMenu
                qualityMenu
            }
            .tint(.primary)
            if vm.player != nil && !vm.usesWeb {
                if let warning = vm.airPlayWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if vm.playbackError != nil || vm.airPlayWarning != nil {
                    Button { vm.retryNative() } label: {
                        Label("Повторить воспроизведение", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
                if vm.externalPlayback || vm.mirrorScreen || vm.airPlayWarning != nil || vm.playbackError != nil {
                    Button { vm.setScreenMirroring(!vm.mirrorScreen) } label: {
                        Label(vm.mirrorScreen ? "Вернуть AirPlay плеера" : "Использовать повтор экрана",
                              systemImage: "rectangle.on.rectangle")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    if let anime, let url = titleURL(anime), vm.airPlayWarning != nil || vm.playbackError != nil {
                        Link(destination: url) {
                            Label("Открыть тайтл в Safari", systemImage: "safari")
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .foregroundStyle(Theme.accent)
                    }
                    if vm.mirrorScreen {
                        Text("В Пункте управления iPhone выбери «Повтор экрана» и свой Mac. Видео остаётся на iPhone.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let note = vm.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !vm.sourceNote.isEmpty {
                Text(vm.sourceNote).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    if vm.usesWeb, let v = vm.current {
                        let ticket = vm.selectionTicket
                        WebPlayerView(url: v.url,
                                      onStream: v.kodik ? { vm.webStream($0, ticket: ticket) } : nil,
                                      onFullscreen: v.kodik ? { t, u in vm.webFullscreen(time: t, url: u, ticket: ticket) } : nil,
                                      interceptFS: v.kodik && Settings.bool("set.autoNative", true))
                            .id(ticket)
                    } else if let p = vm.player {
                        VideoPlayer(player: p)
                            .overlay(alignment: .topTrailing) {
                                Button { vm.openFullscreen() } label: {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 44, height: 44)
                                        .background(reduceTransparency ? AnyShapeStyle(Color.black.opacity(0.85)) : AnyShapeStyle(Material.ultraThinMaterial), in: Circle())
                                }
                                .accessibilityLabel("Полноэкранный режим")
                                .padding(8)
                            }
                    } else if vm.isLoading || vm.isResolving {
                        ProgressView().tint(.white)
                    } else if let e = vm.error {
                        Text(e).foregroundStyle(.white).padding()
                    }
                }
                .overlay(alignment: .bottom) {
                    if let e = vm.playbackError {
                        Text(e)
                            .font(.caption2)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.black.opacity(0.75))
                            .textSelection(.enabled)
                    }
                }
                .aspectRatio(16/9, contentMode: .fit)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        controls
                        if !vm.debug.isEmpty {
                            Text(vm.debug)
                                .font(.system(size: 9, design: .monospaced))
                                .textSelection(.enabled)
                        }
                        CommentsSection(postID: current.id, postType: "episode")
                            .id(current.id)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                }
                .id(current.id)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(current.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { vm.stop(); dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Закрыть плеер")
                }
            }
        }
        .task(id: current.id) {
            guard !Task.isCancelled else { return }
            let ep = current
            vm.onWatched = { if let a = anime { HistoryStore.shared.record(anime: a, episode: ep) } }
            vm.onEnd = { go(nextEpisode) }
            await vm.load(episodeID: ep.id)
            // Веб-плеер не сообщает позицию: считаем просмотром 45 секунд на экране серии.
            if vm.usesWeb, vm.player == nil, vm.error == nil, vm.current != nil {
                let ticket = vm.selectionTicket
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                if !Task.isCancelled, vm.episodeID == ep.id, vm.selectionTicket == ticket,
                   vm.usesWeb, vm.player == nil { vm.markWatched(45) }
            }
        }
        .fullScreenCover(isPresented: $vm.showNative, onDismiss: { vm.nativeDismissed() }) {
            let ticket = vm.fullscreenTicket
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()
                FullscreenPlayer(player: vm.fsPlayer,
                                 onPiPStart: { vm.pipStarted(ticket: ticket) },
                                 onPiPStop: { vm.pipStopped(ticket: ticket) },
                                 onRestore: { vm.pipRestored(ticket: ticket) })
                    .id(ticket)
                    .ignoresSafeArea()
                if #unavailable(iOS 26) {
                    Button { vm.closeNative(ticket: ticket) } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .padding(14)
                }
            }
        }
        .onDisappear {
            // UIKit may hide the presenting screen while fullscreen/PiP is active.
            // Explicit close/episode actions still stop the entire playback session.
            if !vm.showNative && !vm.pipActive { vm.stop() }
        }
    }
}

// MARK: - JSON-помощники (формат ответов сайта разный, разбираем мягко)
enum J {
    static func obj(_ d: Data) -> Any? { try? JSONSerialization.jsonObject(with: d) }

    static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let s = v as? String { return Int(s) }
        return nil
    }

    static func str(_ v: Any?) -> String? {
        if let s = v as? String, !s.isEmpty { return s }
        return nil
    }

    /// Строка из числа или строки (номера глав приходят и так, и так).
    static func s(_ v: Any?) -> String? {
        if let x = v as? String { return x.isEmpty ? nil : x }
        if let i = v as? Int { return String(i) }
        if let d = v as? Double { return d == d.rounded() ? String(Int(d)) : String(d) }
        return nil
    }

    static func text(_ v: Any?) -> String {
        if let s = v as? String { return stripHTML(s) }
        if let d = v as? [String: Any] {
            let type = (d["type"] as? String) ?? ""
            if type == "text" { return (d["text"] as? String) ?? "" }
            let inner = ((d["content"] as? [Any]) ?? []).map { text($0) }.joined()
            switch type {
            case "paragraph", "heading": return inner + "\n"
            case "hardBreak": return "\n"
            default: return inner
            }
        }
        if let a = v as? [Any] { return a.map { text($0) }.joined() }
        return ""
    }

    static func stripHTML(_ s: String) -> String {
        guard s.contains("<") else { return s }
        var t = s.replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "</p>", with: "\n")
        t = t.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return t.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    static func url(_ v: Any?) -> URL? {
        var s: String?
        if let x = v as? String { s = x }
        else if let d = v as? [String: Any] {
            s = str(d["url"]) ?? str(d["default"]) ?? str(d["md"]) ?? str(d["thumbnail"]) ?? str(d["src"])
        }
        guard var t = s else { return nil }
        if t.hasPrefix("//") { t = "https:" + t }
        if t.hasPrefix("/") { t = "https://cover.cdnlibs.org" + t }
        return URL(string: t)
    }

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let outFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    static func date(_ s: String?) -> String {
        guard let s = s else { return "" }
        if let d = isoFrac.date(from: s) ?? isoPlain.date(from: s) { return outFmt.string(from: d) }
        return String(s.prefix(10))
    }
}

// MARK: - Keychain (токен входа хранится в защищённом хранилище)
enum Keychain {
    /// Значения держим в памяти: токен читается на каждый сетевой запрос, а Keychain — сравнительно медленный вызов.
    private static let lock = NSLock()
    private static var cache: [String: String] = [:]

    static func set(_ value: String, key: String) {
        lock.lock(); cache[key] = value; lock.unlock()
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        lock.lock()
        if let v = cache[key] { lock.unlock(); return v }
        lock.unlock()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data, let v = String(data: d, encoding: .utf8) else { return nil }
        lock.lock(); cache[key] = v; lock.unlock()
        return v
    }

    static func delete(_ key: String) {
        lock.lock(); cache[key] = nil; lock.unlock()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: - Комментарии
struct CommentItem: Identifiable {
    let id: Int
    let text: String
    let username: String
    let avatar: URL?
    let up: Int
    let down: Int
    let date: String
    let created: String
    let replyCount: Int
    let replies: [CommentItem]
    /// Номер страницы главы, к которой написан комментарий (если сайт его сообщает).
    let page: Int?

    init?(_ d: [String: Any], extra: [CommentItem] = []) {
        guard let cid = J.int(d["id"]) else { return nil }
        id = cid
        text = J.text(d["comment"] ?? d["content"] ?? d["text"] ?? d["body"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let u = (d["user"] as? [String: Any]) ?? [:]
        username = J.str(u["username"]) ?? J.str(u["name"]) ?? "Аноним"
        avatar = J.url(u["avatar"])
        let votes = d["votes"] as? [String: Any]
        up = J.int(votes?["up"]) ?? J.int(d["likes_count"]) ?? J.int(d["likes"]) ?? J.int(d["votes_up"]) ?? 0
        down = J.int(votes?["down"]) ?? J.int(d["dislikes_count"]) ?? 0
        date = J.date(J.str(d["created_at"]) ?? J.str(d["date"]))
        created = J.str(d["created_at"]) ?? J.str(d["date"]) ?? ""
        page = J.int(d["post_page"]) ?? J.int(d["chapter_page"])
        let rawReplies = (d["replies"] as? [[String: Any]])
            ?? (d["children"] as? [[String: Any]])
            ?? (d["comments"] as? [[String: Any]]) ?? []
        let parsed = rawReplies.compactMap { CommentItem($0) } + extra
        replies = parsed
        replyCount = max(parsed.count, J.int(d["comments_count"]) ?? J.int(d["replies_count"])
            ?? J.int(d["children_count"]) ?? 0)
    }
}

/// Ответ сервера может быть списком или объектом со вложенными массивами:
/// собираем все комментарии, где бы они ни лежали, и выстраиваем ветки по parent_comment.
enum CommentParser {
    static func collect(_ v: Any, into out: inout [[String: Any]]) {
        if let d = v as? [String: Any] {
            if J.int(d["id"]) != nil, d["comment"] != nil { out.append(d); return }
            for k in d.keys.sorted() { if let x = d[k] { collect(x, into: &out) } }
        } else if let a = v as? [Any] {
            for x in a { collect(x, into: &out) }
        }
    }

    static func parse(_ root: Any) -> [CommentItem] {
        var raw: [[String: Any]] = []
        collect(root, into: &raw)
        var seen = Set<Int>()
        raw = raw.filter { d in
            guard let id = J.int(d["id"]) else { return false }
            return seen.insert(id).inserted
        }
        let ids = Set(raw.compactMap { J.int($0["id"]) })
        var children: [Int: [[String: Any]]] = [:]
        var tops: [[String: Any]] = []
        for d in raw {
            if let p = J.int(d["parent_comment"]), p != J.int(d["id"]), ids.contains(p) {
                children[p, default: []].append(d)
            } else {
                tops.append(d)
            }
        }
        func build(_ d: [String: Any], depth: Int) -> CommentItem? {
            let id = J.int(d["id"]) ?? 0
            let kids = depth < 6 ? (children[id] ?? []).compactMap { build($0, depth: depth + 1) } : []
            return CommentItem(d, extra: kids)
        }
        return tops.compactMap { build($0, depth: 0) }
    }
}

enum CommentSort: String, CaseIterable {
    case new = "Новые"
    case popular = "Популярные"
}

@MainActor
final class CommentsViewModel: ObservableObject {
    @Published var items: [CommentItem] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var debug = ""
    @Published var loadingReplies: Set<Int> = []
    @Published var repliesLoaded: [Int: [CommentItem]] = [:]
    @Published var replyTarget: CommentItem?
    @Published var sampleKeys = ""
    var postPage: Int?

    @Published var sort: CommentSort = .new
    let animeID: Int
    let slug: String
    private(set) var types: [String]
    var type: String { types.first ?? "anime" }
    private var page = 1
    private var finished = false
    private var generation = ReaderCommentGeneration()

    init(animeID: Int, slug: String, postType: String? = nil, alternatives: [String] = []) {
        self.animeID = animeID
        self.slug = slug
        self.types = [postType ?? LibSite.current.postType] + alternatives
    }

    var sorted: [CommentItem] {
        switch sort {
        case .new:
            return items.sorted { $0.created == $1.created ? $0.id > $1.id : $0.created > $1.created }
        case .popular:
            return items.sorted { $0.up == $1.up ? $0.created > $1.created : $0.up > $1.up }
        }
    }

    func setSort(_ s: CommentSort) async {
        sort = s
        if s == .popular {
            var n = 0
            while !finished && n < 4 { await loadMore(); n += 1 }
        }
    }

    private func q(_ n: String, _ v: String) -> URLQueryItem { URLQueryItem(name: n, value: v) }

    private func firstPageQuery() -> [URLQueryItem] {
        [q("post_id", String(animeID)), q("post_type", type), q("page", "1")]
    }

    /// id комментариев, пришедших по запросу конкретной страницы манги (как делает сайт: `post_page`).
    @Published var pageIDs: [Int: Set<Int>] = [:]
    @Published var loadingPages: Set<Int> = []
    @Published private var partialPages: Set<Int> = []

    func pageCountLabel(_ pp: Int) -> String? {
        guard pageIDs[pp] != nil else { return nil }
        let count = items.filter { onPostPage($0, pp) }.count
        return "\(count)" + (partialPages.contains(pp) ? "+" : "")
    }

    /// Загружает комментарии одной страницы главы напрямую с сервера — один быстрый запрос
    /// вместо перебора всех комментариев главы (раньше к дальним страницам они могли не дойти).
    func loadPostPage(_ pp: Int) async {
        guard pageIDs[pp] == nil, !loadingPages.contains(pp) else { return }
        let ticket = generation.ticket
        loadingPages.insert(pp)
        defer { if generation.matches(ticket) { loadingPages.remove(pp) } }
        var ids = Set<Int>()
        var pg = 1
        var complete = false
        while pg <= 5 {
            guard !Task.isCancelled, generation.matches(ticket),
                  let (list, hasNext) = try? await fetch(page: pg, postPage: pp),
                  !Task.isCancelled, generation.matches(ticket) else { return }
            let known = Set(items.map { $0.id })
            items += list.filter { !known.contains($0.id) }
            ids.formUnion(list.map { $0.id })
            if hasNext == false || list.isEmpty { complete = true; break }
            if hasNext == nil { break }
            pg += 1
        }
        guard generation.matches(ticket) else { return }
        if !complete { partialPages.insert(pp) }
        pageIDs[pp] = ids
    }

    func onPostPage(_ c: CommentItem, _ pp: Int) -> Bool {
        c.page == pp || (pageIDs[pp]?.contains(c.id) ?? false)
    }

    private func fetch(page: Int, postPage: Int? = nil) async throws -> ([CommentItem], Bool?) {
        let attempts: [(String, [URLQueryItem])] = types.map {
            var items = [q("post_id", String(animeID)), q("post_type", $0), q("page", String(page))]
            if let pp = postPage {
                items += [q("post_page", String(pp)), q("sort_by", "id"), q("sort_type", "desc")]
            }
            return ("/comments", items)
        }
        var lastError: Error = APIError.badURL
        for (path, query) in attempts {
            do {
                let data = try await AnimelibAPI.shared.rawData(path, query: query, token: AuthStore.shared.token)
                guard let root = J.obj(data) else { continue }
                let list = CommentParser.parse(root)
                if sampleKeys.isEmpty {
                    var raw: [[String: Any]] = []
                    CommentParser.collect(root, into: &raw)
                    if let f = raw.first { sampleKeys = f.keys.sorted().joined(separator: ", ") }
                }
                let meta = (root as? [String: Any])?["meta"] as? [String: Any]
                if let used = query.first(where: { $0.name == "post_type" })?.value, types.count > 1 {
                    types = [used]
                }
                return (list, meta?["has_next_page"] as? Bool)
            } catch {
                lastError = error
            }
        }
        if types.count > 1 {
            throw NSError(domain: "comments", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "Сайт не принял ни один тип комментариев (\(types.joined(separator: ", "))). Последняя ошибка: \(lastError.localizedDescription)"])
        }
        throw lastError
    }

    /// Page prefetch may populate items before the first chapter-wide request.
    func loadChapterStartIfNeeded() async {
        guard page == 1 else { return }
        await loadMore()
    }

    func loadMore() async {
        guard !isLoading, !finished else { return }
        let ticket = generation.ticket
        isLoading = true
        defer { if generation.matches(ticket) { isLoading = false } }
        do {
            let (list, hasNext) = try await fetch(page: page)
            guard generation.matches(ticket), !Task.isCancelled else { return }
            let known = Set(items.map { $0.id })
            let fresh = list.filter { !known.contains($0.id) }
            items += fresh
            page += 1
            // A chapter page may overlap prefetched post_page data.
            if hasNext == false || list.isEmpty || (fresh.isEmpty && (type != "chapter" || hasNext == nil)) { finished = true }
            error = nil
            if items.isEmpty {
                let diagnostic = await AnimelibAPI.shared.rawText("/comments", query: firstPageQuery())
                if generation.matches(ticket) { debug = diagnostic }
            }
        } catch {
            guard generation.matches(ticket), !Task.isCancelled else { return }
            finished = true
            if items.isEmpty {
                self.error = error.localizedDescription
                let diagnostic = await AnimelibAPI.shared.rawText("/comments", query: firstPageQuery())
                if generation.matches(ticket) { debug = diagnostic }
            }
        }
    }

    func loadAll(max: Int = 10) async {
        var n = 0
        while !finished && n < max {
            // страница уже грузится (например, предзагрузкой) — ждём её, а не пропускаем
            if isLoading {
                try? await Task.sleep(nanoseconds: 100_000_000)
                if Task.isCancelled { return }
                continue
            }
            await loadMore(); n += 1
        }
    }

    func reload(sourcePages: [Int] = []) async {
        // A send/reply invalidates the page-ID cache together with its items.
        // Old in-flight page, chapter or reply responses must not refill it.
        generation.advance()
        let ticket = generation.ticket
        items = []
        repliesLoaded = [:]
        loadingReplies = []
        pageIDs = [:]
        loadingPages = []
        partialPages = []
        page = 1
        finished = false
        isLoading = false
        error = nil
        debug = ""
        let chapterLoad = Task {
            guard generation.matches(ticket) else { return }
            await loadMore()
        }
        for source in sourcePages {
            guard generation.matches(ticket), !Task.isCancelled else { break }
            await loadPostPage(source)
        }
        await chapterLoad.value
    }

    /// Возвращает текст ошибки или nil при успехе.
    func send(_ text: String, parent: Int?) async -> String? {
        guard let t = AuthStore.shared.token else { return "Сначала войдите во вкладке «Профиль»" }
        // сайт ждёт текст как документ (абзацы) и уровень вложенности
        let paragraphs: [[String: Any]] = text.components(separatedBy: "\n").map { line in
            line.isEmpty ? ["type": "paragraph"] : ["type": "paragraph", "content": [["type": "text", "text": line]]]
        }
        // формат точно как у сайта (по журналу запросов): документ, attachments, root_id, уровень 0
        let doc: [String: Any] = ["type": "doc", "content": paragraphs]
        func body(level: Int, root: Any, pp: Bool = true) -> [String: Any] {
            var b: [String: Any] = ["comment": doc, "attachments": [Any](), "post_type": type, "post_id": animeID,
                                    "parent_comment": parent ?? NSNull(), "root_id": root, "comment_level": level]
            if pp, let page = postPage { b["post_page"] = page }
            return b
        }
        var variants: [(String, [String: Any])] = []
        if parent == nil {
            variants.append(("A", body(level: 0, root: NSNull())))
            variants.append(("B", body(level: 0, root: NSNull(), pp: false)))
        } else if let pid = parent {
            variants.append(("A", body(level: 1, root: pid)))
            variants.append(("B", body(level: 1, root: NSNull())))
            variants.append(("C", body(level: 2, root: pid)))
        }
        var errors: [String] = []
        for (name, b) in variants {
            do {
                _ = try await AnimelibAPI.shared.rawData("/comments", token: t, method: "POST", json: b)
                return nil
            } catch {
                errors.append("\(name): \(error.localizedDescription)")
                // Ошибка сервера (5xx): комментарий мог уже создаться — не шлём другой вариант, чтобы не было дубля.
                if case APIError.http(let code, _) = error, code >= 500 { break }
            }
        }
        return errors.joined(separator: "\n")
    }

    func like(_ id: Int) async -> String? {
        guard let t = AuthStore.shared.token else { return "Сначала войдите во вкладке «Профиль»" }
        let attempts: [(String, [String: Any])] = [
            ("/comments/\(id)/vote", ["vote": 1]),      // формат сайта (по журналу запросов)
            ("/comments/\(id)/vote", ["type": "up"]),
            ("/comments/\(id)/like", [:])
        ]
        var last = ""
        for (path, body) in attempts {
            do {
                _ = try await AnimelibAPI.shared.rawData(path, token: t, method: "POST", json: body)
                return nil
            } catch {
                last = error.localizedDescription
            }
        }
        return last
    }

    func loadReplies(_ c: CommentItem) async {
        guard !loadingReplies.contains(c.id) else { return }
        let ticket = generation.ticket
        loadingReplies.insert(c.id)
        defer { if generation.matches(ticket) { loadingReplies.remove(c.id) } }
        let known = Set(items.map { $0.id })
        for key in ["parent_comment", "parent_id", "parent_comment_id"] {
            guard generation.matches(ticket), !Task.isCancelled else { return }
            let query = [q("post_id", String(animeID)), q("post_type", type), q(key, String(c.id))]
            if let data = try? await AnimelibAPI.shared.rawData("/comments", query: query, token: AuthStore.shared.token),
               let root = J.obj(data) {
                guard generation.matches(ticket), !Task.isCancelled else { return }
                let list = CommentParser.parse(root).filter { $0.id != c.id && !known.contains($0.id) }
                if !list.isEmpty { repliesLoaded[c.id] = list; return }
            }
        }
        guard generation.matches(ticket), !Task.isCancelled else { return }
        repliesLoaded[c.id] = []
    }
}

struct CommentRow: View {
    let c: CommentItem
    var depth = 0
    @ObservedObject var vm: CommentsViewModel
    var episodeStyle = false
    @Environment(\.dynamicTypeSize) private var commentTypeSize
    @State private var expanded = false
    @State private var liked = false
    @State private var note: String?

    private var children: [CommentItem] {
        c.replies.isEmpty ? (vm.repliesLoaded[c.id] ?? []) : c.replies
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                RemoteImage(url: c.avatar)
                    .frame(width: 38, height: 38)
                    .clipShape(Circle())
                VStack(alignment: .leading, spacing: 5) {
                    if episodeStyle {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                Text(c.username).font(.subheadline.bold()).fixedSize()
                                Text(c.date).font(.caption).foregroundStyle(.secondary).fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.username).font(.subheadline.bold())
                                Text(c.date).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text(c.username).font(.subheadline.bold())
                            Text(c.date).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(c.text)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    let actionLayout = episodeStyle
                        ? (commentTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(FlowLayout(spacing: 10)))
                        : AnyLayout(HStackLayout(spacing: 16))
                    actionLayout {
                        Button {
                            Task {
                                if let e = await vm.like(c.id) { note = e } else { liked = true; note = nil; Haptics.tap() }
                            }
                        } label: {
                            Label("\(c.up + (liked ? 1 : 0))", systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                .font(.caption)
                                .foregroundStyle(liked ? Theme.accent : Color.secondary)
                                .frame(minWidth: episodeStyle ? 44 : nil, minHeight: episodeStyle ? 44 : nil)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Нравится")
                        .accessibilityValue("\(c.up + (liked ? 1 : 0))")
                        .buttonStyle(.pressable)
                        if c.down > 0 {
                            Label("\(c.down)", systemImage: "hand.thumbsdown").font(.caption)
                        }
                        if AuthStore.shared.token != nil {
                            Button { vm.replyTarget = c } label: {
                                Text("Ответить").font(.caption.bold()).foregroundStyle(Theme.accent)
                                    .frame(minHeight: episodeStyle ? 44 : nil)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                        }
                        if c.replyCount > 0 {
                            Button {
                                expanded.toggle()
                                if expanded && children.isEmpty { Task { await vm.loadReplies(c) } }
                            } label: {
                                Text(expanded ? "Скрыть ответы" : "Ответы (\(c.replyCount))")
                                    .font(.caption.bold())
                                    .foregroundStyle(Theme.accent)
                                    .frame(minHeight: episodeStyle ? 44 : nil)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
                    if let n = note {
                        Text("Не вышло: " + n).font(.caption2).foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 0)
            }
            if expanded {
                if vm.loadingReplies.contains(c.id) { ProgressView() }
                ForEach(children) { r in
                    CommentRow(c: r, depth: depth + 1, vm: vm, episodeStyle: episodeStyle)
                }
                .padding(.leading, depth < 2 ? 18 : 0)
            }
        }
        .padding(12)
        .background(episodeStyle ? Color(uiColor: .secondarySystemGroupedBackground) : Theme.card,
                    in: RoundedRectangle(cornerRadius: episodeStyle ? 18 : 14))
    }
}

struct ComposeSheet: View {
    let title: String
    let send: (String) async -> String?
    let onSent: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?
    @State private var sending = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 180)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                if let e = error {
                    Text(e).font(.footnote).foregroundStyle(.orange)
                }
                Spacer()
            }
            .padding(14)
            .background(AppBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(sending ? "…" : "Отправить") {
                        Task {
                            sending = true
                            error = await send(text.trimmingCharacters(in: .whitespacesAndNewlines))
                            sending = false
                            if error == nil { onSent(); dismiss() }
                        }
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                }
            }
        }
    }
}

struct CommentSortMenu: View {
    @ObservedObject var vm: CommentsViewModel

    var body: some View {
        Menu {
            Picker("Сортировка", selection: Binding(get: { vm.sort }, set: { s in Task { await vm.setSort(s) } })) {
                ForEach(CommentSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Label(vm.sort.rawValue, systemImage: "arrow.up.arrow.down")
                .font(.subheadline)
        }
    }
}

struct CommentsList: View {
    @ObservedObject var vm: CommentsViewModel
    var filter: ((CommentItem) -> Bool)? = nil
    var showsChapterStatus = true
    var episodeStyle = false

    var body: some View {
        LazyVStack(spacing: 10) {
            ForEach(filter.map { vm.sorted.filter($0) } ?? vm.sorted) { c in
                CommentRow(c: c, vm: vm, episodeStyle: episodeStyle)
                    .onAppear {
                        if showsChapterStatus && c.id == vm.items.last?.id { Task { await vm.loadMore() } }
                    }
            }
            if showsChapterStatus && vm.isLoading { ProgressView().padding() }
            if showsChapterStatus, let e = vm.error {
                Text(e).font(.footnote).foregroundStyle(.red).padding(.top, 30)
            }
            if showsChapterStatus && vm.items.isEmpty && !vm.isLoading {
                if vm.error == nil {
                    Text("Комментариев пока нет").foregroundStyle(.secondary).padding(.top, 30)
                }
                if !vm.debug.isEmpty {
                    Text(vm.debug)
                        .font(.system(size: 9, design: .monospaced))
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

extension View {
    func commentSheets(_ vm: CommentsViewModel, showCompose: Binding<Bool>,
                       refreshPages: @escaping () -> [Int] = { [] }) -> some View {
        self
            .sheet(isPresented: showCompose) {
                ComposeSheet(title: "Новый комментарий",
                             send: { await vm.send($0, parent: nil) },
                             onSent: {
                                let pages = refreshPages()
                                Task { await vm.reload(sourcePages: pages) }
                             })
            }
            .sheet(item: Binding(get: { vm.replyTarget }, set: { vm.replyTarget = $0 })) { target in
                ComposeSheet(title: "Ответ для \(target.username)",
                             send: { await vm.send($0, parent: target.id) },
                             onSent: {
                                let pages = refreshPages()
                                Task { await vm.reload(sourcePages: pages) }
                             })
            }
    }
}

/// Комментарии к серии: встраиваются под плеером.
struct CommentsSection: View {
    @StateObject private var vm: CommentsViewModel
    @State private var showCompose = false

    init(postID: Int, postType: String) {
        _vm = StateObject(wrappedValue: CommentsViewModel(animeID: postID, slug: "", postType: postType,
                                                                alternatives: postType == "episode"
                                                                    ? ["episodes", "anime_episode", "animeEpisode", "anime-episode", "video", "chapter"] : []))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text("Комментарии").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 4)
                    commentActions
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Комментарии").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    commentActions
                }
            }
            CommentsList(vm: vm, episodeStyle: true)
        }
        .padding(.top, 4)
        .commentSheets(vm, showCompose: $showCompose)
        .task { await vm.loadMore() }
    }

    private var commentActions: some View {
        HStack(spacing: 6) {
            CommentSortMenu(vm: vm)
                .frame(minHeight: 44)
                .padding(.horizontal, 8)
            Button { showCompose = true } label: {
                Image(systemName: "square.and.pencil")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: Circle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Написать комментарий")
        }
    }
}

struct CommentsView: View {
    let anime: Anime
    @StateObject private var vm: CommentsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showCompose = false

    init(anime: Anime) {
        self.anime = anime
        _vm = StateObject(wrappedValue: CommentsViewModel(animeID: anime.id, slug: anime.slugUrl ?? String(anime.id)))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                CommentsList(vm: vm).padding(14)
            }
            .background(AppBackground())
            .navigationTitle("Комментарии")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        CommentSortMenu(vm: vm)
                        Button { showCompose = true } label: { Image(systemName: "square.and.pencil") }
                    }
                }
            }
            .commentSheets(vm, showCompose: $showCompose)
            .task { await vm.loadMore() }
        }
    }
}

// MARK: - Вход через сайт и профиль
struct ProfileUser {
    let id: Int
    let username: String
    let avatar: URL?
    var streak: Int? = nil
    var maxStreak: Int? = nil
    var level: Int? = nil
    var premium = false
    var cover: URL? = nil
}

@MainActor
final class AuthStore: ObservableObject {
    static let shared = AuthStore()
    private var generation = UUID()
    @Published private(set) var token: String?
    @Published private(set) var user: ProfileUser?
    var sessionStamp: AccountSessionStamp { .init(generation: generation, token: token) }
    func matches(_ session: AccountSessionStamp) -> Bool { session.matches(sessionStamp) }
    @Published var error: String?
    @Published var coverDebug = ""

    init() {
        token = Keychain.get("lib.token")
        if token != nil { Task { await refreshUser() } }
    }

    func signIn(access: String, refresh: String?) async {
        generation = UUID()
        token = access
        user = nil
        error = nil
        coverDebug = ""
        Keychain.set(access, key: "lib.token")
        if let r = refresh { Keychain.set(r, key: "lib.refresh") } else { Keychain.delete("lib.refresh") }
        let session = sessionStamp
        await RequestGate.engine.clearMetadataCache()
        guard matches(session), !Task.isCancelled else { return }
        await refreshUser()
    }

    func signOut() {
        generation = UUID()
        token = nil
        user = nil
        error = nil
        coverDebug = ""
        Keychain.delete("lib.token")
        Keychain.delete("lib.refresh")
        Task { await RequestGate.engine.clearMetadataCache() }
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                modifiedSince: .distantPast) {}
    }

    nonisolated static func coverURL(_ d: [String: Any]) -> URL? { deepCover(d, depth: 0) }

    /// Ищем баннер по любому ключу с «cover», «background» или «banner», в том числе во вложенных объектах.
    nonisolated private static func deepCover(_ d: [String: Any], depth: Int) -> URL? {
        let hints = ["cover", "background", "banner", "header", "bg"]
        for (k, v) in d where hints.contains(where: { k.lowercased().contains($0) }) {
            if let u = J.url(v) { return u }
        }
        if depth < 3 {
            for (_, v) in d {
                if let nested = v as? [String: Any], let u = deepCover(nested, depth: depth + 1) { return u }
            }
        }
        return nil
    }

    /// Баннер может прийти только в публичном профиле, поэтому спрашиваем его отдельно.
    private func loadCover(id: Int, token: String, site: LibSite, session: AccountSessionStamp) async {
        var log: [String] = []
        let variants: [[String]] = [[], ["background"], ["cover"], ["banner"]]
        for fields in variants {
            guard !Task.isCancelled, matches(session), user?.id == id else { return }
            let q = fields.map { URLQueryItem(name: "fields[]", value: $0) }
            let label = fields.first ?? "без полей"
            do {
                let data = try await AnimelibAPI.shared.rawData("/user/\(id)", query: q, token: token, site: site)
                guard !Task.isCancelled, matches(session), user?.id == id else { return }
                guard let root = J.obj(data) as? [String: Any] else { log.append("\(label): не JSON"); continue }
                let d = (root["data"] as? [String: Any]) ?? root
                if let u = AuthStore.coverURL(d) { user?.cover = u; coverDebug = ""; return }
                log.append("\(label): ключи " + d.keys.sorted().joined(separator: ","))
            } catch APIError.http(let code, _) {
                log.append("\(label): HTTP \(code)")
            } catch {
                log.append("\(label): сбой")
            }
        }
        guard !Task.isCancelled, matches(session), user?.id == id else { return }
        coverDebug = log.joined(separator: "\n")
    }

    func refreshUser() async {
        let session = sessionStamp
        let site = LibSite.current
        guard let t = session.token, !Task.isCancelled else { return }
        do {
            let data = try await AnimelibAPI.shared.rawData("/auth/me", token: t, site: site)
            guard !Task.isCancelled, matches(session) else { return }
            guard let root = J.obj(data) as? [String: Any] else { throw APIError.badURL }
            let d = (root["data"] as? [String: Any]) ?? root
            guard let id = J.int(d["id"]) else { throw APIError.badURL }
            let st = d["login_streak"] as? [String: Any]
            user = ProfileUser(id: id,
                               username: J.str(d["username"]) ?? J.str(d["name"]) ?? "Профиль",
                               avatar: J.url(d["avatar"]),
                               streak: J.int(st?["login_streak"]) ?? J.int(d["login_streak"]),
                               maxStreak: J.int(st?["max_login_streak"]),
                               level: J.int(d["level"]) ?? J.int((d["user_level"] as? [String: Any])?["level"]),
                               premium: ((d["premium"] as? [String: Any])?["enabled"] as? Bool) ?? false,
                               cover: AuthStore.coverURL(d))
            error = nil
            if user?.cover == nil { await loadCover(id: id, token: t, site: site, session: session) }
        } catch {
            // A response from a previous login must never clear the current session.
            guard !Task.isCancelled, !(error is CancellationError), matches(session) else { return }
            if case APIError.http(let code, _) = error, code == 401 || code == 403 {
                signOut()
                self.error = "Сессия закончилась, войдите снова"
            } else {
                self.error = error.localizedDescription
            }
        }
    }
}

struct LoginWebView: UIViewRepresentable {
    var onToken: (String, String?) -> Void

    final class Coordinator {
        var timer: Timer?
        weak var web: WKWebView?
        var onToken: ((String, String?) -> Void)?
        var done = false
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let v = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        v.customUserAgent = Kodik.ua
        v.isOpaque = false
        v.backgroundColor = .black
        if let home = URL(string: "https://animelib.org/ru/") { v.load(URLRequest(url: home)) }
        let c = context.coordinator
        c.web = v
        c.onToken = onToken
        c.timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak c] _ in
            guard let c = c, let web = c.web, !c.done else { return }
            web.evaluateJavaScript("JSON.stringify(Object.assign({}, window.localStorage))") { res, _ in
                guard let s = res as? String,
                      let data = s.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data),
                      let tok = LoginWebView.findToken(obj) else { return }
                c.done = true
                c.timer?.invalidate()
                DispatchQueue.main.async { c.onToken?(tok.0, tok.1) }
            }
        }
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) { context.coordinator.onToken = onToken }

    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) {
        coordinator.timer?.invalidate()
    }

    static func findToken(_ obj: Any) -> (String, String?)? {
        if let d = obj as? [String: Any] {
            if let a = d["access_token"] as? String, !a.isEmpty { return (a, d["refresh_token"] as? String) }
            for v in d.values { if let r = findToken(v) { return r } }
        } else if let arr = obj as? [Any] {
            for v in arr { if let r = findToken(v) { return r } }
        } else if let s = obj as? String, s.hasPrefix("{") || s.hasPrefix("["),
                  let data = s.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: data) {
            return findToken(o)
        }
        return nil
    }
}

struct LoginSheet: View {
    @ObservedObject private var auth = AuthStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Text("Войдите на сайте как обычно. Как только вход завершится, приложение подхватит его само.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(10)
                LoginWebView { access, refresh in
                    Task {
                        await auth.signIn(access: access, refresh: refresh)
                        dismiss()
                    }
                }
            }
            .background(AppBackground())
            .navigationTitle("Вход через сайт")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
            }
        }
    }
}

struct BookmarkFolder: Identifiable, Hashable, Codable {
    let id: Int
    let name: String
    let count: Int?
}

@MainActor
final class ProfileViewModel: ObservableObject {
    @Published var folders: [BookmarkFolder] = []
    @Published var selected: Int?
    @Published var items: [Anime] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var debug = ""
    var totalTitles: Int { folders.compactMap { $0.count }.reduce(0, +) }
    /// В своём профиле обложки списков больше не показываем (они в «Избранном») — тайтлы не грузим
    var loadItems = true

    private var userID: Int?
    private var token: String?
    private var page = 1
    private var finished = false

    func configure(userID: Int, token: String) {
        self.userID = userID
        self.token = token
    }

    private var foldersCacheKey: String { "profile.folders.\(LibSite.current.key)" }

    /// Прошлые списки из памяти телефона: при ошибке сайта профиль не пустеет
    func restoreCachedFolders() {
        guard folders.isEmpty, let d = UserDefaults.standard.data(forKey: foldersCacheKey),
              let v = try? JSONDecoder().decode([BookmarkFolder].self, from: d) else { return }
        folders = v
    }

    func loadFolders() async {
        guard let uid = userID, let t = token else { return }
        restoreCachedFolders()
        do {
            let data = try await AnimelibAPI.shared.rawData("/bookmarks/folder/\(uid)", token: t)
            guard let root = J.obj(data) as? [String: Any],
                  let arr = root["data"] as? [[String: Any]] else {
                error = "Неожиданный ответ сервера для списков"
                debug = await AnimelibAPI.shared.rawText("/bookmarks/folder/\(uid)", token: t)
                return
            }
            folders = arr.compactMap { d -> BookmarkFolder? in
                guard let id = J.int(d["id"]) else { return nil }
                return BookmarkFolder(id: id,
                                      name: J.str(d["name"]) ?? J.str(d["title"]) ?? "Список",
                                      count: J.int(d["count"]) ?? J.int(d["items_count"]) ?? J.int(d["titles_count"]))
            }
            let nonEmpty = folders.filter { ($0.count ?? 1) > 0 }
            if !nonEmpty.isEmpty { folders = nonEmpty }
            if let d = try? JSONEncoder().encode(folders) { UserDefaults.standard.set(d, forKey: foldersCacheKey) }
            if selected == nil || !folders.contains(where: { $0.id == selected }) {
                selected = folders.first?.id
            }
            error = nil
            if loadItems { await reload() }
        } catch {
            if case APIError.http(let code, _) = error, code == 429 {
                self.error = folders.isEmpty ? "Сайт ограничил запросы. Повторите позже." : nil
            } else {
                self.error = folders.isEmpty ? error.localizedDescription : nil
            }
        }
    }

    func select(_ id: Int) async {
        selected = id
        await reload()
    }

    func reload() async {
        items = []
        page = 1
        finished = false
        debug = ""
        await loadMore()
    }

    func loadMore() async {
        guard !isLoading, !finished, let uid = userID, let t = token else { return }
        isLoading = true
        defer { isLoading = false }
        var query = [URLQueryItem(name: "user_id", value: String(uid)),
                     URLQueryItem(name: "page", value: String(page))]
        if let s = selected { query.append(URLQueryItem(name: "status", value: String(s))) }
        do {
            let data = try await AnimelibAPI.shared.rawData("/bookmarks", query: query, token: t)
            guard let root = J.obj(data) as? [String: Any],
                  let arr = root["data"] as? [[String: Any]] else { finished = true; return }
            let list = arr.compactMap { Self.anime(from: $0) }
            let known = Set(items.map { $0.id })
            let fresh = list.filter { !known.contains($0.id) }
            items += fresh
            page += 1
            if fresh.isEmpty { finished = true }
            error = nil
            if items.isEmpty {
                debug = await AnimelibAPI.shared.rawText("/bookmarks", query: query, token: t)
            }
        } catch {
            finished = true
            self.error = error.localizedDescription
        }
    }

    static func anime(from d: [String: Any]) -> Anime? {
        var candidates: [[String: Any]] = []
        for v in d.values { if let sub = v as? [String: Any] { candidates.append(sub) } }
        candidates.append(d)
        var best: (Int, Anime)?
        for c in candidates {
            guard J.int(c["id"]) != nil else { continue }
            var score = 0
            if J.str(c["rus_name"]) != nil { score += 4 }
            if J.str(c["name"]) != nil { score += 2 }
            if c["cover"] != nil { score += 2 }
            if J.str(c["slug_url"]) != nil { score += 1 }
            guard score >= 3,
                  let data = try? JSONSerialization.data(withJSONObject: c),
                  let a = try? JSONDecoder().decode(Anime.self, from: data) else { continue }
            if score > (best?.0 ?? Int.min) { best = (score, a) }
        }
        return best?.1
    }
}

struct BookmarkSheet: View {
    let anime: Anime
    @ObservedObject private var auth = AuthStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var folders: [BookmarkFolder] = []
    @State private var message: String?
    @State private var done: Int?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    if auth.token == nil {
                        Text("Войдите во вкладке «Профиль», чтобы добавлять тайтлы в свои списки на сайте.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 40)
                    } else {
                        ForEach(folders) { f in
                            Button { Task { await add(f) } } label: {
                                HStack {
                                    Text(f.name).foregroundStyle(.primary)
                                    Spacer()
                                    if done == f.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                                    }
                                }
                                .padding(14)
                                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.pressable)
                            .disabled(busy)
                        }
                        if !folders.isEmpty {
                            Button(role: .destructive) { Task { await remove() } } label: {
                                Text("Убрать из списков").frame(maxWidth: .infinity).padding(12)
                            }
                            .disabled(busy)
                        }
                    }
                    if let m = message {
                        Text(m).font(.footnote).foregroundStyle(.orange).padding(.top, 6)
                    }
                }
                .padding(14)
            }
            .background(AppBackground())
            .navigationTitle("В список")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } } }
            .task { await loadFolders() }
        }
    }

    private func loadFolders() async {
        guard let t = auth.token, let uid = auth.user?.id else { return }
        do {
            let data = try await AnimelibAPI.shared.rawData("/bookmarks/folder/\(uid)", token: t)
            guard let root = J.obj(data) as? [String: Any],
                  let arr = root["data"] as? [[String: Any]] else { return }
            folders = arr.compactMap { d in
                guard let id = J.int(d["id"]) else { return nil }
                return BookmarkFolder(id: id, name: J.str(d["name"]) ?? J.str(d["title"]) ?? "Список", count: nil)
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func add(_ f: BookmarkFolder) async {
        guard let t = auth.token else { return }
        busy = true
        defer { busy = false }
        var bodies: [[String: Any]] = []
        // формат сайта (по журналу запросов)
        if let slug = anime.slugUrl {
            bodies.append(["media_type": LibSite.current.postType, "media_slug": slug, "bookmark": ["status": f.id], "meta": [String: Any]()])
        }
        bodies += [
            ["id": anime.id, "type": f.id, "model": LibSite.current.postType],
            ["bookmark": ["type": f.id], "id": anime.id, "model": LibSite.current.postType],
            ["type": f.id, "relation_id": anime.id, "relation_type": LibSite.current.postType]
        ]
        var last = ""
        for b in bodies {
            do {
                _ = try await AnimelibAPI.shared.rawData("/bookmarks", token: t, method: "POST", json: b)
                done = f.id
                message = nil
                return
            } catch {
                last = error.localizedDescription
            }
        }
        message = "Не получилось добавить: " + last
    }

    private func remove() async {
        guard let t = auth.token else { return }
        busy = true
        defer { busy = false }
        for q in [[URLQueryItem(name: "type", value: LibSite.current.postType)], []] {
            do {
                _ = try await AnimelibAPI.shared.rawData("/bookmarks/\(anime.id)", query: q, token: t, method: "DELETE")
                done = nil
                message = "Убрано из списков"
                return
            } catch {
                message = "Не получилось убрать: " + error.localizedDescription
            }
        }
    }
}

// MARK: - Друзья
struct Friend: Identifiable, Hashable, Codable {
    let id: Int
    var username: String
    var avatar: URL?
    var cover: URL?
    var online: Bool?
    var lastSeen: Date?
    var level: Int?
    var streak: Int?
    var premium = false

    var statusText: String {
        if online == true { return "в сети" }
        if let d = lastSeen { return "был(а) " + Friend.relFmt.localizedString(for: d, relativeTo: Date()) }
        return ""
    }

    private static let relFmt: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.unitsStyle = .short
        return f
    }()

    /// Дополняем пустые поля данными из другой записи.
    mutating func merge(_ o: Friend) {
        if avatar == nil { avatar = o.avatar }
        if cover == nil { cover = o.cover }
        if online == nil { online = o.online }
        if lastSeen == nil { lastSeen = o.lastSeen }
        if level == nil { level = o.level }
        if streak == nil { streak = o.streak }
        premium = premium || o.premium
    }
}

enum FriendParser {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func date(_ v: Any?) -> Date? {
        guard let s = v as? String, !s.isEmpty else { return nil }
        if let d = isoFrac.date(from: s) ?? isoPlain.date(from: s) { return d }
        return parseLibDate(s)
    }

    /// Запись о друге может быть самим пользователем или обёрткой с вложенным user.
    static func friend(_ d: [String: Any]) -> Friend? {
        var cands: [[String: Any]] = [d]
        for v in d.values { if let sub = v as? [String: Any] { cands.append(sub) } }
        for c in cands {
            guard let id = J.int(c["id"]), let name = J.str(c["username"]) ?? J.str(c["name"]) else { continue }
            var online = (c["is_online"] as? Bool) ?? (c["online"] as? Bool)
            var seen: Date?
            for k in ["last_online_at", "last_seen_at", "last_online", "last_activity_at", "last_seen"] {
                if let dt = date(c[k]) { seen = dt; break }
            }
            if online == nil, let sn = seen { online = Date().timeIntervalSince(sn) < 300 }
            let st = c["login_streak"] as? [String: Any]
            return Friend(id: id, username: name, avatar: J.url(c["avatar"]),
                          cover: AuthStore.coverURL(c), online: online, lastSeen: seen,
                          level: J.int(c["level"]) ?? J.int((c["user_level"] as? [String: Any])?["level"]),
                          streak: J.int(st?["login_streak"]) ?? J.int(c["login_streak"]),
                          premium: ((c["premium"] as? [String: Any])?["enabled"] as? Bool) ?? false)
        }
        return nil
    }

    static func detail(id: Int, token: String?) async -> Friend? {
        guard let data = try? await AnimelibAPI.shared.rawData("/user/\(id)", token: token),
              let root = J.obj(data) as? [String: Any] else { return nil }
        let d = (root["data"] as? [String: Any]) ?? root
        return friend(d)
    }

    /// Достаёт id из числа или ссылки вида …/user/123 или …/user/123-name.
    static func userID(from text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let n = Int(t) { return n }
        guard let r = t.range(of: "/user/") else { return nil }
        let digits = t[r.upperBound...].prefix { $0.isNumber }
        return Int(digits)
    }
}

@MainActor
final class LocalFriends: ObservableObject {
    static let shared = LocalFriends()
    @Published private(set) var items: [Friend] = []
    private let key = "friends.local.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([Friend].self, from: d) { items = v }
    }

    func contains(_ id: Int) -> Bool { items.contains { $0.id == id } }

    func toggle(_ f: Friend) {
        if let i = items.firstIndex(where: { $0.id == f.id }) { items.remove(at: i) } else { items.insert(f, at: 0) }
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

@MainActor
final class FriendsViewModel: ObservableObject {
    @Published var friends: [Friend] = []
    @Published var isLoading = false
    @Published var loaded = false
    @Published var debug = ""
    private let cacheKey = "friends.cache.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: cacheKey),
           let v = try? JSONDecoder().decode([Friend].self, from: d) { friends = v }
    }

    private var syncReplaced = false
    private static let endpointKey = "friends.endpoint"

    func beginSync() { syncReplaced = false }

    /// Друзья, пойманные из запросов сайта. Адрес запроса запоминаем, чтобы дальше брать список напрямую.
    func absorb(_ list: [Friend], endpoint: String) {
        if !syncReplaced { friends = []; syncReplaced = true }
        for f in list {
            if let i = friends.firstIndex(where: { $0.id == f.id }) { friends[i].merge(f) } else { friends.append(f) }
        }
        UserDefaults.standard.set(endpoint, forKey: Self.endpointKey)
        debug = ""
        loaded = true
        if let d = try? JSONEncoder().encode(friends) { UserDefaults.standard.set(d, forKey: cacheKey) }
    }

    /// Превращает пойманный адрес вида https://api…/api/путь?параметры в путь и параметры для нашего клиента.
    private static func savedEndpoint() -> (String, [URLQueryItem])? {
        guard let e = UserDefaults.standard.string(forKey: endpointKey),
              let c = URLComponents(string: e),
              let r = c.path.range(of: "/api/") else { return nil }
        let path = "/" + c.path[r.upperBound...]
        let q = (c.queryItems ?? []).filter { $0.name != "page" }
        return (path, q)
    }

    /// Список с сайта плюс друзья, добавленные вручную, без повторов и в порядке «сначала в сети».
    static func merged(_ api: [Friend], _ local: [Friend]) -> [Friend] {
        var all = api
        for l in local where !all.contains(where: { $0.id == l.id }) { all.append(l) }
        return all.sorted { a, b in
            if (a.online == true) != (b.online == true) { return a.online == true }
            if let x = a.lastSeen, let y = b.lastSeen, x != y { return x > y }
            return a.username.localizedCaseInsensitiveCompare(b.username) == .orderedAscending
        }
    }

    func parseList(_ data: Data) -> [Friend]? {
        guard let root = J.obj(data) else { return nil }
        var arr: [[String: Any]]?
        if let o = root as? [String: Any] {
            arr = o["data"] as? [[String: Any]]
            if arr == nil, let inner = o["data"] as? [String: Any] {
                arr = (inner["items"] as? [[String: Any]]) ?? (inner["friends"] as? [[String: Any]])
                    ?? (inner["data"] as? [[String: Any]])
            }
            if arr == nil { arr = o["friends"] as? [[String: Any]] }
            if arr == nil { arr = o["items"] as? [[String: Any]] }
        } else if let a = root as? [[String: Any]] {
            arr = a
        }
        return arr?.compactMap { FriendParser.friend($0) }
    }

    func load(userID: Int, token: String) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false; loaded = true }
        let uid = String(userID)
        let u = URLQueryItem(name: "user_id", value: uid)
        let p1 = URLQueryItem(name: "page", value: "1")
        var candidates: [(String, [URLQueryItem])] = [
            ("/user/friends", [p1]),
            ("/user/friends", [u]),
            ("/user/friends", [u, p1]),
            ("/user/friends", []),
            ("/user/\(uid)/friends", [p1]),
            ("/user/\(uid)/friends", []),
            ("/users/\(uid)/friends", []),
            ("/friends", [u]),
            ("/friends", []),
            ("/social/friends", [u]),
            ("/user/\(uid)/relations", []),
            ("/user/relations", [u]),
            ("/user/\(uid)/subscriptions", [])
        ]
        if let saved = Self.savedEndpoint() { candidates.insert(saved, at: 0) }
        var log: [String] = []
        var result: [Friend]?
        var usedPath: (String, [URLQueryItem])?
        for (path, q) in candidates {
            let tag = path + (q.isEmpty ? "" : "?" + q.map { $0.name }.joined(separator: "&"))
            do {
                let data = try await AnimelibAPI.shared.rawData(path, query: q, token: token)
                if let list = parseList(data) {
                    result = list
                    usedPath = (path, q)
                    break
                }
                log.append("\(tag): ответ без списка")
            } catch APIError.http(let code, let body) {
                let b = String("\(body)".replacingOccurrences(of: "\n", with: " ").prefix(70))
                log.append("\(tag): \(code) \(b)")
            } catch {
                log.append("\(tag): сбой")
            }
        }
        if let r = result {
            var all = r
            if let (path, q) = usedPath, !all.isEmpty {
                var page = 2
                while page <= 8 {
                    let base = q.filter { $0.name != "page" }
                    let qq = base + [URLQueryItem(name: "page", value: String(page))]
                    guard let data = try? await AnimelibAPI.shared.rawData(path, query: qq, token: token),
                          let more = parseList(data) else { break }
                    let known = Set(all.map { $0.id })
                    let fresh = more.filter { !known.contains($0.id) }
                    if fresh.isEmpty { break }
                    all += fresh
                    page += 1
                }
            }
            friends = all
            debug = ""
            await enrich(token: token)
            if let d = try? JSONEncoder().encode(friends) { UserDefaults.standard.set(d, forKey: cacheKey) }
        } else {
            debug = log.joined(separator: "\n")
        }
    }

    /// Если список не сообщил, кто в сети, спрашиваем профили по одному.
    func enrich(token: String) async {
        let need = friends.filter { $0.online == nil }.prefix(40).map { $0.id }
        var i = 0
        while i < need.count {
            let chunk = Array(need[i..<min(i + 4, need.count)])
            i += 4
            await withTaskGroup(of: Friend?.self) { group in
                for id in chunk { group.addTask { await FriendParser.detail(id: id, token: token) } }
                for await d in group {
                    guard let d, let idx = friends.firstIndex(where: { $0.id == d.id }) else { continue }
                    friends[idx].merge(d)
                }
            }
        }
    }
}

struct FriendsSniffWebView: UIViewRepresentable {
    let url: URL
    let onData: (String, String) -> Void

    static let script = """
    (function(){
      if (window.__hehe2) return; window.__hehe2 = true;
      function take(u, t){
        try {
          if (!/friend/i.test(String(u))) return;
          if (/request|invit|incoming|outgoing|sent/i.test(String(u))) return;
          window.webkit.messageHandlers.hfriends.postMessage({u: String(u), t: String(t).slice(0, 3000000)});
        } catch (e) {}
      }
      var of = window.fetch;
      if (of) window.fetch = function(a, o){
        var u = typeof a === 'string' ? a : (a && a.url);
        var p = of.apply(this, arguments);
        p.then(function(r){ try { r.clone().text().then(function(t){ take(u, t); }); } catch (e) {} }).catch(function(){});
        return p;
      };
      var oo = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(m, u){
        var x = this; x.__u = u;
        x.addEventListener('loadend', function(){
          try {
            var t = (x.responseType === '' || x.responseType === 'text') ? x.responseText : JSON.stringify(x.response);
            take(x.__u, t);
          } catch (e) {}
        });
        return oo.apply(this, arguments);
      };
      var tries = 0, clicked = false;
      var iv = setInterval(function(){
        tries++; if (tries > 30) { clearInterval(iv); return; }
        if (!clicked) {
          var el = document.querySelector('a[href*="friends"]');
          if (!el) {
            var all = document.querySelectorAll('a,button,li,[role=tab],span,div');
            for (var i = 0; i < all.length; i++) {
              var t = (all[i].children.length === 0 ? all[i].textContent : '').trim();
              if (t === 'Список друзей' || t === 'Друзья') { el = all[i]; break; }
            }
          }
          if (el) { el.click(); clicked = true; }
        } else {
          window.scrollTo(0, document.body.scrollHeight);
          var se = document.scrollingElement; if (se) se.scrollTop = se.scrollHeight;
        }
      }, 1000);
    })();
    """

    final class Coordinator: NSObject, WKScriptMessageHandler {
        let onData: (String, String) -> Void
        init(_ f: @escaping (String, String) -> Void) { onData = f }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let o = m.body as? [String: Any], let u = o["u"] as? String, let t = o["t"] as? String else { return }
            DispatchQueue.main.async { self.onData(u, t) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(onData) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(context.coordinator, name: "hfriends")
        cfg.userContentController.addUserScript(
            WKUserScript(source: Self.script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.customUserAgent = Kodik.ua
        v.load(URLRequest(url: url))
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {}

    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) {
        v.configuration.userContentController.removeScriptMessageHandler(forName: "hfriends")
    }
}

struct FriendsSyncView: View {
    let userID: Int
    @ObservedObject var vm: FriendsViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var found = 0
    @State private var lastHit = Date()

    private var start: URL {
        let host: String
        switch LibSite.current.key {
        case "ranobe": host = "https://ranobelib.me"
        case "manga": host = "https://mangalib.me"
        case "hentai": host = "https://kz.hentailib.me"
        default: host = "https://animelib.org"
        }
        return URL(string: "\(host)/ru/user/\(userID)") ?? URL(string: host)!
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if found == 0 { ProgressView() } else { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(found == 0 ? "Ищу список друзей на сайте…" : "Найдено друзей: \(found)")
                            .font(.subheadline.weight(.semibold))
                        Text(found == 0 ? "Если сайт попросит войти, войди. Если список сам не открылся, нажми на нём «Друзья»." : "Окно закроется само.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(12)
                .background(Theme.card)
                FriendsSniffWebView(url: start) { u, t in
                    guard let d = t.data(using: .utf8), let list = vm.parseList(d), !list.isEmpty else { return }
                    vm.absorb(list, endpoint: u)
                    found = vm.friends.count
                    lastHit = Date()
                }
            }
            .navigationTitle("Синхронизация")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("Готово") { dismiss() } }
            }
            .task {
                vm.beginSync()
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if found > 0 && Date().timeIntervalSince(lastHit) > 5 { dismiss(); break }
                }
            }
        }
    }
}

struct StatusDot: View {
    let online: Bool?
    var size: CGFloat = 14

    var body: some View {
        if let o = online {
            Circle().fill(o ? Color.green : Color.gray.opacity(0.7))
                .frame(width: size, height: size)
                .overlay(Circle().stroke(Theme.base, lineWidth: 2.5))
        }
    }
}

struct FriendsView: View {
    let userID: Int
    @ObservedObject var vm: FriendsViewModel
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var local = LocalFriends.shared
    @State private var search = ""
    @State private var onlyOnline = false
    @State private var showAdd = false
    @State private var showSync = false
    @State private var manual = ""
    @State private var manualMsg = ""
    @State private var opened: Friend?
    @State private var pushOpened = false

    private var all: [Friend] { FriendsViewModel.merged(vm.friends, local.items) }
    private var onlineCount: Int { all.filter { $0.online == true }.count }

    private var shown: [Friend] {
        var list = all
        if onlyOnline { list = list.filter { $0.online == true } }
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? list : list.filter { $0.username.localizedCaseInsensitiveContains(q) }
    }

    private func statTile(_ icon: String, _ value: String, _ label: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background(tint.opacity(0.16), in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.title3.bold())
                Text(label).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.chip))
    }

    private func pill(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .foregroundStyle(on ? Color.white : Color.primary)
                .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.chip), in: Capsule())
        }
        .buttonStyle(.pressable)
    }

    private func row(_ f: Friend) -> some View {
        NavigationLink {
            FriendProfileView(friend: f)
        } label: {
            HStack(spacing: 14) {
                AnimatedRemoteImage(url: f.avatar, maxPixel: 200)
                    .frame(width: 54, height: 54)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(f.online == true ? Color.green.opacity(0.9) : Color.white.opacity(0.12), lineWidth: 2))
                    .overlay(alignment: .bottomTrailing) { StatusDot(online: f.online, size: 15).offset(x: 2, y: 2) }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(f.username).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if f.premium { Image(systemName: "crown.fill").font(.caption2).foregroundStyle(.yellow) }
                    }
                    if !f.statusText.isEmpty {
                        Text(f.statusText)
                            .font(.caption)
                            .foregroundStyle(f.online == true ? Color.green : Color.secondary)
                    }
                    HStack(spacing: 10) {
                        if let lv = f.level { Label("\(lv)", systemImage: "star.fill").foregroundStyle(.yellow) }
                        if let st = f.streak { Label("\(st)", systemImage: "flame.fill").foregroundStyle(.orange) }
                    }
                    .font(.caption2.weight(.semibold))
                    .labelStyle(.titleAndIcon)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(
                LinearGradient(colors: [Theme.accent.opacity(f.online == true ? 0.20 : 0.08), Theme.card],
                               startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.chip))
        }
        .buttonStyle(.pressable)
    }

    private func openManual() async {
        guard let id = FriendParser.userID(from: manual) else {
            manualMsg = "Не понял. Вставь ссылку вида …/user/123 или просто число."
            return
        }
        manualMsg = "Ищу…"
        if let f = await FriendParser.detail(id: id, token: auth.token) {
            manualMsg = ""
            manual = ""
            showAdd = false
            try? await Task.sleep(nanoseconds: 400_000_000)
            opened = f
            pushOpened = true
        } else {
            manualMsg = "Пользователь не найден или профиль закрыт."
        }
    }

    private var addSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Добавить друга").font(.headline)
            Text("Вставь ссылку на профиль или номер пользователя. Профиль откроется, и его можно добавить в свой список.")
                .font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                TextField("https://…/user/123", text: $manual)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(Theme.chip, in: RoundedRectangle(cornerRadius: 14))
                Button { Task { await openManual() } } label: {
                    Image(systemName: "arrow.right")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(Theme.accent, in: Circle())
                }
                .buttonStyle(.pressable)
            }
            if !manualMsg.isEmpty { Text(manualMsg).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background(AppBackground())
        .presentationDetents([.height(270)])
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.2.fill")
                .font(.system(size: 34))
                .foregroundStyle(Theme.accent)
                .frame(width: 76, height: 76)
                .background(Theme.accent.opacity(0.15), in: Circle())
            Text("Здесь пока никого").font(.headline)
            Text("Приложение может подтянуть список прямо с сайта, пока ты в нём вошёл. Или добавь друзей вручную по ссылке.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { showSync = true } label: {
                Label("Синхронизировать с сайтом", systemImage: "arrow.triangle.2.circlepath")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Theme.accent, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.pressable)
            Button { showAdd = true } label: {
                Label("Добавить по ссылке", systemImage: "person.badge.plus")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(22)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.chip))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if !all.isEmpty {
                    HStack(spacing: 10) {
                        statTile("person.2.fill", "\(all.count)", ruPlural(all.count, "друг", "друга", "друзей"), Theme.accent)
                        statTile("dot.radiowaves.left.and.right", "\(onlineCount)", "в сети", .green)
                    }
                    HStack(spacing: 8) {
                        pill("Все", !onlyOnline) { onlyOnline = false }
                        pill("В сети", onlyOnline) { onlyOnline = true }
                        Spacer()
                    }
                    .padding(.top, 2)
                }
                if vm.isLoading && all.isEmpty { ProgressView().padding(.top, 30) }
                ForEach(shown) { row($0) }
                if vm.loaded && all.isEmpty && !vm.isLoading { emptyState.padding(.top, 8) }
                if !all.isEmpty && onlyOnline && shown.isEmpty {
                    Text("Сейчас никого нет в сети").font(.footnote).foregroundStyle(.secondary).padding(.top, 16)
                }

                if !vm.debug.isEmpty {
                    DisclosureGroup {
                        Text(vm.debug)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                    } label: {
                        Text("Технические подробности").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Theme.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
                    .padding(.top, 6)
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle("Друзья")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Поиск среди друзей")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    Button { showSync = true } label: { Image(systemName: "arrow.triangle.2.circlepath") }
                    Button { showAdd = true } label: { Image(systemName: "person.badge.plus") }
                }
            }
        }
        .sheet(isPresented: $showAdd) { addSheet }
        .fullScreenCover(isPresented: $showSync, onDismiss: {
            if let t = auth.token { Task { await vm.enrich(token: t) } }
        }) { FriendsSyncView(userID: userID, vm: vm) }
        .refreshable { if let t = auth.token { await vm.load(userID: userID, token: t) } }
        .task {
            if !vm.loaded, let t = auth.token { await vm.load(userID: userID, token: t) }
        }
        .navigationDestination(isPresented: $pushOpened) {
            if let f = opened { FriendProfileView(friend: f) }
        }
    }
}

struct FriendProfileView: View {
    @State var friend: Friend
    @StateObject private var vm = ProfileViewModel()
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var local = LocalFriends.shared
    private let columns = [GridItem(.adaptive(minimum: 110), spacing: 14, alignment: .top)]

    private func folderIcon(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("любим") { return "heart.fill" }
        if n.contains("смотрю") || n.contains("читаю") { return "play.circle.fill" }
        if n.contains("план") { return "calendar" }
        if n.contains("просмотр") || n.contains("прочитан") { return "checkmark.circle.fill" }
        if n.contains("брош") { return "xmark.circle.fill" }
        if n.contains("отлож") { return "pause.circle.fill" }
        if n.contains("не нрав") { return "hand.thumbsdown.fill" }
        return "bookmark.fill"
    }

    private func stat(_ icon: String, _ tint: Color, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(tint)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
    }

    private var header: some View {
        VStack(spacing: 0) {
            Group {
                if let c = friend.cover {
                    AnimatedRemoteImage(url: c, maxPixel: 900)
                } else {
                    LinearGradient(colors: [Theme.accent.opacity(0.55), Theme.accent.opacity(0.15)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .frame(height: 130)
            .clipped()
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, Theme.base.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 60)
            }

            AnimatedRemoteImage(url: friend.avatar, maxPixel: 360)
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.base, lineWidth: 4))
                .overlay(alignment: .topTrailing) { StatusDot(online: friend.online, size: 18).offset(x: 6, y: -6) }
                .padding(.top, -44)

            VStack(spacing: 10) {
                Text(friend.username).font(.title2.bold())
                if !friend.statusText.isEmpty {
                    Text(friend.statusText)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(friend.online == true ? Color.green : Color.secondary)
                }
                if friend.premium {
                    Label("Premium", systemImage: "crown.fill").font(.caption.bold()).foregroundStyle(.yellow)
                }
                HStack(spacing: 8) {
                    if let st = friend.streak { stat("flame.fill", .orange, "Серия: \(st) дн.") }
                    if let lv = friend.level { stat("star.fill", .yellow, "Уровень \(lv)") }
                    if vm.totalTitles > 0 { stat("rectangle.stack.fill", Theme.accent, "\(vm.totalTitles) " + ruPlural(vm.totalTitles, "тайтл", "тайтла", "тайтлов")) }
                }
                Button {
                    Haptics.tap()
                    local.toggle(friend)
                } label: {
                    Label(local.contains(friend.id) ? "В моём списке друзей" : "Добавить в свой список",
                          systemImage: local.contains(friend.id) ? "checkmark.circle.fill" : "person.badge.plus")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(local.contains(friend.id) ? AnyShapeStyle(Theme.chip) : AnyShapeStyle(Theme.accent), in: Capsule())
                        .foregroundStyle(local.contains(friend.id) ? Color.primary : Color.white)
                }
                .buttonStyle(.pressable)
            }
            .padding(.top, 10)
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.chip))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header

                if !vm.folders.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                        ForEach(vm.folders) { f in
                            Button { Task { await vm.select(f.id) } } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Image(systemName: folderIcon(f.name)).font(.subheadline)
                                        Spacer()
                                        Text(f.count.map(String.init) ?? "").font(.title3.bold())
                                    }
                                    Text(f.name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(f.id == vm.selected ? Color.white : Color.primary)
                                .background(
                                    f.id == vm.selected
                                        ? AnyShapeStyle(LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.6)],
                                                                       startPoint: .topLeading, endPoint: .bottomTrailing))
                                        : AnyShapeStyle(Material.ultraThinMaterial),
                                    in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.chip))
                            }
                            .buttonStyle(.pressable)
                        }
                    }
                }

                if let e = vm.error {
                    Text("Списки недоступны: \(e)").font(.footnote).foregroundStyle(.orange)
                }
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(vm.items) { anime in
                        TitleLink(anime: anime) { AnimeCard(anime: anime) }
                            .buttonStyle(.pressable)
                            .onAppear {
                                if anime.id == vm.items.last?.id { Task { await vm.loadMore() } }
                            }
                    }
                }
                if vm.isLoading { ProgressView() }
                if vm.items.isEmpty && !vm.isLoading && vm.error == nil {
                    Text("В этом списке пока ничего нет или он скрыт").foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(14)
        }
        .background(AppBackground())
        .navigationTitle(friend.username)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let t = auth.token {
                if let d = await FriendParser.detail(id: friend.id, token: t) { friend.merge(d) }
                vm.configure(userID: friend.id, token: t)
                await vm.loadFolders()
            }
        }
    }
}

// MARK: - Своя шапка и аватарка профиля (видны только в этом приложении)

/// Своя картинка, GIF или короткое видео для шапки/аватарки + положение кадра.
struct ProfileMedia: Codable, Equatable {
    var file: String
    /// "image", "gif" или "video"
    var kind: String
    /// Пропорции самого файла: ширина / высота
    var aspect: Double
    var scale: Double = 1
    var x: Double = 0
    var y: Double = 0

    var isVideo: Bool { kind == "video" }
}

@MainActor
final class ProfileLook: ObservableObject {
    static let shared = ProfileLook()

    @Published private(set) var header: ProfileMedia?
    @Published private(set) var avatar: ProfileMedia?
    /// Показывать свою шапку/аватарку (иначе — с сайта)
    @Published var useHeader: Bool { didSet { UserDefaults.standard.set(useHeader, forKey: "profile.header.on") } }
    @Published var useAvatar: Bool { didSet { UserDefaults.standard.set(useAvatar, forKey: "profile.avatar.on") } }

    private init() {
        useHeader = UserDefaults.standard.bool(forKey: "profile.header.on")
        useAvatar = UserDefaults.standard.bool(forKey: "profile.avatar.on")
        header = Self.read("profile.header")
        avatar = Self.read("profile.avatar")
    }

    nonisolated static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ProfileLook", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    nonisolated static func url(_ m: ProfileMedia) -> URL { dir.appendingPathComponent(m.file) }

    nonisolated static func read(_ key: String) -> ProfileMedia? {
        guard let d = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ProfileMedia.self, from: d)
    }

    private static func write(_ m: ProfileMedia?, _ key: String) {
        if let m, let d = try? JSONEncoder().encode(m) { UserDefaults.standard.set(d, forKey: key) }
        else { UserDefaults.standard.removeObject(forKey: key) }
    }

    private func exists(_ m: ProfileMedia?) -> ProfileMedia? {
        guard let m, FileManager.default.fileExists(atPath: Self.url(m).path) else { return nil }
        return m
    }

    /// То, что реально показывать (nil — брать с сайта)
    var activeHeader: ProfileMedia? { useHeader ? exists(header) : nil }
    var activeAvatar: ProfileMedia? { useAvatar ? exists(avatar) : nil }

    func setHeader(_ m: ProfileMedia?) {
        if let old = header, old.file != m?.file { try? FileManager.default.removeItem(at: Self.url(old)) }
        header = m
        Self.write(m, "profile.header")
        useHeader = m != nil
    }

    func setAvatar(_ m: ProfileMedia?) {
        if let old = avatar, old.file != m?.file { try? FileManager.default.removeItem(at: Self.url(old)) }
        avatar = m
        Self.write(m, "profile.avatar")
        useAvatar = m != nil
    }

    /// Только кадр (масштаб/сдвиг) без смены файла
    func updateCrop(header m: ProfileMedia) { header = m; Self.write(m, "profile.header") }
    func updateCrop(avatar m: ProfileMedia) { avatar = m; Self.write(m, "profile.avatar") }

    /// Файлы для резервной копии: фото и GIF (видео — слишком большие).
    nonisolated static func backupFiles() -> [String: Data] {
        var out: [String: Data] = [:]
        for key in ["profile.header", "profile.avatar"] {
            guard let m = read(key), !m.isVideo, BackupSafetyPolicy.safeLeaf(m.file),
                  let d = try? Data(contentsOf: url(m)), !d.isEmpty, d.count < 12_000_000 else { continue }
            out[m.file] = d
        }
        return out
    }

    nonisolated static func restoreFiles(_ files: [String: Data]) {
        for (name, d) in files where !name.contains("/") {
            try? d.write(to: dir.appendingPathComponent(name), options: .atomic)
        }
    }
}

/// Видео из галереи (копируется во временную папку).
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { f in
            let ext = f.file.pathExtension.isEmpty ? "mov" : f.file.pathExtension
            let dst = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: f.file, to: dst)
            return PickedMovie(url: dst)
        }
    }
}

enum ProfileMediaImporter {
    enum Failure: LocalizedError {
        case unreadable, tooBig, noVideo, export(String)
        var errorDescription: String? {
            switch self {
            case .unreadable: return "Не получилось прочитать файл"
            case .tooBig: return "Файл слишком большой (GIF — до 20 МБ)"
            case .noVideo: return "В видео нет картинки"
            case .export(let s): return "Не получилось подготовить видео: \(s)"
            }
        }
    }

    private static func name(_ prefix: String, _ ext: String) -> String {
        "\(prefix)-\(Int(Date().timeIntervalSince1970 * 1000)).\(ext)"
    }

    /// Фото уменьшается до разумного размера; GIF и другие анимации сохраняются как есть, чтобы двигались.
    static func importImage(_ data: Data, prefix: String, maxPixel: CGFloat) async throws -> ProfileMedia {
        try await Task.detached(priority: .userInitiated) { () throws -> ProfileMedia in
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { throw Failure.unreadable }
            let frames = CGImageSourceGetCount(src)
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
            var w = (props?[kCGImagePropertyPixelWidth] as? Double) ?? 1
            var h = (props?[kCGImagePropertyPixelHeight] as? Double) ?? 1
            if let o = props?[kCGImagePropertyOrientation] as? Int, (5...8).contains(o) { swap(&w, &h) }
            if frames > 1 {
                guard data.count < 20_000_000 else { throw Failure.tooBig }
                let n = name(prefix, "gif")
                try data.write(to: ProfileLook.dir.appendingPathComponent(n), options: .atomic)
                return ProfileMedia(file: n, kind: "gif", aspect: w / max(h, 1))
            }
            guard let img = ImageLoader.downsample(data, maxPixel: maxPixel),
                  let jpg = img.jpegData(compressionQuality: 0.9) else { throw Failure.unreadable }
            let n = name(prefix, "jpg")
            try jpg.write(to: ProfileLook.dir.appendingPathComponent(n), options: .atomic)
            return ProfileMedia(file: n, kind: "image", aspect: img.size.width / max(img.size.height, 1))
        }.value
    }

    /// Видео: первые 15 секунд, без звука (чтобы не перебивать музыку), до Full HD.
    static func importVideo(_ src: URL, prefix: String) async throws -> ProfileMedia {
        defer { try? FileManager.default.removeItem(at: src) }
        let asset = AVURLAsset(url: src)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = natural.applying(transform)
        let aspect = abs(shown.width) / max(abs(shown.height), 1)
        let duration = try await asset.load(.duration)
        let length = CMTimeMinimum(duration, CMTime(seconds: 15, preferredTimescale: 600))

        let comp = AVMutableComposition()
        guard let vt = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw Failure.export("дорожка")
        }
        try vt.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: track, at: .zero)
        vt.preferredTransform = transform

        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPreset1920x1080) else {
            throw Failure.export("кодировщик")
        }
        let n = name(prefix, "mp4")
        let out = ProfileLook.dir.appendingPathComponent(n)
        ex.outputURL = out
        ex.outputFileType = .mp4
        ex.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            ex.exportAsynchronously { c.resume() }
        }
        guard ex.status == .completed else { throw Failure.export(ex.error?.localizedDescription ?? "ошибка") }
        return ProfileMedia(file: n, kind: "video", aspect: Double(aspect))
    }

    /// Не даёт сдвинуть кадр так, чтобы появились пустые края.
    static func clamp(_ m: inout ProfileMedia, frame: CGSize) {
        let W = max(frame.width, 1), H = max(frame.height, 1)
        m.scale = min(max(m.scale, 1), 4)
        let a = max(m.aspect, 0.05)
        let base = a > Double(W / H) ? CGSize(width: H * a, height: H) : CGSize(width: W, height: W / a)
        let mx = max(0, (base.width * m.scale - W) / 2 / W)
        let my = max(0, (base.height * m.scale - H) / 2 / H)
        m.x = min(max(m.x, -mx), mx)
        m.y = min(max(m.y, -my), my)
    }
}

/// Показывает свою картинку/GIF/видео с учётом кадра; заполняет весь отведённый прямоугольник.
struct ProfileMediaView: View {
    let media: ProfileMedia
    var maxPixel: CGFloat = 1600

    var body: some View {
        GeometryReader { g in
            let W = max(g.size.width, 1), H = max(g.size.height, 1)
            let a = max(media.aspect, 0.05)
            let base = a > Double(W / H) ? CGSize(width: H * a, height: H) : CGSize(width: W, height: W / a)
            content
                .frame(width: base.width * media.scale, height: base.height * media.scale)
                .offset(x: media.x * W, y: media.y * H)
                .frame(width: W, height: H)
        }
        .clipped()
    }

    @ViewBuilder private var content: some View {
        let u = ProfileLook.url(media)
        if media.isVideo {
            LoopingVideoView(url: u)
        } else {
            AnimatedRemoteImage(url: u, maxPixel: maxPixel)
        }
    }
}

/// Беззвучное видео по кругу (для шапки профиля).
struct LoopingVideoView: UIViewRepresentable {
    let url: URL

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
        var player: AVQueuePlayer?
        var current: URL?

        func play(_ u: URL) {
            guard current != u else { return }
            current = u
            player?.pause()
            let p = AVQueuePlayer()
            p.isMuted = true
            p.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: u))
            playerLayer.player = p
            playerLayer.videoGravity = .resizeAspectFill
            player = p
            p.play()
        }
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .clear
        v.play(url)
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) { v.play(url) }

    static func dismantleUIView(_ v: PlayerView, coordinator: ()) {
        v.player?.pause()
        v.looper = nil
        v.player = nil
    }
}

/// Кадрирование: двигай и увеличивай пальцами, как будет в шапке или аватарке.
struct MediaCropEditor: View {
    let title: String
    let aspect: CGFloat
    let rounded: Bool
    @State var media: ProfileMedia
    let onSave: (ProfileMedia) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var start: ProfileMedia?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Spacer(minLength: 0)
                GeometryReader { g in
                    ProfileMediaView(media: media, maxPixel: 1800)
                        .clipShape(RoundedRectangle(cornerRadius: rounded ? 40 : 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: rounded ? 40 : 20, style: .continuous)
                            .stroke(Color.white.opacity(0.5), lineWidth: 1))
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .onChanged { v in
                                    let s = start ?? media
                                    if start == nil { start = media }
                                    var m = media
                                    m.x = s.x + v.translation.width / g.size.width
                                    m.y = s.y + v.translation.height / g.size.height
                                    ProfileMediaImporter.clamp(&m, frame: g.size)
                                    media = m
                                }
                                .onEnded { _ in start = nil }
                                .simultaneously(with:
                                    MagnificationGesture()
                                        .onChanged { k in
                                            let s = start ?? media
                                            if start == nil { start = media }
                                            var m = media
                                            m.scale = s.scale * k
                                            ProfileMediaImporter.clamp(&m, frame: g.size)
                                            media = m
                                        }
                                        .onEnded { _ in start = nil }
                                )
                        )
                }
                .aspectRatio(aspect, contentMode: .fit)
                .padding(.horizontal, rounded ? 60 : 16)
                Text("Двигай и увеличивай двумя пальцами")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .background(Color.black.ignoresSafeArea())
            .preferredColorScheme(.dark)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { onSave(media); dismiss() }.fontWeight(.semibold)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Сбросить") {
                        withAnimation(.easeOut(duration: 0.2)) { media.scale = 1; media.x = 0; media.y = 0 }
                    }
                }
            }
        }
    }
}

/// Настройки → Шапка и аватарка профиля.
struct ProfileAppearanceView: View {
    @ObservedObject private var look = ProfileLook.shared
    @ObservedObject private var auth = AuthStore.shared
    @State private var headerItem: PhotosPickerItem?
    @State private var avatarItem: PhotosPickerItem?
    @State private var busy: String?
    @State private var error: String?
    @State private var editHeader: ProfileMedia?
    @State private var editAvatar: ProfileMedia?

    private func card<C: View>(_ title: String, footer: String? = nil, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                .padding(.horizontal, 18)
            VStack(alignment: .leading, spacing: 0) { c() }
                .padding(.horizontal, 16).padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            if let footer {
                Text(footer).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ icon: String, _ title: String, tint: Color = .primary) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(tint == .primary ? Theme.accent : tint).frame(width: 26)
            Text(title).foregroundStyle(tint)
            Spacer()
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    private func source(_ on: Binding<Bool>, hasOwn: Bool) -> some View {
        Picker("", selection: Binding(get: { on.wrappedValue && hasOwn }, set: { on.wrappedValue = $0 })) {
            Text("С сайта").tag(false)
            Text("Своя").tag(true)
        }
        .pickerStyle(.segmented)
        .disabled(!hasOwn)
        .padding(.vertical, 10)
    }

    /// Мини-превью: шапка 4:3 и аватарка поверх
    private var preview: some View {
        VStack(spacing: 0) {
            Group {
                if let h = look.activeHeader {
                    ProfileMediaView(media: h, maxPixel: 900)
                } else if let c = auth.user?.cover {
                    AnimatedRemoteImage(url: c, maxPixel: 900)
                } else {
                    LinearGradient(colors: [Theme.accent.opacity(0.7), Theme.accent2.opacity(0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.7),
                                         .init(color: .black.opacity(0), location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            Group {
                if let a = look.activeAvatar {
                    ProfileMediaView(media: a, maxPixel: 400)
                } else {
                    AnimatedRemoteImage(url: auth.user?.avatar, maxPixel: 300)
                }
            }
            .frame(width: 76, height: 76)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.accent, lineWidth: 2.5))
            .padding(.top, -44)
            Text(auth.user?.username ?? "Профиль").font(.headline).padding(.top, 8).padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                preview

                if let busy {
                    HStack(spacing: 10) { ProgressView(); Text(busy).font(.subheadline) }
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }

                card("Шапка профиля", footer: "Фото, GIF или видео. Видео — первые 15 секунд, без звука, крутится по кругу.") {
                    source($look.useHeader, hasOwn: look.header != nil)
                    Divider()
                    let headerTitle = look.header == nil ? "Выбрать из галереи" : "Заменить"
                    PhotosPicker(selection: $headerItem, matching: .any(of: [.images, .videos])) {
                        row("photo.on.rectangle.angled", headerTitle)
                    }
                    if let h = look.header {
                        Divider()
                        Button { editHeader = h } label: { row("crop", "Настроить кадр") }
                        Divider()
                        Button { look.setHeader(nil) } label: { row("trash", "Удалить свою шапку", tint: .red) }
                    }
                }

                card("Аватарка", footer: "Фото или GIF — GIF останется анимированной.") {
                    source($look.useAvatar, hasOwn: look.avatar != nil)
                    Divider()
                    let avatarTitle = look.avatar == nil ? "Выбрать из галереи" : "Заменить"
                    PhotosPicker(selection: $avatarItem, matching: .images) {
                        row("person.crop.square", avatarTitle)
                    }
                    if let a = look.avatar {
                        Divider()
                        Button { editAvatar = a } label: { row("crop", "Настроить кадр") }
                        Divider()
                        Button { look.setAvatar(nil) } label: { row("trash", "Удалить свою аватарку", tint: .red) }
                    }
                }

                Text("Всё это видно только тебе в этом приложении — на сайте и у друзей ничего не меняется. В резервную копию попадают фото и GIF, видео — нет.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
            }
            .padding(16)
        }
        .background(AppBackground())
        .navigationTitle("Шапка и аватарка")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: headerItem) { item in
            guard let item else { return }
            Task { await importItem(item, header: true) }
        }
        .onChange(of: avatarItem) { item in
            guard let item else { return }
            Task { await importItem(item, header: false) }
        }
        .sheet(item: Binding(get: { editHeader.map { CropTarget(media: $0, header: true) } ?? editAvatar.map { CropTarget(media: $0, header: false) } },
                             set: { if $0 == nil { editHeader = nil; editAvatar = nil } })) { t in
            MediaCropEditor(title: t.header ? "Кадр шапки" : "Кадр аватарки",
                            aspect: t.header ? 4 / 3 : 1, rounded: !t.header, media: t.media) { m in
                if t.header { look.updateCrop(header: m) } else { look.updateCrop(avatar: m) }
            }
        }
    }

    private struct CropTarget: Identifiable {
        let media: ProfileMedia
        let header: Bool
        var id: String { media.file }
    }

    private func importItem(_ item: PhotosPickerItem, header: Bool) async {
        error = nil
        busy = header ? "Готовлю шапку…" : "Готовлю аватарку…"
        defer {
            busy = nil
            if header { headerItem = nil } else { avatarItem = nil }
        }
        do {
            let m: ProfileMedia
            if header, item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                guard let mv = try await item.loadTransferable(type: PickedMovie.self) else {
                    throw ProfileMediaImporter.Failure.unreadable
                }
                m = try await ProfileMediaImporter.importVideo(mv.url, prefix: "header")
            } else {
                guard let d = try await item.loadTransferable(type: Data.self) else {
                    throw ProfileMediaImporter.Failure.unreadable
                }
                m = try await ProfileMediaImporter.importImage(d, prefix: header ? "header" : "avatar",
                                                               maxPixel: header ? 2400 : 900)
            }
            if header {
                look.setHeader(m)
                editHeader = m
            } else {
                look.setAvatar(m)
                editAvatar = m
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Иконка своего цвета, текст — обычного
struct TintedIconLabel: LabelStyle {
    let tint: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(tint)
            configuration.title
        }
    }
}

/// Аватарка или обложка на весь экран (GIF остаётся анимированным). Нажатие или свайп закрывают.
/// Баннер профиля в родных пропорциях: во всю ширину, высота по картинке — без растягивания и мыла.
struct ProfileBanner: View {
    let url: URL
    var ratio: Binding<CGFloat?>? = nil
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                // очень «высокие» картинки ограничиваем, чтобы шапка не занимала полэкрана
                let ratio = max(image.size.width / max(image.size.height, 1), 1.6)
                AnimatedImageView(image: image)
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
            } else {
                Color.clear.frame(height: 120)
            }
        }
        .task(id: url) {
            if let c = AnimatedLoader.cached(url, 2400) {
                image = c
                ratio?.wrappedValue = c.size.width / max(c.size.height, 1)
                return
            }
            if let img = await AnimatedLoader.load(url, maxPixel: 2400, referer: LibSite.current.referer) {
                withAnimation(.easeOut(duration: 0.25)) {
                    image = img
                    ratio?.wrappedValue = img.size.width / max(img.size.height, 1)
                }
            }
        }
    }
}

struct ProfileImageViewer: View {
    struct Item: Identifiable { let url: URL; var id: String { url.absoluteString } }
    let item: Item
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            AnimatedRemoteImage(url: item.url, maxPixel: 1600, fit: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .onTapGesture { dismiss() }
        .gesture(DragGesture(minimumDistance: 30).onEnded { if abs($0.translation.height) > 80 { dismiss() } })
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.headline).foregroundStyle(.white)
                    .frame(width: 44, height: 44).glassShape(Circle())
            }
            .padding(16)
        }
    }
}

/// Свой цвет или эмодзи для списков в профиле (только в приложении; попадает в резервную копию).
@MainActor
final class FolderStyles: ObservableObject {
    static let shared = FolderStyles()
    struct Style: Codable, Equatable {
        var hex: String?
        var emoji: String?
        var color: Color? { hex.map { Color(hex: $0) } }
    }
    @Published private var items: [Int: Style] = [:]
    private let key = "profile.folderStyles"

    private init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([Int: Style].self, from: d) { items = v }
    }

    func style(_ id: Int) -> Style? { items[id] }

    func set(_ id: Int, _ s: Style?) {
        items[id] = (s?.hex == nil && (s?.emoji ?? "").isEmpty) ? nil : s
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

struct FolderStyleSheet: View {
    let folder: BookmarkFolder
    @ObservedObject private var styles = FolderStyles.shared
    @Environment(\.dismiss) private var dismiss
    private let colors = ["#A78BFA", "#F472B6", "#FB7185", "#F59E0B", "#FACC15", "#34D399", "#2DD4BF", "#38BDF8", "#60A5FA", "#94A3B8"]
    private let emojis = ["⭐️", "🔥", "💜", "❤️", "🌸", "🎮", "⚔️", "🗡️", "🐉", "👑", "😂", "😭", "🥀", "🌙", "☀️", "🍜", "📚", "🎧", "💤", "✨", "🧩", "🏆", "💀", "👻"]

    var body: some View {
        let cur = styles.style(folder.id) ?? FolderStyles.Style()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Цвет").font(.headline)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 5), spacing: 12) {
                        ForEach(colors, id: \.self) { h in
                            Button {
                                Haptics.select()
                                var s = cur; s.hex = (cur.hex == h ? nil : h); styles.set(folder.id, s)
                            } label: {
                                Circle().fill(Color(hex: h))
                                    .frame(height: 44)
                                    .overlay(Circle().stroke(Color.primary, lineWidth: cur.hex == h ? 3 : 0).padding(-4))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("Эмодзи вместо значка").font(.headline).padding(.top, 6)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                        ForEach(emojis, id: \.self) { e in
                            Button {
                                Haptics.select()
                                var s = cur; s.emoji = (cur.emoji == e ? nil : e); styles.set(folder.id, s)
                            } label: {
                                Text(e).font(.system(size: 28))
                                    .frame(maxWidth: .infinity, minHeight: 50)
                                    .background(cur.emoji == e ? Theme.accent.opacity(0.25) : Theme.card,
                                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button(role: .destructive) { styles.set(folder.id, nil) } label: {
                        Text("Сбросить").frame(maxWidth: .infinity).padding(.vertical, 12)
                    }
                    .padding(.top, 8)
                }
                .padding(20)
            }
            .navigationTitle(folder.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ProfileView: View {
    @ObservedObject private var auth = AuthStore.shared
    @ObservedObject private var localFriends = LocalFriends.shared
    @StateObject private var vm = ProfileViewModel()
    @StateObject private var friendsVM = FriendsViewModel()
    @State private var showLogin = false
    @State private var confirmSignOut = false
    @State private var styleFolder: BookmarkFolder?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject private var folderStyles = FolderStyles.shared
    @Environment(\.colorScheme) private var scheme
    /// Основной цвет обложки (или аватарки): им подкрашены фон страницы и обводка аватарки
    @State private var tint: Color?
    @State private var viewer: ProfileImageViewer.Item?
    /// Пропорции баннера (ширина / высота), когда он загрузился
    @State private var bannerRatio: CGFloat?
    @ObservedObject private var look = ProfileLook.shared
    @State private var showLook = false
    @ObservedObject private var siteFolders = SiteFolders.shared
    @ObservedObject private var favStore: FavoritesStore = FavoritesStore.current
    @ObservedObject private var history: HistoryStore = HistoryStore.current
    @ObservedObject private var activity = ActivityStore.shared
    /// Насколько прокручена страница — размытие под часами появляется, когда шапка уехала
    @State private var scrollY: CGFloat = 0
    @ObservedObject private var genreStats = UserGenreStats.shared
    @ObservedObject private var readStore = ReadStore.shared
    @ObservedObject private var favMeta = FavMetaStore.shared
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 160 : 110), spacing: 14, alignment: .top)]
    }

    /// Папка «Прочитано/Просмотрено», если она есть
    private var doneFolder: BookmarkFolder? {
        vm.folders.first {
            let n = $0.name.lowercased()
            return n.contains("прочитан") || n.contains("просмотрен")
        }
    }

    /// Отступ под часы (вью игнорирует безопасную зону сверху)
    private var topInset: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets.top ?? 47
    }

    /// Круглая кнопка из нейтрального стекла с белой иконкой — не окрашивается баннером
    private func glassCircle(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Color.black.opacity(0.28)))
            .glassShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }

    private func topButtons(_ u: ProfileUser) -> some View {
        HStack(spacing: 10) {
            Button { showLook = true } label: { glassCircle("pencil") }
                .buttonStyle(.pressable)
                .accessibilityLabel("Оформление профиля")
            // «Поделиться» сразу открывает системное окно со ссылкой на профиль на сайте (там есть и «Скопировать»).
            // Выход из аккаунта — в Настройках.
            if let link = URL(string: LibSite.current.referer + "ru/user/\(u.id)") {
                ShareLink(item: link) { glassCircle("square.and.arrow.up") }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Поделиться профилем")
            }
        }
        .padding(.top, topInset + 4)
        .padding(.trailing, 16)
    }

    // MARK: шапка профиля (формат 4:3, своя или с сайта)
    @ViewBuilder
    private func headerArt(_ u: ProfileUser) -> some View {
        if let h = look.activeHeader {
            ProfileMediaView(media: h, maxPixel: 2000)
        } else if let c = u.cover {
            if let r = bannerRatio, r <= 2.3 {
                // высокий баннер с сайта заполняет шапку целиком
                AnimatedRemoteImage(url: c, maxPixel: 2400)
            } else {
                // широкий баннер — резкий по центру, вокруг он же, размытый
                ZStack {
                    BlurredCover(url: c, radius: 26, scale: 1.25)
                    ProfileBanner(url: c, ratio: $bannerRatio)
                        .mask(LinearGradient(stops: [.init(color: .black.opacity(0), location: 0),
                                                     .init(color: .black, location: 0.18),
                                                     .init(color: .black, location: 0.82),
                                                     .init(color: .black.opacity(0), location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                        .padding(.top, 40)
                }
            }
        } else {
            LinearGradient(colors: [Theme.accent.opacity(0.7), Theme.accent2.opacity(0.35)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    /// Что открыть на весь экран по нажатию на шапку
    private func headerViewerURL(_ u: ProfileUser) -> URL? {
        if let h = look.activeHeader { return h.isVideo ? nil : ProfileLook.url(h) }
        return u.cover
    }

    /// Откуда брать цвет для фона страницы и кольца аватарки
    private func tintSource(_ u: ProfileUser) -> URL? {
        if let h = look.activeHeader, !h.isVideo { return ProfileLook.url(h) }
        if let a = look.activeAvatar { return ProfileLook.url(a) }
        return u.cover ?? u.avatar
    }

    @ViewBuilder
    private func profileHeader(_ u: ProfileUser) -> some View {
        VStack(spacing: 0) {
            // Шапка 4:3 от самого верха экрана: тянется при свайпе вниз, низ растворяется в фоне
            Color.clear
                .aspectRatio(3 / 2, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .top) {
                    GeometryReader { g in
                        let y = g.frame(in: .named("profileScroll")).minY
                        let pull = max(0, y)
                        // шапка уходит ниже рамки 4:3 и растворяется длинным мягким градиентом — без видимой границы
                        let extra: CGFloat = 90
                        headerArt(u)
                            .frame(width: g.size.width, height: g.size.height + pull + extra)
                            .clipped()
                            // при прокрутке вниз картинка уезжает медленнее и слегка размывается
                            .blur(radius: y < 0 ? min(14, -y / 14) : 0)
                            .overlay(alignment: .top) {
                                LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 120)
                                    .allowsHitTesting(false)
                            }
                            .overlay(alignment: .bottom) {
                                // плавный переход к фону страницы: аватарка и ник не теряются на пёстрой картинке
                                LinearGradient(colors: [.clear, Color(uiColor: .systemBackground).opacity(0.8)],
                                               startPoint: .top, endPoint: .bottom)
                                    .frame(height: g.size.height * 0.55 + extra)
                                    .allowsHitTesting(false)
                            }
                            .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                                         .init(color: .black, location: 0.5),
                                                         .init(color: .black.opacity(0.6), location: 0.7),
                                                         .init(color: .black.opacity(0.2), location: 0.86),
                                                         .init(color: .black.opacity(0), location: 1)],
                                                 startPoint: .top, endPoint: .bottom))
                            .offset(y: y > 0 ? -y : -y * 0.35)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { if let v = headerViewerURL(u) { viewer = .init(url: v) } }
                .contextMenu {
                    Button { showLook = true } label: { Label("Изменить шапку и аватарку", systemImage: "paintbrush") }
                }
                // кнопки — часть шапки и уезжают вместе с ней
                .overlay(alignment: .topTrailing) { topButtons(u) }
                .background {
                    GeometryReader { g in
                        Color.clear.preference(key: ProfileScrollKey.self, value: g.frame(in: .named("profileScroll")).minY)
                    }
                }

            // Аватарка: одно кольцо с ровным зазором и мягким свечением
            let side: CGFloat = 106
            let r: CGFloat = 28
            let gap: CGFloat = 0   // картинка упирается прямо в рамку
            let line: CGFloat = 2
            ZStack {
                // одна обводка: медленно вращающийся градиент из акцента и цвета баннера
                let bc = tint ?? Theme.accent2
                RoundedRectangle(cornerRadius: r + gap + line / 2, style: .continuous)
                    .stroke(AngularGradient(gradient: Gradient(colors: [Theme.accent, bc, Theme.accent2, bc, Theme.accent]),
                                            center: .center, angle: .degrees(0)),
                            lineWidth: line)
                    .frame(width: side + 2 * gap + line, height: side + 2 * gap + line)
                    .shadow(color: bc.opacity(0.2), radius: 6)
                Group {
                    if let a = look.activeAvatar {
                        ProfileMediaView(media: a, maxPixel: 420)
                    } else if let avatar = u.avatar {
                        AnimatedRemoteImage(url: avatar, maxPixel: 420)
                    } else {
                        ZStack {
                            Theme.accent.opacity(0.2)
                            Text(String(u.username.prefix(2)).uppercased())
                                .font(.largeTitle.bold()).foregroundStyle(Theme.accent)
                        }
                    }
                }
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: r, style: .continuous))
            }
            .padding(.top, -70)
            .onTapGesture {
                if let a = look.activeAvatar { viewer = .init(url: ProfileLook.url(a)) }
                else if let a = u.avatar { viewer = .init(url: a) }
            }
            .contextMenu {
                Button { showLook = true } label: { Label("Изменить шапку и аватарку", systemImage: "paintbrush") }
            }
            .accessibilityLabel("Аватар профиля")

            HStack(spacing: 6) {
                Text(u.username).font(.title.bold()).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if u.premium {
                    Image(systemName: "crown.fill").font(.headline).foregroundStyle(.yellow)
                }
            }
            .padding(.top, 14)
            .padding(.horizontal, 20)

            // Статистика: цифра крупно, подпись под ней
            let items: [(String, Color, String, String)] = [
                u.streak.map { ("flame.fill", Color.orange, "\($0)", ruPlural($0, "день", "дня", "дней") + " подряд") },
                u.level.map { ("star.fill", Color.yellow, "\($0)", "уровень") },
                vm.totalTitles > 0 ? (LibSite.current.isBook ? "books.vertical.fill" : "film.stack.fill", Theme.accent, "\(vm.totalTitles)", ruPlural(vm.totalTitles, "тайтл", "тайтла", "тайтлов")) : nil,
                doneFolder.map { ("trophy.fill", Color(red: 1, green: 0.76, blue: 0.3), "\($0.count ?? 0)", "завершено") }
            ].compactMap { $0 }
            if !items.isEmpty {
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                        if i > 0 {
                            Rectangle().fill(Color.primary.opacity(0.15)).frame(width: 0.5, height: 30)
                        }
                        VStack(spacing: 3) {
                            HStack(spacing: 5) {
                                Image(systemName: it.0).foregroundStyle(it.1)
                                Text(it.2).monospacedDigit()
                            }
                            .font(.headline)
                            Text(it.3)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 8)
                // та же карточка, что у «Друзей» и списков: один стиль на всём экране
                .background(cardFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay {
                    if scheme != .dark {
                        RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 0.6)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: tintSource(u)) { tint = await CoverTint.color(tintSource(u)) }
    }

    /// Цвет иконки списка: системные списки — по статусу, свои — выбранный цвет.
    private func folderColor(_ f: BookmarkFolder) -> Color {
        if let c = folderStyles.style(f.id)?.color { return c }
        let n = f.name.lowercased()
        if n.contains("смотрю") || n.contains("читаю") { return ListStatus.active.color }
        if n.contains("план") { return ListStatus.planned.color }
        if n.contains("просмотр") || n.contains("прочитан") { return ListStatus.done.color }
        if n.contains("брош") { return ListStatus.dropped.color }
        if n.contains("любим") { return Color(red: 1, green: 0.42, blue: 0.62) }
        if n.contains("отлож") { return Color(red: 0.55, green: 0.62, blue: 0.8) }
        if n.contains("не нрав") { return .gray }
        return Theme.accent
    }

    private var cardFill: AnyShapeStyle {
        // светлая тема: белое стекло плотнее, тёмная — как было
        scheme == .dark ? AnyShapeStyle(Theme.card) : AnyShapeStyle(Color.white.opacity(0.72))
    }

    private func folderIcon(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("любим") { return "heart.fill" }
        if let st = ListStatus.fromFolderName(name) { return st.icon(book: LibSite.current.isBook) }
        if n.contains("отлож") { return "pause.circle.fill" }
        if n.contains("не нрав") { return "hand.thumbsdown.fill" }
        return "bookmark.fill"
    }

    private func stat(_ icon: String, _ tint: Color, _ text: String) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(tint)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .glassCapsule()
    }

    private func folderTile(_ f: BookmarkFolder) -> some View {
        // плитка открывает «Избранное» с этим списком
        return Button {
            Haptics.select()
            if let st = ListStatus.fromFolderName(f.name) {
                AppRouter.shared.openFavorites(status: st)
            } else {
                AppRouter.shared.openFavorites(folder: f.id)
            }
        } label: {
            HStack(spacing: 10) {
                Group {
                    if let e = folderStyles.style(f.id)?.emoji, !e.isEmpty {
                        Text(e).font(.system(size: 19))
                    } else {
                        Image(systemName: folderIcon(f.name)).font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(folderColor(f))
                    }
                }
                .frame(width: 24)
                // одно слово — в одну строку с уменьшением (без «Люби-мые»), несколько слов — переносим по словам
                let multiWord = f.name.trimmingCharacters(in: .whitespaces).contains(" ")
                Text(f.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(multiWord ? 2 : 1)
                    .minimumScaleFactor(multiWord ? 0.85 : 0.65)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Text(f.count.map(String.init) ?? "")
                    .font(.headline.monospacedDigit())
            }
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .foregroundStyle(Color.primary)
            .background(cardFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                if scheme != .dark {
                    RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 0.6)
                }
            }
        }
        .buttonStyle(.pressable)
        .contextMenu {
            Button { styleFolder = f } label: { Label("Цвет и эмодзи списка", systemImage: "paintpalette") }
        }
    }

    private func friendsTile(userID: Int) -> some View {
        let list = FriendsViewModel.merged(friendsVM.friends, localFriends.items)
        // три аватарки и кружок «+N», если друзей больше
        let shownAv = Array(list.prefix(list.count > 4 ? 3 : 4))
        let rest = list.count - shownAv.count
        let online = list.filter { $0.online == true }.count
        return NavigationLink {
            FriendsView(userID: userID, vm: friendsVM)
        } label: {
            HStack(spacing: 14) {
                ZStack(alignment: .leading) {
                    if shownAv.isEmpty {
                        Image(systemName: "person.2.fill")
                            .foregroundStyle(Theme.accent)
                            .frame(width: 44, height: 44)
                            .background(Theme.accent.opacity(0.18), in: Circle())
                    }
                    ForEach(Array(shownAv.enumerated()), id: \.element.id) { i, f in
                        Group {
                            if f.avatar != nil {
                                AnimatedRemoteImage(url: f.avatar, maxPixel: 120)
                            } else {
                                Image(systemName: "person.fill").font(.system(size: 16))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(Theme.accent.opacity(0.6))
                            }
                        }
                        .frame(width: 40, height: 40)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(Theme.base, lineWidth: 2.5))
                        .offset(x: CGFloat(i) * 26)
                    }
                    if rest > 0 {
                        Text("+\(rest)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 40, height: 40)
                            .background {
                                ZStack {
                                    Circle().fill(.ultraThinMaterial)
                                    Circle().fill(Theme.accent.opacity(0.12))
                                }
                            }
                            .overlay(Circle().stroke(Theme.accent.opacity(0.35), lineWidth: 1))
                            .overlay(Circle().stroke(Theme.base, lineWidth: 2.5).padding(-1.25))
                            .offset(x: CGFloat(shownAv.count) * 26)
                    }
                }
                .frame(width: shownAv.isEmpty ? 44 : CGFloat(shownAv.count + (rest > 0 ? 1 : 0) - 1) * 26 + 40, height: 44, alignment: .leading)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Друзья").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    if list.isEmpty {
                        Text("Профили и списки друзей").font(.caption).foregroundStyle(.secondary)
                    } else if online > 0 {
                        Text("\(list.count) · \(online) в сети").font(.caption).foregroundStyle(Color.green)
                    } else {
                        Text("\(list.count) " + ruPlural(list.count, "друг", "друга", "друзей")).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(cardFill, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                if scheme != .dark {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 0.6)
                }
            }
        }
        .buttonStyle(.pressable)
    }

    // MARK: подборки вместо сетки обложек

    private var book: Bool { LibSite.current.isBook }

    private func showcaseHeader(_ title: String, action: (() -> Void)? = nil) -> some View {
        HStack(spacing: 4) {
            Text(title).font(.title3.bold())
            if action != nil {
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.accent)
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .onTapGesture { action?() }
        .padding(.horizontal, 4)
    }

    private func coverRail(_ list: [Anime]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(list) { a in
                    TitleLink(anime: a) { PosterCard(anime: a, width: 118) }
                        .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.horizontal, -14)
    }

    /// Тайтлы из папки «Любимые» на сайте — твой топ
    private var favoriteTitles: [Anime] {
        guard let f = siteFolders.favorite else { return [] }
        let byID = Dictionary(favStore.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return f.ids.compactMap { byID[$0] }
    }

    /// Жанры, которые у тебя чаще всего: по избранному и недавно открытому
    private var topGenres: [(String, Int)] {
        var seen = Set<Int>()
        var counts: [String: Int] = [:]
        for a in favStore.items + history.items.map({ $0.anime }) where seen.insert(a.id).inserted {
            for g in a.genres ?? [] where !g.title.isEmpty { counts[g.title, default: 0] += 1 }
        }
        return counts.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }.prefix(5).map { ($0.key, $0.value) }
    }

    /// Последние 7 дней: сколько глав (или серий) за день
    private var week: [(String, Int)] {
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEEEE"
        return (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            let a = activity.days[ActivityStore.dayKey(d)]
            let n = book ? ((a?.manga ?? 0) + (a?.novels ?? 0)) : (a?.episodes ?? 0)
            return (f.string(from: d).capitalized, n)
        }
    }

    private var showcaseCard: AnyShapeStyle { cardFill }

    private func cardBox<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) { c() }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(showcaseCard, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                if scheme != .dark {
                    RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 0.6)
                }
            }
    }

    /// Полоса из цветных кусков по доле (статусы, жанры)
    private func shareBar(_ parts: [(Color, Int)]) -> some View {
        let total = max(parts.map { $0.1 }.reduce(0, +), 1)
        return GeometryReader { g in
            let spacing = min(3, g.size.width / CGFloat(max(parts.count * 2, 1)))
            let gaps = CGFloat(max(parts.count - 1, 0)) * spacing
            HStack(spacing: spacing) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                    Capsule().fill(p.0.gradient)
                        .frame(width: max(0, (g.size.width - gaps) * CGFloat(p.1) / CGFloat(total)))
                }
            }
        }
        .frame(height: 12)
    }

    // MARK: Библиотека — вместо плиток списков

    private var libraryCard: some View {
        let book = LibSite.current.isBook
        let statusFolders: [(BookmarkFolder, ListStatus)] = ListStatus.allCases.compactMap { st in
            vm.folders.first { ListStatus.fromFolderName($0.name) == st }.map { ($0, st) }
        }
        let custom = vm.folders.filter { ListStatus.fromFolderName($0.name) == nil }
        let total = statusFolders.map { $0.0.count ?? 0 }.reduce(0, +)
        return cardBox {
            HStack(alignment: .firstTextBaseline) {
                Text("Библиотека").font(.title3.bold())
                Spacer()
                Text(vm.totalTitles > total ? "\(total) из \(vm.totalTitles) в статусах" : "\(total) в статусах")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if total > 0 {
                shareBar(statusFolders.filter { ($0.0.count ?? 0) > 0 }.map { ($0.1.color, $0.0.count ?? 0) })
            }
            // легенда: нажатие — «Избранное» с этим статусом
            FlowLayout(spacing: 8) {
                ForEach(statusFolders, id: \.0.id) { f, st in
                    Button {
                        Haptics.select()
                        AppRouter.shared.openFavorites(status: st)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: st.badgeIcon(book: book))
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(.white)
                                .frame(width: 18, height: 18)
                                .background(st.color, in: Circle())
                            Text(f.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                            Text("\(f.count ?? 0)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(.primary)
                        }
                        .padding(.leading, 5).padding(.trailing, 11).padding(.vertical, 5)
                        .background(st.color.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.pressable)
                }
            }
            if !custom.isEmpty {
                Divider().opacity(0.5)
                ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(custom) { f in
                        Button {
                            Haptics.select()
                            AppRouter.shared.openFavorites(folder: f.id)
                        } label: {
                            HStack(spacing: 6) {
                                if let e = folderStyles.style(f.id)?.emoji, !e.isEmpty {
                                    Text(e).font(.system(size: 14))
                                } else {
                                    Image(systemName: folderIcon(f.name)).font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(folderColor(f))
                                }
                                Text(f.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                                Text("\(f.count ?? 0)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.pressable)
                        .contextMenu {
                            Button { styleFolder = f } label: { Label("Цвет и эмодзи списка", systemImage: "paintpalette") }
                        }
                    }
                }
                }
            }
        }
    }

    // MARK: Сейчас читаю — обложка, полоска прогресса, где остановился

    private func progress(_ a: Anime) -> Double? {
        if LibSite.current.isBook {
            guard let total = favMeta.items[FavMetaStore.key(a)]?.count, total > 0 else { return nil }
            let done = readStore.read[String(a.readKey)]?.count ?? 0
            return done > 0 ? min(1, Double(done) / Double(total)) : nil
        }
        return nil
    }

    private func recentRail(_ items: [HistoryItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(items) { h in
                    TitleLink(anime: h.anime) {
                        VStack(alignment: .leading, spacing: 6) {
                            RemoteImage(url: h.anime.imageURL, maxPixel: 420)
                                .frame(width: 112, height: 168)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(alignment: .bottom) {
                                    if let p = progress(h.anime) {
                                        GeometryReader { g in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(Color.black.opacity(0.45))
                                                Capsule().fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .leading, endPoint: .trailing))
                                                    .frame(width: max(5, g.size.width * p))
                                            }
                                        }
                                        .frame(height: 5)
                                        .padding(8)
                                    }
                                }
                            Text(h.anime.cardTitle).font(.footnote.weight(.semibold)).lineLimit(2)
                                .multilineTextAlignment(.leading)
                            Text(h.episodeTitle).font(.caption2.weight(.medium)).foregroundStyle(Theme.accent).lineLimit(1)
                        }
                        .frame(width: 112, alignment: .leading)
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 14)
        }
        .padding(.horizontal, -14)
    }

    // MARK: Жанры — как на сайте: полоса долей и цветные плашки

    private static let genrePalette: [Color] = [
        Color(hex: "E5615E"), Color(hex: "F07A6A"), Color(hex: "F2956A"), Color(hex: "F4B489"), Color(hex: "EFC75E"),
        Color(hex: "BFD465"), Color(hex: "9ED6D2"), Color(hex: "8EC5E5"), Color(hex: "6C9BD8"), Color(hex: "7B5EA8")
    ]

    /// С сайта, а если он ничего не отдал — по своим тайтлам
    private var genreList: [(String, Int, Int?)] {
        _ = genreStats.version
        let site = genreStats.genres()
        if !site.isEmpty { return site.map { ($0.name, $0.count, $0.id) } }
        return topGenres.map { ($0.0, $0.1, nil) }
    }

    private var genresCard: some View {
        let list = genreList
        let shown = Array(list.prefix(10))
        let rest = list.dropFirst(10).map { $0.1 }.reduce(0, +)
        let total = max(list.map { $0.1 }.reduce(0, +), 1)
        var parts: [(Color, Int)] = shown.enumerated().map { (Self.genrePalette[$0.offset % Self.genrePalette.count], $0.element.1) }
        if rest > 0 { parts.append((Color.gray.opacity(0.5), rest)) }
        return cardBox {
            shareBar(parts)
            Text(genreStats.genres().isEmpty ? "Жанры сохранённых и недавно открытых тайтлов. Один тайтл может иметь несколько жанров." : "Доли рассчитаны от суммы показателей жанров, полученных с сайта.")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { i, g in
                        Button {
                            if let id = g.2 { AppRouter.shared.openCatalog(genre: id) }
                        } label: {
                            VStack(spacing: 6) {
                                Text(g.0)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Self.genrePalette[i % Self.genrePalette.count].gradient,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                HStack(spacing: 4) {
                                    Text("\(g.1)").font(.subheadline.weight(.semibold).monospacedDigit())
                                    Text("· \(Int((Double(g.1) / Double(total) * 100).rounded()))%")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.pressable)
                        .disabled(g.2 == nil)
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)
            if let d = genreStats.debug[LibSite.current.key], genreStats.genres().isEmpty {
                Text("Сайт отдал статистику в незнакомом виде, жанры посчитаны по твоим тайтлам. Пришли этот текст разработчику:")
                    .font(.caption2).foregroundStyle(.secondary)
                Text(d).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }

    // MARK: За неделю

    private var weekCard: some View {
        let days = week
        let total = days.map { $0.1 }.reduce(0, +)
        let top = max(days.map { $0.1 }.max() ?? 0, 1)
        return cardBox {
            HStack(alignment: .firstTextBaseline) {
                Text(total == 0 ? "Пока ни одной \(book ? "главы" : "серии")" : "\(total) \(book ? "гл." : "эп.")")
                    .font(.title3.bold().monospacedDigit())
                Spacer()
                Text("за 7 дней").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                    VStack(spacing: 6) {
                        Text(d.1 > 0 ? "\(d.1)" : " ").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(d.1 > 0
                                  ? AnyShapeStyle(LinearGradient(colors: [Theme.accent2, Theme.accent], startPoint: .top, endPoint: .bottom))
                                  : AnyShapeStyle(Color.primary.opacity(0.1)))
                            .frame(height: 80 * CGFloat(d.1) / CGFloat(top))
                        Text(d.0).font(.caption2.weight(i == days.count - 1 ? .bold : .regular))
                            .foregroundStyle(i == days.count - 1 ? Theme.accent : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 118, alignment: .bottom)
        }
    }

    // MARK: Достижения — уровни по тому, что уже известно

    private struct Achievement: Identifiable {
        let id: String
        let icon: String
        let colors: [Color]
        let title: String
        let value: Int
        let steps: [Int]
        let unit: String
        var level: Int { steps.filter { value >= $0 }.count }
        var next: Int? { steps.first { value < $0 } }
    }

    private func achievements(_ u: ProfileUser) -> [Achievement] {
        let chapters = activity.days.values.map { book ? $0.manga + $0.novels : $0.episodes }.reduce(0, +)
        return [
            Achievement(id: "streak", icon: "flame.fill", colors: [Color(hex: "FF9F0A"), Color(hex: "FF453A")],
                        title: "Дней подряд", value: u.streak ?? 0, steps: [3, 7, 30, 100, 365], unit: "дн."),
            Achievement(id: "read", icon: book ? "book.fill" : "play.fill", colors: [Theme.accent, Theme.accent2],
                        title: book ? "Глав прочитано" : "Серий просмотрено", value: chapters,
                        steps: [10, 100, 500, 1000, 5000], unit: book ? "гл." : "эп."),
            Achievement(id: "done", icon: "trophy.fill", colors: [Color(hex: "FFD60A"), Color(hex: "FF9F0A")],
                        title: book ? "Дочитано" : "Досмотрено", value: doneFolder?.count ?? 0,
                        steps: [1, 10, 50, 100, 500], unit: "тайтл."),
            Achievement(id: "library", icon: "books.vertical.fill", colors: [Color(hex: "64D2FF"), Color(hex: "0A84FF")],
                        title: "В библиотеке", value: vm.totalTitles, steps: [10, 50, 100, 300, 1000], unit: "тайтл.")
        ]
    }

    private func achievementCell(_ a: Achievement) -> some View {
        let unlocked = a.level > 0
        let lo = a.level > 0 ? a.steps[a.level - 1] : 0
        let frac: Double = a.next.map { Double(a.value - lo) / Double(max($0 - lo, 1)) } ?? 1
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(unlocked
                                  ? AnyShapeStyle(LinearGradient(colors: a.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                  : AnyShapeStyle(Color.primary.opacity(0.1)))
                    Image(systemName: a.icon).font(.system(size: 17, weight: .bold))
                        .foregroundStyle(unlocked ? Color.white : Color.secondary)
                }
                .frame(width: 40, height: 40)
                .overlay(alignment: .bottomTrailing) {
                    if unlocked {
                        Text("\(a.level)")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(width: 17, height: 17)
                            .background(Color.black.opacity(0.75), in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.8))
                            .offset(x: 3, y: 3)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(a.title).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    Text("\(a.value)").font(.title3.bold().monospacedDigit())
                }
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(LinearGradient(colors: a.colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, g.size.width * min(max(frac, 0), 1)))
                }
            }
            .frame(height: 5)
            Text(a.next.map { "до уровня \(a.level + 1): \($0) \(a.unit)" } ?? "максимальный уровень")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(showcaseCard, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if scheme != .dark {
                RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.9), lineWidth: 0.6)
            }
        }
    }

    @ViewBuilder
    private func showcase(_ u: ProfileUser) -> some View {
        let favs = favoriteTitles
        if !favs.isEmpty {
            showcaseHeader("Любимые") { AppRouter.shared.openFavorites(folder: siteFolders.favorite?.id) }
                .padding(.top, 6)
            coverRail(Array(favs.prefix(15)))
        }

        let recent = Array(history.items.prefix(10))
        if !recent.isEmpty {
            showcaseHeader(book ? "Сейчас читаю" : "Сейчас смотрю").padding(.top, 6)
            recentRail(recent)
        }

        if genreList.count >= 3 {
            showcaseHeader("Жанры").padding(.top, 6)
            genresCard
        }

        showcaseHeader("За неделю").padding(.top, 6)
        weekCard

        showcaseHeader("Достижения").padding(.top, 6)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(achievements(u)) { achievementCell($0) }
        }
        Color.clear.frame(height: 90)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let u = auth.user {
                    VStack(spacing: 16) {
                        profileHeader(u)
                            .padding(.horizontal, -14)
                            .padding(.top, -14)

                        friendsTile(userID: u.id)

                        if u.cover == nil && !auth.coverDebug.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Баннер профиля не найден. Пришли этот текст разработчику:")
                                    .font(.caption2).foregroundStyle(.secondary)
                                Text(auth.coverDebug)
                                    .font(.system(size: 9, design: .monospaced))
                                    .textSelection(.enabled)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if !vm.folders.isEmpty { libraryCard }

                        if let e = vm.error {
                            Text(e).font(.footnote).foregroundStyle(.red)
                        }
                        showcase(u)
                    }
                    .padding(14)
                } else if auth.token != nil {
                    VStack(spacing: 12) {
                        ProgressView()
                        if let e = auth.error {
                            Text(e).font(.footnote).foregroundStyle(.red)
                            Button("Повторить") { Task { await auth.refreshUser() } }
                            Button("Выйти") { auth.signOut() }.foregroundStyle(.red)
                        }
                    }
                    .padding(.top, 80)
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "person.crop.circle.fill")
                            .font(.system(size: 64))
                            .foregroundStyle(Theme.accent)
                        Text("Профиль").font(.title2.bold())
                        Text("Войдите через сайт, чтобы видеть свои списки: смотрю, в планах, просмотрено и другие.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        if let e = auth.error {
                            Text(e).font(.footnote).foregroundStyle(.orange)
                        }
                        Button { showLogin = true } label: {
                            Text("Войти через сайт")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.pressable)
                    }
                    .padding(24)
                    .padding(.top, 40)
                }
            }
            .coordinateSpace(name: "profileScroll")
            .ignoresSafeArea(edges: auth.user != nil ? .top : [])
            .background {
                ZStack {
                    AppBackground()
                    if auth.user != nil, let t = tint {
                        // вся страница слегка окрашена в цвета обложки
                        LinearGradient(colors: [t.opacity(0.45), t.opacity(0.12), .clear],
                                       startPoint: .top, endPoint: .bottom)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
                }
            }
            .fullScreenCover(item: $viewer) { ProfileImageViewer(item: $0) }
            .sheet(isPresented: $showLook) { NavigationStack { ProfileAppearanceView() } }
            .sheet(item: $styleFolder) { f in FolderStyleSheet(folder: f) }
            .toolbarBackground(.hidden, for: .navigationBar)
            // в профиле своя панель кнопок (нейтральное стекло), системная скрыта
            .toolbar(auth.user != nil ? .hidden : .visible, for: .navigationBar)
            .onPreferenceChange(ProfileScrollKey.self) { scrollY = $0 }

            .statusBarBlur(opacity: auth.user == nil ? 1 : Double(min(1, max(0, (-scrollY - 110) / 50))))
            .navigationTitle(auth.user != nil ? "" : "Профиль")
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { auth.signOut() }
                Button("Отмена", role: .cancel) {}
            }
            .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
            .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            .sheet(isPresented: $showLogin) { LoginSheet() }
            .task(id: auth.user?.id) {
                if let u = auth.user, let t = auth.token {
                    if !friendsVM.loaded { Task { await friendsVM.load(userID: u.id, token: t) } }
                    vm.configure(userID: u.id, token: t)
                    vm.loadItems = false
                    await vm.loadFolders()
                    await SiteListSync.syncIfDue()
                    await genreStats.load(userID: u.id, token: t)
                }
            }
        }
    }
}

// MARK: - Ранобэ: модели и сервис
struct Novel: Codable, Identifiable, Hashable {
    let anime: Anime
    var id: Int { anime.id }
    init(_ a: Anime) { anime = a }
    init(from decoder: Decoder) throws { anime = try Anime(from: decoder) }
    func encode(to encoder: Encoder) throws { try anime.encode(to: encoder) }
}

extension Anime {
    /// Ключ в хранилище прочитанного: у манги и ранобэ id тайтлов могут совпасть.
    var readKey: Int {
        let site = LibSite.current
        return site.isHentai ? -(id + 500_000_000) : (site.isManga ? -id : id)
    }
}

struct NovelChapter: Identifiable, Hashable, Codable {
    let id: Int
    let volume: String
    let number: String
    let name: String
    let date: Date?

    init(id: Int, volume: String, number: String, name: String, date: Date? = nil) {
        self.id = id; self.volume = volume; self.number = number; self.name = name; self.date = date
    }

    var saved: SavedChapter { SavedChapter(id: id, volume: volume, number: number, name: name, date: date) }

    init?(_ d: [String: Any]) {
        guard let cid = J.int(d["id"]) else { return nil }
        id = cid
        volume = J.s(d["volume"]) ?? "1"
        number = J.s(d["number"]) ?? "0"
        name = J.str(d["name"]) ?? ""
        // Дата выхода: самая ранняя загрузка среди переводов этой главы.
        var dates: [Date] = []
        for b in (d["branches"] as? [[String: Any]]) ?? [] {
            if let dt = FriendParser.date(b["created_at"]) { dates.append(dt) }
        }
        if dates.isEmpty, let dt = FriendParser.date(d["created_at"]) ?? FriendParser.date(d["date"]) { dates.append(dt) }
        date = dates.min()
    }

    var title: String { name.isEmpty ? "Глава \(number)" : "Глава \(number) · \(name)" }
}

enum ReaderBlock: Identifiable {
    case paragraph(Int, String)
    case heading(Int, String)
    case quote(Int, String)
    case image(Int, URL)
    case rule(Int)
    case rich(Int, AttributedString)

    var id: Int {
        switch self {
        case .paragraph(let i, _), .heading(let i, _), .quote(let i, _), .image(let i, _), .rich(let i, _): return i
        case .rule(let i): return i
        }
    }
}

/// Текст главы приходит как документ ProseMirror (или как HTML-строка).
enum ReaderParser {
    static func absolute(_ s: String?) -> URL? {
        guard var t = s, !t.isEmpty else { return nil }
        if t.hasPrefix("//") { t = "https:" + t }
        else if t.hasPrefix("/") { t = "https://ranobelib.me" + t }
        else if !t.hasPrefix("http") { t = "https://ranobelib.me/" + t }
        return URL(string: t)
    }

    static func parse(_ content: Any?, attachments: [[String: Any]]) -> [ReaderBlock] {
        var out: [ReaderBlock] = []
        var map: [String: URL] = [:]
        for a in attachments {
            guard let u = absolute(J.str(a["url"])) else { continue }
            for k in ["name", "filename", "id"] {
                if let key = J.s(a[k]) { map[key] = u }
            }
        }
        if let s = content as? String {
            out = parseHTML(s)
        } else if let d = content as? [String: Any] {
            walk(d, map: map, out: &out)
        }
        return out
    }

    private static func decode(_ s: String) -> String {
        var t = s
        let pairs = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"),
                     ("&laquo;", "«"), ("&raquo;", "»"), ("&mdash;", "—"), ("&ndash;", "–"),
                     ("&hellip;", "…"), ("&amp;", "&")]
        for (a, b) in pairs { t = t.replacingOccurrences(of: a, with: b) }
        return t
    }

    /// Глава как HTML-строка: абзацы, заголовки, цитаты, <img>, курсив и жирный.
    static func parseHTML(_ html: String) -> [ReaderBlock] {
        var out: [ReaderBlock] = []
        if !html.contains("<") {
            for line in decode(html).components(separatedBy: "\n") {
                let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(.paragraph(out.count, t)) }
            }
            return out
        }
        var cur = AttributedString()
        var bold = 0, italic = 0, kind = 0
        func flush() {
            while let l = cur.characters.last, l.isWhitespace || l.isNewline { cur.characters.removeLast() }
            if !cur.characters.isEmpty {
                let plain = String(cur.characters)
                switch kind {
                case 1: out.append(.heading(out.count, plain))
                case 2: out.append(.quote(out.count, plain))
                default: out.append(.rich(out.count, cur))
                }
            }
            cur = AttributedString()
        }
        func addText(_ raw: String) {
            var t = decode(raw).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            if cur.characters.isEmpty { while t.hasPrefix(" ") { t.removeFirst() } }
            if t.isEmpty { return }
            var run = AttributedString(t)
            if bold > 0 && italic > 0 { run.inlinePresentationIntent = [.stronglyEmphasized, .emphasized] }
            else if bold > 0 { run.inlinePresentationIntent = .stronglyEmphasized }
            else if italic > 0 { run.inlinePresentationIntent = .emphasized }
            cur.append(run)
        }
        let ns = html as NSString
        guard let re = try? NSRegularExpression(pattern: "<[^>]*>"),
              let srcRe = try? NSRegularExpression(pattern: "(?:data-src|src)\\s*=\\s*[\"']([^\"']+)[\"']") else { return out }
        var pos = 0
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > pos {
                addText(ns.substring(with: NSRange(location: pos, length: m.range.location - pos)))
            }
            pos = m.range.location + m.range.length
            let tag = ns.substring(with: m.range)
            let low = tag.lowercased()
            let closing = low.hasPrefix("</")
            let name = String(low.dropFirst(closing ? 2 : 1).prefix { $0.isLetter || $0.isNumber })
            switch name {
            case "p", "div": flush()
            case "br": cur.append(AttributedString("\n"))
            case "h1", "h2", "h3", "h4", "h5", "h6": flush(); kind = closing ? 0 : 1
            case "blockquote": flush(); kind = closing ? 0 : 2
            case "strong", "b": bold = max(0, bold + (closing ? -1 : 1))
            case "em", "i": italic = max(0, italic + (closing ? -1 : 1))
            case "hr": flush(); out.append(.rule(out.count))
            case "img":
                flush()
                let r = NSRange(location: 0, length: (tag as NSString).length)
                if let sm = srcRe.firstMatch(in: tag, range: r) {
                    let src = (tag as NSString).substring(with: sm.range(at: 1))
                    if let u = absolute(decode(src)) { out.append(.image(out.count, u)) }
                }
            default: break
            }
        }
        if pos < ns.length { addText(ns.substring(from: pos)) }
        flush()
        return out
    }

    private static func inline(_ node: [String: Any]) -> String {
        let type = (node["type"] as? String) ?? ""
        if type == "text" { return (node["text"] as? String) ?? "" }
        if type == "hardBreak" { return "\n" }
        let ch = (node["content"] as? [[String: Any]]) ?? []
        return ch.map { inline($0) }.joined()
    }

    private static func walk(_ node: [String: Any], map: [String: URL], out: inout [ReaderBlock]) {
        let type = (node["type"] as? String) ?? ""
        let children = (node["content"] as? [[String: Any]]) ?? []
        switch type {
        case "paragraph":
            let t = inline(node).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.paragraph(out.count, t)) }
        case "heading":
            let t = inline(node).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.heading(out.count, t)) }
        case "blockquote":
            let t = children.map { inline($0) }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.quote(out.count, t)) }
        case "listItem":
            let t = inline(node).trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { out.append(.paragraph(out.count, "• " + t)) }
        case "horizontalRule":
            out.append(.rule(out.count))
        case "image":
            let attrs = node["attrs"] as? [String: Any]
            let imgs = (attrs?["images"] as? [[String: Any]]) ?? []
            for im in imgs {
                if let key = J.s(im["image"]), let u = map[key] { out.append(.image(out.count, u)) }
            }
            if imgs.isEmpty, let u = absolute(J.str(attrs?["src"])) { out.append(.image(out.count, u)) }
        default:
            for c in children { walk(c, map: map, out: &out) }
        }
    }
}

enum ChapterAge {
    private static let absFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    /// «сегодня», «вчера», «3 дн. назад», «2 нед. назад», «5 мес. назад», «год назад».
    static func ago(_ d: Date) -> String {
        let cal = Calendar.current
        let days = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 0)
        switch days {
        case 0: return "сегодня"
        case 1: return "вчера"
        case 2..<7: return "\(days) дн. назад"
        case 7..<30: return "\(days / 7) нед. назад"
        case 30..<365: return "\(max(1, days / 30)) мес. назад"
        default:
            let y = days / 365
            return y == 1 ? "год назад" : "\(y) г. назад"
        }
    }

    static func full(_ d: Date) -> String { absFmt.string(from: d) }
}

enum NovelService {
    static func chapters(slug: String, site: LibSite? = nil, wifiOnly: Bool = false,
                         authSnapshot: LibraryAuthSnapshot = .current) async throws -> [NovelChapter] {
        let data = try await AnimelibAPI.shared.rawData("/manga/\(slug)/chapters", site: site, wifiOnly: wifiOnly, authSnapshot: authSnapshot)
        guard let root = J.obj(data) as? [String: Any],
              let arr = root["data"] as? [[String: Any]] else { throw APIError.badURL }
        return arr.compactMap { NovelChapter($0) }
    }

    static func chapterPath(slug: String) -> String { "/manga/\(slug)/chapter" }

    static func chapterQuery(_ c: NovelChapter) -> [URLQueryItem] {
        [URLQueryItem(name: "number", value: c.number), URLQueryItem(name: "volume", value: c.volume)]
    }

    static func content(slug: String, chapter c: NovelChapter) async throws -> [ReaderBlock] {
        let data = try await AnimelibAPI.shared.rawData(chapterPath(slug: slug), query: chapterQuery(c))
        guard let root = J.obj(data) as? [String: Any],
              let d = root["data"] as? [String: Any] else { throw APIError.badURL }
        let att = (d["attachments"] as? [[String: Any]]) ?? []
        return ReaderParser.parse(d["content"], attachments: att)
    }
}

// MARK: - Ранобэ: что уже прочитано
/// Отправка прочитанных глав на сайт (как делает сайт: POST .../chapters/{id}/view). Только для вошедших в аккаунт.
enum SiteSync {
    private static var sent = Set<String>()

    static func view(novelID: Int, chapterID: Int) {
        guard let token = Keychain.get("lib.token"), !token.isEmpty else { return }
        let site = LibSite.current
        guard site.isBook else { return }
        let key = "\(site.key):\(novelID):\(chapterID)"
        guard sent.insert(key).inserted else { return }
        let path = "\(site.apiPath)/\(novelID)/chapters/\(chapterID)/view"
        Task.detached(priority: .utility) {
            do {
                _ = try await AnimelibAPI.shared.rawData(path, token: token, method: "POST", json: [:])
            } catch {
                await MainActor.run { _ = SiteSync.sent.remove(key) }
            }
        }
    }
}

@MainActor
final class ReadStore: ObservableObject {
    static let shared = ReadStore()
    @Published private(set) var read: [String: Set<Int>] = [:]
    @Published private(set) var last: [String: Int] = [:]

    init() {
        if let d = UserDefaults.standard.data(forKey: "read.v1"),
           let v = try? JSONDecoder().decode([String: Set<Int>].self, from: d) { read = v }
        if let d = UserDefaults.standard.data(forKey: "readlast.v1"),
           let v = try? JSONDecoder().decode([String: Int].self, from: d) { last = v }
    }

    func isRead(_ novel: Int, _ chapter: Int) -> Bool { read[String(novel)]?.contains(chapter) ?? false }
    func lastChapter(_ novel: Int) -> Int? { last[String(novel)] }

    func mark(_ novel: Int, _ chapter: Int) {
        var list = read[String(novel)] ?? []
        if list.insert(chapter).inserted {
            ActivityStore.shared.addChapter(manga: novel < 0)
        }
        read[String(novel)] = list
        last[String(novel)] = chapter
        if let d = try? JSONEncoder().encode(read) { UserDefaults.standard.set(d, forKey: "read.v1") }
        if let d = try? JSONEncoder().encode(last) { UserDefaults.standard.set(d, forKey: "readlast.v1") }
    }

    func clear() {
        read = [:]; last = [:]
        UserDefaults.standard.removeObject(forKey: "read.v1")
        UserDefaults.standard.removeObject(forKey: "readlast.v1")
    }
}

@MainActor
final class ReadPosStore {
    static let shared = ReadPosStore()
    private var items: [String: ReadPos] = [:]
    private let key = "readpos.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([String: ReadPos].self, from: d) { items = v }
    }

    func get(_ k: Int) -> ReadPos? { items[String(k)] }

    private var saveTask: Task<Void, Never>?

    func set(_ k: Int, _ pos: ReadPos) {
        items[String(k)] = pos
        if items.count > 300 {
            let keep = items.sorted { $0.value.t > $1.value.t }.prefix(250)
            items = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        // на диск не чаще раза в секунду: при прокрутке позиция меняется десятки раз
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if let d = try? JSONEncoder().encode(self.items) { UserDefaults.standard.set(d, forKey: self.key) }
        }
    }

    func flush() {
        saveTask?.cancel()
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }

    func clear() {
        saveTask?.cancel()
        items = [:]
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Ссылка на тайтл: для аниме ведёт на экран аниме, для ранобэ на экран ранобэ.
struct TitleLink<Content: View>: View {
    let anime: Anime
    let label: () -> Content

    init(anime: Anime, @ViewBuilder label: @escaping () -> Content) {
        self.anime = anime
        self.label = label
    }

    var body: some View {
        Group {
            if LibSite.current.isBook {
                NavigationLink(value: Novel(anime)) { label() }
            } else {
                NavigationLink(value: anime) { label() }
            }
        }
        .contextMenu {
            let store = FavoritesStore.current
            Button { store.toggle(anime) } label: {
                SwiftUI.Label(store.contains(anime) ? "Убрать из избранного" : "В избранное",
                      systemImage: store.contains(anime) ? "heart.slash" : "heart")
            }
            if let u = titleURL(anime) {
                ShareLink(item: u) { SwiftUI.Label("Поделиться", systemImage: "square.and.arrow.up") }
            }
        }
    }
}

struct FitImage: View {
    let url: URL
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().transition(.opacity)
            } else if failed {
                Label("Иллюстрация не загрузилась", systemImage: "photo")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .task(id: url) { await load() }
    }

    private func load() async {
        if url.isFileURL {
            let key = ImageCache.key(url, 1600)
            if let c = ImageCache.shared.object(forKey: key) { image = c; return }
            let img = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let d = try? Data(contentsOf: url) else { return nil }
                return ImageLoader.downsample(d, maxPixel: 1600)
            }.value
            if let img { ImageCache.store(img, key); image = img } else { failed = true }
            return
        }
        let key = ImageCache.key(url, 1600)
        if let c = ImageCache.shared.object(forKey: key) { image = c; return }
        if let img = await ImageLoader.shared.image(url, referer: LibSite.ranobe.referer, maxPixel: 1600) {
            ImageCache.store(img, key)
            withAnimation(.easeOut(duration: 0.25)) { image = img }
        } else if !Task.isCancelled {
            failed = true
        }
    }
}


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
}

/// Размер по-русски: «0 КБ», «820 КБ», «107,7 МБ», «1,25 ГБ» (системный формат давал «Zero KB»).
func fmtBytes(_ n: Int) -> String {
    func num(_ v: Double, _ digits: Int) -> String {
        String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: ",")
    }
    if n <= 0 { return "0 КБ" }
    let kb = Double(n) / 1000
    if kb < 1000 { return "\(max(1, Int(kb.rounded()))) КБ" }
    let mb = kb / 1000
    if mb < 1000 { return num(mb, mb < 100 ? 1 : 0) + " МБ" }
    return num(mb / 1000, 2) + " ГБ"
}

private let ruDateFmt: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "ru_RU")
    f.dateFormat = "d MMMM, HH:mm"
    return f
}()
/// «21 ноября, 23:51»
func ruDate(_ d: Date) -> String { ruDateFmt.string(from: d) }

/// Скачанные главы лежат в Application Support/Offline/<id тайтла>/:
/// <id главы>.json (ответ сайта как есть) и картинки <id главы>_<хэш>.img.
@MainActor
final class OfflineStore: ObservableObject {
    static let shared = OfflineStore()
    static let manga = OfflineStore(folder: "OfflineManga")
    static var current: OfflineStore { LibSite.current.isManga ? manga : shared }
    @Published private(set) var entries: [Int: OfflineEntry] = [:]
    @Published private(set) var storageIssue: String?
    @Published private(set) var writeBlocked = false
    nonisolated let root: URL

    init(folder: String = "Offline") {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = base.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dir.setResourceValues(rv)
        root = dir
        let loaded = OfflineManifestPolicy.load(root: dir, empty: [Int: OfflineEntry]())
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

    private func persist(_ proposed: [Int: OfflineEntry]) throws {
        try ensureWritable()
        do {
            try OfflineManifestPolicy.commit(proposed, root: root)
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

    func coverURL(_ novel: Int) -> URL? {
        let f = coverFile(novel)
        return FileManager.default.fileExists(atPath: f.path) ? f : nil
    }

    /// Список глав, сохранённый вместе с тайтлом, только скачанные.
    func savedChapters(_ novel: Int) -> [NovelChapter] {
        guard let e = entries[novel] else { return [] }
        let ids = OfflineChapterPolicy.orderedIDs(metadata: e.chapters.map(\.id), downloaded: Set(e.files.keys))
        return ids.map { id in
            if let c = e.chapters.first(where: { $0.id == id }) {
                return NovelChapter(id: c.id, volume: c.volume, number: c.number, name: c.name, date: c.date)
            }
            let data = try? Data(contentsOf: chapterFile(novel, id))
            let root = data.flatMap { J.obj($0) as? [String: Any] }
            let d = root?["data"] as? [String: Any]
            return NovelChapter(id: id, volume: J.s(d?["volume"]) ?? "—",
                                number: J.s(d?["number"]) ?? "ID \(id)", name: J.str(d?["name"]) ?? "")
        }
    }

    /// Обновляем сохранённый список глав, пока есть сеть (чтобы офлайн было что показать).
    func refresh(novel: Anime, chapters: [NovelChapter]) {
        guard var e = entries[novel.id] else { return }
        e.novel = novel
        e.chapters = OfflineChapterPolicy.mergeMetadata(incoming: chapters.map(\.saved), previous: e.chapters,
                                                        downloaded: Set(e.files.keys), id: { $0.id })
        var proposed = entries
        proposed[novel.id] = e
        do { try persist(proposed) } catch { /* storageIssue remains visible */ }
    }

    func record(novel: Anime, chapters: [NovelChapter], chapter: NovelChapter, raw: Data, extraBytes: Int) throws {
        try ensureWritable()
        try FileManager.default.createDirectory(at: folder(novel.id), withIntermediateDirectories: true)
        try raw.write(to: chapterFile(novel.id, chapter.id), options: .atomic)
        var e = entries[novel.id] ?? OfflineEntry(novel: novel, chapters: [], files: [:], updated: Date())
        e.novel = novel
        e.files[chapter.id] = raw.count + extraBytes
        var incoming = chapters.map(\.saved)
        if !incoming.contains(where: { $0.id == chapter.id }) { incoming.append(chapter.saved) }
        e.chapters = OfflineChapterPolicy.mergeMetadata(incoming: incoming, previous: e.chapters,
                                                        downloaded: Set(e.files.keys), id: { $0.id })
        e.updated = Date()
        var updatedEntries = entries
        updatedEntries[novel.id] = e
        try persist(updatedEntries)
    }

    /// Commit the new index before removing media. If the manifest write
    /// fails, not a single chapter file is deleted. Leftover files from an
    /// interrupted cleanup are preserved; never sweep them automatically.
    @discardableResult
    func remove(novel: Int, chapter: Int) -> Bool {
        guard var e = entries[novel], e.files[chapter] != nil else { return false }
        if e.files.count == 1 { return remove(novel: novel) }
        e.files[chapter] = nil
        var proposed = entries
        proposed[novel] = e
        do {
            try persist(proposed)
            let fm = FileManager.default
            let raw = chapterFile(novel, chapter)
            if fm.fileExists(atPath: raw.path) { try fm.removeItem(at: raw) }
            let prefix = "\(chapter)_"
            for name in try fm.contentsOfDirectory(atPath: folder(novel).path) where name.hasPrefix(prefix) {
                try fm.removeItem(at: folder(novel).appendingPathComponent(name))
            }
            return true
        } catch {
            storageIssue = "Не удалось завершить удаление главы: \(error.localizedDescription). Оставшиеся файлы не удалены."
            return false
        }
    }

    func deleteSavedTitle(_ id: Int) throws {
        var proposed = entries
        proposed[id] = nil
        try persist(proposed)
        let directory = folder(id)
        do {
            if FileManager.default.fileExists(atPath: directory.path) {
                try FileManager.default.removeItem(at: directory)
            }
        } catch {
            storageIssue = "Индекс обновлён, но не удалось удалить все файлы тайтла."
            throw error
        }
    }

    @discardableResult
    func remove(novel: Int) -> Bool {
        do { try deleteSavedTitle(novel); return true }
        catch {
            if storageIssue == nil { storageIssue = error.localizedDescription }
            return false
        }
    }

    func removeAll() {
        for id in Array(entries.keys) {
            if !remove(novel: id) { break }
        }
    }

    /// Глава с телефона: картинки подменяются локальными файлами.
    func blocks(novel: Int, chapter: Int, localOnly: Bool = false) -> [ReaderBlock]? {
        guard isDownloaded(novel, chapter),
              let data = try? Data(contentsOf: chapterFile(novel, chapter)),
              let root = J.obj(data) as? [String: Any],
              let d = root["data"] as? [String: Any] else { return nil }
        let att = (d["attachments"] as? [[String: Any]]) ?? []
        let parsed = ReaderParser.parse(d["content"], attachments: att)
        if parsed.isEmpty { return nil }
        return parsed.map { (b: ReaderBlock) -> ReaderBlock in
            if case .image(let i, let u) = b {
                let f = imageFile(novel: novel, chapter: chapter, url: u)
                if localOnly || FileManager.default.fileExists(atPath: f.path) { return .image(i, f) }
            }
            return b
        }
    }
}

// MARK: - Ранобэ: очередь загрузок
final class BackgroundBox {
    var id = UIBackgroundTaskIdentifier.invalid
}

@MainActor
final class DownloadProgress: ObservableObject {
    @Published var status = ""
    @Published var pageDone = 0
    @Published var pageTotal = 0
    @Published var bytes = 0
    @Published var speed = 0
    private var started = Date()
    func reset(total: Int = 0) {
        pageDone = 0; pageTotal = total; bytes = 0; speed = 0; started = Date()
    }
    func completed(bytes n: Int) {
        if n > 0 { pageDone += 1; bytes += n }
        speed = Int(Double(bytes) / max(1, Date().timeIntervalSince(started)))
    }
}

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    struct Job: Codable, Identifiable {
        let novel: Anime
        let chapters: [NovelChapter]
        let chapter: NovelChapter
        let siteKey: String
        var state: DownloadQueueState = .queued
        var error: String? = nil
        var repair = false

        var site: LibSite {
            switch siteKey {
            case "manga": return .manga
            case "hentai": return .hentai
            default: return .ranobe
            }
        }
        @MainActor var store: OfflineStore { site.isManga ? .manga : .shared }
        var id: DownloadKey { DownloadKey(site: siteKey, title: novel.id, chapter: chapter.id) }
    }

    @Published private(set) var jobs: [Job] = []
    @Published private(set) var current: DownloadKey?
    @Published private(set) var total = 0
    @Published private(set) var done = 0
    @Published private(set) var paused = false
    @Published private(set) var networkReady = false
    @Published private(set) var wifi = false
    @Published private(set) var titleRules: [String: Int] = [:]
    @Published private(set) var protectedChapters: Set<String> = []
    @Published private(set) var deletingTitles: Set<OfflineTitleKey> = []
    let progress = DownloadProgress()
    var status: String {
        get { progress.status }
        set { progress.status = newValue }
    }
    @Published var notice: String?
    private var worker: Task<Void, Never>?
    private let monitor = NWPathMonitor()
    private(set) var expensive = false
    private let defaults = UserDefaults.standard
    private let queueURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("download-queue-v2.json")

    init() {
        let d = UserDefaults.standard
        paused = d.bool(forKey: "off.queuePaused")
        titleRules = (d.dictionary(forKey: "off.titleRules") as? [String: Int]) ?? [:]
        protectedChapters = Set(d.stringArray(forKey: "off.protected") ?? [])
        if let data = try? Data(contentsOf: queueURL) {
            do {
                jobs = try JSONDecoder().decode([Job].self, from: data)
                for i in jobs.indices { jobs[i].state = jobs[i].state.restored }
                jobs.removeAll { !$0.store.writeBlocked && $0.store.isDownloaded($0.novel.id, $0.chapter.id) && !$0.repair }
                total = jobs.count
            } catch {
                notice = "Не удалось восстановить очередь. Скачанные главы не затронуты."
            }
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let ready = path.status == .satisfied
            let onWifi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            let exp = path.isExpensive
            Task { @MainActor in
                guard let self else { return }
                self.expensive = exp
                self.wifi = onWifi
                self.networkReady = ready
                if !self.canDownload { self.interruptCurrent() }
                self.startIfNeeded()
                self.syncActivity(force: true)
            }
        }
        monitor.start(queue: DispatchQueue(label: "hehe.netmonitor"))
    }

    var canDownload: Bool {
        networkReady && (!Settings.bool("off.wifi", false) || wifi)
    }
    var queuedCount: Int { jobs.filter { $0.state == .queued }.count }
    var failedCount: Int { jobs.filter { $0.state == .failed }.count }
    func job(novel: Int, chapter: Int, site: LibSite = .current) -> Job? {
        jobs.first { $0.id == DownloadKey(site: site.key, title: novel, chapter: chapter) }
    }
    private func persistQueue() {
        do {
            try FileManager.default.createDirectory(at: queueURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(jobs).write(to: queueURL, options: .atomic)
        } catch { notice = "Не удалось сохранить очередь: \(error.localizedDescription)" }
        syncActivity(force: true)
    }
    private func setState(_ key: DownloadKey, _ state: DownloadQueueState, error: String? = nil) {
        guard let i = jobs.firstIndex(where: { $0.id == key }) else { return }
        jobs[i].state = state
        jobs[i].error = error
        persistQueue()
    }
    private func interruptCurrent() {
        if let current, jobs.first(where: { $0.id == current })?.state == .running {
            setState(current, .queued)
        }
        worker?.cancel()
    }
    func pauseAll() {
        paused = true
        defaults.set(true, forKey: "off.queuePaused")
        interruptCurrent()
        syncActivity(force: true)
    }
    func resumeAll() {
        paused = false
        defaults.set(false, forKey: "off.queuePaused")
        startIfNeeded()
        syncActivity(force: true)
    }
    func pause(_ key: DownloadKey) {
        setState(key, .paused)
        if current == key { worker?.cancel() }
    }
    func resume(_ key: DownloadKey) {
        setState(key, .queued)
        startIfNeeded()
    }
    func prioritize(_ key: DownloadKey) {
        guard let i = jobs.firstIndex(where: { $0.id == key }), current != key else { return }
        let job = jobs.remove(at: i)
        jobs.insert(job, at: 0)
        persistQueue()
    }
    func cancel(_ key: DownloadKey) {
        jobs.removeAll { $0.id == key }
        total = max(done, total - 1)
        persistQueue()
        if current == key { worker?.cancel() }
    }
    /// Stop only matching work and wait for its writer to finish before deleting
    /// directories. Other jobs, reading history, favorites and notes stay intact.
    func deleteSavedTitles(_ requested: Set<OfflineTitleKey>) async -> [String] {
        guard deletingTitles.isEmpty else { return ["Дождитесь окончания удаления."] }
        let targets = requested.filter { key in
            let store = key.storage == .manga ? OfflineStore.manga : OfflineStore.shared
            return store.entries[key.title] != nil
        }
        guard !targets.isEmpty else { return [] }
        guard !targets.contains(where: {
            ($0.storage == .manga ? OfflineStore.manga : OfflineStore.shared).writeBlocked
        }) else { return ["Индекс загрузок недоступен. Файлы и задания не изменены."] }
        deletingTitles = targets
        defer { deletingTitles = []; startIfNeeded(); syncActivity(force: true) }
        let isSelected: (DownloadKey) -> Bool = { job in targets.contains { $0.matches(job) } }
        let running = current.map(isSelected) ?? false
        let active = running ? worker : nil
        let before = jobs.count
        jobs.removeAll { isSelected($0.id) }
        total = max(done, total - (before - jobs.count))
        if running { active?.cancel() }
        persistQueue()
        if let active { await active.value }
        var errors: [String] = []
        for key in targets {
            let store = key.storage == .manga ? OfflineStore.manga : OfflineStore.shared
            let name = store.entries[key.title]?.novel.displayTitle ?? "№\(key.title)"
            do {
                try store.deleteSavedTitle(key.title)
                for site in key.sites {
                    titleRules["\(site):\(key.title)"] = 0
                    defaults.removeObject(forKey: "off.new.\(site).\(key.title)")
                }
                protectedChapters = protectedChapters.filter { !$0.hasPrefix(key.protectionPrefix) }
            } catch { errors.append("\(name): \(error.localizedDescription)") }
        }
        defaults.set(titleRules, forKey: "off.titleRules")
        defaults.set(Array(protectedChapters), forKey: "off.protected")
        return errors
    }

    func retryFailed() {
        for i in jobs.indices where jobs[i].state == .failed {
            jobs[i].state = .queued
            jobs[i].error = nil
        }
        persistQueue()
        startIfNeeded()
    }
    func rule(novel: Int, site: LibSite) -> Int {
        titleRules["\(site.key):\(novel)"] ?? (Settings.bool("off.prefetch", false) ? 3 : 0)
    }
    func setRule(novel: Int, site: LibSite, count: Int) {
        titleRules["\(site.key):\(novel)"] = count
        defaults.set(titleRules, forKey: "off.titleRules")
    }
    func protectionKey(store: OfflineStore, novel: Int, chapter: Int) -> String {
        "\(store === OfflineStore.manga ? "manga" : "ranobe"):\(novel):\(chapter)"
    }
    func isProtected(store: OfflineStore, novel: Int, chapter: Int) -> Bool {
        protectedChapters.contains(protectionKey(store: store, novel: novel, chapter: chapter))
    }
    func toggleProtection(store: OfflineStore, novel: Int, chapter: Int) {
        let key = protectionKey(store: store, novel: novel, chapter: chapter)
        if !protectedChapters.insert(key).inserted { protectedChapters.remove(key) }
        defaults.set(Array(protectedChapters), forKey: "off.protected")
    }
    func automaticKey(novel: Int, site: LibSite) -> String { "off.new.\(site.key).\(novel)" }
    func followsNew(novel: Int, site: LibSite) -> Bool {
        defaults.array(forKey: automaticKey(novel: novel, site: site)) != nil
    }
    func toggleNew(novel: Anime, chapters: [NovelChapter], site: LibSite) {
        let key = automaticKey(novel: novel.id, site: site)
        if followsNew(novel: novel.id, site: site) { defaults.removeObject(forKey: key) }
        else { defaults.set(chapters.map(\.id), forKey: key) }
        objectWillChange.send()
    }
    func observedChapters(novel: Anime, chapters: [NovelChapter], site: LibSite) {
        guard !(site.isManga ? OfflineStore.manga : OfflineStore.shared).writeBlocked else { return }
        let key = automaticKey(novel: novel.id, site: site)
        guard let old = defaults.array(forKey: key) as? [Int], !chapters.isEmpty else { return }
        let known = Set(old)
        let fresh = chapters.filter { !known.contains($0.id) }
        guard !fresh.isEmpty else { return }
        enqueue(novel: novel, all: chapters, targets: fresh, site: site)
        defaults.set(Array(known.union(chapters.map(\.id))), forKey: key)
    }
    func prefetch(novel: Anime, chapters: [NovelChapter], index: Int, site: LibSite = .current) {
        let count = rule(novel: novel.id, site: site)
        let indices = DownloadQueuePolicy.nextIndices(after: index, count: count, total: chapters.count)
        guard !indices.isEmpty else { return }
        enqueue(novel: novel, all: chapters, targets: indices.map { chapters[$0] }.filter { !ReadStore.shared.isRead(site.isManga ? -novel.id : novel.id, $0.id) }, site: site)
    }

    /// Удаляет самые давние прочитанные главы, пока занято не больше target. Возвращает, получилось ли.
    private func purgeRead(target: Int) -> Bool {
        var list: [(OfflineStore, Int, Int, Date)] = []
        for st in [OfflineStore.shared, OfflineStore.manga] {
            for e in st.entries.values {
                let key = st === OfflineStore.manga ? -e.novel.id : e.novel.id
                for cid in e.files.keys where ReadStore.shared.isRead(key, cid) && !isProtected(store: st, novel: e.novel.id, chapter: cid) && ReadStore.shared.lastChapter(key) != cid {
                    list.append((st, e.novel.id, cid, e.updated))
                }
            }
        }
        list.sort { $0.3 < $1.3 }
        for (st, nid, cid, _) in list {
            if OfflineStore.usedBytes <= target { break }
            if !st.remove(novel: nid, chapter: cid) { return false }
        }
        return OfflineStore.usedBytes <= target
    }

    func enqueue(novel: Anime, all: [NovelChapter], targets: [NovelChapter], site: LibSite = .current, repair: Bool = false) {
        guard site.isBook, !deletingTitles.contains(where: { $0.matches(DownloadKey(site: site.key, title: novel.id, chapter: 0)) }) else { return }
        notice = nil
        let store = site.isManga ? OfflineStore.manga : OfflineStore.shared
        guard !store.writeBlocked else { notice = store.storageIssue; return }
        for c in targets {
            let key = DownloadKey(site: site.key, title: novel.id, chapter: c.id)
            if let i = jobs.firstIndex(where: { $0.id == key }) {
                if jobs[i].state == .failed {
                    jobs[i].state = .queued
                    jobs[i].error = nil
                }
                continue
            }
            guard repair || !store.isDownloaded(novel.id, c.id) else { continue }
            jobs.append(Job(novel: novel, chapters: all, chapter: c, siteKey: site.key, repair: repair))
            total += 1
        }
        persistQueue()
        startIfNeeded()
    }

    func cancelAll() {
        jobs.removeAll()
        total = 0
        done = 0
        persistQueue()
        worker?.cancel()
    }

    func syncActivity(force: Bool = false) {
        let running = !paused && canDownload && jobs.contains { $0.id == current && $0.state == .running }
        let status: String
        if paused { status = "На паузе" }
        else if !canDownload { status = Settings.bool("off.wifi", false) ? "Ожидаем Wi-Fi" : "Ожидаем сеть" }
        else if running { status = "Скачивается" }
        else if queuedCount > 0 { status = "В очереди" }
        else if jobs.contains(where: { $0.state == .paused }) { status = "На паузе" }
        else { status = "Есть ошибки" }
        DownloadLiveActivity.shared.sync(active: !jobs.isEmpty,
            done: done, total: total, pages: running ? progress.pageDone : 0,
            pageTotal: running ? progress.pageTotal : 0, status: status, force: force)
    }

    func refreshScheduling() {
        if !canDownload { interruptCurrent() }
        startIfNeeded()
        syncActivity(force: true)
    }

    private func startIfNeeded() {
        guard worker == nil, !paused, canDownload, jobs.contains(where: { $0.state == .queued }) else { return }
        worker = Task { [weak self] in await self?.run() }
    }

    private func run() async {
        let box = BackgroundBox()
        box.id = UIApplication.shared.beginBackgroundTask(withName: "hehe.download") { [weak self] in
            let id = box.id
            box.id = .invalid
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
            Task { @MainActor in self?.pauseAll() }
        }
        while !Task.isCancelled, !paused, canDownload,
              let job = jobs.first(where: { $0.state == .queued }) {
            let limit = OfflineStore.limitBytes
            if limit > 0 && OfflineStore.usedBytes >= limit,
               !(OfflineStore.purgeMode && purgeRead(target: Int(Double(limit) * 0.9))) {
                notice = "Достигнут лимит места (\(fmtBytes(limit))). Очередь сохранена."
                paused = true
                defaults.set(true, forKey: "off.queuePaused")
                break
            }
            current = job.id
            progress.reset()
            setState(job.id, .running)
            status = job.chapter.title
            syncActivity(force: true)
            do {
                try await RequestGate.inBackground { try await download(job) }
                try Task.checkCancellation()
                jobs.removeAll { $0.id == job.id }
                done += 1
                persistQueue()
            } catch {
                if jobs.first(where: { $0.id == job.id })?.state == .running {
                    setState(job.id, Task.isCancelled ? .queued : .failed,
                             error: Task.isCancelled ? nil : error.localizedDescription)
                }
            }
            current = nil
            status = ""
        }
        if box.id != .invalid { UIApplication.shared.endBackgroundTask(box.id); box.id = .invalid }
        current = nil
        worker = nil
        syncActivity(force: true)
        if jobs.isEmpty { total = 0; done = 0 }
        startIfNeeded()
    }

    /// Качает элементы с «скользящим окном»: как только одна загрузка закончилась, стартует следующая.
    nonisolated static func pool<T>(_ items: [T], width: Int, _ work: @escaping (T) async -> Int) async -> [Int] {
        await withTaskGroup(of: Int.self) { group -> [Int] in
            var out: [Int] = []
            var it = items.makeIterator()
            for _ in 0..<min(width, items.count) {
                if let x = it.next() { group.addTask { await work(x) } }
            }
            while let n = await group.next() {
                out.append(n)
                if Task.isCancelled { group.cancelAll(); continue }
                if let x = it.next() { group.addTask { await work(x) } }
            }
            return out
        }
    }

    nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpMaximumConnectionsPerHost = 12
        c.timeoutIntervalForRequest = 30
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    private var pageConcurrency: Int { max(1, min(6, defaults.object(forKey: "off.pageConcurrency") as? Int ?? 6)) }

    private func download(_ job: Job) async throws {
        try job.store.ensureWritable()
        guard let slug = job.novel.slugUrl else { throw APIError.badURL }
        let c = job.chapter
        var raw: Data?
        var lastError: Error = APIError.badURL
        for attempt in 0..<3 {
            do {
                raw = try await AnimelibAPI.shared.rawData(NovelService.chapterPath(slug: slug),
                                                           query: NovelService.chapterQuery(c), site: job.site, wifiOnly: Settings.bool("off.wifi", false))
                break
            } catch APIError.http(let code, let body) where code >= 500 {
                lastError = APIError.http(code, body)
                try await Task.sleep(nanoseconds: UInt64(3_000_000_000 * (attempt + 1)))
            }
        }
        guard let raw, let root = J.obj(raw) as? [String: Any],
              let d = root["data"] as? [String: Any] else { throw lastError }
        if job.store === OfflineStore.manga {
            try await downloadManga(job, raw: raw, data: d)
            return
        }
        let att = (d["attachments"] as? [[String: Any]]) ?? []
        let blocks = ReaderParser.parse(d["content"], attachments: att)
        if blocks.isEmpty {
            throw NSError(domain: "offline", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Текст главы пуст или недоступен"])
        }
        var urls: [URL] = []
        for b in blocks {
            if case .image(_, let u) = b, !urls.contains(u) { urls.append(u) }
        }
        let store = job.store
        let nid = job.novel.id
        try? FileManager.default.createDirectory(at: store.folder(nid), withIntermediateDirectories: true)
        let targets: [(URL, URL)] = urls.map { ($0, store.imageFile(novel: nid, chapter: c.id, url: $0)) }
        progress.reset(total: targets.count)
        let sizes = await DownloadManager.pool(targets, width: pageConcurrency) { t in
            let n = await DownloadManager.fetchImage(t.0, to: t.1)
            await MainActor.run { DownloadManager.shared.progress.completed(bytes: n); DownloadManager.shared.syncActivity() }
            return n
        }
        guard sizes.count == targets.count, !sizes.contains(0) else {
            throw NSError(domain: "offline", code: 4, userInfo: [NSLocalizedDescriptionKey: "Не все иллюстрации скачались"])
        }
        let imageBytes = sizes.reduce(0, +)
        if Task.isCancelled { throw CancellationError() }
        if let cover = job.novel.posterURL, store.coverURL(nid) == nil {
            _ = await DownloadManager.fetchImage(cover, to: store.coverFile(nid))
        }
        try Task.checkCancellation()
        try store.record(novel: job.novel, chapters: job.chapters, chapter: c, raw: raw, extraBytes: imageBytes)
    }

    /// Манга: все страницы главы кладём в файлы 〈глава〉_〈номер〉.img. Глава сохраняется, только если скачались все.
    private func downloadManga(_ job: Job, raw: Data, data d: [String: Any]) async throws {
        let c = job.chapter
        let bases = await MangaImageServers.shared.bases(site: job.site)
        let pages = MangaService.parse(d, bases: bases)
        if pages.isEmpty {
            throw NSError(domain: "offline", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "У главы нет страниц или она недоступна"])
        }
        let store = job.store
        let nid = job.novel.id
        try? FileManager.default.createDirectory(at: store.folder(nid), withIntermediateDirectories: true)
        var bytes = 0
        var failedPages = 0
        let targets: [([URL], URL)] = pages.map { ($0.urls, store.mangaPageFile(nid, c.id, $0.id)) }
        let titleText = c.title
        let totalPages = targets.count
        let referer = job.site.isManga ? job.site.referer : LibSite.manga.referer
        progress.reset(total: totalPages)
        status = "\(titleText) · 0/\(totalPages)"
        let sizes = await DownloadManager.pool(targets, width: min(pageConcurrency, expensive ? 4 : 6)) { t in
            let n = await DownloadManager.fetchMangaPage(t.0, to: t.1, referer: referer)
            await MainActor.run {
                let progress = DownloadManager.shared.progress
                progress.completed(bytes: n)
                progress.status = "\(titleText) · \(progress.pageDone)/\(totalPages)"
                DownloadManager.shared.syncActivity()
            }
            return n
        }
        if Task.isCancelled { throw CancellationError() }
        for n in sizes { if n == 0 { failedPages += 1 } else { bytes += n } }
        if failedPages > 0 {
            throw NSError(domain: "offline", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "Не скачалось страниц: \(failedPages). Попробуй ещё раз"])
        }
        if let cover = job.novel.posterURL, store.coverURL(nid) == nil {
            _ = await DownloadManager.fetchImage(cover, to: store.coverFile(nid))
        }
        try Task.checkCancellation()
        try store.record(novel: job.novel, chapters: job.chapters, chapter: c, raw: raw, extraBytes: bytes)
    }

    nonisolated static func validImageData(_ data: Data) -> Bool {
        guard !data.isEmpty, let image = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(image) > 0 && CGImageSourceGetStatus(image) == .statusComplete
    }

    nonisolated static func validImageBytes(_ file: URL) -> Int? {
        guard let data = try? Data(contentsOf: file), validImageData(data) else { return nil }
        return data.count
    }

    nonisolated static func fetchMangaPage(_ urls: [URL], to file: URL, referer: String) async -> Int {
        if let size = validImageBytes(file) { return size }
        guard !Task.isCancelled else { return 0 }
        let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        for round in 0..<2 {
            for u in urls {
                guard !Task.isCancelled else { return 0 }
                var req = URLRequest(url: u)
                req.allowsCellularAccess = !Settings.bool("off.wifi", false)
                req.timeoutInterval = 20
                req.setValue(referer, forHTTPHeaderField: "Referer")
                req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
                req.setValue(agent, forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await RequestGate.engine.data(for: req, session: DownloadManager.session, background: true) {
                    if (resp as? HTTPURLResponse)?.statusCode == 429 { return 0 }
                    if let code = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(code),
                   validImageData(data) {
                    guard !Task.isCancelled else { return 0 }
                    do {
                        try data.write(to: file, options: .atomic)
                        return data.count
                    } catch { return 0 }
                    }
                }
            }
            if round == 0 { try? await Task.sleep(nanoseconds: 700_000_000) }
        }
        return 0
    }

    nonisolated static func fetchImage(_ url: URL, to file: URL) async -> Int {
        if let size = validImageBytes(file) { return size }
        guard !Task.isCancelled else { return 0 }
        for attempt in 0..<3 {
            guard !Task.isCancelled else { return 0 }
            var req = URLRequest(url: url)
            req.allowsCellularAccess = !Settings.bool("off.wifi", false)
            req.timeoutInterval = 30
            req.setValue("https://ranobelib.me/", forHTTPHeaderField: "Referer")
            if let (data, resp) = try? await RequestGate.engine.data(for: req, session: DownloadManager.session, background: true) {
                if (resp as? HTTPURLResponse)?.statusCode == 429 { return 0 }
                if (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
               validImageData(data) {
                guard !Task.isCancelled else { return 0 }
                do {
                    try data.write(to: file, options: .atomic)
                    return data.count
                } catch { return 0 }
                }
            }
            try? await Task.sleep(nanoseconds: UInt64(600_000_000 * (attempt + 1)))
        }
        return 0
    }
}

struct ChapterDownloadButton: View {
    let novel: Anime
    let chapters: [NovelChapter]
    let chapter: NovelChapter
    @ObservedObject private var store = OfflineStore.current
    @ObservedObject private var dl = DownloadManager.shared

    var body: some View {
        let saved = store.isDownloaded(novel.id, chapter.id)
        let job = dl.job(novel: novel.id, chapter: chapter.id)
        let queued = job != nil
        Button {
            if let job {
                switch job.state {
                case .running, .queued: dl.pause(job.id)
                case .paused, .failed: dl.resume(job.id)
                }
            }
            else if !saved { dl.enqueue(novel: novel, all: chapters, targets: [chapter]) }
        } label: {
            Group {
                if saved {
                    Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.green)
                } else if queued {
                    if job?.state == .running { ProgressView() }
                    else if job?.state == .paused { Image(systemName: "pause.circle").foregroundStyle(.secondary) }
                    else if job?.state == .failed { Image(systemName: "exclamationmark.circle").foregroundStyle(.orange) }
                    else { Image(systemName: "clock").foregroundStyle(.secondary) }
                } else {
                    Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
                }
            }
            .font(.title3)
            .frame(width: 34, height: 34)
        }
        .buttonStyle(.pressable)
    }
}

enum OfflineRoute: Hashable {
    case library
    case downloads
    case title(Int)
}

struct OfflineLibraryView: View {
    @ObservedObject var store: OfflineStore

    var body: some View {
        SavedDownloadsView(scope: store === OfflineStore.manga ? .manga : .ranobe)
    }
}

// MARK: - Ранобэ: экран тайтла
@MainActor
final class NovelDetailViewModel: ObservableObject {
    @Published var anime: Anime
    @Published var chapters: [NovelChapter] = []
    @Published var isLoading = true
    @Published var error: String?
    @Published var offline = false

    init(anime: Anime) { self.anime = anime }

    func load() async {
        isLoading = true
        error = nil
        guard let slug = anime.slugUrl else {
            let saved = OfflineStore.current.savedChapters(anime.id)
            chapters = saved
            offline = !saved.isEmpty
            error = saved.isEmpty ? "У тайтла нет адреса" : nil
            isLoading = false
            return
        }
        async let d = AnimelibAPI.shared.details(slug: slug)
        async let c = NovelService.chapters(slug: slug)
        if let full = try? await d { anime = full }
        do {
            let list = try await c
            chapters = list
            offline = false
            OfflineStore.current.refresh(novel: anime, chapters: list)
            DownloadManager.shared.observedChapters(novel: anime, chapters: list, site: .current)
        } catch {
            let saved = OfflineStore.current.savedChapters(anime.id)
            if saved.isEmpty {
                self.error = error.localizedDescription
            } else {
                chapters = saved
                offline = true
            }
        }
        isLoading = false
    }

    var volumeGroups: [(volume: String, indices: [Int])] {
        var order: [String] = []
        var map: [String: [Int]] = [:]
        for (i, c) in chapters.enumerated() {
            if map[c.volume] == nil { order.append(c.volume) }
            map[c.volume, default: []].append(i)
        }
        return order.map { ($0, map[$0] ?? []) }
    }
}

struct ReaderStart: Identifiable {
    let id: Int
}

/// Плашка загрузки: закреплена внизу экрана, поэтому не двигает список глав при появлении и исчезновении.
struct DownloadBannerView: View {
    @ObservedObject var dl: DownloadManager
    @ObservedObject var progress: DownloadProgress

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
            Text("Загрузка: \(dl.done) из \(dl.total)" + (progress.status.isEmpty ? "" : " · " + progress.status))
                .font(.caption)
                .lineLimit(1)
            Spacer()
            Button(dl.paused ? "Продолжить" : "Пауза") { if dl.paused { dl.resumeAll() } else { dl.pauseAll() } }
                .font(.caption.bold())
        }
        .padding(12)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 0.5))
        .padding(.horizontal, 16).padding(.bottom, 8)
    }
}

struct NovelDetailView: View {
    @StateObject private var vm: NovelDetailViewModel
    @ObservedObject private var read = ReadStore.shared
    @ObservedObject private var favorites = FavoritesStore.current
    @State private var expanded = false
    @State private var reversed = false
    @State private var chapterQuery = ""
    @State private var collapsedVolumes: Set<String> = []
    @State private var reader: ReaderStart?
    @State private var showComments = false
    @State private var showBookmark = false
    @ObservedObject private var store = OfflineStore.current
    @ObservedObject private var dl = DownloadManager.shared
    @State private var confirmRemove = false
    @State private var showEstimate = false
    @State private var estimateMsg = ""
    @State private var estimateIdx: [Int] = []
    private var isManga: Bool { LibSite.current.isManga }
    private let autoContinue: Bool
    @State private var didAutoContinue = false

    init(novel: Novel, autoContinue: Bool = false) {
        _vm = StateObject(wrappedValue: NovelDetailViewModel(anime: novel.anime))
        self.autoContinue = autoContinue
    }

    private var backdrop: some View {
        ZStack {
            Theme.base
            BlurredCover(url: vm.anime.imageURL, radius: 16).opacity(0.55)
            CoverTintLayer(url: vm.anime.imageURL, strength: 0.4)
            LinearGradient(colors: [.clear, Theme.base.opacity(0.85), Theme.base], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    private var resumePctText: String {
        if let rp = ReadPosStore.shared.get(vm.anime.readKey), rp.pct > 0,
           vm.chapters.indices.contains(resumeIndex), vm.chapters[resumeIndex].id == rp.c {
            return " · \(rp.pct)%"
        }
        return ""
    }

    private var resumeIndex: Int {
        if let last = read.lastChapter(vm.anime.readKey),
           let i = vm.chapters.firstIndex(where: { $0.id == last }) { return i }
        return 0
    }

    private func doQueue(_ idx: [Int]) {
        dl.enqueue(novel: vm.anime, all: vm.chapters, targets: idx.map { vm.chapters[$0] })
    }

    private func queue(_ idx: [Int]) {
        let todo = idx.filter { !store.isDownloaded(vm.anime.id, vm.chapters[$0].id) }
        guard !todo.isEmpty else { return }
        let avg = store.avgChapterBytes ?? (isManga ? 20_000_000 : 800_000)
        let est = avg * todo.count
        let used = OfflineStore.usedBytes
        let limit = OfflineStore.limitBytes
        let over = limit > 0 && used + est > limit
        if over || todo.count >= 10 {
            var m = "Примерно \(fmtBytes(est))"
            m += store.avgChapterBytes == nil ? " (грубая оценка, пока нет скачанных глав). " : " (по среднему размеру ваших глав). "
            m += "Сейчас занято \(fmtBytes(used))" + (limit > 0 ? " из \(fmtBytes(limit))." : ".")
            if over { m += OfflineStore.purgeMode ? " Лимит превышен: удалю самые старые прочитанные главы." : " Лимит будет превышен, скачивание остановится на нём." }
            estimateMsg = m
            estimateIdx = todo
            showEstimate = true
        } else {
            doQueue(todo)
        }
    }

    private func nextIndices(_ n: Int) -> [Int] {
        let start = read.lastChapter(vm.anime.readKey) == nil ? 0 : resumeIndex
        return Array(vm.chapters.indices.dropFirst(start).prefix(n))
    }

    private var downloadMenu: some View {
        Menu {
            Button { queue(Array(vm.chapters.indices)) } label: {
                Label("Скачать все главы", systemImage: "arrow.down.circle")
            }
            Button {
                queue(vm.chapters.indices.filter { !read.isRead(vm.anime.readKey, vm.chapters[$0].id) })
            } label: {
                Label("Скачать непрочитанные", systemImage: "book.closed")
            }
            Menu {
                ForEach([5, 10, 25, 50], id: \.self) { n in
                    Button("\(n) глав") { queue(nextIndices(n)) }
                }
            } label: {
                Label("Следующие главы…", systemImage: "forward.end")
            }
            Button {
                dl.toggleNew(novel: vm.anime, chapters: vm.chapters, site: .current)
            } label: {
                Label(dl.followsNew(novel: vm.anime.id, site: .current) ? "Новые главы: автозагрузка включена" : "Автозагрузка новых глав", systemImage: dl.followsNew(novel: vm.anime.id, site: .current) ? "checkmark.circle" : "arrow.clockwise")
            }
            Menu {
                ForEach([0, 3, 5, 10, 20], id: \.self) { count in
                    Button {
                        dl.setRule(novel: vm.anime.id, site: .current, count: count)
                    } label: {
                        let label = count == 0 ? "Выключено" : "\(count) глав"
                        if dl.rule(novel: vm.anime.id, site: .current) == count {
                            Label(label, systemImage: "checkmark")
                        } else { Text(label) }
                    }
                }
            } label: { Label("Запас глав при чтении", systemImage: "arrow.down.to.line") }
            Menu {
                ForEach([10, 25, 50], id: \.self) { count in
                    Button("\(count) непрочитанных глав") {
                        queue(Array(vm.chapters.indices.filter { !read.isRead(vm.anime.readKey, vm.chapters[$0].id) && !store.isDownloaded(vm.anime.id, vm.chapters[$0].id) }.prefix(count)))
                    }
                }
            } label: { Label("Подготовить к поездке", systemImage: "airplane") }
            if store.downloadedCount(vm.anime.id) > 0 {
                Divider()
                Button(role: .destructive) { confirmRemove = true } label: {
                    Label("Удалить загруженные", systemImage: "trash")
                }
            }
        } label: {
            let n = store.downloadedCount(vm.anime.id)
            Label(n > 0 ? "Скачано: \(n)" : "Скачать", systemImage: "arrow.down.circle")
                .font(.footnote)
        }
    }

    @ViewBuilder
    private func volumeButton(_ idx: [Int]) -> some View {
        let all = idx.allSatisfy { store.isDownloaded(vm.anime.id, vm.chapters[$0].id) }
        if all {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green).font(.footnote)
        } else {
            Button { queue(idx) } label: {
                Label("Скачать том", systemImage: "arrow.down.circle").font(.caption)
            }
            .buttonStyle(.pressable)
            .foregroundStyle(Theme.accent)
        }
    }

    private var novelPills: [(String, String)] {
        var p: [(String, String)] = []
        if let r = vm.anime.rateAvg { p.append(("star.fill", r)) }
        if let s = vm.anime.status?.title, !s.isEmpty { p.append(("dot.radiowaves.left.and.right", s)) }
        if let t = vm.anime.type?.title, !t.isEmpty { p.append(("book", t)) }
        if let a = vm.anime.ageRestriction?.title, !a.isEmpty { p.append(("exclamationmark.shield", a)) }
        if !vm.chapters.isEmpty { p.append(("list.bullet", "\(vm.chapters.count) гл.")) }
        if let last = vm.chapters.compactMap({ $0.date }).max() { p.append(("clock", ChapterAge.ago(last))) }
        return p
    }

    private func row(_ i: Int) -> some View {
        let c = vm.chapters[i]
        let isRead = read.isRead(vm.anime.readKey, c.id)
        let saved = store.isDownloaded(vm.anime.id, c.id)
        let current = read.lastChapter(vm.anime.readKey) == c.id
        return HStack(spacing: 8) {
            Button { reader = ReaderStart(id: i) } label: {
                HStack(spacing: 12) {
                    Text(c.number)
                        .font(.footnote.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(isRead ? Color.secondary : Color.primary)
                        .frame(width: 46, height: 46)
                        .background(isRead ? Color.gray.opacity(0.22) : Theme.accent.opacity(0.28), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(c.name.isEmpty ? "Глава \(c.number)" : c.name)
                            .font(.subheadline)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if current {
                            Text("Текущая глава" + resumePctText).font(.caption).foregroundStyle(Theme.accent)
                        }
                        if let f = dl.job(novel: vm.anime.id, chapter: c.id)?.error {
                            Text(f).font(.caption2).foregroundStyle(Color.orange).lineLimit(1)
                        } else if let dt = c.date {
                            Text((isRead ? "Прочитано · " : "") + ChapterAge.full(dt))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        } else if isRead {
                            Text("Прочитано").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(isRead ? Color.secondary : Color.primary)
                    Spacer()
                    Image(systemName: isRead ? "checkmark.circle.fill" : "book.fill")
                        .foregroundStyle(isRead ? Color.gray : Theme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            if !vm.offline { ChapterDownloadButton(novel: vm.anime, chapters: vm.chapters, chapter: c) }
        }
        .padding(8)
        .background(current ? Theme.accent.opacity(0.12) : Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(current ? Theme.accent.opacity(0.5) : Color.white.opacity(0.06), lineWidth: 0.5))
        .contextMenu {
            if saved {
                Button(role: .destructive) { store.remove(novel: vm.anime.id, chapter: c.id) } label: {
                    Label("Удалить загрузку", systemImage: "trash")
                }
            } else {
                Button { queue([i]) } label: { Label("Скачать главу", systemImage: "arrow.down.circle") }
            }
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TitleHero(cover: vm.anime.largeImageURL ?? vm.anime.imageURL, title: vm.anime.displayTitle,
                          subtitle: (vm.anime.name != nil && vm.anime.name != vm.anime.displayTitle) ? vm.anime.name : nil,
                          pills: novelPills,
                          alternateCovers: vm.anime.fullSizeCoverURLs)

                if !vm.chapters.isEmpty {
                    PrimaryActionButton(icon: "book.fill",
                                        title: read.lastChapter(vm.anime.readKey) == nil
                                            ? "Начать читать"
                                            : "Продолжить: Глава \(vm.chapters[resumeIndex].number)" + resumePctText) {
                        reader = ReaderStart(id: resumeIndex)
                    }
                }

                if !(vm.anime.genres ?? []).isEmpty || !(vm.anime.tags ?? []).isEmpty {
                    GenreStrip(genres: vm.anime.genres ?? [], tags: vm.anime.tags ?? [])
                }

                if let s = vm.anime.summary, !s.isEmpty { SummaryCard(text: s, expanded: $expanded) }

                TitleActionsRow(anime: vm.anime) { showComments = true }

                HStack {
                    Text("Главы").font(.title2.bold())
                    Spacer()
                    if !vm.offline && !vm.chapters.isEmpty { downloadMenu }
                    if vm.chapters.count > 1 {
                        Button { withAnimation { reversed.toggle() } } label: {
                            Label(reversed ? "Сначала новые" : "Сначала старые", systemImage: "arrow.up.arrow.down")
                                .font(.footnote)
                        }
                        .padding(.leading, 6)
                    }
                }
                if !vm.chapters.isEmpty {
                    SearchBar(text: $chapterQuery) {}
                    if read.lastChapter(vm.anime.readKey) != nil {
                        Button {
                            chapterQuery = ""
                            collapsedVolumes.removeAll()
                            let target = resumeIndex
                            DispatchQueue.main.async {
                                withAnimation { proxy.scrollTo(target, anchor: .center) }
                            }
                        } label: {
                            Label("К текущей главе", systemImage: "arrow.down.to.line")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                }
                if let n = dl.notice {
                    Text(n).font(.footnote).foregroundStyle(Color.orange)
                }
                if vm.offline {
                    Text("Нет сети: показаны только скачанные главы.")
                        .font(.footnote).foregroundStyle(Color.orange)
                }
                if vm.isLoading { ProgressView() }
                if let e = vm.error { Text(e).foregroundStyle(.red).font(.footnote) }
                if !vm.isLoading && vm.chapters.isEmpty && vm.error == nil {
                    Text("Глав пока нет").foregroundStyle(.secondary)
                }
                LazyVStack(alignment: .leading, spacing: 8) {
                    let groups = reversed ? Array(vm.volumeGroups.reversed()) : vm.volumeGroups
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                        let key = String(describing: g.volume)
                        let term = chapterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        let indices = (reversed ? Array(g.indices.reversed()) : g.indices).filter { i in
                            term.isEmpty || vm.chapters[i].number.localizedStandardContains(term) || vm.chapters[i].name.localizedStandardContains(term)
                        }
                        if !indices.isEmpty {
                            HStack {
                                Button {
                                    if collapsedVolumes.contains(key) { collapsedVolumes.remove(key) }
                                    else { collapsedVolumes.insert(key) }
                                } label: {
                                    Label("Том \(g.volume)", systemImage: collapsedVolumes.contains(key) && term.isEmpty ? "chevron.right" : "chevron.down")
                                        .font(.footnote.weight(.bold))
                                        .padding(.horizontal, 12).padding(.vertical, 8)
                                        .glassCapsule()
                                }
                                Spacer()
                                if !vm.offline { volumeButton(g.indices) }
                            }
                            .padding(.top, 8)
                            if !collapsedVolumes.contains(key) || !term.isEmpty {
                                ForEach(indices, id: \.self) { i in
                                    row(i).id(i)
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        }
        .background(backdrop)
        .safeAreaInset(edge: .bottom) {
            if dl.total > 0 { DownloadBannerView(dl: dl, progress: dl.progress) }
        }
        .navigationTitle(vm.anime.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationDestination(for: AuthorRef.self) { AuthorView(author: $0) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let u = titleURL(vm.anime) {
                    Link(destination: u) { Image(systemName: "safari") }
                    ShareLink(item: u) { Image(systemName: "square.and.arrow.up") }
                }
                Button { showBookmark = true } label: { Image(systemName: "bookmark") }
                    .accessibilityLabel("Статус в библиотеке")
                Button { favorites.toggle(vm.anime) } label: {
                    Image(systemName: favorites.contains(vm.anime) ? "heart.fill" : "heart")
                        .foregroundStyle(favorites.contains(vm.anime) ? Color.pink : Color.primary)
                }
            }
        }
        .task {
            await vm.load()
            if autoContinue, !didAutoContinue, !vm.chapters.isEmpty {
                didAutoContinue = true
                reader = ReaderStart(id: resumeIndex)
            }
        }
        .sheet(isPresented: $showComments) { CommentsView(anime: vm.anime) }
        .sheet(isPresented: $showBookmark) { BookmarkSheet(anime: vm.anime) }
        .confirmationDialog("Скачать \(estimateIdx.count) гл.?", isPresented: $showEstimate, titleVisibility: .visible) {
            Button("Скачать") { doQueue(estimateIdx) }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text(estimateMsg)
        }
        .confirmationDialog("Удалить загруженные главы этого тайтла?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                if store.remove(novel: vm.anime.id) && vm.offline { vm.chapters = [] }
            }
        }
        .fullScreenCover(item: $reader) { r in
            if isManga {
                MangaReaderView(novel: vm.anime, chapters: vm.chapters, start: r.id, offlineOnly: vm.offline)
            } else {
                NovelReaderView(novel: vm.anime, chapters: vm.chapters, start: r.id, offlineOnly: vm.offline)
            }
        }
    }
}

// MARK: - Манга: страницы и читалка
struct MangaPage: Identifiable, Hashable {
    let id: Int
    let urls: [URL]
    let width: CGFloat
    let height: CGFloat
    var sourcePage: Int? = nil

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
        if path.hasPrefix("http") { return nil }
        return URL(string: base + (path.hasPrefix("/") ? path : "/" + path))
    }

    static func resolve(_ path: String, base: String) -> URL? {
        // Путь страницы приходит как «//manga/…»: это часть адреса на сервере картинок, а не хост.
        if path.hasPrefix("http") { return URL(string: path) }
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
    static func localPages(novel: Int, chapter: Int) -> [MangaPage]? {
        let store = OfflineStore.manga
        guard store.isDownloaded(novel, chapter),
              let data = try? Data(contentsOf: store.chapterFile(novel, chapter)),
              let root = J.obj(data) as? [String: Any],
              let d = root["data"] as? [String: Any] else { return nil }
        let parsed = parse(d, bases: ["https://img3.cdnlibs.org"])
        guard !parsed.isEmpty else { return nil }
        var out: [MangaPage] = []
        for page in parsed {
            let f = store.mangaPageFile(novel, chapter, page.id)
            guard OfflineChapterPolicy.hasLocalFile(f) else { return nil }
            out.append(MangaPage(id: page.id, urls: [f], width: page.width, height: page.height, sourcePage: page.sourcePage))
        }
        return out
    }

    static func pages(slug: String, chapter c: NovelChapter, novelID: Int? = nil) async throws -> [MangaPage] {
        if let n = novelID, let local = await localPages(novel: n, chapter: c.id) { return local }
        let data = try await AnimelibAPI.shared.rawData(NovelService.chapterPath(slug: slug),
                                                        query: NovelService.chapterQuery(c))
        guard let root = J.obj(data) as? [String: Any],
              let d = root["data"] as? [String: Any] else { throw APIError.badURL }
        let bases = await MangaImageServers.shared.bases()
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

struct MangaPageView: View {
    let page: MangaPage
    var vertical = false
    var dim: CGFloat = 1
    var autoBG = false
    let onTap: (CGFloat) -> Void
    var onRatio: ((CGFloat) -> Void)? = nil
    var options = MangaReaderOptions()
    var onZoom: (() -> Void)? = nil
    var onPagingBlocked: ((Bool) -> Void)? = nil
    var onBookImageSize: ((CGSize) -> Void)? = nil
    @State private var cropped: UIImage?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var note = ""
    @State private var attempt = 0
    @State private var scale: CGFloat = 1
    @State private var base: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var bg: Color?

    /// Белое или чёрное поле по краям самой страницы.
    nonisolated static func edgeColor(_ img: UIImage) -> Color? {
        guard let cg = img.cgImage else { return nil }
        let n = 24
        var px = [UInt8](repeating: 0, count: n * n * 4)
        var ok = false
        px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8,
                                      bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            ok = true
        }
        guard ok else { return nil }
        var sum = 0.0
        var cnt = 0.0
        for y in 0..<n {
            for x in 0..<n where x < 2 || y < 2 || x >= n - 2 || y >= n - 2 {
                let i = (y * n + x) * 4
                sum += 0.299 * Double(px[i]) + 0.587 * Double(px[i + 1]) + 0.114 * Double(px[i + 2])
                cnt += 1
            }
        }
        return sum / max(cnt, 1) / 255 > 0.5 ? Color.white : Color.black
    }

    private func resetZoom() {
        scale = 1; base = 1; offset = .zero; lastOffset = .zero
    }

    var body: some View {
        Group {
            if vertical {
                flow
            } else {
                GeometryReader { geo in content(geo.size) }
            }
        }
        .background(autoBG ? (bg ?? Color.clear) : Color.clear)
        .task(id: "\(page.url.absoluteString)-\(page.id)-\(attempt)") { await load() }
        .task(id: autoBG) {
            if autoBG, let image { await updateBackground(for: image) }
        }
        .task(id: options.crop) {
            if options.crop, !vertical, let image { await updateCrop(for: image) }
            else { cropped = nil }
        }
    }

    /// The strip's only pan is the collection view. Double-tap opens an isolated
    /// zoom view, so zooming cannot compete with the outer vertical scroll.
    @ViewBuilder
    private var flow: some View {
        if let image {
            let picture = Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity).contentShape(Rectangle())
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onTap(0.5) }
            if options.doubleTap, let onZoom {
                picture.gesture(TapGesture(count: 2).exclusively(before: TapGesture()).onEnded { value in
                    switch value {
                    case .first: onZoom()
                    case .second: onTap(0.5)
                    }
                })
                .accessibilityAction(named: Text("Увеличить")) { onZoom() }
            } else {
                picture.onTapGesture { onTap(0.5) }
            }
        } else if failed {
            Button { failed = false; attempt += 1 } label: {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise").font(.title3)
                    Text("Страница \(page.id + 1) не загрузилась. Нажми, чтобы повторить.")
                        .font(.footnote).multilineTextAlignment(.center)
                    if !note.isEmpty {
                        Text(note).font(.caption2).opacity(0.6).multilineTextAlignment(.center)
                    }
                }
                .foregroundStyle(.white.opacity(0.8))
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: 200)
            }
        } else {
            ZStack {
                Color.white.opacity(0.04)
                ProgressView().tint(.white)
            }
            .aspectRatio(page.ratio > 0 ? 1 / page.ratio : 0.7, contentMode: .fit)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func content(_ size: CGSize) -> some View {
        if let image = image ?? ReaderPageCache.cachedImage(page) {
            let displayed = options.crop ? (cropped ?? image) : image
            ZoomableImageView(image: displayed, dim: dim, onTap: onTap, options: options, onPagingBlocked: onPagingBlocked, readerPageLabel: "Страница \(page.commentPage)")
                .frame(width: size.width, height: size.height)
                .onAppear { onBookImageSize?(displayed.size) }
                .onChange(of: displayed.size) { onBookImageSize?($0) }
        } else if failed {
            Button { failed = false; attempt += 1 } label: {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.clockwise").font(.title2)
                    Text("Страница \(page.id + 1) не загрузилась. Нажми, чтобы повторить.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                    if !note.isEmpty {
                        Text(note).font(.caption2).opacity(0.6).multilineTextAlignment(.center)
                    }
                }
                .foregroundStyle(.white.opacity(0.8))
                .padding(24)
                .frame(width: size.width, height: size.height)
            }
        } else {
            ProgressView().tint(.white).frame(width: size.width, height: size.height)
        }
    }

    private func load() async {
        let span = ReaderDiagnostics.begin("PageViewLoad")
        defer { ReaderDiagnostics.end("PageViewLoad", span) }
        guard !Task.isCancelled else { return }
        let prepared = vertical ? nil : ReaderPageCache.cachedImage(page)
        if image !== prepared || prepared == nil {
            cropped = nil
            bg = nil
        }
        image = prepared
        if prepared == nil { onPagingBlocked?(false) }
        failed = false
        note = ""
        let result = await MangaImageStore.shared.result(for: page)
        if let img = result.image {
            guard !Task.isCancelled else { return }
            image = img
            ReaderDiagnostics.event("PageImageAssigned")
            if img.size.width > 0 { onRatio?(img.size.height / img.size.width) }
            // Цвет полей считается в фоне: для длинной страницы это заметная работа.
            if autoBG { await updateBackground(for: img) }
            if options.crop && !vertical { await updateCrop(for: img) }
            return
        }
        if Task.isCancelled { return }
        note = result.note
        failed = true
    }

    private func updateCrop(for img: UIImage) async {
        let result = await Task.detached(priority: .utility) { MangaPageCrop.crop(img) }.value
        guard !Task.isCancelled, image === img else { return }
        cropped = result
    }

    private func updateBackground(for img: UIImage) async {
        let color = await Task.detached(priority: .utility) { MangaPageView.edgeColor(img) }.value
        guard !Task.isCancelled, image === img else { return }
        bg = color
    }
}

/// Страница манги с настоящим зумом: щипок приближает к точке между пальцами, палец двигает приближенную страницу
/// по всем краям, двойное касание приближает к месту касания и возвращает обратно.
final class FitScrollView: UIScrollView {
    let imageView = UIImageView()
    private var lastSize: CGSize = .zero
    private weak var lastImage: UIImage?
    var initialZoom: CGFloat?
    var onPagingBlocked: ((Bool) -> Void)?
    private var lastPagingBlock: Bool?
    var zoomGestureActive = false
    var onAccessibleTap: (() -> Void)?

    var pagingBlocked: Bool {
        ReaderGesturePolicy.blocksPaging(zoom: zoomScale, minimum: minimumZoomScale,
                                         zooming: zoomGestureActive || isZooming,
                                         content: contentSize, viewport: bounds.size)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            guard ReaderGesturePolicy.imageOwnsPan(velocity: panGestureRecognizer.velocity(in: self),
                    zoom: zoomScale, minimum: minimumZoomScale, zooming: zoomGestureActive || isZooming,
                    content: contentSize, viewport: bounds.size) else { return false }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    override func accessibilityActivate() -> Bool {
        guard let onAccessibleTap else { return super.accessibilityActivate() }
        onAccessibleTap()
        return true
    }

    func reservePagingForZoom() {
        guard onPagingBlocked != nil, lastPagingBlock != true else { return }
        lastPagingBlock = true
        onPagingBlocked?(true)
    }

    func reportPagingBlock() {
        guard onPagingBlocked != nil, bounds.width > 1 else { return }
        let blocked = pagingBlocked
        guard lastPagingBlock != blocked else { return }
        lastPagingBlock = blocked
        onPagingBlocked?(blocked)
    }
    var fitMode = "screen" {
        didSet { if oldValue != fitMode { lastSize = .zero; setNeedsLayout() } }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let img = imageView.image, bounds.width > 1, bounds.height > 1,
              img.size.width > 0, img.size.height > 0 else { return }
        let relayout = bounds.size != lastSize || lastImage !== img
        if relayout {
            lastSize = bounds.size
            lastImage = img
            zoomScale = 1
            let wr = bounds.width / img.size.width, hr = bounds.height / img.size.height
            let r: CGFloat
            switch fitMode {
            case "width": r = wr
            case "height": r = hr
            case "original": r = 1 / max(window?.screen.scale ?? 1, 1)
            default: r = min(wr, hr)
            }
            let fit = CGSize(width: img.size.width * r, height: img.size.height * r)
            imageView.frame = CGRect(origin: .zero, size: fit)
            contentSize = fit
        }
        let ix = max((bounds.width - contentSize.width) / 2, 0)
        let iy = max((bounds.height - contentSize.height) / 2, 0)
        let inset = UIEdgeInsets(top: iy, left: ix, bottom: iy, right: ix)
        if contentInset != inset { contentInset = inset }
        if relayout {
            contentOffset = CGPoint(x: -ix, y: -iy)
            if let initialZoom {
                self.initialZoom = nil
                let z = min(max(initialZoom, minimumZoomScale), maximumZoomScale)
                setZoomScale(z, animated: false)
                contentOffset = CGPoint(x: max(0, (contentSize.width - bounds.width) / 2), y: 0)
            }
        }
        reportPagingBlock()
    }
}

struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    var dim: CGFloat = 1
    let onTap: (CGFloat) -> Void
    var options = MangaReaderOptions()
    var startZoom = false
    var onPagingBlocked: ((Bool) -> Void)? = nil
    var readerPageLabel: String? = nil

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var onTap: ((CGFloat) -> Void)?
        var doubleTap: UITapGestureRecognizer?
        var zoomTarget: CGFloat = 2.6
        var reduceMotion = false

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? FitScrollView)?.imageView }
        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollView.setNeedsLayout()
            (scrollView as? FitScrollView)?.reportPagingBlock()
        }
        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            guard let s = scrollView as? FitScrollView else { return }
            s.zoomGestureActive = true
            s.reportPagingBlock()
        }
        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            guard let s = scrollView as? FitScrollView else { return }
            s.zoomGestureActive = false
            s.reportPagingBlock()
            s.setNeedsLayout()
        }

        @objc func single(_ g: UITapGestureRecognizer) {
            guard let s = g.view as? FitScrollView,
                  !s.isDragging, !s.isDecelerating, !s.zoomGestureActive, !s.isZooming else { return }
            let x = (g.location(in: s).x - s.contentOffset.x) / max(s.bounds.width, 1)
            onTap?(ReaderGesturePolicy.tapX(x, blocksPaging: s.pagingBlocked))
        }

        @objc func double(_ g: UITapGestureRecognizer) {
            guard let s = g.view as? FitScrollView, !s.isDragging, !s.isDecelerating,
                  !s.zoomGestureActive, !s.isZooming else { return }
            toggleZoom(s, at: g.location(in: s.imageView))
        }

        func toggleZoom(_ s: FitScrollView, at point: CGPoint) {
            guard s.imageView.image != nil, s.bounds.width > 1, s.bounds.height > 1 else { return }
            if s.zoomScale > s.minimumZoomScale + 0.05 {
                s.setZoomScale(s.minimumZoomScale, animated: !reduceMotion)
            } else {
                let target = zoomTarget
                let p = CGPoint(x: min(max(0, point.x), s.imageView.bounds.width),
                                y: min(max(0, point.y), s.imageView.bounds.height))
                // Reserve the page recognizer before the first animated zoom frame.
                s.reservePagingForZoom()
                let w = s.bounds.width / target
                let h = s.bounds.height / target
                s.zoom(to: CGRect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h), animated: !reduceMotion)
            }
        }
    }

    func makeUIView(context: Context) -> FitScrollView {
        let s = FitScrollView()
        s.delegate = context.coordinator
        s.minimumZoomScale = 1
        s.maximumZoomScale = 5
        if startZoom { s.initialZoom = options.zoom }
        s.bouncesZoom = true
        s.showsVerticalScrollIndicator = false
        s.showsHorizontalScrollIndicator = false
        s.contentInsetAdjustmentBehavior = .never
        s.decelerationRate = .fast
        s.backgroundColor = .clear
        s.imageView.contentMode = .scaleToFill
        s.addSubview(s.imageView)
        let dbl = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.double(_:)))
        dbl.numberOfTapsRequired = 2
        context.coordinator.doubleTap = dbl
        let one = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.single(_:)))
        one.require(toFail: dbl)
        s.addGestureRecognizer(dbl)
        s.addGestureRecognizer(one)
        return s
    }

    func updateUIView(_ s: FitScrollView, context: Context) {
        context.coordinator.onTap = onTap
        context.coordinator.doubleTap?.isEnabled = options.doubleTap
        context.coordinator.zoomTarget = options.zoom
        context.coordinator.reduceMotion = UIAccessibility.isReduceMotionEnabled
        s.onPagingBlocked = onPagingBlocked
        s.fitMode = options.fit
        if s.imageView.image !== image {
            s.imageView.image = image
            s.setNeedsLayout()
        }
        s.imageView.alpha = dim
        s.isAccessibilityElement = true
        s.accessibilityLabel = readerPageLabel ?? "Изображение"
        s.accessibilityTraits = readerPageLabel == nil ? [.image] : [.image, .button]
        s.accessibilityHint = readerPageLabel == nil ? nil : "Показать или скрыть меню"
        s.onAccessibleTap = readerPageLabel == nil ? nil : { [weak coordinator = context.coordinator] in coordinator?.onTap?(0.5) }
        s.accessibilityCustomActions = options.doubleTap ? [
            UIAccessibilityCustomAction(name: "Увеличить или вернуть масштаб") { [weak s, weak coordinator = context.coordinator] _ in
                guard let s, let coordinator else { return false }
                let center = s.convert(CGPoint(x: s.bounds.midX, y: s.bounds.midY), to: s.imageView)
                coordinator.toggleZoom(s, at: center)
                return true
            }
        ] : nil
    }
}

/// Комментарии глав, загруженные заранее: открываются мгновенно, без ожидания сети.
@MainActor
final class ChapterCommentsCache {
    private var vms: [Int: CommentsViewModel] = [:]

    func vm(_ chapter: NovelChapter, novel: Anime) -> CommentsViewModel {
        if let v = vms[chapter.id] { return v }
        let v = CommentsViewModel(animeID: chapter.id, slug: novel.slugUrl ?? String(novel.id), postType: "chapter")
        vms[chapter.id] = v
        if vms.count > 6, let old = vms.keys.first(where: { $0 != chapter.id }) { vms[old] = nil }
        return v
    }

    /// Тихо подгружает первую страницу комментариев главы.
    func prefetch(_ chapter: NovelChapter, novel: Anime) {
        let v = vm(chapter, novel: novel)
        guard v.items.isEmpty, !v.isLoading else { return }
        Task { await RequestGate.inBackground { await v.loadMore() } }
    }
}

struct MangaCommentButton: View {
    @ObservedObject var vm: CommentsViewModel
    let page: Int
    let floating: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "bubble.left").font(.system(size: 16, weight: .semibold))
                if floating {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.pageCountLabel(page) ?? "—").font(.subheadline.weight(.semibold).monospacedDigit())
                        Text("Стр. \(page)").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text(vm.pageCountLabel(page) ?? "—").font(.caption.weight(.semibold).monospacedDigit())
                }
            }
            .padding(.horizontal, floating ? 14 : 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Комментарии к странице \(page)")
        .accessibilityValue(vm.pageCountLabel(page) ?? "Количество неизвестно")
        .task(id: page) {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            let requestedPage = page
            Task { await vm.loadPostPage(requestedPage) }
        }
    }
}

struct ChapterCommentsView: View {
    let chapter: NovelChapter
    @State private var selection: ReaderCommentSelection
    @StateObject private var vm: CommentsViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showCompose = false

    init(chapter: NovelChapter, context: ReaderCommentContext, vm ready: CommentsViewModel) {
        self.chapter = chapter
        _selection = State(initialValue: ReaderCommentSelection(context: context))
        _vm = StateObject(wrappedValue: ready)
    }

    private var scope: Binding<Bool> {
        Binding(get: { selection.wholeChapter }, set: { value in
            selection.setWholeChapter(value)
            syncPostPage()
            if value { Task { await vm.loadChapterStartIfNeeded() } }
            else { loadAround() }
        })
    }

    private func syncPostPage() { vm.postPage = selection.postPage }

    /// Keep the cached chapter VM and warm the selected source and its neighbors.
    private func loadAround() {
        let sources = selection.prefetchPages
        guard let current = sources.first else { return }
        Task { await vm.loadPostPage(current) }
        Task {
            for p in sources.dropFirst() { await vm.loadPostPage(p) }
        }
    }

    private func movePage(by offset: Int) {
        let previous = selection.page
        selection.move(by: offset)
        guard previous != selection.page else { return }
        syncPostPage()
        loadAround()
    }

    private var scopePicker: some View {
        Picker("Область комментариев", selection: scope) {
            Text("Эта страница").tag(false)
            Text("Вся глава").tag(true)
        }
    }

    private var pageBar: some View {
        VStack(spacing: 8) {
            if dynamicTypeSize.isAccessibilitySize {
                scopePicker.pickerStyle(.menu).frame(minHeight: 44)
            } else {
                scopePicker.pickerStyle(.segmented).controlSize(.large).frame(minHeight: 44)
            }
            // Keep the row mounted in both scopes. Changing scope must not resize
            // the header or move the scroll view underneath the navigation bar.
            HStack(spacing: 8) {
                Button { movePage(by: -1) } label: {
                    Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44)
                }
                .disabled(!selection.canGoPrevious)
                .accessibilityLabel("Предыдущая страница")

                Spacer(minLength: 0)
                Text(selection.wholeChapter ? "Все страницы" : "Страница \(selection.page) · \(vm.pageCountLabel(selection.page) ?? "—")")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
                Spacer(minLength: 0)

                Button { movePage(by: 1) } label: {
                    Image(systemName: "chevron.right").frame(minWidth: 44, minHeight: 44)
                }
                .disabled(!selection.canGoNext)
                .accessibilityLabel("Следующая страница")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(uiColor: .systemBackground))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                pageBar
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 10) {
                            Color.clear.frame(height: 0).id("comments-top").accessibilityHidden(true)
                            if let p = selection.postPage {
                                CommentsList(vm: vm, filter: { vm.onPostPage($0, p) }, showsChapterStatus: false)
                                if vm.loadingPages.contains(p) {
                                    ProgressView().padding(.top, 30)
                                } else if vm.pageIDs[p] == nil {
                                    Button("Не удалось загрузить. Повторить") {
                                        Task { await vm.loadPostPage(p) }
                                    }
                                    .frame(minHeight: 44)
                                    .padding(.top, 30)
                                } else if !vm.items.contains(where: { vm.onPostPage($0, p) }) {
                                    Text("К этой странице комментариев нет")
                                        .foregroundStyle(.secondary).padding(.top, 30)
                                }
                            } else {
                                CommentsList(vm: vm)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: selection.postPage) { _ in
                        // Only an explicit scope/page change resets this list's scroll.
                        // Counts, replies, sorting and network updates do not reset it.
                        withTransaction(Transaction(animation: nil)) { proxy.scrollTo("comments-top", anchor: .top) }
                    }
                }
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("Глава \(chapter.number)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") { dismiss() }.frame(minHeight: 44)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    CommentSortMenu(vm: vm).frame(minWidth: 44, minHeight: 44)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { syncPostPage(); showCompose = true } label: {
                        Image(systemName: "square.and.pencil").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Новый комментарий")
                }
            }
            .commentSheets(vm, showCompose: $showCompose, refreshPages: { selection.refreshPages })
            .task {
                syncPostPage()
                loadAround()
                await vm.loadChapterStartIfNeeded()
            }
        }
    }
}

/// Перелистывание как в Apple Books: страница загибается и переворачивается за край.
struct BookPager: UIViewControllerRepresentable {
    let count: Int
    @Binding var current: Int
    var backColor: UIColor = .black
    var rtl = false
    let content: (Int) -> AnyView

    final class Host: UIHostingController<AnyView> {
        var index = 0
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate {
        var parent: BookPager
        private var state: ReaderPagerState
        private var mounted = true
        private weak var native: UIPageViewController?
        init(_ p: BookPager) {
            parent = p
            state = ReaderPagerState(shown: min(max(p.current, 0), max(p.count - 1, 0)))
        }

        func host(_ i: Int) -> Host? {
            guard (0..<parent.count).contains(i) else { return nil }
            let h = Host(rootView: parent.content(i))
            h.index = i
            h.view.backgroundColor = parent.backColor
            return h
        }

        func install(_ pvc: UIPageViewController) {
            native = pvc
            if let h = host(state.shown) {
                pvc.setViewControllers(ReaderNativeBookContract.controllers(front: h), direction: .forward, animated: false)
            }
            for recognizer in pvc.gestureRecognizers where recognizer is UIPanGestureRecognizer {
                recognizer.addTarget(self, action: #selector(observePan(_:)))
            }
        }

        @objc private func observePan(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let pvc = self.native else { return }
                self.reconcile(pvc)
            }
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            guard let h = vc as? Host,
                  let before = ReaderPagerState.neighbor(of: h.index, forward: false, rtl: parent.rtl, count: parent.count)
            else { return nil }
            return host(before)
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            guard let h = vc as? Host,
                  let after = ReaderPagerState.neighbor(of: h.index, forward: true, rtl: parent.rtl, count: parent.count)
            else { return nil }
            return host(after)
        }

        func pageViewController(_ pvc: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
            _ = state.beginInteractive()
        }

        func pageViewController(_ pvc: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard mounted, case .interactive = state.flight else { return }
            let actual = (pvc.viewControllers?.first as? Host)?.index ?? state.shown
            if let selection = state.finishInteractive(actual: actual, completed: completed, requested: parent.current) {
                parent.current = selection
            }
            DispatchQueue.main.async { [weak self, weak pvc] in
                guard let self, let pvc else { return }
                self.reconcile(pvc)
            }
        }

        func reconcile(_ pvc: UIPageViewController) {
            guard mounted, state.flight == nil, parent.count > 0 else { return }
            guard !pvc.gestureRecognizers.contains(where: {
                $0 is UIPanGestureRecognizer && ($0.state == .began || $0.state == .changed)
            }) else { return }
            let target = min(max(parent.current, 0), parent.count - 1)
            guard target != state.shown, let h = host(target) else { return }
            let forward = ReaderPagerState.forward(from: state.shown, to: target, rtl: parent.rtl)
            guard state.beginProgrammatic(target: target) else { return }
            pvc.setViewControllers(ReaderNativeBookContract.controllers(front: h), direction: forward ? .forward : .reverse,
                                   animated: !UIAccessibility.isReduceMotionEnabled) { [weak self, weak pvc] _ in
                guard let self, let pvc, self.mounted else { return }
                let actual = (pvc.viewControllers?.first as? Host)?.index ?? target
                self.state.finishProgrammatic(actual: actual)
                DispatchQueue.main.async { [weak self, weak pvc] in
                    guard let self, let pvc else { return }
                    self.reconcile(pvc)
                }
            }
        }

        func stop(_ pvc: UIPageViewController) {
            mounted = false
            for recognizer in pvc.gestureRecognizers where recognizer is UIPanGestureRecognizer {
                recognizer.removeTarget(self, action: #selector(observePan(_:)))
            }
            native = nil
            pvc.delegate = nil
            pvc.dataSource = nil
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pvc = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal,
                                       options: [.spineLocation: UIPageViewController.SpineLocation.min.rawValue])
        // A single front requires a single-sided spine. UIKit supplies the reverse.
        pvc.isDoubleSided = ReaderNativeBookContract.isDoubleSided
        pvc.dataSource = context.coordinator
        pvc.delegate = context.coordinator
        pvc.view.backgroundColor = backColor
        context.coordinator.install(pvc)
        for g in pvc.gestureRecognizers where g is UITapGestureRecognizer { g.isEnabled = false }
        return pvc
    }

    func updateUIViewController(_ pvc: UIPageViewController, context: Context) {
        let c = context.coordinator
        c.parent = self
        pvc.view.backgroundColor = backColor
        c.reconcile(pvc)
    }

    static func dismantleUIViewController(_ pvc: UIPageViewController, coordinator: Coordinator) {
        coordinator.stop(pvc)
    }
}

struct GrayIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.saturation(0) } else { content }
    }
}

/// Список глав внутри читалки: поиск, сортировка, группы по томам, отметки прочитанного, быстрый переход.
struct MangaChapterPicker: View {
    let chapters: [NovelChapter]
    let current: Int
    let readKey: Int
    let onPick: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var read = ReadStore.shared
    @State private var query = ""
    @State private var newestFirst = true

    private var entries: [(i: Int, ch: NovelChapter)] {
        var list = chapters.enumerated().map { (i: $0.offset, ch: $0.element) }
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !q.isEmpty {
            list = list.filter { $0.ch.number.lowercased().contains(q) || $0.ch.name.lowercased().contains(q) || "том \($0.ch.volume)".contains(q) }
        }
        return newestFirst ? Array(list.reversed()) : list
    }

    private var groups: [(vol: String, items: [(i: Int, ch: NovelChapter)])] {
        var out: [(vol: String, items: [(i: Int, ch: NovelChapter)])] = []
        for e in entries {
            if let last = out.last, last.vol == e.ch.volume { out[out.count - 1].items.append(e) }
            else { out.append((vol: e.ch.volume, items: [e])) }
        }
        return out
    }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateStyle = .medium; return f
    }()

    private func row(_ e: (i: Int, ch: NovelChapter)) -> some View {
        let isCur = e.i == current
        let isRead = read.isRead(readKey, e.ch.id)
        return Button {
            onPick(e.i)
            dismiss()
        } label: {
            HStack(spacing: 14) {
                Text(e.ch.number)
                    .font(.system(size: 15, weight: .bold).monospacedDigit())
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .foregroundStyle(isCur ? Color.white : Color.primary)
                    .frame(width: 52, height: 44)
                    .background {
                        if isCur {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(LinearGradient(colors: [Theme.accent, Theme.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.08))
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(e.ch.name.isEmpty ? "Глава \(e.ch.number)" : e.ch.name)
                        .font(.system(size: 16, weight: isCur ? .semibold : .regular))
                        .foregroundStyle(isRead && !isCur ? Color.secondary : Color.primary)
                        .lineLimit(2).multilineTextAlignment(.leading)
                    if let d = e.ch.date {
                        Text(Self.dateFmt.string(from: d)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if isCur {
                    Image(systemName: "book.fill").foregroundStyle(Theme.accent)
                } else if isRead {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent.opacity(0.7))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(isCur ? Theme.accent.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(e.i)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VStack(spacing: 2) {
                    Text("Главы").font(.headline)
                    Text("\(chapters.count) всего · прочитано \(chapters.filter { read.isRead(readKey, $0.id) }.count)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary).frame(width: 46, height: 46).glassShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Номер или название", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14).frame(height: 44)
                .background(Color.primary.opacity(0.08), in: Capsule())
                Button {
                    Haptics.select()
                    newestFirst.toggle()
                } label: {
                    Image(systemName: newestFirst ? "arrow.down" : "arrow.up")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(Color.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.bottom, 8)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4, pinnedViews: [.sectionHeaders]) {
                        ForEach(groups, id: \.vol) { g in
                            Section {
                                ForEach(g.items, id: \.i) { row($0) }
                            } header: {
                                Text("Том \(g.vol)")
                                    .font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 12).padding(.vertical, 6)
                                    .background(.ultraThinMaterial)
                            }
                        }
                        if groups.isEmpty {
                            Text("Ничего не найдено").foregroundStyle(.secondary).padding(.top, 40)
                        }
                    }
                    .padding(.horizontal, 10).padding(.bottom, 24)
                }
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { proxy.scrollTo(current, anchor: .center) }
                }
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        query = ""
                        withAnimation { proxy.scrollTo(current, anchor: .center) }
                    } label: {
                        Label("К текущей", systemImage: "scope")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .glassShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
    }
}

extension View {
    /// Стекло в духе iOS: размытие, лёгкая светлая подложка, блик по краю и мягкая тень.
    @ViewBuilder func liquidGlass<S: Shape>(_ shape: S) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            legacyGlass(shape)
        }
    }

    func legacyGlass<S: Shape>(_ shape: S) -> some View {
        self
            .background(shape.fill(.ultraThinMaterial))
            .background(shape.fill(Color.white.opacity(0.10)))
            .overlay(shape.stroke(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.06), .white.opacity(0.25)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.9))
            .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
    }
}

/// Группа стеклянных элементов: на iOS 26 они делят одну область и не «просвечивают» друг сквозь друга.
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}

/// Верхняя панель читалки: на iOS 26 системная стеклянная, ниже — размытая.
struct ReaderBarBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
        } else {
            content
                .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}

/// Мягкое размытие у края экрана под панелями читалки: текст не наезжает на кнопки.
struct EdgeBlur: View {
    let top: Bool
    let height: CGFloat

    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .frame(height: height)
            .mask(LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black.opacity(0.8), location: 0.55),
                .init(color: .clear, location: 1)
            ], startPoint: top ? .top : .bottom, endPoint: top ? .bottom : .top))
            .allowsHitTesting(false)
    }
}

struct SolidSheetBackground: ViewModifier {
    let color: Color
    func body(content: Content) -> some View {
        if #available(iOS 16.4, *) {
            content.presentationBackground(color)
        } else {
            content
        }
    }
}

/// Находит UIScrollView, внутри которого лежит SwiftUI-лента. Ищет, как только вид попал в окно и при каждой раскладке.
struct ScrollFinder: UIViewRepresentable {
    let onFound: (UIScrollView) -> Void

    final class Finder: UIView {
        var onFound: (UIScrollView) -> Void = { _ in }
        private weak var last: UIScrollView?

        private func find() {
            var p: UIView? = superview
            while let x = p {
                if let sv = x as? UIScrollView {
                    if sv !== last { last = sv; onFound(sv) }
                    return
                }
                p = x.superview
            }
        }

        override func didMoveToWindow() { super.didMoveToWindow(); find() }
        override func layoutSubviews() { super.layoutSubviews(); find() }
    }

    func makeUIView(context: Context) -> Finder {
        let v = Finder()
        v.isUserInteractionEnabled = false
        v.onFound = onFound
        return v
    }

    func updateUIView(_ v: Finder, context: Context) {
        v.onFound = onFound
    }
}

/// Плавная прокрутка ленты по таймеру кадров. Стоит на паузе, пока палец на экране,
/// и ждёт, если следующие страницы ещё не загрузились.
final class AutoScroller {
    weak var scrollView: UIScrollView? {
        didSet {
            if scrollView !== oldValue {
                clock.reset()
                readiness.reset()
                updateFrameRange()
                pos = scrollView?.contentOffset.y ?? 0
            }
        }
    }
    var speed: CGFloat = 60
    var canRun: () -> Bool = { true }
    var imagesReady: () -> Bool = { true }
    /// True if the end of the current chapter was handled.
    var onEnd: () -> Bool = { true }
    var onNote: (ReaderAutoScrollClock.Note) -> Void = { _ in }
    private var note: ReaderAutoScrollClock.Note = .none
    private var clock = ReaderAutoScrollClock()
    private var readiness = ReaderReadinessSampler()
    private var budget = ReaderResourcePolicy.normal
    private var reduceMotion = false

    func applyBudget(_ value: ReaderResourcePolicy, reduceMotion: Bool) {
        budget = value
        self.reduceMotion = reduceMotion
        readiness.reset()
        updateFrameRange()
    }

    func invalidateReadiness() { readiness.reset() }

    private func updateFrameRange() {
        guard let link else { return }
        let screen = scrollView?.window?.screen ?? UIScreen.main
        let rate = budget.frames(displayMaximum: screen.maximumFramesPerSecond, reduceMotion: reduceMotion)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: Float(rate.minimum),
                                                        maximum: Float(rate.maximum),
                                                        preferred: Float(rate.preferred))
    }
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var pos: CGFloat = 0

    func start() {
        guard link == nil else { return }
        clock.reset()
        readiness.reset()
        last = 0
        pos = scrollView?.contentOffset.y ?? 0
        publish(.none)
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link = l
        updateFrameRange()
        l.add(to: .main, forMode: .common)
    }

    func stop() {
        link?.invalidate()
        link = nil
        clock.reset()
        readiness.reset()
        last = 0
        publish(.none)
    }

    func detach() {
        canRun = { false }
        imagesReady = { false }
        onEnd = { true }
        onNote = { _ in }
    }

    private func publish(_ value: ReaderAutoScrollClock.Note) {
        guard note != value else { return }
        note = value
        onNote(value)
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        let dt = last == 0 ? 0 : min(max(now - last, 0), 0.1)
        last = now
        guard dt > 0 else { return }

        let sv = scrollView
        let gate: ReaderAutoScrollClock.Gate
        if !canRun() { gate = .suspended }
        else if sv?.window == nil { gate = .detached }
        else if let sv, sv.isTracking || sv.isDragging || sv.isDecelerating { gate = .manual }
        else {
            let probe = imagesReady
            gate = readiness.value(at: now, probe: probe) ? .ready : .waitingForImage
        }
        if gate == .suspended || gate == .detached || gate == .manual { readiness.reset() }

        let maxY = sv.map { max(0, $0.contentSize.height - $0.bounds.height + $0.adjustedContentInset.bottom) } ?? 0
        let atEnd = maxY > 0 && (sv?.contentOffset.y ?? 0) >= maxY - 1
        let decision = clock.step(delta: dt, gate: gate, atEnd: atEnd)
        publish(decision.note)
        guard let sv else { return }
        switch decision.motion {
        case .hold:
            // Resync while the reader is manually scrolling or the geometry changes.
            pos = sv.contentOffset.y
        case .finish:
            if !onEnd() { clock.retryEnd() }
        case .advance:
            if abs(sv.contentOffset.y - pos) > 1 { pos = sv.contentOffset.y }
            pos = min(maxY, max(0, pos + speed * CGFloat(dt)))
            sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: pos), animated: false)
        }
    }
}

struct MangaReaderView: View {
    let novel: Anime
    let chapters: [NovelChapter]
    private let offlineOnly: Bool
    @State private var index: Int
    @State private var pages: [MangaPage] = []
    @State private var chapterWindow: [Int: [MangaPage]] = [:]
    @State private var loadEpoch = 0
    @State private var seamlessSession = false
    @State private var commentsContext: ReaderCommentContext?
    @State private var loading = true
    @State private var error: String?
    @State private var chromeHidden = false
    @State private var current = 0
    @State private var scrollPage = 0
    @State private var historyTask: Task<Void, Never>?
    @State private var showChapters = false
    @State private var stripPosition = MangaStripPosition()
    @State private var loadedChapterID: Int?
    @State private var chapterPositions: [Int: ReadPos] = [:]
    @State private var jumpTick = 0
    /// Комментарии глав подгружаются заранее, чтобы открывались сразу
    @State private var commentsCache = ChapterCommentsCache()
    @State private var prefetchWindow = ReaderPrefetchWindow<MangaPage>()
    // Read thermalState before SwiftUI subscribes to the change notification.
    @State private var resourceBudget = ReaderResourcePolicy.system(memoryWarning: false)
    // A warning stays sticky until this reader is dismissed. No oscillation
    // or immediate refill after a memory eviction.
    @State private var memoryConstrained = false
    @State private var titleMode: String
    @State private var prefs: MangaTitlePrefs
    @State private var showSettings = false
    @State private var globalOptions: MangaReaderOptions
    @State private var showBookmarks = false
    @State private var pendingBookmark: Bookmark?
    @State private var savingPage = false
    @State private var pageSaveTask: Task<Void, Never>?
    @State private var pageSaveNotice: String?
    @State private var pageSaveAlert: String?
    @State private var pageFile: MangaPageFileDocument?
    @State private var pageFileType = UTType.data
    @State private var pageFileName = "manga-page"
    @State private var showingPageFileExporter = false
    @State private var zoomPage: MangaPage?
    @State private var visionSession: ReaderVisionSession?
    @State private var pendingVisionJump: (chapterID: Int, page: Int)?
    @ObservedObject private var bookmarks = BookmarkStore.shared
    @AppStorage("manga.tapzones") private var legacyTapZones = true
    @AppStorage("set.keepAwake") private var legacyKeepAwake = true
    @State private var sliding = false
    @State private var sliderValue = 0.0
    @State private var scroller = AutoScroller()
    @State private var autoOn = false
    @State private var reachedEnd = false
    @State private var autoNote = ""
    @AppStorage("manga.auto.speed") private var autoSpeed = 60.0
    @AppStorage("manga.auto.next") private var autoNext = true
    @AppStorage("manga.mode.default") private var defaultMode = "auto"
    @AppStorage("manga.anim") private var anim = "slide"
    @AppStorage("manga.autobg") private var gAutoBG = false
    @AppStorage("manga.f.dim") private var gDim = 0.0
    @AppStorage("manga.f.warm") private var gWarm = 0.0
    @AppStorage("manga.f.gray") private var gGray = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(novel: Anime, chapters: [NovelChapter], start: Int, offlineOnly: Bool = false) {
        self.novel = novel
        self.chapters = chapters
        self.offlineOnly = offlineOnly
        _titleMode = State(initialValue: UserDefaults.standard.string(forKey: "manga.mode.\(novel.id)") ?? "auto")
        let saved = UserDefaults.standard.data(forKey: "manga.tprefs.\(novel.id)")
            .flatMap { try? JSONDecoder().decode(MangaTitlePrefs.self, from: $0) }
        _prefs = State(initialValue: saved ?? MangaTitlePrefs())
        let advanced = UserDefaults.standard.data(forKey: "manga.options.v1")
            .flatMap { try? JSONDecoder().decode(MangaReaderOptions.self, from: $0) }
        _globalOptions = State(initialValue: advanced ?? MangaReaderOptions())
        _index = State(initialValue: min(max(start, 0), max(chapters.count - 1, 0)))
    }

    private var own: Bool { prefs.enabled }
    private var effAnim: String { own ? prefs.anim : anim }
    private var effAutoBG: Bool { own ? prefs.autoBG : gAutoBG }
    private var effAutoNext: Bool { own ? prefs.autoNext : autoNext }
    private var effSpeed: Double { own ? prefs.speed : autoSpeed }
    private var effDim: Double { own ? prefs.dim : gDim }
    private var effWarm: Double { own ? prefs.warm : gWarm }
    private var effGray: Bool { own ? prefs.gray : gGray }
    private var defaults: MangaReaderOptions {
        var value = globalOptions
        value.keepAwake = legacyKeepAwake
        value.tapMode = legacyTapZones ? (value.tapMode == "wide" ? "wide" : "edges") : "center"
        return value
    }
    private var options: MangaReaderOptions { own ? (prefs.advanced ?? defaults) : defaults }
    private var advancedBinding: Binding<MangaReaderOptions> {
        Binding(get: { options }, set: { value in
            if own { prefs.advanced = value }
            else {
                globalOptions = value
                legacyKeepAwake = value.keepAwake
                legacyTapZones = value.tapMode != "center"
                if let data = try? JSONEncoder().encode(value) {
                    UserDefaults.standard.set(data, forKey: "manga.options.v1")
                }
            }
        })
    }

    private func resetTitleSettings() {
        prefs = MangaTitlePrefs()
        titleMode = "auto"
    }

    /// Значение читается и пишется либо в свои настройки тайтла, либо в общие.
    private func bind<T>(_ path: WritableKeyPath<MangaTitlePrefs, T>, _ global: Binding<T>) -> Binding<T> {
        Binding(get: { own ? prefs[keyPath: path] : global.wrappedValue },
                set: { v in if own { prefs[keyPath: path] = v } else { global.wrappedValue = v } })
    }

    private var ownBinding: Binding<Bool> {
        Binding(get: { prefs.enabled },
                set: { on in
                    if on && !prefs.enabled {
                        prefs.anim = anim; prefs.autoBG = gAutoBG; prefs.autoNext = autoNext
                        prefs.speed = autoSpeed; prefs.dim = gDim; prefs.warm = gWarm; prefs.gray = gGray
                        prefs.advanced = defaults
                        titleMode = defaultMode
                    }
                    prefs.enabled = on
                })
    }

    private var chapter: NovelChapter? { chapters.indices.contains(index) ? chapters[index] : nil }

    /// Манхву, маньхуа и длинные полосы читаем лентой, обычную мангу листаем.
    private var autoVertical: Bool {
        let t = [novel.type?.title, novel.type?.slug].compactMap { $0 }.joined(separator: " ").lowercased()
        if ["манхв", "маньхуа", "манхуа", "веб", "manhwa", "manhua", "webtoon"].contains(where: { t.contains($0) }) { return true }
        let r = pages.map { $0.ratio }.filter { $0 > 0 }.sorted()
        if r.isEmpty { return false }
        return r[r.count / 2] > 1.9
    }

    private var shown: Int { vertical ? scrollPage : current }

    private var spreadPlan: ReaderSpreadPlan {
        ReaderSpreadPlan(ratios: pages.map(\.ratio), enabled: options.spreadsEnabled)
    }

    private var visibleSourceIndices: [Int] {
        guard !pages.isEmpty else { return [] }
        if vertical { return [min(max(scrollPage, 0), pages.count - 1)] }
        let visible = spreadPlan.sources(at: current)
        return visible.isEmpty ? [pages.count - 1] : visible
    }

    private var stripChapterIndices: [Int] {
        guard options.seamlessEnabled, vertical else { return [index] }
        return ReaderChapterWindow.indices(active: index, available: Set(chapterWindow.keys), count: chapters.count,
                                           includeNext: !autoOn || effAutoNext)
    }

    private func pagesForChapter(_ i: Int) -> [MangaPage] { i == index ? pages : chapterWindow[i] ?? [] }

    private var stripPages: [MangaPage] { stripChapterIndices.flatMap { pagesForChapter($0) } }

    private var stripKeys: [ReaderStripKey] {
        stripChapterIndices.flatMap { i in
            pagesForChapter(i).indices.map { ReaderStripKey(chapterID: chapters[i].id, sourceIndex: $0) }
        }
    }

    private var flatPosition: MangaStripPosition {
        let key = ReaderStripKey(chapterID: chapter?.id ?? -1, sourceIndex: stripPosition.page)
        return .init(page: stripKeys.firstIndex(of: key) ?? 0, fraction: stripPosition.fraction)
    }

    private var stripSnapshot: (ReaderStripKey, Double)? {
        (scroller.scrollView as? MangaStrip.StripView)?.snapshotKey?()
    }

    private var measuredStripPosition: MangaStripPosition {
        guard let (key, fraction) = stripSnapshot, key.chapterID == chapter?.id else { return stripPosition }
        return .init(page: key.sourceIndex, fraction: fraction)
    }

    private var neighborRequestKey: String {
        "\(loadEpoch)-\(loadedChapterID ?? -1)-\(index)-\(vertical)-\(options.seamlessEnabled)-\(loading)-\(scenePhase == .active)"
    }

    private func prepareNeighbors() async {
        guard scenePhase == .active, options.seamlessEnabled, vertical, !loading,
              loadedChapterID == chapter?.id, !pages.isEmpty else { return }
        let origin = index
        let epoch = loadEpoch
        chapterWindow[origin] = pages
        for i in [origin + 1, origin - 1] where chapters.indices.contains(i) {
            if Task.isCancelled || scenePhase != .active || index != origin || loadEpoch != epoch { return }
            if chapterWindow[i] != nil { continue }
            do {
                let ch = chapters[i]
                let result: [MangaPage]
                if let local = MangaService.localPages(novel: novel.id, chapter: ch.id) { result = local }
                else if !offlineOnly, let slug = novel.slugUrl { result = try await MangaService.pages(slug: slug, chapter: ch, novelID: novel.id) }
                else { continue }
                guard !Task.isCancelled, scenePhase == .active, index == origin, loadEpoch == epoch, options.seamlessEnabled else { return }
                if !result.isEmpty { chapterWindow[i] = result }
            } catch {
                // A failed neighbor never hides the chapter being read; the
                // normal chapter-end button remains available for manual retry.
                if Task.isCancelled { return }
            }
        }
    }

    private func persistPos(snapshot: Bool = false) {
        guard let ch = chapter, loadedChapterID == ch.id, !loading, !pages.isEmpty else { return }
        var target = index
        var local = vertical ? stripPosition : MangaStripPosition(page: shown)
        if vertical && snapshot, let (key, fraction) = stripSnapshot,
           let i = chapters.firstIndex(where: { $0.id == key.chapterID }),
           !pagesForChapter(i).isEmpty {
            target = i
            local = .init(page: key.sourceIndex, fraction: fraction)
        }
        let list = pagesForChapter(target)
        guard !list.isEmpty else { return }
        let n = min(max(local.page, 0), list.count - 1)
        let fraction = vertical ? local.fraction : 0
        let pct = vertical ? min(100, Int((Double(n) + fraction) * 100 / Double(list.count))) :
            (list.count > 1 ? min(100, n * 100 / (list.count - 1)) : 0)
        let pos = ReadPos(c: chapters[target].id, p: n, b: 0,
                          pct: target == index && (shown >= pages.count || (vertical && reachedEnd)) ? 100 : pct,
                          t: Int(Date().timeIntervalSince1970), n: list.count,
                          mangaFraction: vertical ? fraction : (stripPosition.page == n ? stripPosition.fraction : nil),
                          mangaSourcePage: list[n].commentPage)
        chapterPositions[chapters[target].id] = pos
        ReadPosStore.shared.set(novel.readKey, pos)
    }

    private func updateStrip(_ key: ReaderStripKey, fraction: Double, end: Bool) {
        guard chapter?.id == loadedChapterID, !loading, vertical,
              let target = chapters.firstIndex(where: { $0.id == key.chapterID }) else { return }
        if target != index {
            guard options.seamlessEnabled, abs(target - index) == 1, let next = chapterWindow[target], !next.isEmpty else { return }
            // Commit the source chapter only when its page reaches the top
            // of the viewport, not when it is prefetched.
            persistPos()
            ReadPosStore.shared.flush()
            chapterWindow[index] = pages
            seamlessSession = true
            index = target
            pages = next
            loadedChapterID = chapters[target].id
            chapterWindow = chapterWindow.filter { abs($0.key - target) <= 1 }
            ReadStore.shared.mark(novel.readKey, chapters[target].id)
            if !offlineOnly { SiteSync.view(novelID: novel.id, chapterID: chapters[target].id) }
            scheduleHistory(chapters[target])
            if !offlineOnly { DownloadManager.shared.prefetch(novel: novel, chapters: chapters, index: target) }
            current = min(max(key.sourceIndex, 0), next.count - 1)
            preload(from: current)
            ReaderDiagnostics.event("StripChapterEntered")
        }
        guard pages.indices.contains(key.sourceIndex) else { return }
        let pos = MangaStripPosition(page: key.sourceIndex, fraction: fraction)
        stripPosition = pos
        scrollPage = pos.page
        reachedEnd = end
        if !sliding { sliderValue = Double(pos.page) }
        persistPos()
    }

    private func changeChapter(_ n: Int, keepAuto: Bool = false) {
        guard chapters.indices.contains(n), n != index else { return }
        if pendingBookmark?.chapterID != chapters[n].id { pendingBookmark = nil }
        persistPos(snapshot: true)
        ReadPosStore.shared.flush()
        if autoOn && !keepAuto { setAuto(false) }
        scroller.scrollView = nil
        loadedChapterID = nil
        chapterWindow.removeAll()
        seamlessSession = false
        index = n
        loadEpoch += 1
    }

    private var automaticStrip: Bool {
        ReaderSettingsPresentation.automaticStrip(detectedStrip: autoVertical,
                                                  seamlessEnabled: options.seamlessEnabled,
                                                  seamlessSession: seamlessSession)
    }

    private var vertical: Bool {
        let mode = ReaderSettingsPresentation.mode(own: own, title: titleMode, global: defaultMode)
        return ReaderSettingsPresentation.isStrip(mode: mode, detectedStrip: automaticStrip)
    }

    private func go(_ delta: Int) {
        let n = index + delta
        guard chapters.indices.contains(n) else { return }
        Haptics.tap()
        changeChapter(n)
    }

    private func turn(_ delta: Int) {
        let plan = spreadPlan
        let n = plan.slot(for: current) + delta
        guard n >= 0, n <= plan.terminal else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { current = plan.source(for: n) }
    }

    private func refreshResources(restartPreload: Bool = false) {
        let next = ReaderResourcePolicy.system(memoryWarning: memoryConstrained)
        let changed = next != resourceBudget
        resourceBudget = next
        ReaderPageCache.apply(next)
        scroller.applyBudget(next, reduceMotion: reduceMotion)
        if changed { ReaderDiagnostics.event("ReaderResourceBudgetChanged") }
        if changed || restartPreload {
            prefetchWindow.cancel()
            if scenePhase == .active, !loading, loadedChapterID == chapter?.id { preload(from: shown) }
        }
    }

    private func pagesReady() -> Bool {
        guard !pages.isEmpty else { return false }
        let lo = min(max(scrollPage, 0), pages.count - 1)
        let hi = min(lo + (resourceBudget.decodedAhead(requested: options.decodedAhead(strip: true)) > 0 ? 1 : 0), pages.count - 1)
        for k in lo...hi {
            let p = pages[k]
            if !ReaderPageCache.contains(p) { return false }
        }
        return true
    }

    private var autoMayRun: Bool {
        autoOn && vertical && !loading && loadedChapterID == chapter?.id && !pages.isEmpty &&
        chromeHidden && !sliding && !showSettings && commentsContext == nil && !showChapters &&
        !showBookmarks && !savingPage && zoomPage == nil && visionSession == nil
    }

    private func setAuto(_ on: Bool) {
        if on && (!vertical || loading || pages.isEmpty || scenePhase != .active) { return }
        autoOn = on
        if on {
            scroller.speed = CGFloat(effSpeed)
            scroller.canRun = { autoMayRun }
            scroller.imagesReady = { pagesReady() }
            scroller.onEnd = {
                guard autoMayRun, reachedEnd else { return false }
                if effAutoNext && index + 1 < chapters.count {
                    Haptics.tap()
                    changeChapter(index + 1, keepAuto: true)
                } else {
                    setAuto(false)
                    chromeHidden = false
                }
                return true
            }
            scroller.onNote = { note in
                switch note {
                case .none: autoNote = ""
                case .image: autoNote = "Жду загрузки страниц…"
                case .view: autoNote = "Не нашёл ленту для прокрутки"
                }
            }
            autoNote = ""
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { chromeHidden = true }
            scroller.start()
        } else {
            scroller.stop()
            autoNote = ""
        }
    }

    /// The reader keeps its source anchor when an overlay or explicit seek opens.
    private func pauseForInteraction() {
        if autoOn { setAuto(false) }
        if let scroll = scroller.scrollView {
            scroll.setContentOffset(scroll.contentOffset, animated: false)
        }
        persistPos(snapshot: true)
    }

    private func handleTap(_ x: CGFloat) {
        if vertical && autoOn {
            pauseForInteraction()
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { chromeHidden = false }
            return
        }
        if vertical {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { chromeHidden.toggle() }
            return
        }
        let delta = options.tapDelta(x)
        if delta != 0 { turn(delta) }
        else { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { chromeHidden.toggle() } }
    }

    /// Фоновая подгрузка. Декодируются (занимают память) только страницы рядом с текущей:
    /// одна назад и три вперёд. Остальные страницы главы лишь скачиваются в дисковый кэш.
    private func preload(from start: Int) {
        let list = pages
        guard scenePhase == .active, !list.isEmpty else { prefetchWindow.cancel(); return }
        let first = min(max(start, 0), list.count - 1)
        let window = resourceBudget.prefetchWindow(current: first, count: list.count,
                                                 requestedDecoded: options.decodedAhead(strip: vertical),
                                                 requestedDisk: options.diskAhead(cellular: DownloadManager.shared.expensive, count: list.count),
                                                 backwardWarm: !DownloadManager.shared.expensive && options.prefetch == "extended")
        // The visible cell/pager owns the current request. Keep overlapping
        // speculative subscriptions rather than cancelling the whole queue.
        prefetchWindow.update(near: window.near.map { list[$0] },
                              disk: window.disk.map { list[$0] }, batch: window.batchSize,
                              decode: { page in
            _ = await MangaImageStore.shared.image(for: page, priority: .near)
        }, warm: { page in
            await MangaImageStore.shared.warm(page)
        })
    }

    private var pagedView: some View {
        let plan = spreadPlan
        let selection = Binding<Int>(get: { plan.slot(for: current) }, set: { current = plan.source(for: $0) })
        let mode = ReaderPagerMode(setting: effAnim, reduceMotion: reduceMotion)
        return MangaPager(count: plan.terminal + 1, current: selection, rtl: options.rtl,
                          mode: mode, reduceMotion: reduceMotion, options: options, onTap: handleTap,
                          bookPageSizes: { i in
            guard plan.slots.indices.contains(i) else { return [] }
            let images = plan.slots[i].map { pages[$0] }
            let physical = options.rtl ? Array(images.reversed()) : images
            return physical.map { page in
                ReaderPageCache.cachedImage(page)?.size ?? (options.fit == "original" ? .zero : CGSize(width: page.width, height: page.height))
            }
        }) { i, onPagingBlocked, onTap, reportBookSize in
            if plan.slots.indices.contains(i) {
                let images = plan.slots[i].map { pages[$0] }
                if images.count == 2 {
                    return AnyView(MangaSpreadView(pages: images, options: options, dim: effAnim == "book" ? 0.9 : 1,
                                                   autoBG: effAutoBG, onTap: onTap, onPagingBlocked: onPagingBlocked,
                                                   bookSurface: mode == .book, onBookImageSize: reportBookSize))
                }
                return AnyView(MangaPageView(page: images[0], dim: effAnim == "book" ? 0.9 : 1,
                                             autoBG: effAutoBG, onTap: onTap, options: options,
                                             onPagingBlocked: onPagingBlocked,
                                             onBookImageSize: mode == .book ? { reportBookSize(0, $0) } : nil))
            }
            return AnyView(endCard(onTap: onTap))
        }
    }

    private func endCard(onTap: @escaping (CGFloat) -> Void, chapterIndex: Int? = nil) -> some View {
        let endIndex = chapterIndex ?? index
        return VStack(spacing: 14) {
            Text(endIndex + 1 < chapters.count ? "Глава закончилась" : (offlineOnly ? "Это последняя скачанная глава" : "Это последняя глава"))
                .font(.subheadline).foregroundStyle(.white.opacity(0.7))
            if endIndex + 1 < chapters.count {
                Button { Haptics.tap(); changeChapter(endIndex + 1) } label: {
                    Label(offlineOnly ? "Следующая скачанная глава" : "Следующая глава", systemImage: "chevron.right.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.pressable)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { onTap(0.5) }
    }

    // Each island owns its own neutral system glass; never wrap the row in a surface.
    private var closeReaderButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Circle())
        }
        .accessibilityLabel("Закрыть читалку")
        .mangaReaderGlass(Circle())
    }

    private var readerTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(novel.displayTitle)
                .font(.subheadline.weight(.semibold))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .truncationMode(.tail)
            if let c = chapter {
                Text("Том \(c.volume) · Глава \(c.number)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .accessibilityElement(children: .combine)
        .mangaReaderGlass(Capsule())
    }

    private var readerHeaderActions: some View {
        HStack(spacing: 0) {
            Button { pauseForInteraction(); showSettings = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .frame(minWidth: 44, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Настройки читалки")
            Button { pauseForInteraction(); showChapters = true } label: {
                Image(systemName: "list.bullet")
                    .frame(minWidth: 44, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Список глав")
        }
        .font(.body.weight(.medium))
        .padding(.horizontal, 2)
        .fixedSize(horizontal: true, vertical: false)
        .mangaReaderGlass(Capsule())
    }

    private var topBar: some View {
        GlassGroup(spacing: 4) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        closeReaderButton
                        Spacer(minLength: 0)
                        readerHeaderActions
                    }
                    readerTitle
                }
            } else {
                HStack(spacing: 8) {
                    closeReaderButton
                    readerTitle
                    readerHeaderActions
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }

    private func seek(_ p: Int) {
        if autoOn { pauseForInteraction() }
        let n = min(max(p, 0), max(pages.count - 1, 0))
        if vertical {
            stripPosition = MangaStripPosition(page: n)
            current = n
            scrollPage = n
            reachedEnd = false
            jumpTick += 1
        } else {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { current = n }
        }
    }

    @ViewBuilder private var commentControl: some View {
        if !offlineOnly, let c = chapter, loadedChapterID == c.id, !pages.isEmpty, !loading {
            let sources = visibleSourceIndices.map { pages[$0].commentPage }
            if sources.count > 1 {
                Menu {
                    ForEach(sources, id: \.self) { p in
                        Button { openComments(page: p, chapterID: c.id) } label: { Label("Комментарии · стр. \(p)", systemImage: "bubble.left") }
                    }
                } label: {
                    Image(systemName: "bubble.left.and.bubble.right")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Комментарии к двум страницам")
            } else if let p = sources.first {
                MangaCommentButton(vm: commentsCache.vm(c, novel: novel), page: p, floating: vertical,
                                   action: { openComments(page: p, chapterID: c.id) })
                    .id(c.id)
            }
        }
    }

    private var activePage: MangaPage? {
        guard !loading, loadedChapterID == chapter?.id, !pages.isEmpty else { return nil }
        return pages[min(max(shown, 0), pages.count - 1)]
    }

    private var pageBookmark: Bookmark? {
        guard let ch = chapter, let page = activePage else { return nil }
        let fraction = vertical ? stripPosition.fraction : 0
        return bookmarks.forTitle(novel.readKey).first {
            !$0.isText && $0.chapterID == ch.id &&
            ($0.mangaSourcePage ?? $0.position + 1) == page.commentPage &&
            abs(($0.mangaFraction ?? 0) - fraction) < (vertical ? 0.015 : 1)
        }
    }

    private func toggleBookmark(source: Int? = nil) {
        guard let ch = chapter, !loading, !pages.isEmpty else { return }
        let anchor = vertical ? measuredStripPosition : MangaStripPosition(page: min(source ?? current, pages.count - 1))
        let page = pages[min(max(anchor.page, 0), pages.count - 1)]
        if let existing = bookmarks.forTitle(novel.readKey).first(where: {
            !$0.isText && $0.chapterID == ch.id &&
            ($0.mangaSourcePage ?? $0.position + 1) == page.commentPage &&
            abs(($0.mangaFraction ?? 0) - anchor.fraction) < (vertical ? 0.015 : 1)
        }) { bookmarks.remove(existing.id) }
        else {
            bookmarks.add(Bookmark(titleKey: novel.readKey, chapterID: ch.id,
                                   chapterLabel: ch.title, position: page.id, isText: false,
                                   snippet: "", note: "", created: Date(),
                                   mangaFraction: vertical ? anchor.fraction : nil, mangaSourcePage: page.commentPage))
        }
        Haptics.tap()
    }

    private func openBookmark(_ mark: Bookmark) {
        guard !mark.isText, let target = chapters.firstIndex(where: { $0.id == mark.chapterID }) else { return }
        if target != index {
            pendingBookmark = mark
            changeChapter(target)
        } else if !pages.isEmpty {
            let n = mark.mangaSourcePage.flatMap { source in pages.firstIndex(where: { $0.commentPage == source }) } ?? mark.position
            seek(n)
            if vertical {
                stripPosition.fraction = min(max(mark.mangaFraction ?? 0, 0), 1)
                jumpTick += 1
            }
        }
    }

    // The final chapter card is not an image. In a spread use the original
    // source index, and in a strip snapshot the visible anchor at tap time.
    private var exportableSourceIndices: [Int] {
        guard !loading, loadedChapterID == chapter?.id, pages.indices.contains(current) else { return [] }
        return spreadPlan.sources(at: current).filter { pages.indices.contains($0) }
    }

    private var pageDownloadAvailable: Bool {
        guard !loading, loadedChapterID == chapter?.id, !pages.isEmpty else { return false }
        return vertical ? !reachedEnd : !exportableSourceIndices.isEmpty
    }

    private var pageDownloadIcon: some View {
        Group {
            if savingPage { ProgressView() }
            else { Image(systemName: "arrow.down.to.line") }
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }

    private func exportTarget(source: Int?) -> (page: MangaPage, chapterID: Int)? {
        guard pageDownloadAvailable else { return nil }
        if vertical {
            // The scroll callback can lag behind a seamless chapter boundary.
            // Resolve the measured chapter/page together rather than using a stale index.
            if let (key, _) = stripSnapshot {
                guard let chapterIndex = chapters.firstIndex(where: { $0.id == key.chapterID }) else { return nil }
                let actual = pagesForChapter(chapterIndex)
                guard actual.indices.contains(key.sourceIndex) else { return nil }
                return (actual[key.sourceIndex], key.chapterID)
            }
            guard let chapter, pages.indices.contains(scrollPage) else { return nil }
            return (pages[scrollPage], chapter.id)
        }
        let choices = exportableSourceIndices
        guard let chapter, let source = source ?? choices.first, choices.contains(source) else { return nil }
        return (pages[source], chapter.id)
    }

    private func saveCurrentPage(source: Int? = nil) {
        guard !savingPage, let target = exportTarget(source: source) else { return }
        pauseForInteraction()
        Haptics.tap()
        let referer = LibSite.current.isManga ? LibSite.current.referer : LibSite.manga.referer
        let filename = "manga-\(novel.id)-chapter-\(target.chapterID)-page-\(target.page.commentPage)"
        savingPage = true
        pageSaveNotice = nil
        pageSaveAlert = nil
        pageFile = nil
        pageSaveTask = Task { @MainActor in
            defer { savingPage = false; pageSaveTask = nil }
            do {
                let original = try await MangaImageStore.shared.originalImage(for: target.page, referer: referer)
                try Task.checkCancellation()
                do {
                    try await MangaPageExporter.saveToPhotos(original, filename: filename)
                    try Task.checkCancellation()
                    Haptics.success()
                    pageSaveNotice = "Страница \(target.page.commentPage) сохранена в Фото"
                } catch is CancellationError {
                    return
                } catch {
                    // Preserve the original bytes even when Photos rejects a format or access.
                    guard !Task.isCancelled else { return }
                    pageFile = MangaPageFileDocument(data: original.data)
                    pageFileType = original.type
                    pageFileName = filename + "." + original.fileExtension
                    pageSaveAlert = error.localizedDescription
                }
            } catch is CancellationError {
                return
            } catch {
                if !Task.isCancelled { pageSaveAlert = error.localizedDescription }
            }
        }
    }

    private func openVision(_ mode: ReaderVisionMode, source: Int? = nil) {
        let enabled: Bool
        switch mode {
        case .panels: enabled=options.panelsEnabled
        case .bubbles: enabled=options.bubblesEnabled
        case .navigator: enabled=options.navigatorEnabled
        case .magnifier: enabled=options.magnifierEnabled
        }
        guard enabled, !loading, loadedChapterID == chapter?.id, !pages.isEmpty else { return }
        let target = exportTarget(source: source)
        let actualChapter: Int
        let actualPages: [MangaPage]
        let start: Int
        if let target, let i = chapters.firstIndex(where: { $0.id == target.chapterID }),
           let p = pagesForChapter(i).firstIndex(of: target.page) {
            actualChapter = target.chapterID
            actualPages = pagesForChapter(i)
            start = p
        } else if mode == .navigator, let ch = chapter {
            actualChapter = ch.id; actualPages = pages
            start = min(max(shown,0),pages.count-1)
        } else { return }
        pauseForInteraction()
        Haptics.tap()
        pendingVisionJump = nil
        visionSession = ReaderVisionSession(mode: mode, chapterID: actualChapter, pages: actualPages,
                                            start: start, rtl: options.rtl,
                                            referer: LibSite.current.isManga ? LibSite.current.referer : LibSite.manga.referer)
    }

    private func returnFromVision() {
        guard let target = pendingVisionJump else { return }
        pendingVisionJump = nil
        // The measured strip anchor may be in an already loaded adjacent
        // chapter. Commit it using the same existing transition path.
        if vertical && target.chapterID != chapter?.id {
            updateStrip(ReaderStripKey(chapterID: target.chapterID, sourceIndex: target.page), fraction: 0, end: false)
        }
        guard chapter?.id == target.chapterID, loadedChapterID == target.chapterID,
              pages.indices.contains(target.page) else { return }
        seek(target.page)
    }

    @ViewBuilder private func visionPageAction(_ title: String, symbol: String, action: @escaping (Int?) -> Void) -> some View {
        if !vertical && exportableSourceIndices.count > 1 {
            Menu {
                ForEach(exportableSourceIndices, id: \.self) { source in
                    Button("Страница \(pages[source].commentPage)") { action(source) }
                }
            } label: { Label(title, systemImage: symbol) }
        } else {
            Button { action(nil) } label: { Label(title, systemImage: symbol) }
                .disabled(!pageDownloadAvailable)
        }
    }

    @ViewBuilder private var visionControl: some View {
        if options.hasVisionTools {
            Menu {
                if options.magnifierEnabled {
                    visionPageAction("Умная лупа", symbol: "magnifyingglass") { openVision(.magnifier, source: $0) }
                }
                if options.panelsEnabled {
                    visionPageAction("Панельное чтение", symbol: "rectangle.split.2x2") { openVision(.panels, source: $0) }
                }
                if options.bubblesEnabled {
                    visionPageAction("Smart Bubble 2.0", symbol: "text.bubble") { openVision(.bubbles, source: $0) }
                }
                if options.navigatorEnabled {
                    Button { openVision(.navigator) } label: { Label("Навигатор страниц", systemImage: "square.grid.3x3") }
                }
            } label: {
                Image(systemName: "sparkles").frame(minWidth: 44, minHeight: 44)
            }.disabled(loading || pages.isEmpty || loadedChapterID != chapter?.id)
                .accessibilityLabel("Reader Vision")
        }
    }

    private var extraControls: some View {
        HStack(spacing: 6) {
            Menu {
                if visibleSourceIndices.count > 1 {
                    ForEach(visibleSourceIndices, id: \.self) { source in
                        let p = pages[source].commentPage
                        let marked = bookmarks.forTitle(novel.readKey).contains {
                            !$0.isText && $0.chapterID == chapter?.id && ($0.mangaSourcePage ?? $0.position + 1) == p
                        }
                        Button { toggleBookmark(source: source) } label: {
                            Label(marked ? "Удалить закладку · стр. \(p)" : "Добавить закладку · стр. \(p)", systemImage: marked ? "bookmark.slash" : "bookmark")
                        }
                    }
                } else {
                    Button { toggleBookmark() } label: {
                        Label(pageBookmark == nil ? "Добавить закладку" : "Удалить закладку",
                              systemImage: pageBookmark == nil ? "bookmark" : "bookmark.slash")
                    }.disabled(activePage == nil)
                }
                Button { pauseForInteraction(); showBookmarks = true } label: {
                    Label("Все закладки", systemImage: "book.closed")
                }
            } label: {
                Image(systemName: pageBookmark == nil ? "bookmark" : "bookmark.fill")
                    .foregroundStyle(pageBookmark == nil ? Color.primary : Theme.accent)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("Закладки")
            if !vertical && exportableSourceIndices.count > 1 {
                Menu {
                    ForEach(exportableSourceIndices, id: \.self) { source in
                        Button {
                            saveCurrentPage(source: source)
                        } label: {
                            Label("Страница \(pages[source].commentPage)", systemImage: "arrow.down.to.line")
                        }
                    }
                } label: {
                    pageDownloadIcon
                }
                .disabled(savingPage)
                .accessibilityLabel("Сохранить страницу разворота")
            } else {
                Button { saveCurrentPage() } label: { pageDownloadIcon }
                    .disabled(savingPage || !pageDownloadAvailable)
                    .accessibilityLabel("Сохранить текущую страницу")
            }
            visionControl
        }
    }

    private var lowerChrome: some View {
        VStack(alignment: .trailing, spacing: 8) {
            if vertical && !loading && !pages.isEmpty && loadedChapterID == chapter?.id {
                commentControl
                    .mangaReaderGlass(Capsule())
                    .padding(.trailing, 12)
            }
            bottomBar
        }
        .foregroundStyle(.primary)
    }

    private var progressText: String {
        pages.isEmpty ? "…" : "\(sliding ? Int(sliderValue) + 1 : min(shown + 1, pages.count)) / \(pages.count)"
    }

    private var pageReadout: some View {
        Text(progressText)
            .font(.footnote.weight(.semibold).monospacedDigit())
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityHidden(pages.count > 1)
    }

    private var pageSeekSlider: some View {
        Slider(value: $sliderValue, in: 0...Double(max(1, pages.count - 1)), step: 1) { editing in
            if editing { pauseForInteraction() }
            sliding = editing
            if !editing { seek(Int(sliderValue)) }
        }
        .tint(Theme.accent)
        .controlSize(.small)
        .frame(minHeight: 44)
        .accessibilityLabel("Страница")
        .accessibilityValue(progressText)
        .onAppear { sliderValue = Double(min(shown, max(pages.count - 1, 0))) }
        .onChange(of: shown) { v in
            if !sliding { sliderValue = Double(min(v, pages.count - 1)) }
        }
        .onChange(of: pages.count) { _ in
            sliderValue = Double(min(shown, max(pages.count - 1, 0)))
        }
        .onChange(of: sliderValue) { _ in
            if sliding { Haptics.select() }
        }
    }

    private var autoSpeedControl: some View {
        HStack(spacing: 8) {
            Button { setAuto(!autoOn) } label: {
                Image(systemName: autoOn ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(autoOn ? Theme.accent : Color.primary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(autoOn ? "Остановить автопрокрутку" : "Запустить автопрокрутку")
            .disabled(pages.isEmpty || loading)
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "tortoise.fill").font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Slider(value: bind(\.speed, $autoSpeed), in: 15...240, step: 5)
                .tint(Theme.accent)
                .frame(minHeight: 44)
                .accessibilityLabel("Скорость автопрокрутки")
                .accessibilityValue("\(Int(effSpeed))")
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: "hare.fill").font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text("\(Int(effSpeed))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityHidden(true)
        }
    }

    private var pageProgressIsland: some View {
        Group {
            if pages.count > 1 {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(spacing: 0) {
                        pageReadout
                        pageSeekSlider
                    }
                    .padding(.vertical, 4)
                } else {
                    HStack(spacing: 10) {
                        pageSeekSlider
                        pageReadout
                    }
                }
            } else {
                pageReadout
                    .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 44)
        .mangaReaderGlass(Capsule())
    }

    private func chapterNavButton(_ delta: Int) -> some View {
        Button { go(delta) } label: {
            Image(systemName: delta < 0 ? "backward.end" : "forward.end")
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Circle())
        }
        .disabled(delta < 0 ? index == 0 : index + 1 >= chapters.count)
        .accessibilityLabel(delta < 0 ? "Предыдущая глава" : "Следующая глава")
        .mangaReaderGlass(Circle())
    }

    private var readerToolIsland: some View {
        HStack(spacing: 4) {
            extraControls
            if !vertical { commentControl }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 48)
        .mangaReaderGlass(Capsule())
    }

    private var chapterNavigationIslands: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                chapterNavButton(-1)
                readerToolIsland
                chapterNavButton(1)
            }
            // Large accessibility text or a very narrow viewport: keep every tool accessible.
            VStack(spacing: 8) {
                readerToolIsland
                HStack {
                    chapterNavButton(-1)
                    Spacer(minLength: 0)
                    chapterNavButton(1)
                }
            }
        }
        .font(.body.weight(.medium))
    }

    private var bottomBar: some View {
        GlassGroup(spacing: 4) {
            VStack(spacing: 8) {
                if vertical {
                    VStack(spacing: 2) {
                        autoSpeedControl
                        if !autoNote.isEmpty {
                            Text(autoNote).font(.caption).foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.bottom, 6)
                        }
                    }
                    .padding(.horizontal, 10)
                    .mangaReaderGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                pageProgressIsland
                chapterNavigationIslands
            }
        }
        .foregroundStyle(.primary)
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            Group {
            if !pages.isEmpty, loadedChapterID == chapter?.id {
                if vertical {
                    MangaStrip(pages: stripPages, keys: stripKeys, position: flatPosition, jump: jumpTick,
                               autoBG: effAutoBG, options: options,
                               onTap: handleTap, onZoom: { page in
                                   pauseForInteraction()
                                   zoomPage = page
                               }, onZoomInteraction: {
                                   if autoOn { setAuto(false) }
                               }, onPosition: { [epoch = loadEpoch] key, fraction, end in
                                   guard epoch == loadEpoch else { return }
                                   updateStrip(key, fraction: fraction, end: end)
                               }, onScrollView: { [epoch = loadEpoch] view in
                                   if epoch == loadEpoch { scroller.scrollView = view }
                               }, end: AnyView(endCard(onTap: handleTap, chapterIndex: stripChapterIndices.last)))
                        .id("v\(loadEpoch)")
                        .modifier(MangaImmersiveLayout(enabled: options.immersive))
                } else {
                    pagedView
                        .id("p\(index)-\(effAnim)-\(options.direction)-\(options.fit)-\(options.crop)-\(options.doubleTap)-\(options.doubleTapScale)-\(effAutoBG)-\(reduceMotion)-\(options.spreadsEnabled)")
                        .modifier(MangaImmersiveLayout(enabled: options.immersive))
                }
            }
            }
            .modifier(GrayIf(on: effGray))
            if effDim > 0.001 {
                Color.black.opacity(effDim).ignoresSafeArea().allowsHitTesting(false)
            }
            if effWarm > 0.001 {
                Color(red: 1, green: 0.6, blue: 0.2).opacity(effWarm * 0.5).ignoresSafeArea().allowsHitTesting(false)
            }
            if loading {
                ProgressView().tint(.white)
            }
            if let e = error {
                VStack(spacing: 10) {
                    Text(e).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center)
                    Button("Повторить") { loadEpoch += 1 }
                }
                .padding(24)
            }

            VStack {
                if !chromeHidden { topBar.transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity)) }
                Spacer()
                if !chromeHidden { lowerChrome.transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity)) }
                else if let page = ReaderChromePolicy.hiddenProgressPage(
                    enabled: options.showProgress, chromeHidden: chromeHidden,
                    chapterReady: !loading && loadedChapterID == chapter?.id,
                    index: shown, count: pages.count
                ) {
                    Text("\(page) / \(pages.count)")
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .mangaReaderGlass(Capsule())
                        .padding(.bottom, 6)
                        .allowsHitTesting(false)
                        .accessibilityLabel("Страница \(page) из \(pages.count)")
                }
            }
        }
        .onChange(of: shown) { _ in if !vertical { persistPos() } }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                prefetchWindow.cancel()
                if autoOn { pauseForInteraction(); chromeHidden = false }
                persistPos(snapshot: true)
                ReadPosStore.shared.flush()
            }
            else {
                MangaOrientationDelegate.apply(options.orientation)
                refreshResources(restartPreload: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
            refreshResources()
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: DispatchQueue.main)) { _ in
            refreshResources()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification).receive(on: DispatchQueue.main)) { _ in
            memoryConstrained = true
            refreshResources(restartPreload: true)
        }
        .onChange(of: reduceMotion) { _ in scroller.applyBudget(resourceBudget, reduceMotion: reduceMotion) }
        .statusBarHidden(chromeHidden && options.immersive)
        .persistentSystemOverlays(chromeHidden && options.immersive ? .hidden : .visible)
        .task(id: loadEpoch) { await load() }
        .task(id: neighborRequestKey) { await prepareNeighbors() }
        .onChange(of: current) { v in
            ReaderDiagnostics.event("PagedSelectionChanged")
            Haptics.select()
            if !vertical && v < pages.count {
                if stripPosition.page != v { stripPosition = MangaStripPosition(page: v) }
                preload(from: v)
            }
        }
        .onChange(of: scrollPage) { v in
            scroller.invalidateReadiness()
            ReaderDiagnostics.event("StripSelectionChanged")
            if vertical && v < pages.count { preload(from: v) }
        }
        .onChange(of: vertical) { v in
            guard loadedChapterID == chapter?.id, !loading, !pages.isEmpty else { return }
            if v {
                scrollPage = min(current, pages.count - 1)
                if stripPosition.page != scrollPage { stripPosition = MangaStripPosition(page: scrollPage) }
                jumpTick += 1
            } else {
                stripPosition = measuredStripPosition
                current = min(stripPosition.page, pages.count - 1)
                scroller.scrollView = nil
            }
            if !v && autoOn { setAuto(false) }
        }
        .onChange(of: effSpeed) { v in scroller.speed = CGFloat(v) }
        .onChange(of: options.keepAwake) { UIApplication.shared.isIdleTimerDisabled = $0 }
        .onChange(of: options.orientation) { MangaOrientationDelegate.apply($0) }
        .onChange(of: options.seamlessEnabled) { enabled in
            if !enabled { chapterWindow.removeAll(); seamlessSession = false }
        }
        .onChange(of: options.prefetch) { _ in if !pages.isEmpty { preload(from: shown) } }
        .onChange(of: prefs) { v in
            if let d = try? JSONEncoder().encode(v) { UserDefaults.standard.set(d, forKey: "manga.tprefs.\(novel.id)") }
        }
        .onChange(of: titleMode) { v in
            UserDefaults.standard.set(v, forKey: "manga.mode.\(novel.id)")
        }
        .sheet(isPresented: $showSettings) {
            MangaReaderSettings(titleMode: $titleMode, defaultMode: $defaultMode, own: ownBinding,
                                anim: bind(\.anim, $anim), autoBG: bind(\.autoBG, $gAutoBG),
                                autoNext: bind(\.autoNext, $autoNext), speed: bind(\.speed, $autoSpeed),
                                dim: bind(\.dim, $gDim), warm: bind(\.warm, $gWarm), gray: bind(\.gray, $gGray),
                                options: advancedBinding, detected: automaticStrip ? "лента" : "страницы", resetTitle: resetTitleSettings)
        }
        .sheet(isPresented: $showChapters) {
            MangaChapterPicker(chapters: chapters, current: index, readKey: novel.readKey) { i in
                guard i != index else { return }
                Haptics.tap()
                changeChapter(i)
            }
        }
        .sheet(item: $commentsContext) { context in
            if let c = chapters.first(where: { $0.id == context.chapterID }) {
                ChapterCommentsView(chapter: c, context: context,
                                    vm: commentsCache.vm(c, novel: novel))
                    // One native detent: list gestures cannot switch sheet height.
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: $showBookmarks) {
            BookmarksSheet(titleKey: novel.readKey, titleName: novel.displayTitle, showHighlights: false,
                           onBookmark: openBookmark, onHighlight: { _ in })
        }
        .alert("Сохранение страницы", isPresented: Binding(get: { pageSaveAlert != nil }, set: { if !$0 { pageSaveAlert = nil } })) {
            if pageFile != nil {
                Button("Сохранить в Файлы") { showingPageFileExporter = true }
            }
            Button("Закрыть", role: .cancel) { pageFile = nil }
        } message: {
            Text(pageSaveAlert ?? "")
        }
        .fileExporter(isPresented: $showingPageFileExporter, document: pageFile,
                      contentType: pageFileType, defaultFilename: pageFileName) { result in
            pageFile = nil
            switch result {
            case .success:
                Haptics.success()
                pageSaveNotice = "Страница сохранена в Файлы"
            case .failure(let error):
                pageSaveAlert = error.localizedDescription
            }
        }
        .onChange(of: showingPageFileExporter) { presented in
            if !presented {
                // A cancelled exporter may not call its completion handler.
                pageFile = nil
            }
        }
        .overlay(alignment: .top) {
            if let notice = pageSaveNotice {
                Label(notice, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .padding(12)
                    .mangaReaderGlass(Capsule())
                    .padding(.horizontal, 12)
                    .padding(.top, 62)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
                    .task(id: notice) {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        if !Task.isCancelled, pageSaveNotice == notice { pageSaveNotice = nil }
                    }
            }
        }
        .sheet(item: $zoomPage) { page in MangaZoomSheet(page: page, options: options) }
        .sheet(item: $visionSession, onDismiss: returnFromVision) { session in
            if session.mode == .navigator {
                ReaderVisionNavigator(session: session) { page in
                    pendingVisionJump = (session.chapterID, page)
                }
            } else if session.mode == .bubbles {
                ReaderBubbleView(session: session) { page in
                    pendingVisionJump = page != session.start ? (session.chapterID,page) : nil
                }
            } else if session.mode == .magnifier {
                MangaMagnifierView(session: session) { page in
                    pendingVisionJump = page != session.start ? (session.chapterID,page) : nil
                }
            } else {
                ReaderVisionGuidedView(session: session) { page in
                    if page != session.start { pendingVisionJump = (session.chapterID, page) }
                    else { pendingVisionJump = nil }
                }
            }
        }
        .task(id: index) {
            // Пока читаешь начало главы, тихо подгружаем первые комментарии к ней.
            guard !offlineOnly else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let c = chapter else { return }
            commentsCache.prefetch(c, novel: novel)
        }
        .onAppear {
            refreshResources()
            UIApplication.shared.isIdleTimerDisabled = options.keepAwake
            MangaOrientationDelegate.apply(options.orientation)
        }
        .onDisappear {
            persistPos(snapshot: true)
            ReadPosStore.shared.flush()
            UIApplication.shared.isIdleTimerDisabled = false
            MangaOrientationDelegate.apply("auto")
            prefetchWindow.cancel()
            historyTask?.cancel()
            pageSaveTask?.cancel()
            autoOn = false
            scroller.stop()
            scroller.detach()
            ReaderPageCache.clear()
        }
    }

    /// Only the visible lower control opens comments; freeze the source page while the sheet is open.
    private func openComments(page: Int, chapterID: Int) {
        guard !offlineOnly, !chromeHidden, commentsContext == nil, !loading, loadedChapterID == chapterID,
              chapter?.id == chapterID,
              let context = ReaderCommentContext(chapterID: chapterID,
                                                  pageNumbers: pages.map(\.commentPage),
                                                  initialPage: page) else { return }
        pauseForInteraction()
        Haptics.tap()
        commentsContext = context
    }

    private func scheduleHistory(_ ch: NovelChapter) {
        historyTask?.cancel()
        HistoryStore.current.recordChapter(anime: novel, chapterID: ch.id, title: ch.title)
    }

    private func load() async {
        guard let ch = chapter else { return }
        let token = ReaderChapterLoadToken(epoch: loadEpoch, chapterID: ch.id)
        let span = ReaderDiagnostics.begin("ChapterLoad")
        defer { ReaderDiagnostics.end("ChapterLoad", span) }
        let bookmark = pendingBookmark?.chapterID == ch.id ? pendingBookmark : nil
        let saved = bookmark.map { ReadPos(c: ch.id, p: $0.position, b: 0, pct: 0, t: 0,
                                            mangaFraction: $0.mangaFraction, mangaSourcePage: $0.mangaSourcePage) }
            ?? chapterPositions[ch.id] ?? ReadPosStore.shared.get(novel.readKey).flatMap { $0.c == ch.id ? $0 : nil }
        prefetchWindow.cancel()
        loading = true
        loadedChapterID = nil
        error = nil
        pages = []
        chapterWindow.removeAll()
        seamlessSession = false
        current = 0
        scrollPage = 0
        stripPosition = MangaStripPosition()
        sliderValue = 0
        sliding = false
        reachedEnd = false
        scroller.scrollView = nil
        do {
            let result: [MangaPage]
            if let local = MangaService.localPages(novel: novel.id, chapter: ch.id) { result = local }
            else if offlineOnly { throw OfflineChapterPolicy.LocalError.unavailable }
            else if let slug = novel.slugUrl { result = try await MangaService.pages(slug: slug, chapter: ch, novelID: novel.id) }
            else { throw APIError.badURL }
            guard !Task.isCancelled, token.matches(epoch: loadEpoch, chapterID: chapter?.id) else { return }
            pages = result
            if result.isEmpty {
                error = "У главы нет страниц или она недоступна."
            } else {
                if let saved {
                    stripPosition = MangaStripPosition.restore(saved, sourcePages: result.map(\.commentPage))
                    current = stripPosition.page
                    scrollPage = current
                }
                if bookmark != nil { pendingBookmark = nil }
                sliderValue = Double(current)
                loadedChapterID = ch.id
                ReadStore.shared.mark(novel.readKey, ch.id)
                if !offlineOnly { SiteSync.view(novelID: novel.id, chapterID: ch.id) }
                scheduleHistory(ch)
                if !offlineOnly { DownloadManager.shared.prefetch(novel: novel, chapters: chapters, index: index) }
                if options.seamlessEnabled && vertical { seamlessSession = true; chapterWindow[index] = result }
                preload(from: current)
            }
        } catch {
            guard !Task.isCancelled, token.matches(epoch: loadEpoch, chapterID: chapter?.id) else { return }
            self.error = error.localizedDescription
        }
        guard !Task.isCancelled, token.matches(epoch: loadEpoch, chapterID: chapter?.id) else { return }
        loading = false
        persistPos()
    }
}

// MARK: - Ранобэ: постраничное чтение
enum NovelPage: Identifiable {
    case text(Int, NSAttributedString)
    case image(Int, URL, sourceID: Int)

    var id: Int {
        switch self {
        case .text(let i, _), .image(let i, _, _): return i
        }
    }
}

/// Режет текст главы на страницы по размеру экрана средствами TextKit.
enum NovelPaginator {
    static func font(_ size: CGFloat, serif: Bool, bold: Bool = false, italic: Bool = false) -> UIFont {
        var d = UIFont.systemFont(ofSize: size).fontDescriptor
        if serif, let s = d.withDesign(.serif) { d = s }
        var traits = d.symbolicTraits
        if bold { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        if let t = d.withSymbolicTraits(traits) { d = t }
        return UIFont(descriptor: d, size: size)
    }

    static func split(_ text: NSAttributedString, size: CGSize) -> [NSRange] {
        let storage = NSTextStorage(attributedString: text)
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let ns = text.string as NSString
        var ranges: [NSRange] = []
        var loc = 0
        while loc < text.length && ranges.count < 3000 {
            guard !Task.isCancelled else { return [] }
            let tc = NSTextContainer(size: size)
            tc.lineFragmentPadding = 0
            lm.addTextContainer(tc)
            let glyphs = lm.glyphRange(for: tc)
            if glyphs.length == 0 { break }
            var r = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            loc = NSMaxRange(r)
            while r.length > 0 && ns.character(at: r.location) == 10 {
                r.location += 1
                r.length -= 1
            }
            if r.length > 0 { ranges.append(r) }
        }
        return ranges
    }

    static func paginate(blocks: [ReaderBlock], title: String, size: CGSize, fontSize: CGFloat,
                         serif: Bool, lineGap: CGFloat, color: UIColor,
                         bodyAlign: NSTextAlignment = .natural, firstIndent: CGFloat = 0,
                         family: String = "", allBold: Bool = false) -> [NovelPage] {
        let fam = family, ab = allBold
        func font(_ size: CGFloat, serif: Bool, bold: Bool = false, italic: Bool = false) -> UIFont {
            let b = bold || ab
            if !fam.isEmpty, let base = UIFont(name: fam, size: size) {
                var traits = base.fontDescriptor.symbolicTraits
                if b { traits.insert(.traitBold) }
                if italic { traits.insert(.traitItalic) }
                if let d = base.fontDescriptor.withSymbolicTraits(traits) { return UIFont(descriptor: d, size: size) }
                return base
            }
            return NovelPaginator.font(size, serif: serif, bold: b, italic: italic)
        }
        var pages: [NovelPage] = []
        let text = NSMutableAttributedString()

        func style(spacing: CGFloat, before: CGFloat = 0, indent: CGFloat = 0,
                   align: NSTextAlignment = .natural, first: CGFloat = 0) -> NSParagraphStyle {
            let p = NSMutableParagraphStyle()
            p.lineSpacing = fontSize * lineGap
            p.paragraphSpacing = spacing
            p.paragraphSpacingBefore = before
            p.headIndent = indent
            p.firstLineHeadIndent = indent + first
            p.alignment = align
            p.lineBreakMode = .byWordWrapping
            return p
        }
        func add(_ s: String, _ f: UIFont, _ st: NSParagraphStyle) {
            text.append(NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: color, .paragraphStyle: st]))
        }
        var globalBase = 0
        func flush() {
            guard text.length > 0 else { return }
            for r in split(text, size: size) {
                let sub = NSMutableAttributedString(attributedString: text.attributedSubstring(from: r))
                sub.addAttribute(.heheBase, value: globalBase + r.location, range: NSRange(location: 0, length: sub.length))
                pages.append(.text(pages.count, sub))
            }
            globalBase += text.length
            text.deleteCharacters(in: NSRange(location: 0, length: text.length))
        }

        let body = font(fontSize, serif: serif)
        add(title + "\n", font(fontSize + 6, serif: serif, bold: true), style(spacing: fontSize))
        for b in blocks {
            if Task.isCancelled { return [] }
            switch b {
            case .paragraph(_, let t):
                add(t + "\n", body, style(spacing: fontSize * 0.6, align: bodyAlign, first: firstIndent))
            case .rich(_, let a):
                let st = style(spacing: fontSize * 0.6, align: bodyAlign, first: firstIndent)
                for run in a.runs {
                    let piece = String(a[run.range].characters)
                    let intent = run.inlinePresentationIntent ?? []
                    let f = font(fontSize, serif: serif, bold: intent.contains(.stronglyEmphasized),
                                 italic: intent.contains(.emphasized))
                    add(piece, f, st)
                }
                add("\n", body, st)
            case .heading(_, let t):
                add(t + "\n", font(fontSize + 4, serif: serif, bold: true),
                    style(spacing: fontSize * 0.6, before: fontSize * 0.6))
            case .quote(_, let t):
                add(t + "\n", font(fontSize, serif: serif, italic: true),
                    style(spacing: fontSize * 0.6, indent: 14))
            case .rule:
                add("* * *\n", body, style(spacing: fontSize * 0.6, align: .center))
            case .image(let id, let u):
                flush()
                pages.append(.image(pages.count, u, sourceID: id))
            }
        }
        flush()
        return pages
    }
}

extension NSAttributedString.Key {
    /// Смещение первого символа страницы в тексте всей главы (нужно для выделений и закладок).
    static let heheBase = NSAttributedString.Key("hehe.base")
}

/// Накладывает цветные выделения на текст страницы.
func applyHighlights(_ t: NSAttributedString, _ list: [Highlight]) -> NSAttributedString {
    guard !list.isEmpty, t.length > 0,
          let base = t.attribute(.heheBase, at: 0, effectiveRange: nil) as? Int else { return t }
    let m = NSMutableAttributedString(attributedString: t)
    let page = NSRange(location: base, length: t.length)
    for h in list {
        let r = NSIntersectionRange(page, NSRange(location: h.start, length: h.length))
        guard r.length > 0 else { continue }
        let local = NSRange(location: r.location - base, length: r.length)
        m.addAttribute(.backgroundColor, value: h.uiColor, range: local)
        if !h.note.isEmpty {
            m.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: local)
        }
    }
    return m
}

extension NovelPage {
    var plainText: String {
        if case .text(_, let t) = self { return t.string }
        return ""
    }
}

final class PageTextUIView: UIView {
    var text = NSAttributedString() {
        didSet { setNeedsDisplay() }
    }
    /// Долгое нажатие: диапазон абзаца внутри страницы и его текст.
    var onLongPress: ((NSRange, String) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        let g = UILongPressGestureRecognizer(target: self, action: #selector(handleLong(_:)))
        g.minimumPressDuration = 0.5
        addGestureRecognizer(g)
    }

    @objc private func handleLong(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let cb = onLongPress, text.length > 0 else { return }
        let storage = NSTextStorage(attributedString: text)
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: CGSize(width: bounds.width, height: 100_000))
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc)
        lm.ensureLayout(for: tc)
        let idx = lm.characterIndex(for: g.location(in: self), in: tc, fractionOfDistanceBetweenInsertionPoints: nil)
        let ns = text.string as NSString
        guard idx < ns.length else { return }
        var r = ns.paragraphRange(for: NSRange(location: idx, length: 0))
        while r.length > 0, ns.character(at: NSMaxRange(r) - 1) == 10 { r.length -= 1 }
        guard r.length > 0 else { return }
        cb(r, ns.substring(with: r))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        let storage = NSTextStorage(attributedString: text)
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: CGSize(width: bounds.width, height: 100_000))
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc)
        let r = lm.glyphRange(for: tc)
        lm.drawBackground(forGlyphRange: r, at: .zero)
        lm.drawGlyphs(forGlyphRange: r, at: .zero)
    }
}

struct PageText: UIViewRepresentable {
    let text: NSAttributedString
    var onLongPress: ((NSRange, String) -> Void)? = nil

    func makeUIView(context: Context) -> PageTextUIView {
        let v = PageTextUIView()
        v.text = text
        v.onLongPress = onLongPress
        return v
    }

    func updateUIView(_ v: PageTextUIView, context: Context) {
        v.onLongPress = onLongPress
        if !v.text.isEqual(to: text) { v.text = text }
    }
}

/// Одна страница книги: текст или иллюстрация на фоне темы, с номером внизу.
struct NovelPageCard: View {
    let page: NovelPage
    let number: Int
    let total: Int
    let bg: Color
    let fg: Color
    let margins: UIEdgeInsets
    let onTap: (CGFloat) -> Void
    var highlights: [Highlight] = []
    var onLongPress: ((NSRange, String) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - margins.left - margins.right
            let h = geo.size.height - margins.top - margins.bottom
            ZStack {
                bg
                Group {
                    switch page {
                    case .text(_, let t):
                        PageText(text: applyHighlights(t, highlights), onLongPress: { local, str in
                            let base = (t.attribute(.heheBase, at: 0, effectiveRange: nil) as? Int) ?? 0
                            onLongPress?(NSRange(location: base + local.location, length: local.length), str)
                        })
                    case .image(_, let u, _):
                        FitImage(url: u)
                    }
                }
                .frame(width: w, height: h, alignment: .topLeading)
                .position(x: margins.left + w / 2, y: margins.top + h / 2)

                Text("\(number) / \(total)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(fg.opacity(0.45))
                    .position(x: geo.size.width / 2, y: geo.size.height - max(margins.bottom / 2 - 12, 20))
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { v in onTap(v.location.x / max(geo.size.width, 1)) })
        }
        .ignoresSafeArea()
    }
}

// MARK: - Ранобэ: читалка
func readerPalette(_ id: String) -> (bg: UIColor, fg: UIColor) {
    switch id {
    case "sepia": return (UIColor(red: 0.96, green: 0.93, blue: 0.85, alpha: 1), UIColor(red: 0.23, green: 0.18, blue: 0.18, alpha: 1))
    case "light": return (.white, UIColor(white: 0.1, alpha: 1))
    case "black": return (.black, UIColor(white: 0.85, alpha: 1))
    case "quiet": return (UIColor(white: 0.27, alpha: 1), UIColor(white: 0.72, alpha: 1))
    case "paper": return (UIColor(white: 0.93, alpha: 1), UIColor(white: 0.12, alpha: 1))
    case "accent": return (.white, .black)
    case "focus": return (UIColor(red: 0.99, green: 0.98, blue: 0.95, alpha: 1), UIColor(white: 0.1, alpha: 1))
    default: return (UIColor(white: 0.07, alpha: 1), UIColor(white: 0.9, alpha: 1))
    }
}

func readerThemeIsDark(_ id: String) -> Bool { id == "dark" || id == "black" || id == "quiet" }

/// Панель «Темы и настройки» в стиле Apple Books.
struct NovelReaderSettings: View {
    @Binding var fontSize: Double
    @Binding var lineGap: Double
    @Binding var serif: Bool
    @Binding var family: String
    @Binding var bold: Bool
    @Binding var theme: String
    @Binding var margin: Double
    @Binding var justify: Bool
    @Binding var indent: Bool
    @Binding var dim: Double
    @Binding var warm: Double
    @Binding var mode: String
    @Binding var anim: String
    let activeTheme: String
    let canSearch: Bool
    let downloaded: Bool
    let onSearch: () -> Void
    let onBookmarks: () -> Void
    let onDownload: () -> Void

    struct Snap {
        var fs = 18.0, lg = 0.4, serif = true, family = "", bold = false, margin = 24.0
        var justify = false, indent = false, theme = "dark", mode = "pages", anim = "book"
        var dim = 0.0, warm = 0.0
    }

    @State private var lg = 0.4
    @State private var mg = 24.0
    @State private var brightness = Double(UIScreen.main.brightness)
    @State private var showCustom = false
    @State private var layoutOn = false
    @State private var snap = Snap()
    @Environment(\.dismiss) private var dismiss

    private var isDark: Bool { readerThemeIsDark(activeTheme) }
    private var boldOn: Bool { bold || activeTheme == "accent" }
    private let glass = Color.primary.opacity(0.08)

    private let tiles: [(id: String, title: String, serif: Bool, bold: Bool)] = [
        ("light", "Оригинал", false, false), ("quiet", "Тишина", true, false), ("paper", "Бумага", false, false),
        ("accent", "Акцент", false, true), ("sepia", "Покой", true, false), ("focus", "Фокус", true, false)
    ]

    private let fonts: [(id: String, title: String)] = [
        ("orig", "Исходный"), ("sans", "Без засечек"), ("Georgia", "Georgia"), ("Palatino-Roman", "Palatino"),
        ("IowanOldStyle-Roman", "Iowan Old Style"), ("Charter-Roman", "Charter"), ("AvenirNext-Regular", "Avenir Next")
    ]

    // MARK: главная панель

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Button { dismiss() } label: { roundIcon("xmark") }.buttonStyle(.plain)
                Text("Темы и настройки").font(.headline)
                Spacer()
            }

            HStack(spacing: 12) {
                HStack(spacing: 0) {
                    Button { step(-1) } label: {
                        Text("A").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    Divider().frame(height: 28)
                    Button { step(1) } label: {
                        Text("A").font(.system(size: 28, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 50)
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .background(glass, in: Capsule())

                HStack(spacing: 0) {
                    modeMenu
                    appearanceMenu
                }
                .frame(width: 150)
                .background(glass, in: Capsule())
            }

            HStack(spacing: 12) {
                Image(systemName: "sun.min").font(.system(size: 15))
                Slider(value: $brightness, in: 0.02...1).tint(.primary)
                Image(systemName: "sun.max").font(.system(size: 21))
            }
            .foregroundStyle(.primary)
            .onChange(of: brightness) { v in UIScreen.main.brightness = CGFloat(v) }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(tiles, id: \.id) { tile($0) }
            }

            Button {
                snap = Snap(fs: fontSize, lg: lineGap, serif: serif, family: family, bold: bold, margin: margin,
                            justify: justify, indent: indent, theme: theme, mode: mode, anim: anim,
                            dim: dim, warm: warm)
                showCustom = true
            } label: {
                Label("Настроить", systemImage: "gearshape")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(.primary)
                    .background(glass, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(isDark ? .dark : .light)
        .presentationDetents([.height(610)])
        .presentationDragIndicator(.hidden)
        .onAppear { lg = lineGap; mg = margin }
        .sheet(isPresented: $showCustom) { customize }
    }

    private func roundIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 46, height: 46)
            .glassShape(Circle())
    }

    private func step(_ d: Double) {
        let v = min(34, max(12, fontSize + d))
        if v != fontSize { fontSize = v; Haptics.select() }
    }

    private func tile(_ t: (id: String, title: String, serif: Bool, bold: Bool)) -> some View {
        let p = readerPalette(t.id)
        let on = activeTheme == t.id
        return Button {
            Haptics.select()
            theme = t.id
        } label: {
            VStack(spacing: 4) {
                Text("Aa").font(.system(size: 40, weight: t.bold ? .bold : .regular, design: t.serif ? .serif : .default))
                Text(t.title).font(.system(size: 15, weight: .medium, design: t.serif ? .serif : .default))
            }
            .foregroundStyle(Color(p.fg))
            .frame(maxWidth: .infinity, minHeight: 112)
            .background(Color(p.bg), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.primary, lineWidth: on ? 3.5 : 0))
        }
        .buttonStyle(.plain)
    }

    private var modeMenu: some View {
        Menu {
            Picker("Режим чтения", selection: $mode) {
                Label("Горизонтально", systemImage: "rectangle.split.2x1").tag("pages")
                Label("Вертикально", systemImage: "rectangle.split.1x2").tag("scroll")
            }
            if mode == "pages" {
                Menu {
                    Picker("Листание", selection: $anim) {
                        Text("Сдвиг").tag("slide")
                        Text("Плавно").tag("fade")
                        Text("Как в книге").tag("book")
                    }
                } label: {
                    Label("Анимация листания", systemImage: "book")
                }
            }
        } label: {
            Image(systemName: "doc.plaintext")
                .font(.system(size: 22))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 50)
        }
    }

    private var appearance: String {
        switch theme {
        case "auto", "ambient", "black": return theme
        case "dark", "quiet": return "dark"
        default: return "light"
        }
    }

    private var appearanceIcon: String {
        switch appearance {
        case "dark", "black": return "moon.stars"
        case "auto": return "circle.lefthalf.filled"
        case "ambient": return "sun.max"
        default: return "sunrise"
        }
    }

    private var appearanceMenu: some View {
        Menu {
            Picker("Оформление", selection: Binding(get: { appearance }, set: { v in
                switch v {
                case "light":
                    if readerThemeIsDark(theme) || theme == "auto" || theme == "ambient" { theme = "light" }
                case "dark":
                    if theme != "quiet" { theme = "dark" }
                default:
                    theme = v
                }
            })) {
                Label("Светлая", systemImage: "sunrise").tag("light")
                Label("Тёмная", systemImage: "moon.stars").tag("dark")
                Label("Чёрная (AMOLED)", systemImage: "moon.fill").tag("black")
                Label("Как на устройстве", systemImage: "circle.lefthalf.filled").tag("auto")
                Label("Как вокруг", systemImage: "sun.max").tag("ambient")
            }
        } label: {
            Image(systemName: appearanceIcon)
                .font(.system(size: 22))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, minHeight: 50)
        }
    }

    // MARK: экран «Настройка темы»

    private var fontChoice: Binding<String> {
        Binding(get: { family.isEmpty ? (serif ? "orig" : "sans") : family },
                set: { v in
                    switch v {
                    case "orig": serif = true; family = ""
                    case "sans": serif = false; family = ""
                    default: family = v
                    }
                })
    }

    private var fontTitle: String { fonts.first { $0.id == fontChoice.wrappedValue }?.title ?? "Исходный" }

    private func previewFont(_ size: CGFloat) -> Font {
        let w: Font.Weight = boldOn ? .semibold : .regular
        if !family.isEmpty { return Font.custom(family, size: size).weight(w) }
        return .system(size: size, weight: w, design: serif ? .serif : .default)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.title3.weight(.bold)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func toggleRow(_ title: String, icon: String? = nil, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 14) {
            if let icon { Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(width: 26) }
            Toggle(title, isOn: on).tint(Theme.accent)
        }
        .font(.system(size: 17))
        .frame(minHeight: 54)
    }

    private func sliderRow(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, step: Double? = nil,
                           _ fmt: String, commit: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 16))
                Spacer()
                Text(fmt).font(.system(size: 15).monospacedDigit()).foregroundStyle(.secondary)
            }
            if let step {
                Slider(value: v, in: range, step: step) { if !$0 { commit?() } }.tint(Theme.accent)
            } else {
                Slider(value: v, in: range) { if !$0 { commit?() } }.tint(Theme.accent)
            }
        }
        .padding(.vertical, 10)
    }

    private func actionRow(_ title: String, _ icon: String, enabled: Bool = true, tint: Color = .primary,
                           _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.system(size: 18, weight: .semibold)).frame(width: 26)
                Text(title).font(.system(size: 17))
                Spacer()
            }
            .foregroundStyle(enabled ? tint : Color.secondary)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func restore() {
        fontSize = snap.fs; lineGap = snap.lg; serif = snap.serif; family = snap.family; bold = snap.bold
        margin = snap.margin; justify = snap.justify; indent = snap.indent; theme = snap.theme
        mode = snap.mode; anim = snap.anim; dim = snap.dim; warm = snap.warm
        lg = snap.lg; mg = snap.margin
    }

    private func reset() {
        fontSize = 18; lineGap = 0.4; serif = true; family = ""; bold = false
        margin = 24; justify = false; indent = false; theme = "auto"
        dim = 0; warm = 0
        lg = 0.4; mg = 24
    }

    private var customize: some View {
        let p = readerPalette(activeTheme)
        return VStack(spacing: 0) {
            ZStack {
                Text("Настройка темы").font(.headline)
                HStack {
                    Button { restore(); showCustom = false } label: { roundIcon("xmark") }.buttonStyle(.plain)
                    Spacer()
                    Button { showCustom = false } label: {
                        Image(systemName: "checkmark")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(Color(.systemBackground))
                            .frame(width: 46, height: 46)
                            .background(Color.primary, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 10)

            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Aa").font(.system(size: 46, weight: .bold)).padding(.leading, 4)
                        Text("Жизнь — странная штука, однако: никогда не знаешь, чего от нее ждать… Достаточно подружиться с одной красавицей, как все твои лучшие друзья в одночасье")
                            .font(previewFont(min(CGFloat(fontSize), 24)))
                            .lineSpacing(min(CGFloat(fontSize), 24) * CGFloat(lg))
                            .foregroundStyle(Color(p.fg))
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150, alignment: .topLeading)
                            .background(Color(p.bg), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .clipped()
                    }

                    sectionTitle("Текст")
                    card {
                        Menu {
                            Picker("Шрифт", selection: fontChoice) {
                                ForEach(fonts, id: \.id) { Text($0.title).tag($0.id) }
                            }
                        } label: {
                            HStack(spacing: 14) {
                                Text("Aa").font(.system(size: 18, weight: .semibold)).frame(width: 26)
                                Text("Шрифт").font(.system(size: 17))
                                Spacer()
                                Text(fontTitle).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                            }
                            .foregroundStyle(.primary)
                            .frame(minHeight: 54)
                        }
                        Divider().padding(.leading, 40)
                        toggleRow("Жирный шрифт", icon: "bold", $bold)
                    }

                    sectionTitle("Универсальный доступ и макет")
                    card {
                        toggleRow("Настроить", $layoutOn.animation())
                        if layoutOn {
                            Divider()
                            sliderRow("Межстрочный интервал", $lg, 0.15...0.9, "\(Int(lg * 100))%") { lineGap = lg }
                            Divider()
                            sliderRow("Поля", $mg, 8...48, step: 2, "\(Int(mg))") { margin = mg }
                            Divider()
                            toggleRow("Выравнивание по ширине", $justify)
                            Divider()
                            toggleRow("Красная строка", $indent)
                        }
                    }
                    if layoutOn {
                        Text("Выравнивание и красная строка работают при горизонтальном чтении.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
                            .offset(y: -10)
                    }

                    sectionTitle("Режим чтения")
                    card {
                        VStack(spacing: 12) {
                            Picker("", selection: $mode) {
                                Text("Горизонтально").tag("pages")
                                Text("Вертикально").tag("scroll")
                            }
                            .pickerStyle(.segmented)
                            if mode == "pages" {
                                Picker("", selection: $anim) {
                                    Text("Сдвиг").tag("slide")
                                    Text("Плавно").tag("fade")
                                    Text("Как в книге").tag("book")
                                }
                                .pickerStyle(.segmented)
                            }
                        }
                        .padding(.vertical, 14)
                    }

                    sectionTitle("Экран")
                    card {
                        sliderRow("Затемнение", $dim, 0...0.7, "\(Int(dim * 100))%")
                        Divider()
                        sliderRow("Тёплый свет", $warm, 0...0.5, "\(Int(warm * 200))%")
                    }

                    sectionTitle("Глава")
                    card {
                        actionRow("Поиск по главе", "magnifyingglass", enabled: canSearch) {
                            showCustom = false
                            onSearch()
                        }
                        Divider().padding(.leading, 40)
                        actionRow("Закладки и заметки", "bookmark") {
                            showCustom = false
                            onBookmarks()
                        }
                        Divider().padding(.leading, 40)
                        actionRow(downloaded ? "Удалить главу с телефона" : "Скачать главу",
                                  downloaded ? "trash" : "arrow.down.circle",
                                  tint: downloaded ? .red : .primary) {
                            onDownload()
                            Haptics.tap()
                        }
                    }

                    Button(role: .destructive) { reset() } label: {
                        Text("Сбросить тему")
                            .font(.system(size: 17))
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .padding(.bottom, 20)
                }
                .padding(.horizontal, 16)
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .preferredColorScheme(isDark ? .dark : .light)
        .presentationDetents([.large])
    }
}

private struct NovelScrollFrames: PreferenceKey {
    static var defaultValue: [NovelScrollTarget: CGRect] = [:]
    static func reduce(value: inout [NovelScrollTarget: CGRect], nextValue: () -> [NovelScrollTarget: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, next in next })
    }
}

private extension View {
    func novelScrollFrame(_ target: NovelScrollTarget) -> some View {
        background {
            GeometryReader { geo in
                Color.clear.preference(key: NovelScrollFrames.self,
                    value: [target: geo.frame(in: .named("novel-reader-scroll"))])
            }
        }
        .id(target)
    }
}

struct NovelReaderView: View {
    let novel: Anime
    let chapters: [NovelChapter]
    private let offlineOnly: Bool
    @State private var index: Int
    @State private var blocks: [ReaderBlock] = []
    @State private var loading = true
    @State private var error: String?
    @State private var debug = ""
    @AppStorage("reader.font") private var fontSize = 18.0
    @AppStorage("reader.theme") private var theme = "dark"
    @AppStorage("reader.serif") private var serif = true
    @AppStorage("reader.family") private var family = ""
    @AppStorage("reader.bold") private var bold = false
    @AppStorage("reader.lh") private var lineGap = 0.4
    @AppStorage("reader.margin") private var margin = 24.0
    @AppStorage("reader.justify") private var justify = false
    @AppStorage("reader.indent") private var indentOn = false
    @AppStorage("reader.dim") private var dimV = 0.0
    @AppStorage("reader.warm") private var warmV = 0.0
    @State private var showReaderSettings = false
    @AppStorage("novel.mode") private var mode = "pages"
    @State private var historyTask: Task<Void, Never>?
    @State private var showBookmarks = false
    @State private var showSearch = false
    @State private var pendingSel: ReaderSelection?
    @State private var noteFor: NoteRequest?
    @State private var lastLongPress = Date.distantPast
    @State private var loadEpoch = 0
    @State private var loadedChapterID: Int?
    @State private var paginationRevision = 0
    @State private var readingAnchor: NovelReadingAnchor = .start
    @State private var chapterAnchors: [Int: NovelReadingAnchor] = [:]
    @State private var requestedAnchor: NovelReadingAnchor?
    @State private var anchoredPageIndex: Int?
    @State private var sourceSpans: [NovelSourceSpan] = []
    @State private var lastScrollTarget: NovelScrollTarget?
    @State private var restoreTarget: NovelScrollTarget?
    @State private var restoreRevision = 0
    @State private var hlRev = 0
    @ObservedObject private var bms = BookmarkStore.shared
    @ObservedObject private var hls = HighlightStore.shared
    @AppStorage("novel.anim") private var novelAnim = "book"
    @State private var pages: [NovelPage] = []
    @State private var pageIndex = 0
    @State private var paginating = false
    @State private var chromeHidden = false
    @ObservedObject private var store = OfflineStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    init(novel: Anime, chapters: [NovelChapter], start: Int, offlineOnly: Bool = false) {
        self.novel = novel
        self.chapters = chapters
        self.offlineOnly = offlineOnly
        _index = State(initialValue: min(max(start, 0), max(chapters.count - 1, 0)))
    }

    private var activeTheme: String {
        if theme == "ambient" { return UIScreen.main.brightness < 0.35 ? "dark" : "light" }
        if theme == "auto" {
            switch UserDefaults.standard.string(forKey: "set.theme") ?? "system" {
            case "light": return "light"
            case "dark": return "dark"
            default: return UIScreen.main.traitCollection.userInterfaceStyle == .dark ? "dark" : "light"
            }
        }
        return theme
    }

    private var bg: Color { Color(readerPalette(activeTheme).bg) }
    private var fg: Color { Color(readerPalette(activeTheme).fg) }

    private var readMinutes: Int {
        var n = 0
        for b in blocks {
            switch b {
            case .paragraph(_, let t), .heading(_, let t), .quote(_, let t):
                n += t.split(separator: " ").count
            case .rich(_, let t):
                n += String(t.characters).split(separator: " ").count
            default:
                break
            }
        }
        return max(1, Int((Double(n) / 180).rounded()))
    }

    private var boldOn: Bool { bold || activeTheme == "accent" }
    private func rf(_ size: CGFloat, heavy: Bool = false) -> Font {
        let w: Font.Weight = heavy ? .bold : (boldOn ? .semibold : .regular)
        if !family.isEmpty { return Font.custom(family, size: size).weight(w) }
        return .system(size: size, weight: w, design: serif ? .serif : .default)
    }
    private var bodyFont: Font { rf(fontSize) }

    private var fgUI: UIColor { readerPalette(activeTheme).fg }

    private var windowInsets: UIEdgeInsets {
        let w = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return w?.safeAreaInsets ?? UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0)
    }

    private func pageMargins() -> UIEdgeInsets {
        let ins = windowInsets
        return UIEdgeInsets(top: ins.top + 58, left: CGFloat(margin), bottom: ins.bottom + 76, right: CGFloat(margin))
    }

    private func textSize(_ full: CGSize, _ m: UIEdgeInsets) -> CGSize {
        CGSize(width: max(full.width - m.left - m.right, 50), height: max(full.height - m.top - m.bottom, 50))
    }

    private func turn(_ delta: Int) {
        let n = pageIndex + delta
        guard n >= 0, n <= pages.count else { return }
        withAnimation(.easeOut(duration: 0.2)) { pageIndex = n }
    }

    private func handleTap(_ x: CGFloat) {
        // после долгого нажатия палец отпускается: этот «тап» игнорируем
        if Date().timeIntervalSince(lastLongPress) < 0.8 { return }
        if x < 0.3 { turn(-1) }
        else if x > 0.7 { turn(1) }
        else { withAnimation(.easeInOut(duration: 0.2)) { chromeHidden.toggle() } }
    }

    private var chapterID: Int { chapters.indices.contains(index) ? chapters[index].id : 0 }
    private var chapterReady: Bool { loadedChapterID == chapterID && !loading && !blocks.isEmpty }
    private var chapterToken: NovelChapterEpoch { NovelChapterEpoch(generation: loadEpoch, chapterID: chapterID) }

    private func accepts(_ token: NovelChapterEpoch) -> Bool {
        !Task.isCancelled && token.matches(generation: loadEpoch, chapterID: chapterID)
    }

    private func sourceMap(_ list: [ReaderBlock], title: String) -> [NovelSourceSpan] {
        // Keep UTF-16 offsets identical to NovelPaginator, including the title
        // and inserted line breaks. Images have their own source block IDs.
        var start = (title + "\n").utf16.count
        return list.map { block in
            let length: Int
            let illustration: Bool
            switch block {
            case .paragraph(_, let t), .heading(_, let t), .quote(_, let t):
                length = (t + "\n").utf16.count; illustration = false
            case .rich(_, let t):
                length = (String(t.characters) + "\n").utf16.count; illustration = false
            case .rule:
                length = "* * *\n".utf16.count; illustration = false
            case .image:
                length = 0; illustration = true
            }
            defer { start += length }
            return NovelSourceSpan(blockID: block.id, start: start, length: length, illustration: illustration)
        }
    }

    private var pageSpans: [NovelPageSpan] {
        pages.map { page in
            switch page {
            case .text(_, let t):
                let start = t.length > 0 ? (t.attribute(.heheBase, at: 0, effectiveRange: nil) as? Int ?? 0) : 0
                return .text(start: start, end: start + t.length)
            case .image(_, _, let id):
                return .illustration(id)
            }
        }
    }

    private func capturePageAnchor() {
        guard mode == "pages", chapterReady, !pages.isEmpty,
              let anchoredPageIndex, anchoredPageIndex != pageIndex else { return }
        readingAnchor = NovelAnchorPolicy.anchor(at: pageIndex, pages: pageSpans)
        self.anchoredPageIndex = pageIndex
    }

    private func scrollChanged(_ frames: [NovelScrollTarget: CGRect], viewportHeight: CGFloat, token: NovelChapterEpoch) {
        guard accepts(token), mode == "scroll", chapterReady, restoreTarget == nil,
              let target = NovelAnchorPolicy.visibleTarget(frames: frames, viewportHeight: viewportHeight),
              target != lastScrollTarget else { return }
        lastScrollTarget = target
        readingAnchor = NovelAnchorPolicy.anchor(for: target, blocks: sourceSpans)
        persistPos()
    }

    private func requestScrollRestore() {
        let target = NovelAnchorPolicy.scrollTarget(for: readingAnchor, blocks: sourceSpans)
        lastScrollTarget = target
        restoreTarget = target
        restoreRevision += 1
    }

    private func persistPos() {
        guard chapterReady else { return }
        if mode == "pages", !paginating { capturePageAnchor() }
        chapterAnchors[chapterID] = readingAnchor
        let fields = NovelAnchorPolicy.legacyFields(for: readingAnchor, blocks: sourceSpans)
        let pct: Int
        if readingAnchor == .end { pct = 100 }
        else if mode == "pages", !pages.isEmpty { pct = min(99, max(0, pageIndex * 100 / max(pages.count, 1))) }
        else {
            let ordinal = sourceSpans.firstIndex(where: { $0.blockID == fields.block }) ?? 0
            pct = min(99, ordinal * 100 / max(sourceSpans.count, 1))
        }
        ReadPosStore.shared.set(novel.id, ReadPos(c: chapterID, p: fields.offset, b: fields.block,
                                                pct: pct, t: Int(Date().timeIntervalSince1970), novelAnchor: readingAnchor))
    }

    private func changeChapter(_ target: Int, anchor: NovelReadingAnchor? = nil) {
        guard chapters.indices.contains(target), target != index else { return }
        persistPos()
        ReadPosStore.shared.flush()
        // Invalidate before changing index; old callbacks cannot write a new chapter.
        loadEpoch += 1
        paginationRevision += 1
        loadedChapterID = nil
        loading = true
        paginating = false
        requestedAnchor = anchor
        restoreTarget = nil
        restoreRevision += 1
        lastScrollTarget = nil
        anchoredPageIndex = nil
        blocks = []
        pages = []
        sourceSpans = []
        pendingSel = nil
        pageIndex = 0
        index = target
    }

    private func setMode(_ value: String, anchor: NovelReadingAnchor? = nil) {
        guard value == "pages" || value == "scroll" else { return }
        if value == mode, anchor == nil { return }
        persistPos()
        if let anchor {
            readingAnchor = anchor
            if !chapterReady { requestedAnchor = anchor }
        }
        let switching = value != mode
        if switching {
            paginationRevision += 1
            paginating = false
            mode = value
        }
        if value == "pages" {
            restoreTarget = nil
            restoreRevision += 1
            if chapterReady, !pages.isEmpty, !paginating {
                pageIndex = NovelAnchorPolicy.page(for: readingAnchor, pages: pageSpans, blocks: sourceSpans)
                anchoredPageIndex = pageIndex
                persistPos()
            } else { anchoredPageIndex = nil }
        } else {
            anchoredPageIndex = nil
            requestScrollRestore()
        }
    }

    private var modeBinding: Binding<String> {
        Binding(get: { mode }, set: { setMode($0) })
    }

    private var chapterLabel: String {
        chapters.indices.contains(index) ? "Том \(chapters[index].volume) · \(chapters[index].title)" : ""
    }

    /// Диапазон символов главы, который занимает страница.
    private func pageRange(_ i: Int) -> (Int, Int)? {
        guard i >= 0, i < pages.count, case .text(_, let t) = pages[i], t.length > 0,
              let b = t.attribute(.heheBase, at: 0, effectiveRange: nil) as? Int else { return nil }
        return (b, b + t.length)
    }

    private func pageFor(offset: Int) -> Int? {
        for i in 0..<pages.count {
            if let r = pageRange(i), offset >= r.0, offset < r.1 { return i }
        }
        return nil
    }

    private var currentBookmark: Bookmark? {
        guard let r = pageRange(pageIndex) else { return nil }
        return bms.find(titleKey: novel.id, chapterID: chapterID, from: r.0, to: r.1)
    }

    private func toggleBookmark() {
        guard let r = pageRange(pageIndex), case .text(_, let t) = pages[pageIndex] else {
            Haptics.tap()
            return
        }
        if let b = currentBookmark {
            bms.remove(b.id)
            Haptics.tap()
            return
        }
        let snip = String(t.string.trimmingCharacters(in: .whitespacesAndNewlines).prefix(110))
        bms.add(Bookmark(titleKey: novel.id, chapterID: chapterID, chapterLabel: chapterLabel,
                         position: r.0, isText: true, snippet: snip, note: "", created: Date()))
        Haptics.success()
    }

    private func jumpTo(offset: Int, chapterID cid: Int) {
        guard let ci = chapters.firstIndex(where: { $0.id == cid }) else { return }
        let anchor = NovelReadingAnchor.textOffset(max(0, offset))
        if ci == index {
            setMode("pages", anchor: anchor)
        } else {
            changeChapter(ci, anchor: anchor)
            mode = "pages"
        }
    }

    private func handleLong(_ r: NSRange, _ text: String) {
        lastLongPress = Date()
        Haptics.bump()
        pendingSel = ReaderSelection(range: r, text: text)
    }

    private func applyHighlight(_ sel: ReaderSelection, color: Int) {
        hls.set(titleKey: novel.id, chapterID: chapterID, label: chapterLabel,
                range: sel.range, snippet: sel.text, color: color, note: nil)
        hlRev += 1
        Haptics.success()
    }

    private func removeHighlight(_ sel: ReaderSelection) {
        if let h = hls.exact(novel.id, chapterID, sel.range) {
            hls.remove(h.id)
            hlRev += 1
        }
    }

    private func openNote(_ sel: ReaderSelection) {
        let existing = hls.exact(novel.id, chapterID, sel.range)
        let key = novel.id, cid = chapterID, label = chapterLabel
        noteFor = NoteRequest(title: String(sel.text.prefix(140)), initial: existing?.note ?? "") { text in
            hls.set(titleKey: key, chapterID: cid, label: label, range: sel.range, snippet: sel.text,
                    color: existing?.color ?? 0, note: text)
            hlRev += 1
        }
    }

    private func paginate(_ full: CGSize) async {
        guard !Task.isCancelled, mode == "pages", chapterReady, full.width > 100 else { return }
        capturePageAnchor()
        let token = chapterToken
        paginationRevision += 1
        let revision = paginationRevision
        paginating = true
        let m = pageMargins()
        let size = textSize(full, m)
        let list = blocks
        let title = chapters[index].title
        let fs = CGFloat(fontSize), sf = serif, lg = CGFloat(lineGap), col = fgUI
        let al: NSTextAlignment = justify ? .justified : .natural
        let ind: CGFloat = indentOn ? CGFloat(fontSize) * 1.4 : 0
        let fam = family, ab = boldOn
        let worker = Task.detached(priority: .userInitiated) {
            NovelPaginator.paginate(blocks: list, title: title, size: size, fontSize: fs,
                                    serif: sf, lineGap: lg, color: col, bodyAlign: al, firstIndent: ind,
                                    family: fam, allBold: ab)
        }
        let result = await withTaskCancellationHandler(operation: {
            await worker.value
        }, onCancel: {
            worker.cancel()
        })
        guard accepts(token), mode == "pages", paginationRevision == revision else { return }
        pages = result
        pageIndex = NovelAnchorPolicy.page(for: readingAnchor, pages: pageSpans, blocks: sourceSpans)
        anchoredPageIndex = pageIndex
        paginating = false
        persistPos()
    }

    private var endPage: some View {
        VStack(spacing: 16) {
            Text(index + 1 < chapters.count ? "Глава закончилась" : "Это последняя глава")
                .font(.subheadline).opacity(0.7)
            if index + 1 < chapters.count {
                Button { Haptics.tap(); changeChapter(index + 1) } label: {
                    Text("Следующая глава")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.pressable)
            }
        }
        .foregroundStyle(fg)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(bg.ignoresSafeArea())
    }

    @ViewBuilder
    private func pageContent(_ i: Int, margins m: UIEdgeInsets) -> some View {
        if i < pages.count {
            NovelPageCard(page: pages[i], number: i + 1, total: pages.count, bg: bg, fg: fg,
                          margins: m, onTap: handleTap,
                          highlights: hls.forChapter(novel.id, chapterID),
                          onLongPress: { r, s in handleLong(r, s) })
        } else {
            endPage
        }
    }

    @ViewBuilder
    private var pagedBody: some View {
        GeometryReader { geo in
            let m = pageMargins()
            ZStack {
                bg
                if loading || paginating {
                    ProgressView()
                } else if let e = error {
                    Text(e).font(.footnote).foregroundStyle(.orange).padding(24)
                } else if !pages.isEmpty {
                    let count = pages.count + 1
                    switch novelAnim {
                    case "book":
                        BookPager(count: count, current: $pageIndex, backColor: UIColor(bg)) { i in
                            AnyView(pageContent(i, margins: m))
                        }
                    case "fade":
                        ZStack {
                            pageContent(pageIndex, margins: m)
                                .id(pageIndex)
                                .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.03)),
                                                        removal: .opacity))
                        }
                        .animation(.easeInOut(duration: 0.25), value: pageIndex)
                        .gesture(
                            DragGesture(minimumDistance: 30).onEnded { v in
                                let dx = v.translation.width
                                guard abs(dx) > 60, abs(dx) > abs(v.translation.height) else { return }
                                turn(dx < 0 ? 1 : -1)
                            }
                        )
                    default:
                        TabView(selection: $pageIndex) {
                            ForEach(0..<count, id: \.self) { i in
                                pageContent(i, margins: m).tag(i)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .id("\(index)-\(novelAnim)-\(activeTheme)-\(hlRev)")
            .task(id: "\(loadEpoch)-\(loading)-\(blocks.count)-\(fontSize)-\(serif)-\(family)-\(boldOn)-\(lineGap)-\(margin)-\(justify)-\(indentOn)-\(activeTheme)-\(Int(geo.size.width))x\(Int(geo.size.height))") {
                await paginate(geo.size)
            }
        }
        .ignoresSafeArea()
        .onAppear { if mode == "pages" { chromeHidden = true } }
    }

    @ViewBuilder
    private func blockView(_ b: ReaderBlock) -> some View {
        switch b {
        case .paragraph(_, let t):
            Text(t).font(bodyFont).lineSpacing(fontSize * lineGap)
        case .rich(_, let t):
            Text(t).font(bodyFont).lineSpacing(fontSize * lineGap)
        case .heading(_, let t):
            Text(t).font(rf(fontSize + 4, heavy: true))
        case .quote(_, let t):
            Text(t).font(bodyFont.italic()).lineSpacing(fontSize * lineGap)
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.accent).frame(width: 3) }
        case .image(_, let u):
            FitImage(url: u).frame(maxWidth: .infinity)
        case .rule:
            Divider()
        }
    }

    private var scrollBody: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                let token = chapterToken
                let revision = restoreRevision
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: fontSize * (0.5 + lineGap)) {
                        Color.clear.frame(height: 1).novelScrollFrame(.top)
                        if chapters.indices.contains(index) {
                            Text(chapters[index].title)
                                .font(rf(fontSize + 6, heavy: true))
                        }
                        if !loading && !blocks.isEmpty {
                            Text("≈ \(readMinutes) мин чтения")
                                .font(.caption)
                                .opacity(0.55)
                        }
                        if loading { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
                        ForEach(blocks) { b in blockView(b).novelScrollFrame(.block(b.id)) }
                        if let e = error {
                            Text(e).font(.footnote).foregroundStyle(.orange)
                        }
                        if !debug.isEmpty {
                            Text(debug)
                                .font(.system(size: 9, design: .monospaced))
                                .textSelection(.enabled)
                                .opacity(0.6)
                        }
                        if chapterReady {
                            VStack(spacing: 0) {
                                if index < chapters.count - 1 {
                                    Button { changeChapter(index + 1) } label: {
                                        Text("Следующая глава")
                                            .font(.subheadline.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Theme.accent.opacity(0.25), in: Capsule())
                                    }
                                    .padding(.top, 16)
                                }
                                Color.clear.frame(height: 90)
                            }
                            .novelScrollFrame(.end)
                        }
                    }
                    .frame(maxWidth: 700, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, CGFloat(margin))
                    .padding(.top, 8)
                    .foregroundStyle(fg)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { chromeHidden.toggle() } }
                }
                .coordinateSpace(name: "novel-reader-scroll")
                .background(bg.ignoresSafeArea())
                .onPreferenceChange(NovelScrollFrames.self) { frames in
                    scrollChanged(frames, viewportHeight: viewport.size.height, token: token)
                }
                .task(id: "\(token.generation)-\(revision)-\(loading)") {
                    guard chapterReady, let target = restoreTarget else { return }
                    // Wait for the loaded lazy stack; a changed chapter or mode
                    // cancels this task and invalidates its generation.
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    guard accepts(token), mode == "scroll", restoreRevision == revision, restoreTarget == target else { return }
                    withTransaction(Transaction(animation: nil)) {
                        proxy.scrollTo(target, anchor: target == .end ? .bottom : .top)
                    }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                    guard accepts(token), mode == "scroll", restoreRevision == revision, restoreTarget == target else { return }
                    restoreTarget = nil
                    persistPos()
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if mode == "scroll" { scrollBody }
                else { pagedBody }
            }
            .task(id: loadEpoch) { await load() }
            .overlay {
                if !chromeHidden {
                    VStack(spacing: 0) {
                        EdgeBlur(top: true, height: windowInsets.top + 64)
                        Spacer(minLength: 0)
                        EdgeBlur(top: false, height: windowInsets.bottom + 84)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !chromeHidden {
                HStack {
                    Button { Haptics.tap(); changeChapter(index - 1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 40) }
                        .disabled(index <= 0)
                    Spacer()
                    Text("\(index + 1) из \(chapters.count)").font(.footnote.weight(.semibold))
                    Spacer()
                    Button { Haptics.tap(); changeChapter(index + 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 40) }
                        .disabled(index >= chapters.count - 1)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .liquidGlass(Capsule())
                .foregroundStyle(fg)
                .padding(.horizontal, 24).padding(.bottom, 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
            .onChange(of: pageIndex) { _ in persistPos() }
            .statusBarHidden(chromeHidden)
            .navigationTitle(novel.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(readerThemeIsDark(activeTheme) ? .dark : .light, for: .navigationBar)
            .modifier(ReaderBarBackground())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    if mode == "pages" {
                        Button { toggleBookmark() } label: {
                            Image(systemName: currentBookmark == nil ? "bookmark" : "bookmark.fill")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReaderSettings = true } label: { Image(systemName: "textformat.size") }
                }
            }
        }
        .preferredColorScheme(readerThemeIsDark(activeTheme) ? .dark : .light)
        .overlay {
            ZStack {
                if dimV > 0.001 { Color.black.opacity(dimV).ignoresSafeArea() }
                if warmV > 0.001 { Color(red: 1, green: 0.6, blue: 0.2).opacity(warmV * 0.5).ignoresSafeArea() }
            }
            .allowsHitTesting(false)
        }
        .sheet(isPresented: $showReaderSettings) {
            NovelReaderSettings(fontSize: $fontSize, lineGap: $lineGap, serif: $serif, family: $family,
                                bold: $bold, theme: $theme, margin: $margin, justify: $justify,
                                indent: $indentOn, dim: $dimV, warm: $warmV, mode: modeBinding, anim: $novelAnim,
                                activeTheme: activeTheme,
                                canSearch: mode == "pages",
                                downloaded: chapters.indices.contains(index) && store.isDownloaded(novel.id, chapters[index].id),
                                onSearch: {
                                    showReaderSettings = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showSearch = true }
                                },
                                onBookmarks: {
                                    showReaderSettings = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showBookmarks = true }
                                },
                                onDownload: {
                                    guard chapters.indices.contains(index) else { return }
                                    let cur = chapters[index]
                                    if store.isDownloaded(novel.id, cur.id) {
                                        store.remove(novel: novel.id, chapter: cur.id)
                                    } else {
                                        DownloadManager.shared.enqueue(novel: novel, all: chapters, targets: [cur])
                                    }
                                })
        }
        .sheet(isPresented: $showBookmarks) {
            BookmarksSheet(titleKey: novel.id, titleName: novel.displayTitle, showHighlights: true,
                           onBookmark: { jumpTo(offset: $0.position, chapterID: $0.chapterID) },
                           onHighlight: { jumpTo(offset: $0.start, chapterID: $0.chapterID) })
        }
        .sheet(isPresented: $showSearch) {
            ChapterSearchSheet(pages: pages) { p in withAnimation { pageIndex = p } }
        }
        .sheet(item: $noteFor) { r in
            NoteSheet(title: r.title, initial: r.initial, onSave: r.save)
        }
        .confirmationDialog("Выделение", isPresented: Binding(get: { pendingSel != nil },
                                                              set: { if !$0 { pendingSel = nil } }),
                            titleVisibility: .visible, presenting: pendingSel) { sel in
            Button("Выделить жёлтым") { applyHighlight(sel, color: 0) }
            Button("Выделить зелёным") { applyHighlight(sel, color: 1) }
            Button("Выделить синим") { applyHighlight(sel, color: 2) }
            Button("Выделить розовым") { applyHighlight(sel, color: 3) }
            Button("Заметка…") { openNote(sel) }
            if hls.exact(novel.id, chapterID, sel.range) != nil {
                Button("Убрать выделение", role: .destructive) { removeHighlight(sel) }
            }
            Button("Копировать текст") { UIPasteboard.general.string = sel.text }
            Button("Отмена", role: .cancel) {}
        } message: { sel in
            Text(String(sel.text.prefix(120)))
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = Settings.bool("set.keepAwake", true) }
        .onChange(of: scenePhase) { phase in
            if phase != .active { persistPos(); ReadPosStore.shared.flush() }
        }
        .onDisappear {
            persistPos()
            ReadPosStore.shared.flush()
            UIApplication.shared.isIdleTimerDisabled = false
            historyTask?.cancel()
        }
    }

    private func scheduleHistory(_ ch: NovelChapter) {
        historyTask?.cancel()
        HistoryStore.current.recordChapter(anime: novel, chapterID: ch.id, title: ch.title)
    }

    private func load() async {
        guard !Task.isCancelled, chapters.indices.contains(index), !chapterReady else { return }
        let ch = chapters[index]
        let token = chapterToken
        let startAnchor = requestedAnchor ?? chapterAnchors[ch.id]
            ?? ReadPosStore.shared.get(novel.id).flatMap { $0.c == ch.id ? NovelAnchorPolicy.legacy($0) : nil }
            ?? .start
        loading = true
        loadedChapterID = nil
        error = nil
        debug = ""
        blocks = []
        pages = []
        pageIndex = 0
        anchoredPageIndex = nil
        readingAnchor = startAnchor
        restoreTarget = nil
        restoreRevision += 1
        lastScrollTarget = nil
        sourceSpans = []
        do {
            let result: [ReaderBlock]
            if let local = store.blocks(novel: novel.id, chapter: ch.id, localOnly: offlineOnly) {
                result = local
            } else if offlineOnly {
                throw OfflineChapterPolicy.LocalError.unavailable
            } else if let slug = novel.slugUrl {
                result = try await NovelService.content(slug: slug, chapter: ch)
            } else {
                throw APIError.badURL
            }
            guard accepts(token) else { return }
            if result.isEmpty {
                error = "Текст главы пуст или недоступен."
                if !offlineOnly, let slug = novel.slugUrl {
                    let diagnostic = await AnimelibAPI.shared.rawText(NovelService.chapterPath(slug: slug),
                                                                    query: NovelService.chapterQuery(ch))
                    guard accepts(token) else { return }
                    debug = diagnostic
                }
            } else {
                if let requestedAnchor { readingAnchor = requestedAnchor }
                requestedAnchor = nil
                blocks = result
                sourceSpans = sourceMap(result, title: ch.title)
                loadedChapterID = ch.id
                ReadStore.shared.mark(novel.id, ch.id)
                if !offlineOnly { SiteSync.view(novelID: novel.id, chapterID: ch.id) }
                scheduleHistory(ch)
                if !offlineOnly { DownloadManager.shared.prefetch(novel: novel, chapters: chapters, index: index) }
                if mode == "scroll" { requestScrollRestore() }
            }
        } catch {
            guard accepts(token) else { return }
            error = error.localizedDescription
        }
        guard accepts(token) else { return }
        loading = false
    }
}

// MARK: - Закладки, выделения и заметки
struct ReaderSelection: Identifiable {
    let id = UUID()
    let range: NSRange
    let text: String
}

struct NoteRequest: Identifiable {
    let id = UUID()
    let title: String
    let initial: String
    let save: (String) -> Void
}

@MainActor
final class BookmarkStore: ObservableObject {
    static let shared = BookmarkStore()
    @Published private(set) var items: [Bookmark] = []
    private let key = "bookmarks.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([Bookmark].self, from: d) { items = v }
    }

    func forTitle(_ k: Int) -> [Bookmark] {
        items.filter { $0.titleKey == k }.sorted { $0.created > $1.created }
    }

    func find(titleKey: Int, chapterID: Int, from: Int, to: Int) -> Bookmark? {
        items.first { $0.titleKey == titleKey && $0.chapterID == chapterID && $0.position >= from && $0.position < to }
    }

    func add(_ b: Bookmark) {
        items.append(b)
        save()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func setNote(_ id: UUID, _ note: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].note = note
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

struct Highlight: Codable, Identifiable {
    var id = UUID()
    let titleKey: Int
    let chapterID: Int
    let chapterLabel: String
    let start: Int
    let length: Int
    var color: Int
    var note: String
    let snippet: String
    let created: Date

    static let palette: [UIColor] = [
        UIColor(red: 1.0, green: 0.84, blue: 0.2, alpha: 0.5),
        UIColor(red: 0.35, green: 0.85, blue: 0.45, alpha: 0.45),
        UIColor(red: 0.3, green: 0.65, blue: 1.0, alpha: 0.45),
        UIColor(red: 1.0, green: 0.45, blue: 0.7, alpha: 0.45)
    ]

    var uiColor: UIColor { Highlight.palette[min(max(color, 0), Highlight.palette.count - 1)] }
    var swiftUIColor: Color { Color(uiColor.withAlphaComponent(1)) }
}

@MainActor
final class HighlightStore: ObservableObject {
    static let shared = HighlightStore()
    @Published private(set) var items: [Highlight] = []
    private let key = "highlights.v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([Highlight].self, from: d) { items = v }
    }

    func forChapter(_ k: Int, _ chapter: Int) -> [Highlight] {
        items.filter { $0.titleKey == k && $0.chapterID == chapter }
    }

    func forTitle(_ k: Int) -> [Highlight] {
        items.filter { $0.titleKey == k }.sorted { $0.created > $1.created }
    }

    func exact(_ k: Int, _ chapter: Int, _ r: NSRange) -> Highlight? {
        items.first { $0.titleKey == k && $0.chapterID == chapter && $0.start == r.location && $0.length == r.length }
    }

    @discardableResult
    func set(titleKey: Int, chapterID: Int, label: String, range: NSRange, snippet: String,
             color: Int?, note: String?) -> Highlight {
        if let i = items.firstIndex(where: {
            $0.titleKey == titleKey && $0.chapterID == chapterID && $0.start == range.location && $0.length == range.length
        }) {
            if let c = color { items[i].color = c }
            if let n = note { items[i].note = n }
            save()
            return items[i]
        }
        let h = Highlight(titleKey: titleKey, chapterID: chapterID, chapterLabel: label,
                          start: range.location, length: range.length, color: color ?? 0,
                          note: note ?? "", snippet: String(snippet.prefix(160)), created: Date())
        items.append(h)
        save()
        return h
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func setNote(_ id: UUID, _ note: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].note = note
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }
}

struct NoteSheet: View {
    let title: String
    let onSave: (String) -> Void
    @State private var text: String
    @Environment(\.dismiss) private var dismiss

    init(title: String, initial: String, onSave: @escaping (String) -> Void) {
        self.title = title
        self.onSave = onSave
        _text = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.footnote).foregroundStyle(.secondary).lineLimit(4)
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                    .frame(minHeight: 160)
                Spacer()
            }
            .padding(14)
            .background(AppBackground())
            .navigationTitle("Заметка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") {
                        onSave(text.trimmingCharacters(in: .whitespacesAndNewlines))
                        dismiss()
                    }
                    .bold()
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Список закладок, выделений и заметок одного тайтла.
struct BookmarksSheet: View {
    let titleKey: Int
    let titleName: String
    let showHighlights: Bool
    let onBookmark: (Bookmark) -> Void
    let onHighlight: (Highlight) -> Void
    @ObservedObject private var bms = BookmarkStore.shared
    @ObservedObject private var hls = HighlightStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var noteFor: NoteRequest?

    var body: some View {
        let marks = bms.forTitle(titleKey)
        let lights = hls.forTitle(titleKey)
        NavigationStack {
            List {
                Section("Закладки") {
                    if marks.isEmpty {
                        Text("Пока нет закладок. Нажми значок закладки в читалке.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach(marks) { b in
                        Button {
                            dismiss()
                            onBookmark(b)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(b.chapterLabel).font(.subheadline.weight(.semibold))
                                Text(b.isText ? b.snippet : "Страница \(b.mangaSourcePage ?? b.position + 1)" + (b.mangaFraction.map { " · \(Int($0 * 100))%" } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                if !b.note.isEmpty {
                                    Text(b.note).font(.caption).foregroundStyle(Theme.accent)
                                }
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) { bms.remove(b.id) } label: { Label("Удалить", systemImage: "trash") }
                            Button {
                                noteFor = NoteRequest(title: b.chapterLabel, initial: b.note) { bms.setNote(b.id, $0) }
                            } label: { Label("Заметка", systemImage: "note.text") }
                            .tint(.orange)
                        }
                    }
                }
                if showHighlights {
                    Section("Выделения и заметки") {
                        if lights.isEmpty {
                            Text("Удерживай палец на абзаце в читалке, чтобы выделить его или добавить заметку.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach(lights) { h in
                            Button {
                                dismiss()
                                onHighlight(h)
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    RoundedRectangle(cornerRadius: 2).fill(h.swiftUIColor).frame(width: 4)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(h.chapterLabel).font(.caption).foregroundStyle(.secondary)
                                        Text(h.snippet).font(.subheadline).lineLimit(3)
                                        if !h.note.isEmpty {
                                            Text(h.note).font(.caption).foregroundStyle(Theme.accent)
                                        }
                                    }
                                }
                            }
                            .swipeActions {
                                Button(role: .destructive) { hls.remove(h.id) } label: { Label("Удалить", systemImage: "trash") }
                                Button {
                                    noteFor = NoteRequest(title: h.snippet, initial: h.note) { hls.setNote(h.id, $0) }
                                } label: { Label("Заметка", systemImage: "note.text") }
                                .tint(.orange)
                            }
                        }
                    }
                }
            }
            .navigationTitle(titleName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
            }
            .sheet(item: $noteFor) { r in
                NoteSheet(title: r.title, initial: r.initial, onSave: r.save)
            }
        }
    }
}

/// Поиск по тексту открытой главы (ранобэ, постраничный режим).
struct ChapterSearchSheet: View {
    let pages: [NovelPage]
    let onPick: (Int) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    struct Hit: Identifiable {
        let id: Int
        let page: Int
        let snippet: String
    }

    private func search(_ q: String) -> [Hit] {
        let needle = q.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else { return [] }
        var out: [Hit] = []
        for (i, p) in pages.enumerated() {
            let s = p.plainText as NSString
            guard s.length > 0 else { continue }
            var from = 0
            while from < s.length, out.count < 300 {
                let r = s.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive],
                                range: NSRange(location: from, length: s.length - from))
                if r.location == NSNotFound { break }
                let a = max(0, r.location - 30)
                let b = min(s.length, NSMaxRange(r) + 50)
                let snip = s.substring(with: NSRange(location: a, length: b - a))
                    .replacingOccurrences(of: "\n", with: " ")
                out.append(Hit(id: out.count, page: i,
                               snippet: (a > 0 ? "…" : "") + snip + (b < s.length ? "…" : "")))
                from = NSMaxRange(r)
            }
        }
        return out
    }

    var body: some View {
        let hits = search(query)
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    Text("Введи слово или фразу (от 2 букв).").foregroundStyle(.secondary)
                } else if hits.isEmpty {
                    Text("В этой главе ничего не найдено.").foregroundStyle(.secondary)
                }
                ForEach(hits) { h in
                    Button {
                        dismiss()
                        onPick(h.page)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Страница \(h.page + 1)").font(.caption).foregroundStyle(Theme.accent)
                            Text(h.snippet).font(.subheadline).lineLimit(3)
                        }
                    }
                }
            }
            .navigationTitle("Поиск по главе")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Слово или фраза")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
            }
        }
    }
}

// MARK: - Похожие тайтлы
@MainActor
final class SimilarViewModel: ObservableObject {
    @Published var similar: [Anime] = []
    @Published var related: [Anime] = []
    @Published var adapt: [Anime] = []
    @Published var note = ""
    @Published var loaded = false
    private var loadedFor: Int?

    func load(_ a: Anime) async {
        guard loadedFor != a.id, let slug = a.slugUrl else { return }
        loadedFor = a.id
        let r = await AnimelibAPI.shared.similarTitles(slug: slug)
        similar = r.similar
        related = r.related
        adapt = r.adapt
        note = r.note
        loaded = true
        ImageLoader.prefetch((r.similar + r.related + r.adapt).compactMap { $0.imageURL }, maxPixel: 320)
    }
}

/// Ряд кнопок под описанием: комментарии, связанное, похожие. Списки открываются снизу, а не лежат на странице.
struct TitleActionsRow: View {
    let anime: Anime
    let onComments: () -> Void
    @StateObject private var vm = SimilarViewModel()
    @State private var showSheet = false
    @State private var startTab = 0
    @State private var pushed: Anime?
    @State private var pushActive = false

    private func chipLabel(_ icon: String, _ title: String, _ count: Int?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(title)
            if let c = count {
                Text("\(c)")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Theme.accent.opacity(0.22), in: Capsule())
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.accent)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Theme.chip, in: Capsule())
    }

    private func chip(_ icon: String, _ title: String, _ count: Int?, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(icon, title, count) }
            .buttonStyle(.pressable)
    }

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array((anime.authors ?? []).enumerated()), id: \.offset) { _, a in
                if let aid = a.id {
                    NavigationLink(value: AuthorRef(id: aid, name: a.title, slug: a.slug)) {
                        HStack(spacing: 6) {
                            Image(systemName: "person.fill")
                            Text(a.title)
                        }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Theme.chip, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                } else {
                    Text(a.title)
                        .font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Theme.chip, in: Capsule())
                }
            }
            chip("bubble.left.and.bubble.right.fill", "Комментарии", nil, onComments)
            if !vm.related.isEmpty || !vm.similar.isEmpty || !vm.adapt.isEmpty {
                let relEmpty = vm.related.isEmpty && vm.adapt.isEmpty
                let both = !relEmpty && !vm.similar.isEmpty
                chip(both ? "square.stack.3d.up.fill" : (relEmpty ? "sparkles" : "link"),
                     both ? "Похожее" : (relEmpty ? "Похожие" : "Связанное"),
                     vm.related.count + vm.similar.count + vm.adapt.count) { showSheet = true }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: anime.id) { await vm.load(anime) }
        .sheet(isPresented: $showSheet) {
            SimilarSheet(related: vm.related, similar: vm.similar, adapt: vm.adapt, start: startTab) { a, isAdapt in
                showSheet = false
                if isAdapt {
                    // экранизация живёт на сайте аниме: переключаем платформу и ищем её в каталоге
                    let ud = UserDefaults.standard
                    let old = ud.string(forKey: "set.platform") ?? "anime"
                    if old != "anime" {
                        ud.set(ud.string(forKey: "accent.hex") ?? PlatformSwitcher.defaultHex(old), forKey: "accent.hex.\(old)")
                        PlatformSwitcher.applyAccent(ud.string(forKey: "accent.hex.anime") ?? PlatformSwitcher.defaultHex("anime"), platform: "anime")
                        ud.set("anime", forKey: "set.platform")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        AppRouter.shared.openCatalog(query: a.displayTitle)
                        AppRouter.shared.toast = "Платформа: Аниме"
                    }
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    pushed = a
                    pushActive = true
                }
            }
        }
        .navigationDestination(isPresented: $pushActive) {
            if let a = pushed {
                if LibSite.current.isBook { NovelDetailView(novel: Novel(a)) } else { DetailView(anime: a) }
            }
        }
    }
}

struct SimilarCell: View {
    let anime: Anime

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RemoteImage(url: anime.imageURL, maxPixel: 320)
                .aspectRatio(2/3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .bottomLeading) {
                    if let r = anime.rateAvg {
                        Text("★ " + r)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .padding(5)
                    }
                }
            Text(anime.displayTitle)
                .font(.caption.weight(.medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }
}

struct SimilarSheet: View {
    let related: [Anime]
    let similar: [Anime]
    var adapt: [Anime] = []
    let start: Int
    let onPick: (Anime, Bool) -> Void
    @State private var tab = 0
    @State private var limit = 18
    @Environment(\.dismiss) private var dismiss
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 12)]

    private var tabs: [(title: String, icon: String, list: [Anime])] {
        var t: [(title: String, icon: String, list: [Anime])] = []
        if !related.isEmpty { t.append(("Связанное", "link", related)) }
        if !adapt.isEmpty { t.append(("Экранизации", "tv", adapt)) }
        if !similar.isEmpty { t.append(("Похожие", "sparkles", similar)) }
        return t
    }

    private func tabButton(_ i: Int, _ t: (title: String, icon: String, list: [Anime])) -> some View {
        let on = i == tab
        return Button {
            Haptics.select()
            tab = i
            limit = 18
        } label: {
            HStack(spacing: 6) {
                Image(systemName: t.icon)
                Text(t.title)
                Text("\(t.list.count)")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background((on ? Color.white : Theme.accent).opacity(0.25), in: Capsule())
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(on ? Color.white : Color.primary)
            .background(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.chip), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        let all = tabs
        let cur = all.indices.contains(tab) ? all[tab].list : []
        let shown = Array(cur.prefix(limit))
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if all.count > 1 {
                        HStack(spacing: 8) {
                            ForEach(Array(all.enumerated()), id: \.offset) { i, t in tabButton(i, t) }
                        }
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(shown) { a in
                            Button { Haptics.tap(); onPick(a, all.indices.contains(tab) && all[tab].title == "Экранизации") } label: { SimilarCell(anime: a) }
                                .buttonStyle(.plain)
                        }
                    }
                    if cur.count > shown.count {
                        Button {
                            limit += 24
                        } label: {
                            Text("Показать ещё · \(cur.count - shown.count)")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 18).padding(.vertical, 10)
                                .background(Theme.chip, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
            }
            .background(AppBackground())
            .navigationTitle(all.count == 1 ? all[0].title : "Связанное и похожее")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } }
            }
        }
        .onAppear { tab = min(start, max(all.count - 1, 0)) }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct SimilarSection: View {
    let anime: Anime
    @StateObject private var vm = SimilarViewModel()

    private func row(_ title: String, _ list: [Anime]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(list.prefix(20))) { a in
                        TitleLink(anime: a) { PosterCard(anime: a) }
                            .buttonStyle(.pressable)
                    }
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !vm.related.isEmpty { row("Связанное", vm.related) }
            if !vm.similar.isEmpty { row("Похожие", vm.similar) }
            if vm.loaded, vm.related.isEmpty, vm.similar.isEmpty, !vm.note.isEmpty {
                Text("Похожие: сайт не вернул список (\(vm.note))")
                    .font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .task(id: anime.id) { await vm.load(anime) }
    }
}

// MARK: - App
@main
struct HeheApp: App {
    @UIApplicationDelegateAdaptor(MangaOrientationDelegate.self) private var orientationDelegate

    init() {
        BackupManager.restoreOnLaunch()
        let defaults = UserDefaults.standard
        let storedPlatform = defaults.string(forKey: "set.platform")
        let safePlatform = UniversalSearchPolicy.platform(storedPlatform)
        if let storedPlatform, storedPlatform != safePlatform {
            defaults.set(safePlatform, forKey: "set.platform")
            PlatformSwitcher.applyAccent(defaults.string(forKey: "accent.hex.\(safePlatform)") ?? PlatformSwitcher.defaultHex(safePlatform), platform: safePlatform)
        }
        // Неактивные вкладки — серые с оттенком акцента, а не чистые серые/чёрные
        _ = Theme.accent
        UITabBar.appearance().unselectedItemTintColor = Theme.mutedUI
        // iOS 26+: стеклянный таб-бар берёт цвета из «внешнего вида» — меняем только цвет неактивных иконок и подписей,
        // фон не трогаем
        let tabLook = UITabBar.appearance().standardAppearance.copy()
        for item in [tabLook.stackedLayoutAppearance, tabLook.inlineLayoutAppearance, tabLook.compactInlineLayoutAppearance] {
            item.normal.iconColor = Theme.mutedUI
            item.normal.titleTextAttributes = [.foregroundColor: Theme.mutedUI]
        }
        UITabBar.appearance().standardAppearance = tabLook
        UITabBar.appearance().scrollEdgeAppearance = tabLook
        // Только выбираем режим «воспроизведение видео». Саму аудиосессию iOS включит при старте плеера:
        // музыка из других приложений не обрывается, пока ты просто листаешь каталог или читаешь.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .onAppear { DownloadManager.shared.refreshScheduling() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    DownloadManager.shared.refreshScheduling()
                }
        }
    }
}
