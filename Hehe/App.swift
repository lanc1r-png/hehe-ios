import SwiftUI
import YumeCore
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
    var wrapLongItems = false

    private func measure(_ child: LayoutSubview, width: CGFloat) -> CGSize {
        let natural = child.sizeThatFits(.unspecified)
        guard wrapLongItems, width.isFinite, width > 0, natural.width > width else { return natural }
        return child.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            let sz = measure(s, width: maxW)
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
            let sz = measure(s, width: bounds.width)
            if x + sz.width > bounds.maxX && x > bounds.minX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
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
        SettingsPlatform.defaultAccentHex(id)
    }

    static func applyAccent(_ hex: String, platform: String) {
        let ud = UserDefaults.standard
        ud.set(hex, forKey: "accent.hex.\(platform)")
        ud.set(hex, forKey: "accent.hex")
    }

    private func wait(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

    func switchTo(_ id: String, title: String, site: String, icon: String, fromDock: Bool = false) {
        let ud = UserDefaults.standard
        let old = ud.string(forKey: "set.platform") ?? "anime"
        guard UniversalSearchPolicy.sites.contains(id), old != id, !busy else { return }
        busy = true
        // запоминаем цвет уходящего раздела и берём цвет нового
        let curHex = ud.string(forKey: "accent.hex") ?? Theme.defaultAccentHex
        ud.set(curHex, forKey: "accent.hex.\(old)")
        let newHex = ud.string(forKey: "accent.hex.\(id)") ?? Self.defaultHex(id)
        Haptics.soft(0.5)

        // The settings dock already provides its own transition.
        if fromDock || UIAccessibility.isReduceMotionEnabled {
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
            .task(id: url.map { CoverKey($0, maxPixel, LibSite.current.referer) }) {
                guard !Task.isCancelled else { return }
                guard let url else { image = nil; return }
                if let c = AnimatedLoader.cached(url, maxPixel, referer: LibSite.current.referer) { image = c; return }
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
            .task(id: url.map { CoverKey($0, maxPixel, sourceReferer ?? LibSite.current.referer) }) { await load() }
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
        let referer = sourceReferer ?? LibSite.current.referer
        let key = ImageCache.key(url, maxPixel, referer: referer)
        if let cached = ImageCache.shared.object(forKey: key) { image = cached; failed = false; return }
        image = nil
        failed = false
        if let img = await ImageLoader.shared.image(url, referer: referer, maxPixel: maxPixel) {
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
    let membership = CurrentValueSubject<Set<Int>, Never>([])
    @Published private(set) var items: [Anime] = [] {
        didSet { membership.send(Set(items.map { $0.id })) }
    }
    private let key: String

    init(key: String) {
        self.key = key
        if let d = UserDefaults.standard.data(forKey: key),
           let a = try? JSONDecoder().decode([Anime].self, from: d) {
            items = a
            membership.send(Set(a.map { $0.id }))
        }
    }

    func contains(_ a: Anime) -> Bool { membership.value.contains(a.id) }

    /// Тайтлы из списков на сайте: новые добавляются в конец, а те, что раньше пришли с сайта
    /// и оттуда убраны, — убираются и здесь. Добавленное только в приложении не трогаем.
    func mergeFromSite(_ list: [Anime], siteKey: String) {
        let idsKey = "sitelists.ids.\(siteKey)"
        let before = Set((UserDefaults.standard.array(forKey: idsKey) as? [Int]) ?? [])
        let now = Set(list.map { $0.id })
        var out = items.filter { !(before.contains($0.id) && !now.contains($0.id)) }
        let incoming = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        out = out.map { old in
            guard old.slugUrl?.isEmpty != false, let fresh = incoming[old.id], fresh.slugUrl?.isEmpty == false else { return old }
            return fresh
        }
        var have = Set(out.map { $0.id })
        for a in list where have.insert(a.id).inserted { out.append(a) }
        if out != items {
            items = out
            if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
        }
        UserDefaults.standard.set(Array(now), forKey: idsKey)
        EcosystemSync.shared.libraryChanged()
    }

    func clear() {
        items = []
        UserDefaults.standard.removeObject(forKey: key)
        EcosystemSync.shared.libraryChanged()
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
        EcosystemSync.shared.libraryChanged()
    }
    /// Sync modifies local membership without contacting a provider or firing haptics.
    func importEcosystem(_ updates: [(Int, Anime?)]) throws {
        guard !updates.isEmpty else { return }
        var next = items
        for (id, value) in updates {
            if let value {
                if !next.contains(where: { $0.id == id }) { next.append(value) }
            } else { next.removeAll { $0.id == id } }
        }
        guard next != items else { return }
        let bytes = try JSONEncoder().encode(next)
        UserDefaults.standard.set(bytes, forKey: key)
        items = next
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

struct FavMeta: Codable, Sendable {
    var status: String?
    /// Статус по спискам сайта при прошлой синхронизации: меняем свой, только когда на сайте он сменился
    var site: String?
    var count: Int?
    var release: Date?
    var changed: Date?
    var checked: Date?
    var seen: Int?
    var releases: LibraryReleaseSnapshot?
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

    /// One release index drives home, favorites, badges and smart collections.
    func newCount(_ a: Anime, site: LibSite = LibSite.current) -> Int {
        guard let m = items[Self.key(a, site: site)], LibraryUpdatePolicy.follows(status: m.status) else { return 0 }
        if let releases = m.releases { return releases.newCount }
        guard let c = m.count, let seen = m.seen else { return 0 }
        return max(0, c - seen)
    }

    func totalNew(_ list: [Anime], site: LibSite = LibSite.current) -> Int {
        list.filter { newCount($0, site: site) > 0 }.count
    }

    func markOpened(_ a: Anime, part: Int, site: LibSite = LibSite.current) {
        let key = Self.key(a, site: site)
        guard var m = items[key], var index = m.releases else { return }
        let old = index
        index.opened(part)
        guard index != old else { return }
        m.releases = index
        items[key] = m
        save()
    }

    func markAllSeen(_ list: [Anime], site: LibSite = LibSite.current) {
        var all = items
        for a in list {
            let key = Self.key(a, site: site)
            if var m = all[key] {
                m.seen = m.count
                m.releases?.acknowledge()
                all[key] = m
            }
        }
        items = all
        save()
    }

    func applyReleases(_ results: [(Anime, [LibraryRelease])], site: LibSite) {
        guard !results.isEmpty else { return }
        let now = Date()
        let history = HistoryStore.store(for: site)
        let last = ScreenProjections.firstByID(history.items) { $0.anime.id }
        var visits: [Int: Set<Int>] = [:]
        for visit in history.visits.entries { visits[visit.title, default: []].insert(visit.part) }
        var all = items
        for (a, list) in results {
            let key = Self.key(a, site: site)
            var m = all[key] ?? FavMeta()
            var opened = visits[a.id] ?? []
            if site.isBook {
                opened.formUnion(ReadStore.shared.read[String(DownloadQueuePolicy.readKey(title: a.id, site: site.key))] ?? [])
            } else {
                for part in list where ProgressStore.shared.get(part.id) != nil { opened.insert(part.id) }
            }
            if let part = last[a.id]?.episodeID { opened.insert(part) }
            let previous = m.releases
            let cutoff = m.checked ?? last[a.id]?.updated
            let oldCount = newCount(a, site: site)
            let index = LibraryReleaseSnapshot.reconcile(previous: previous, releases: list, opened: opened,
                                                        cutoff: cutoff, legacyCount: oldCount, now: now)
            if index.newCount > oldCount { m.changed = now }
            m.releases = index
            m.count = index.order.count
            m.seen = max(0, index.order.count - index.newCount)
            if let date = list.compactMap(\.date).filter({ $0 <= now }).max() { m.release = date }
            m.checked = now
            all[key] = m
        }
        items = all
        save()
    }

    private var saveTask: Task<Void, Never>?
    private var revision: UInt64 = 0
    private var dirty = false

    private func save() {
        dirty = true
        revision &+= 1
        scheduleSave()
        EcosystemSync.shared.libraryChanged()
    }

    private func scheduleSave() {
        guard saveTask == nil else { return }
        saveTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(nanoseconds: 300_000_000) } catch { return }
            guard let self, !Task.isCancelled else { return }
            let snapshot = self.items, revision = self.revision
            let data = await Task.detached(priority: .utility) { try? JSONEncoder().encode(snapshot) }.value
            guard !Task.isCancelled else { return }
            self.saveTask = nil
            if let data { UserDefaults.standard.set(data, forKey: self.key) }
            self.dirty = data == nil || revision != self.revision
            if revision != self.revision { self.scheduleSave() }
        }
    }

    func flush() {
        saveTask?.cancel()
        saveTask = nil
        guard dirty, let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
        dirty = false
    }

    /// Preserve provider metadata and local counters; import only explicit status values.
    func importEcosystem(_ updates: [(String, String?)]) throws {
        guard !updates.isEmpty else { return }
        var next = items
        for (name, status) in updates {
            var value = next[name] ?? FavMeta()
            value.status = status
            next[name] = value
        }
        let bytes = try JSONEncoder().encode(next)
        saveTask?.cancel(); saveTask = nil
        revision &+= 1; dirty = false
        UserDefaults.standard.set(bytes, forKey: key)
        items = next
    }

}

/// Статистика по жанрам из профиля на сайте (`/user/{id}/stats`) — отдельно для каждой платформы.
@MainActor
final class UserGenreStats: ObservableObject {
    private let scope = AuthStore.shared.profileScope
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

    func genres(_ site: String = LibSite.current.key) -> [Genre] {
        guard let scope, scope == AuthStore.shared.profileScope, site == scope.site else { return [] }
        if let c = cache[site] { return c }
        var v: [Genre] = []
        if let d = UserDefaults.standard.data(forKey: scope.genres),
           let dec = try? JSONDecoder().decode([Genre].self, from: d) { v = dec }
        cache[site] = v
        return v
    }

    func load(userID: Int, token: String) async {
        guard let scope, scope.owner == userID, scope == AuthStore.shared.profileScope,
              !Task.isCancelled else { return }
        let platform = LibSite.current
        let site = scope.site
        if let t = loadedAt[site], Date().timeIntervalSince(t) < 1800 { return }
        loadedAt[site] = Date()
        guard let data = try? await RequestGate.inBackground({
                  try await AnimelibAPI.shared.rawData("/user/\(userID)/stats", token: token, site: platform)
              }),
              let root = J.obj(data) else { loadedAt[site] = nil; return }
        guard !Task.isCancelled, scope == AuthStore.shared.profileScope else { loadedAt[site] = nil; return }
        let list = Self.parse(root)
        if list.isEmpty {
            debug[site] = String((String(data: data, encoding: .utf8) ?? "").prefix(700))
        } else {
            debug[site] = nil
            cache[site] = list
            if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: scope.genres) }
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
            TitleLink(anime: anime) { AnimeCard(anime: anime, showRating: false, subtitle: subtitle, progress: progress,
                                               libraryStatus: muted ? nil : status?.title(book: book)) }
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
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Статус: " + (status?.title(book: book) ?? "не выбран"))
                    .position(x: 22, y: 22)

                    if canContinue {
                    Button(action: onContinue) {
                        Image(systemName: book ? "book.fill" : "play.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Theme.onAccent)
                            .frame(width: 30, height: 30)
                            .background(Theme.accent, in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.6))
                            .shadow(color: Theme.accent.opacity(0.45), radius: 4, y: 1)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(book ? "Продолжить чтение" : "Продолжить просмотр")
                    .position(x: geo.size.width - 22, y: geo.size.width * 1.5 - 22)
                    }
                }
            }
        }
    }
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

struct SettingsView: View {
    @Environment(\.accessibilityReduceTransparency) private var opaqueSettings
    @Environment(\.colorSchemeContrast) private var settingsContrast
    @Environment(\.dynamicTypeSize) private var settingsType
    @Environment(\.accessibilityReduceMotion) private var reduceSettingsMotion
    @State private var settingQuery = ""
    @State private var previewPlatform: String?
    @AppStorage("reader.font") private var novelFontSize = 18.0
    @AppStorage("reader.lh") private var novelLineGap = 0.4
    @AppStorage("reader.theme") private var novelTheme = "dark"
    @AppStorage("reader.serif") private var novelSerif = true
    @AppStorage("reader.family") private var novelFamily = ""
    @AppStorage("reader.bold") private var novelBold = false

    private var settingsAccent: Color {
        let id = previewPlatform ?? platform
        let hex = SettingsPlatform.accentHex(for: id, current: platform, currentHex: accentHex,
                                            savedHex: UserDefaults.standard.string(forKey: "accent.hex." + id))
        return Color(hex: YumeDesign.normalizedAccent(hex))
    }
    @State private var backupBytes: Int?
    @State private var backupPending = false
    @State private var backupBlocked = false
    @AppStorage("widgets.enabled") private var widgetsEnabled = false
    @ObservedObject private var privacySettings = PrivacyStore.shared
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
    @State private var info: String?
    @State private var shareItem: ShareItem?
    @State private var restored = false
    @State private var showRestartAlert = false
    @State private var confirmBackupRestore = false
    @State private var backupInfo = ""
    @State private var confirmSignOut = false
    @State private var confirmHistory = false
    @State private var confirmFavorites = false
    @AppStorage("backup.sent") private var backupSent: Double = 0

    @State private var preparingBackup = false
    @State private var externalDate: Date?
    @State private var backupDate: Date?
    @State private var archivedBackups: [BackupManager.ArchiveEntry] = []
    @State private var restoreIssue = false

    @State private var invalidBackupDate: Date?
    @State private var backupLoaded = false
    @State private var cacheBytes: Int?

    private var backupStatus: SettingsBackupStatus? {
        guard backupLoaded else { return nil }
        return .resolve(date: backupDate,
                        failed: restoreIssue || backupDate != nil && (backupBytes == 0 || invalidBackupDate == backupDate),
                        pending: restored || backupPending, external: backupBlocked)
    }

    private var backupTint: Color {
        switch backupStatus {
        case .failed: return .red
        case .external: return .orange
        default: return .secondary
        }
    }

    private func readBackupStatus() async {
        let status = await StorageIO.run(on: StorageIO.backups) {
            let pending = BackupManager.hasPendingRestore
            let bytes = try? BackupManager.autoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
            let external = pending ? nil : BackupManager.externalCopyDate()
            return (BackupManager.lastAuto, external,
                    BackupManager.restoreNeedsAttention, pending, bytes,
                    external != nil || BackupManager.requiresReview, BackupManager.archivedCopies())
        }
        guard !Task.isCancelled else { return }
        (backupDate, externalDate, restoreIssue, backupPending, backupBytes, backupBlocked, archivedBackups) = status
        invalidBackupDate = backupBlocked && externalDate == nil && !backupPending ? backupDate : nil
        backupLoaded = true
    }

    private func saveBackupNow() {
        guard !preparingBackup else { return }
        preparingBackup = true
        BackupManager.flushProgress()
        Task {
            defer { preparingBackup = false }
            let saved = await StorageIO.run(on: StorageIO.backups) { BackupManager.writeAuto() != nil }
            backupInfo = saved ? "Локальная копия сохранена. Состояние внешней копии — в разделе ниже." : "Не удалось записать копию. Проверьте файл и свободное место."
            await readBackupStatus()
        }
    }

    private func exportBackup() {
        guard !preparingBackup else { return }
        preparingBackup = true
        BackupManager.flushProgress()
        Task { @MainActor in
            defer { preparingBackup = false }
            if let url = await StorageIO.run(on: StorageIO.backups, { BackupManager.shareURL() }) {
                shareItem = ShareItem(url: url)
            } else {
                backupInfo = "Не удалось подготовить файл."
            }
        }
    }

    private func exportArchivedBackup(_ id: String) {
        guard !preparingBackup else { return }
        preparingBackup = true
        Task { @MainActor in
            defer { preparingBackup = false }
            if let url = await StorageIO.run(on: StorageIO.backups, { BackupManager.shareArchived(id) }) {
                shareItem = ShareItem(url: url, countsAsCurrentBackup: false)
            } else {
                backupInfo = "Не удалось открыть страховочную копию."
            }
        }
    }

    private func finishRestore() async {
        guard !preparingBackup else { return }
        preparingBackup = true
        defer { preparingBackup = false }
        let (d, reason) = await StorageIO.run(on: StorageIO.backups) { BackupManager.readAppFolderCopy() }
        guard let d else {
            backupInfo = "Файл не прочитался: \(reason)."
            return
        }
        let (sum, count) = await StorageIO.run(on: StorageIO.backups) {
            (BackupManager.summary(d), BackupManager.restore(d))
        }
        if let n = count {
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
    private func card<Content: View>(_ title: String, icon: String = "gearshape.fill", tint: Color = Theme.accent,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 32, height: 32)
                    .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .yumePanel()
    }

    @ViewBuilder
    private func categoryContent(_ category: SettingsCategory) -> some View {
        switch category {
        case .platform: appearanceBlock
        case .feel: feelBlock
        case .reader:
            if platform == "ranobe" { ranobeBlock } else { mangaBlock }
        case .player: playbackBlock
        case .downloads: downloadsBlock
        case .data: SettingsStorageView()
        case .about: versionFooter
        case .network, .activity, .profile: EmptyView()
        case .backup:
            backupWarning.disabled(preparingBackup)
            backupBlock
            ExternalBackupSettingsView()
        case .ecosystem:
            EcosystemHubView()
        case .widgets: WidgetSettingsPanel()
        case .privacy: PrivacyPanel()
        case .developer: devBlock
        case .account:
            Button { AppRouter.shared.tab = 3 } label: {
                Label("Открыть профиль", systemImage: "person.crop.circle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered)
            resetBlock
            accountBlock
            if let info { Text(info).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private func settingValue(_ category: SettingsCategory) -> String? {
        switch category {
        case .platform:
            return appTheme == "dark" ? "Тёмная" : appTheme == "light" ? "Светлая" : "Системная"
        case .reader:
            let mode = platform == "ranobe" ? novelMode : mangaMode
            if platform == "ranobe" {
                return (mode == "scroll" ? "Лента" : "Страницы") + " · \(Int(novelFontSize.isFinite ? min(34, max(12, novelFontSize)) : 18)) пт"
            }
            return mode == "pages" ? "Страницы" : mode == "scroll" ? "Лента" : "Авто"
        case .player: return autoNext ? "Автопереход" : nil
        case .feel: return haptics ? "Вибрация вкл." : "Вибрация выкл."
        case .backup: return backupStatus?.label
        case .data: return cacheBytes.map { "Кэш · " + fmtBytes($0) }
        case .about: return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        case .privacy: return privacySettings.rules.enabled ? "Вкл." : "Выкл."
        case .widgets: return privacySettings.rules.enabled ? "На паузе" : (widgetsEnabled ? "Вкл." : "Выкл.")
        case .downloads:
            let count = offline.entries.values.reduce(0) { $0 + $1.files.count }
            return count > 0 ? SettingsUsage.chapters(count) : nil
        default: return nil
        }
    }

    @ViewBuilder
    private func settingsGroup(_ group: SettingsGroup, rows: [SettingsCategory]) -> some View {
        if group == .ecosystem {
            SettingsEcosystemOverview()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(group.title(platform: platform))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(rows, id: \.self) { category in
                        if category != rows.first { Divider().padding(.leading, 56) }
                        SettingsCategoryRow(category: category, value: settingValue(category),
                                            displayTitle: category.title(platform: platform), valueColor: category == .backup ? backupTint : .secondary)
                    }
                }
                .modifier(SettingsSurface())
            }
        }
    }

    @ViewBuilder
    private func quickControl(_ option: SettingsShortcut) -> some View {
        switch option {
        case .wifi:
            toggleRow("wifi", option.rawValue, nil, $offWifi)
                .onChange(of: offWifi) { _ in DownloadManager.shared.refreshScheduling() }
        case .prefetch: toggleRow("arrow.down.to.line", option.rawValue, "3 следующие главы при чтении", $offPrefetch)
        case .haptics:
            toggleRow("hand.tap.fill", option.rawValue, nil, $haptics, feedback: false)
                .onChange(of: haptics) { if $0 { Haptics.bump() } }
        case .awake: toggleRow("sun.max.fill", option.rawValue, nil, $keepAwake)
        case .tap: toggleRow("hand.point.up.left.fill", option.rawValue, nil, $tapZones)
        case .background: toggleRow("rectangle.inset.filled", option.rawValue, nil, $mangaAutoBG)
        case .native: toggleRow("play.rectangle.fill", option.rawValue, nil, $autoNative)
        case .kodik: toggleRow("bolt.fill", option.rawValue, nil, $kodikDirect)
        case .resume: toggleRow("gobackward", option.rawValue, nil, $resume)
        case .next: toggleRow("forward.end.fill", option.rawValue, nil, $autoNext)
        case .readerMode: readerModeControl
        case .pageAnimation: readerAnimationControl
        case .fontSize: novelFontControl
        case .fontFamily: novelFamilyControl
        case .lineGap: novelSpacingControl
        case .readerTheme: novelThemeControl
        }
    }

    private var categories: some View {
        let matches = SettingsCategory.results(settingQuery, platform: platform)
        let shortcuts = SettingsShortcut.results(settingQuery, platform: platform)
        let searching = !settingQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 16) {
            if !searching { hero.transition(.opacity) }
            SettingsSearchField(query: $settingQuery)
            if searching {
                if matches.isEmpty && shortcuts.isEmpty { Text("На этой платформе ничего не найдено").foregroundStyle(.secondary) }
                if !shortcuts.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Найденные параметры").font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary).padding(.horizontal, 12)
                            .accessibilityAddTraits(.isHeader)
                        listCard {
                            ForEach(shortcuts, id: \.self) { option in
                                if option != shortcuts.first { rowDivider }
                                VStack(alignment: .leading, spacing: 0) {
                                    NavigationLink(value: option.category) {
                                        HStack {
                                            Text(SettingsGroup.group(for: option.category).title(platform: platform)
                                                 + " › " + option.category.title(platform: platform))
                                                .font(.caption).foregroundStyle(.secondary)
                                            Spacer(minLength: 4)
                                            Image(systemName: "chevron.forward").font(.caption2).foregroundStyle(.secondary)
                                        }.frame(minHeight: 44).contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    quickControl(option)
                                }
                            }
                        }
                    }
                }
                if matches.contains(.platform) { platformSwitch }
                let other = matches.filter { category in !shortcuts.contains { $0.category == category } }
                ForEach(SettingsGroup.allCases, id: \.self) { group in
                    let rows = group.rows(in: other)
                    if !rows.isEmpty { settingsGroup(group, rows: rows) }
                }
            } else {
                platformSwitch
                ForEach(SettingsGroup.allCases, id: \.self) { group in
                    let rows = group.rows(in: matches)
                    if !rows.isEmpty { settingsGroup(group, rows: rows) }
                }
            }
        }
        .animation(reduceSettingsMotion ? nil : .easeInOut(duration: 0.16), value: searching)
    }

    /// Версия — внизу экрана, здесь только сайт
    private var heroSubtitle: String {
        let pl = SettingsPlatform.all.first { $0.id == platform }?.service ?? "AnimeLib"
        if auth.user != nil && auth.token != nil { return pl + " · Аккаунт подключён" }
        if auth.token != nil { return pl + (auth.error == nil ? " · Проверяем вход" : " · Проверьте вход") }
        return pl + " · Гость"
    }

    @ViewBuilder private var hero: some View {
        if auth.user == nil {
            Button { AppRouter.shared.tab = 3 } label: { accountHeader }
                .buttonStyle(.plain).accessibilityHint("Открыть профиль для входа")
        } else {
            NavigationLink(value: SettingsCategory.account) { accountHeader }
                .buttonStyle(.plain).accessibilityHint("Управление аккаунтом")
        }
    }

    private var accountHeader: some View {
        HStack(spacing: 14) {
            Group {
                if heroLook.useAvatar, let a = heroLook.avatar {
                    ProfileMediaView(media: a, maxPixel: 300)
                } else if let av = auth.user?.avatar {
                    AnimatedRemoteImage(url: av, maxPixel: 300)
                } else {
                    Image(systemName: "person.fill").font(.title2)
                        .foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.accent)
                }
            }
            .frame(width: 54, height: 54)
            .clipShape(Circle())
            .background {
                if !opaqueSettings && settingsContrast != .increased {
                    RadialGradient(colors: [settingsAccent.opacity(0.13), .clear], center: .center,
                                   startRadius: 22, endRadius: 35)
                        .frame(width: 70, height: 70)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(auth.user?.username ?? (auth.token == nil ? "Войти в Yume" : "Yume")).font(.headline).foregroundStyle(.primary)
                HStack(spacing: 6) {
                    if auth.user != nil && auth.token != nil {
                        Circle().fill(Color.green).frame(width: 7, height: 7).accessibilityHidden(true)
                    }
                    Text(heroSubtitle).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 14).padding(.vertical, 12).contentShape(Rectangle()).modifier(SettingsSurface())
    }

    private func iconBadge(_ name: String) -> some View { SettingsIcon(name: name) }

    private var rowDivider: some View { Divider().padding(.leading, 42) }

    private func listCard<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(SettingsSurface())
    }

    private func section<C: View>(_ title: String, footer: String? = nil,
                                  @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase).padding(.horizontal, 18)
            listCard { content() }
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

    private func toggleRow(_ icon: String, _ title: String, _ subtitle: String? = nil,
                           _ on: Binding<Bool>, feedback: Bool = true) -> some View {
        Toggle(isOn: Binding(get: { on.wrappedValue }, set: { value in
            guard on.wrappedValue != value else { return }
            on.wrappedValue = value
            if feedback { Haptics.select() }
        })) {
            HStack(spacing: 12) {
                iconBadge(icon).accessibilityHidden(true)
                rowText(title, subtitle)
            }
        }
        .tint(Theme.accent)
        .padding(.vertical, 9)
        .frame(minHeight: 52)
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
            let picker = Picker(title, selection: Binding(get: { sel.wrappedValue }, set: { value in
                guard sel.wrappedValue != value else { return }
                sel.wrappedValue = value
                Haptics.select()
            })) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            if settingsType.isAccessibilitySize || options.contains(where: { $0.1.count > 16 }) {
                picker.pickerStyle(.menu).frame(minHeight: 44)
            } else {
                picker.pickerStyle(.segmented)
            }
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
        SettingsPlatformDock(platform: platform, pending: $previewPlatform) { item in
            PlatformSwitcher.shared.switchTo(item.id, title: item.name, site: item.service,
                                             icon: item.symbol, fromDock: true)
        }
    }

    private var appearanceBlock: some View {
        section("Внешний вид") {
            let layout = settingsType.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                ForEach([("system", "Системная"), ("dark", "Тёмная"), ("light", "Светлая")], id: \.0) { t in
                    let on = appTheme == t.0
                    Button { Haptics.select(); appTheme = t.0 } label: {
                        VStack(spacing: 8) {
                            themePreview(t.0)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Theme.accent, lineWidth: on ? 2.5 : 0))
                            Text(t.1).font(.footnote.weight(on ? .semibold : .regular))
                                .foregroundStyle(.primary)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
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
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], spacing: 4) {
                ForEach(presets, id: \.1) { p in
                    let on = accentHex.uppercased() == p.1
                    Button {
                        Haptics.select()
                        PlatformSwitcher.applyAccent(p.1, platform: platform)
                    } label: {
                        Circle().fill(Color(hex: p.1))
                            .frame(width: 30, height: 30)
                            .overlay {
                                if on { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Theme.onAccent) }
                            }
                            .padding(3)
                            .overlay(Circle().stroke(Color.primary, lineWidth: on ? 1.5 : 0))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(p.0)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                ColorPicker("Свой цвет", selection: Binding(
                    get: { Color(hex: accentHex) },
                    set: { PlatformSwitcher.applyAccent($0.hexString, platform: platform) }
                ), supportsOpacity: false)
                .labelsHidden().frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("Свой цвет платформы")
            }
            .padding(.vertical, 8)
        }
    }

    // MARK: чтение и просмотр

    private var feelBlock: some View {
        section("Отклик") {
            toggleRow("hand.tap.fill", "Вибрация", "при нажатиях", $haptics, feedback: false)
                .onChange(of: haptics) { on in if on { Haptics.bump() } }
            rowDivider
            toggleRow("sun.max.fill", "Не гасить экран", "пока читаешь или смотришь", $keepAwake)
        }
    }

    @ViewBuilder private var readerModeControl: some View {
        if platform == "ranobe" {
            segRow("Режим чтения", $novelMode, [("pages", "Страницы"), ("scroll", "Прокрутка")])
        } else {
            segRow("Режим чтения", $mangaMode, [("auto", "Авто"), ("pages", "Страницы"), ("scroll", "Лента")])
        }
    }

    private var readerAnimationControl: some View {
        segRow("Анимация листания", platform == "ranobe" ? $novelAnim : $mangaAnim,
               [("slide", "Сдвиг"), ("fade", "Плавно"), ("book", "Как в книге")])
    }

    private var novelFontChoice: Binding<String> {
        Binding(get: { novelFamily.isEmpty ? (novelSerif ? "orig" : "sans") : novelFamily },
                set: { value in
                    switch value {
                    case "orig": novelSerif = true; novelFamily = ""
                    case "sans": novelSerif = false; novelFamily = ""
                    default: novelFamily = value
                    }
                    Haptics.select()
                })
    }

    private var novelFamilyControl: some View {
        Picker("Шрифт", selection: novelFontChoice) {
            Text("Исходный").tag("orig")
            Text("Без засечек").tag("sans")
            Text("Georgia").tag("Georgia")
            Text("Palatino").tag("Palatino-Roman")
            Text("Iowan Old Style").tag("IowanOldStyle-Roman")
            Text("Charter").tag("Charter-Roman")
            Text("Avenir Next").tag("AvenirNext-Regular")
            if !novelFamily.isEmpty && !["Georgia", "Palatino-Roman", "IowanOldStyle-Roman",
                                         "Charter-Roman", "AvenirNext-Regular"].contains(novelFamily) {
                Text(novelFamily).tag(novelFamily)
            }
        }.pickerStyle(.menu).frame(minHeight: 44)
    }

    private func boundedReaderValue(_ value: Binding<Double>, range: ClosedRange<Double>, fallback: Double) -> Binding<Double> {
        Binding(get: { value.wrappedValue.isFinite ? min(range.upperBound, max(range.lowerBound, value.wrappedValue)) : fallback },
                set: { value.wrappedValue = min(range.upperBound, max(range.lowerBound, $0)) })
    }

    private var novelFontControl: some View {
        let size = boundedReaderValue($novelFontSize, range: 12...34, fallback: 18)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Размер шрифта")
                Spacer()
                Text("\(Int(size.wrappedValue)) пт").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: size, in: 12...34, step: 1) { editing in if !editing { Haptics.select() } }
                .accessibilityLabel("Размер шрифта")
                .accessibilityValue("\(Int(size.wrappedValue)) пунктов")
        }.padding(.vertical, 10)
    }

    private var novelSpacingControl: some View {
        let gap = boundedReaderValue($novelLineGap, range: 0.15...0.9, fallback: 0.4)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Межстрочный интервал").fixedSize(horizontal: false, vertical: true)
                Spacer()
                Text("\(Int((gap.wrappedValue * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: gap, in: 0.15...0.9, step: 0.05) { editing in if !editing { Haptics.select() } }
                .accessibilityLabel("Межстрочный интервал")
                .accessibilityValue("\(Int((gap.wrappedValue * 100).rounded())) процентов")
        }.padding(.vertical, 10)
    }

    private var novelThemeControl: some View {
        Picker("Тема чтения", selection: $novelTheme) {
            ForEach([("auto", "Как на устройстве"), ("ambient", "Как вокруг"), ("light", "Светлая"),
                     ("dark", "Тёмная"), ("black", "AMOLED"), ("sepia", "Покой"), ("quiet", "Тишина"),
                     ("paper", "Бумага"), ("accent", "Акцент"), ("focus", "Фокус")], id: \.0) { item in
                Text(item.1).tag(item.0)
            }
        }.pickerStyle(.menu).frame(minHeight: 44)
            .onChange(of: novelTheme) { _ in Haptics.select() }
    }

    private var ranobeBlock: some View {
        VStack(alignment: .leading, spacing: 16) {
            section("Чтение ранобэ", footer: "Эти параметры используются и в читалке.") {
                readerModeControl
                rowDivider
                readerAnimationControl
            }
            section("Текст и оформление") {
                novelFamilyControl
                rowDivider
                novelFontControl
                rowDivider
                novelSpacingControl
                rowDivider
                novelThemeControl
                rowDivider
                toggleRow("bold", "Жирный шрифт", nil, $novelBold)
            }
        }
    }

    private var mangaBlock: some View {
        section("Чтение манги",
                footer: "Режим можно поменять для каждого тайтла прямо в читалке, он запомнится.") {
            readerModeControl
            rowDivider
            readerAnimationControl
            rowDivider
            toggleRow("hand.point.up.left.fill", "Тап по краям", "листает страницы", $tapZones)
            rowDivider
            toggleRow("rectangle.inset.filled", "Фон под страницу", "белый или чёрный по краям", $mangaAutoBG)
        }
    }

    private var playbackBlock: some View {
        section("Воспроизведение",
                footer: "Качество и дорожки выбираются в самом плеере, если источник их предоставляет. В веб-плеере Kodik можно включить полноэкранный режим для перехода в родной плеер iOS.") {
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
        section("Загрузки") {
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
                    Text(offline.entries.isEmpty ? "пусто" : "\(offline.entries.count) · \(fmtBytes(offline.totalBytes))")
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
                textRow("Занято \(fmtBytes(OfflineStore.usedBytes)) из \(offLimit) ГБ. «Отказаться» — загрузка встанет на лимите, «Удалять прочитанное» — сначала удалятся только главы, для которых зафиксирован конец чтения. Текущая и защищённые главы сохранятся.")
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

    /// Сбросы отдельно от обычных пунктов, каждый — с подтверждением
    private var resetBlock: some View {
        section("Сброс",
                footer: auth.user != nil ? "Тайтлы из твоих списков на сайте вернутся в «Избранное» при следующей синхронизации." : nil) {
            actionRow("clock.arrow.circlepath", "Сбросить историю", "прогресс чтения и просмотра", tint: .red) { confirmHistory = true }
            rowDivider
            actionRow("heart.slash.fill", "Очистить избранное", "на всех платформах", tint: .red) { confirmFavorites = true }
        }
        .confirmationDialog("Сбросить историю просмотра и чтения?", isPresented: $confirmHistory, titleVisibility: .visible) {
            Button("Сбросить", role: .destructive) {
                ProgressStore.shared.clear(); HistoryStore.shared.clear()
                HistoryStore.novels.clear(); HistoryStore.manga.clear(); HistoryStore.hentai.clear(); ReadStore.shared.clear(); ReadPosStore.shared.clear(); OfflineReadCompletion.clear()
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
        if hasDataToLose, (days ?? 7) >= 7 {
            Button {
                exportBackup()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.icloud.fill").font(.title3).foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(days.map { "Копия не отправлялась \($0) дн." } ?? "Копия ещё не отправлялась")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text("Сохрани копию вне папки Yume перед переустановкой.")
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

    @ViewBuilder private var archivedBackupRows: some View {
        if !archivedBackups.isEmpty {
            rowDivider
            textRow("Страховочные копии — \(archivedBackups.count) из \(BackupArchivePolicy.limit)")
            ForEach(archivedBackups) { copy in
                rowDivider
                actionRow("archivebox", "Отправить страховочную копию", ruDate(copy.date)) {
                    exportArchivedBackup(copy.id)
                }.disabled(preparingBackup)
            }
        }
    }

    /// Внутри только действия, пояснение — подписью под карточкой
    private var backupBlock: some View {
        section("Резервная копия",
                footer: "Прогресс, избранное, история и настройки. Скачанные главы, «Мои файлы» с заметками и видео профиля не входят в копию. Перед удалением приложения экспортируй её. Восстановление существующих данных требует подтверждения и перезапуска.") {
            HStack(spacing: 12) {
                iconBadge("folder.fill")
                rowText("Файл копии",
                        "Файлы → На iPhone → Yume" + (backupDate.map { " · \(ruDate($0))" } ?? ""))
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
            rowDivider
            if let backupBytes {
                textRow("Размер файла — " + fmtBytes(backupBytes))
                rowDivider
            }
            if restoreIssue || backupPending || restored {
                textRow(restoreIssue ? "Проверь отложенное восстановление." : "Восстановление подготовлено. Автозапись приостановлена.")
            } else if backupBlocked && backupStatus == .failed {
                textRow("Не удалось прочитать копию. Сохрани файл отдельно перед восстановлением.")
            } else if backupBlocked {
                textRow("Автозапись приостановлена. Файл в папке приложения защищён от перезаписи.")
            } else {
                textRow("Автосохранение при переходе в фон")
                rowDivider
                actionRow("icloud.and.arrow.up", "Создать копию сейчас", "в папке приложения") { saveBackupNow() }
            }
            rowDivider
            actionRow("arrow.down.doc.fill", "Восстановить из копии", "из папки приложения") {
                confirmBackupRestore = true
            }.disabled(backupPending || restored)
            rowDivider
            actionRow("square.and.arrow.up.fill", "Отправить копию", "в Telegram, Файлы и т. п.") {
                exportBackup()
            }
            archivedBackupRows
            if restored {
                rowDivider
                actionRow("power", "Закрыть приложение", "чтобы применить копию") { exit(0) }
            }
            if let externalDate, !restored {
                rowDivider
                textRow("Обнаружена копия от \(ruDate(externalDate)). Автозапись приостановлена для защиты файла. Можно загрузить копию или сохранить её отдельно.")
                actionRow("archivebox", "Сохранить отдельно", "возобновить автокопирование без восстановления") {
                    guard !preparingBackup else { return }
                    preparingBackup = true
                    Task {
                        defer { preparingBackup = false }
                        await StorageIO.run(on: StorageIO.backups) { BackupManager.acceptExternal() }
                        await readBackupStatus()
                        if self.externalDate == nil { BackupManager.scheduleAuto() }
                        else { backupInfo = "Не удалось сохранить отдельную копию. Исходный файл сохранён." }
                    }
                }
            }
            if restoreIssue {
                rowDivider
                textRow("Не удалось применить отложенную копию. Исходные данные и файл копии сохранены.")
                actionRow("xmark.circle", "Отменить отложенное восстановление", "не удалять исходный файл") {
                    guard !preparingBackup else { return }
                    preparingBackup = true
                    Task {
                        defer { preparingBackup = false }
                        await StorageIO.run(on: StorageIO.backups) { BackupManager.cancelPendingRestore() }
                        restored = false
                        await readBackupStatus()
                        backupInfo = "Восстановление отменено. Файл сохранён."
                    }
                }
            }
            if !backupInfo.isEmpty {
                rowDivider
                textRow(backupInfo)
            }
        }
        .disabled(preparingBackup)
        .task { await readBackupStatus() }
    }

    private var devBlock: some View {
        section("Для разработчика") {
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

    @ViewBuilder
    private func destination(_ category: SettingsCategory) -> some View {
        switch category {
        case .profile: ProfileAppearanceView()
        case .activity: StatsView()
        case .network: NetworkStatusView()
        default:
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    categoryContent(category)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .background(SettingsBackdrop())
            .navigationTitle(category.title(platform: platform))
            .navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { auth.signOut() }
                Button("Отмена", role: .cancel) {}
            }
            .sheet(item: $shareItem, onDismiss: { Task { await readBackupStatus() } }) { item in
                ShareSheet(url: item.url) {
                    if item.countsAsCurrentBackup { backupSent = Date().timeIntervalSince1970 }
                }
            }
            .confirmationDialog("Применить резервную копию?", isPresented: $confirmBackupRestore, titleVisibility: .visible) {
                Button("Подготовить восстановление", role: .destructive) {
                    Task { await finishRestore() }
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    categories
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .yumeTabEdges()
            .background(SettingsBackdrop())
            .navigationTitle("Настройки")
            .settingsTitleStyle()
            .environment(\.settingsPreviewAccent, settingsAccent)
            .toolbar(.visible, for: .navigationBar)
            .navigationDestination(for: SettingsCategory.self) { category in destination(category) }
            .task {
                let snapshot = await StorageIO.run(on: StorageIO.backups) {
                    let size = try? BackupManager.autoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    return (BackupManager.lastAuto, BackupManager.requiresReview, BackupManager.hasPendingRestore,
                            BackupManager.restoreNeedsAttention, size)
                }
                guard !Task.isCancelled else { return }
                (backupDate, backupBlocked, backupPending, restoreIssue, backupBytes) = snapshot
                backupLoaded = true
                let bytes = await StorageIO.run { ImageLoader.cachesBytes }
                if !Task.isCancelled { cacheBytes = bytes }
            }
            .navigationDestination(for: OfflineRoute.self) { route in
                switch route {
                case .library: OfflineLibraryView(store: offline)
                case .downloads: DownloadCenterView()
                case .title(let id): OfflineTitleView(store: offline, novelID: id)
                }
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
    static var current: HistoryStore { store(for: LibSite.current) }
    static func store(for site: LibSite) -> HistoryStore {
        if site.isHentai { return hentai }
        return site.isManga ? manga : (site.isRanobe ? novels : shared)
    }
    @Published private(set) var items: [HistoryItem] = []
    @Published private(set) var visits = VisitLog()
    private let key: String

    init(key: String) {
        self.key = key
        if let d = UserDefaults.standard.data(forKey: key),
           let v = try? JSONDecoder().decode([HistoryItem].self, from: d) {
            items = v
        }
        if let bytes = UserDefaults.standard.data(forKey: key + ".visits"),
           let log = try? JSONDecoder().decode(VisitLog.self, from: bytes) {
            visits = log
        } else {
            for item in items.reversed() { visits.record(item.anime.id, item.episodeID, at: item.updated) }
        }
    }

    func recordChapter(anime: Anime, chapterID: Int, title: String, site: LibSite = .current) {
        FavMetaStore.shared.markOpened(anime, part: chapterID, site: site)
        items.removeAll { $0.anime.id == anime.id }
        items.insert(HistoryItem(anime: anime, episodeID: chapterID, episodeTitle: title, updated: Date()), at: 0)
        if let item = items.first { visits.record(item.anime.id, item.episodeID, at: item.updated) }
        if key == "history.hentai.v1", items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    func record(anime: Anime, episode: EpisodeShort) {
        FavMetaStore.shared.markOpened(anime, part: episode.id)
        items.removeAll { $0.anime.id == anime.id }
        items.insert(HistoryItem(anime: anime, episodeID: episode.id,
                                 episodeTitle: episode.title, updated: Date()), at: 0)
        if let item = items.first { visits.record(item.anime.id, item.episodeID, at: item.updated) }
        if key == "history.hentai.v1", items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    /// Apply confirmed remote resume metadata without recording a local visit
    /// or marking a chapter seen. New items never evict existing history.
    func importContinuity(_ incoming: [HistoryItem]) {
        var next = items
        for item in incoming {
            if let existing = next.first(where: { $0.anime.id == item.anime.id }), existing.updated > item.updated { continue }
            next.removeAll { $0.anime.id == item.anime.id }
            next.append(item)
        }
        next.sort { $0.updated == $1.updated ? $0.anime.id < $1.anime.id : $0.updated > $1.updated }
        items = next
        if key == "history.hentai.v1", items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    func remove(_ animeID: Int) {
        visits.entries.removeAll { $0.title == animeID }
        items.removeAll { $0.anime.id == animeID }
        if key == "history.hentai.v1", items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    func clear() {
        visits = VisitLog()
        items = []
        if key == "history.hentai.v1", items.count > 30 { items = Array(items.prefix(30)) }
        save()
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
        if let bytes = try? JSONEncoder().encode(visits) { UserDefaults.standard.set(bytes, forKey: key + ".visits") }
        WidgetBridge.shared.refresh()
    }
}

struct ProfileScrollKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Компактная иконка-пометка на обложке: «НОВОЕ» — искра, «НОВАЯ ГЛАВА» — плюс главы. Почти не закрывает обложку.
struct UpdateMark: View {
    let text: String
    private var isNew: Bool { text == "НОВОЕ" }
    var body: some View {
        Image(systemName: isNew ? "sparkles" : "plus")
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(isNew ? Theme.onAccent : Color.white)
            .frame(width: 24, height: 24)
            .background {
                if isNew {
                    Circle().fill(LinearGradient(colors: [Theme.accent, Theme.actionEnd], startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    Circle().fill(Color.black.opacity(0.55))
                }
            }
            .overlay(Circle().stroke(Color.white.opacity(0.3), lineWidth: 0.6))
            .padding(6)
            .accessibilityLabel(text)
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
    @ObservedObject private var auth = AuthStore.shared
    @State private var widgetDestination: WidgetDestination?
    @State private var connectRequest: ContinuityRecord?
    @State private var showConnectResume = false
    @State private var showLocalFiles = false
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
            guard PrivacyStore.shared.rules.allowsWidgets(optedIn: UserDefaults.standard.bool(forKey: WidgetBridge.enabledKey)), let anime else {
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
            if phase == .inactive { BackupManager.flushProgress() }
            if phase == .background {
                FavUpdater.shared.pause()
                ReleaseCalendarStore.shared.pause()
                BackupManager.flushProgress()
                BackupManager.scheduleAuto()
                WidgetBridge.shared.refresh()
            }
        }
        .task(id: "\(platform)-\(scenePhase)-\(auth.sessionStamp.generation)-\(auth.user?.id ?? 0)") {
            guard scenePhase == .active else { return }
            // Let the first interactive frame render before maintenance.
            do { try await Task.sleep(nanoseconds: 650_000_000) } catch { return }
            guard !Task.isCancelled, scenePhase == .active else { return }
            await StorageIO.run(on: StorageIO.backups) { BackupManager.performMaintenance() }
            await RequestGate.inBackground { await FavUpdater.refreshIfDue() }
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await EcosystemSync.shared.runActive() }
        }
        .onReceive(EcosystemSync.shared.$resumeRequest.compactMap { $0 }) { record in
            guard (try? ContinuityBridge.scope()) != nil, !PrivacyStore.shared.rules.hidden(record.key.titleID, site: record.key.site.rawValue) else { return }
            let site: LibSite = record.key.site == .manga ? .manga : (record.key.site == .ranobe ? .ranobe : .anime)
            guard let item = HistoryStore.store(for: site).items.first(where: { $0.anime.id == record.key.titleID && $0.episodeID == record.partID }) else { return }
            guard EcosystemSync.shared.claimResume(record) else { return }
            platform = site.key
            widgetDestination = WidgetDestination(target: .title(item.anime, resume: true))
            EcosystemSync.shared.acknowledgeResume(record)
        }
        .sheet(isPresented: $showLocalFiles) {
            NavigationStack {
                LocalShelf()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Готово") { showLocalFiles = false }
                        }
                    }
            }
        }
        .onOpenURL { url in
            if url.isFileURL {
                showLocalFiles = true
                LocalBooks.shared.add([url])
                return
            }
            if url.scheme == "yume-connect" {
                guard EcosystemSync.shared.canPublishConnect, let route = ConnectResumeRoute(url),
                      let record = ConnectPublisher.shared.resolve(route) else {
                    router.toast = "Позиция Connect недоступна на этом устройстве."
                    return
                }
                connectRequest = record
                showConnectResume = true
                return
            }
            openWidget(url)
        }
        .confirmationDialog("Продолжить в Yume?", isPresented: $showConnectResume, titleVisibility: .visible, presenting: connectRequest) { record in
            Button("Продолжить") { EcosystemSync.shared.openConnect(record); connectRequest = nil }
            Button("Отмена", role: .cancel) { connectRequest = nil }
        } message: { record in
            Text(record.title + " · " + record.partLabel)
        }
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

// MARK: - Автор: все его тайтлы
struct AuthorRef: Hashable {
    let id: Int
    let name: String
    var slug: String? = nil
}

@MainActor
final class AuthorViewModel: ObservableObject {
    let covers = CoverPrefetch()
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
            covers.start(fresh.compactMap { $0.posterURL ?? $0.imageURL }, maxPixel: 520, site: site)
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
        .onDisappear { vm.covers.cancel() }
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
    @State private var showVisits = false
    @State private var requestedPart: Int?
    @State private var onlyNew = false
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

    @ObservedObject private var history = HistoryStore.shared

    private var lastEpisodeIndex: Int? {
        guard let last = history.items.first(where: { $0.anime.id == vm.anime.id }) else { return nil }
        return vm.episodes.firstIndex { $0.id == last.episodeID }
    }

    private var episodePosition: LibraryPosition? {
        guard let index = lastEpisodeIndex else { return nil }
        let episode = vm.episodes[index]
        let saved = progress.get(episode.id)
        return .watching(title: episode.title, position: saved?.position, duration: saved?.duration)
    }

    private var nextEpisode: EpisodeShort? {
        let last = lastEpisodeIndex
        let finished = last.map { progress.get(vm.episodes[$0].id)?.currentlyFinished == true } ?? false
        guard let index = TitleResumePolicy.target(previous: last, finished: finished, count: vm.episodes.count)
        else { return nil }
        return vm.episodes[index]
    }

    private func openContinue() {
        if let nextEpisode { selected = nextEpisode }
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
        guard lastEpisodeIndex != nil, let nextEpisode else { return "Смотреть" }
        if let number = nextEpisode.number, !number.isEmpty { return "Смотреть · серия \(number)" }
        return "Продолжить просмотр"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                TitleHero(anime: vm.anime, pills: animePills, position: episodePosition,
                          favorite: favorites.contains(vm.anime),
                          toggleFavorite: { favorites.toggle(vm.anime) },
                          editStatus: { showBookmark = true }, comments: { showComments = true })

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
                if !vm.episodes.isEmpty {
                    SearchBar(text: $episodeQuery) {}
                    HStack {
                        Toggle("Не просмотрены", isOn: $onlyNew).toggleStyle(.button)
                        Spacer()
                        Button { showVisits = true } label: { Label("История", systemImage: "clock") }
                    }.font(.subheadline).frame(minHeight: 44)
                }
                if vm.isLoading { ProgressView() }
                if let e = vm.error { Text(e).foregroundStyle(.red).font(.footnote) }
                if !vm.isLoading && vm.episodes.isEmpty && vm.error == nil {
                    Text("Серий пока нет").foregroundStyle(.secondary)
                }
                LazyVStack(spacing: 8) {
                    ForEach(vm.episodes.filter { ep in
                        let term = episodeQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        if onlyNew && progress.get(ep.id)?.finished == true { return false }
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
                                    if history.items.first(where: { $0.anime.id == vm.anime.id })?.episodeID == ep.id {
                                        Text("Последняя открытая серия").font(.caption.bold()).foregroundStyle(Theme.accent)
                                    }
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
        .background(Theme.base.ignoresSafeArea())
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
        .sheet(isPresented: $showVisits, onDismiss: {
            defer { requestedPart = nil }
            guard let id = requestedPart, let index = vm.episodes.firstIndex(where: { $0.id == id }) else { return }
            selected = vm.episodes[index]
        }) {
            PartHistory(title: vm.anime.id, parts: vm.episodes.map { ($0.id, $0.title) }) { requestedPart = $0 }
        }
        .sheet(isPresented: $showComments) { CommentsView(anime: vm.anime) }
        .sheet(isPresented: $showBookmark) { BookmarkSheet(anime: vm.anime) }
        .fullScreenCover(item: $selected) { ep in
            PlayerScreen(episode: ep, animeTitle: vm.anime.displayTitle, anime: vm.anime, episodes: vm.episodes)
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
    private var pageWaiters: [Int: [CheckedContinuation<Void, Never>]] = [:]

    private func finishPage(_ pp: Int) {
        loadingPages.remove(pp)
        let waiting = pageWaiters.removeValue(forKey: pp) ?? []
        for waiter in waiting { waiter.resume() }
    }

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
            while !finished && n < 4 { await loadMore(); n += 1; if error != nil || Task.isCancelled { break } }
        }
    }

    private func q(_ n: String, _ v: String) -> URLQueryItem { URLQueryItem(name: n, value: v) }

    /// id комментариев, пришедших по запросу конкретной страницы манги (как делает сайт: `post_page`).
    @Published var pageIDs: [Int: Set<Int>] = [:]
    @Published var loadingPages: Set<Int> = []
    @Published private(set) var nextBatch: [Int: Int] = [:]
    @Published private(set) var pageErrors: Set<Int> = []

    func pageCountLabel(_ pp: Int) -> String? {
        guard pageIDs[pp] != nil else { return nil }
        let count = items.lazy.filter { self.onPostPage($0, pp) }.count
        return "\(count)" + (nextBatch[pp] == nil ? "" : "+")
    }

    /// Commit each response before requesting another batch. Never discard an earlier success on retry.
    func loadPostPage(_ pp: Int, more: Bool = false) async {
        let ticket = generation.ticket
        let pg = nextBatch[pp] ?? 1
        // A disappearing preview can cancel the request that the sheet needs.
        // Wait for that owner and retry only if it left this batch unresolved.
        while loadingPages.contains(pp) {
            await withCheckedContinuation { waiter in pageWaiters[pp, default: []].append(waiter) }
            guard !Task.isCancelled, generation.matches(ticket),
                  ReaderCommentBatch.canTakeOver(requested: pg, next: nextBatch[pp],
                                                 loaded: pageIDs[pp] != nil, failed: pageErrors.contains(pp)) else { return }
        }
        guard !Task.isCancelled, pageIDs[pp] == nil || (more && nextBatch[pp] != nil) else { return }
        loadingPages.insert(pp)
        pageErrors.remove(pp)
        defer { if generation.matches(ticket) { finishPage(pp) } }
        do {
            let (list, hasNext) = try await fetch(page: pg, postPage: pp)
            guard generation.matches(ticket), !Task.isCancelled else { return }
            var known = Set(items.map(\.id))
            let fresh = list.filter { known.insert($0.id).inserted }
            if !fresh.isEmpty { items += fresh }
            var ids = pageIDs[pp] ?? []
            let before = ids.count
            ids.formUnion(list.map(\.id))
            pageIDs[pp] = ids
            nextBatch[pp] = ReaderCommentBatch.next(page: pg, added: ids.count - before, hasNext: hasNext)
        } catch {
            if generation.matches(ticket), !Task.isCancelled { pageErrors.insert(pp) }
        }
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
            var known = Set(items.map { $0.id })
            let fresh = list.filter { known.insert($0.id).inserted }
            items += fresh
            page += 1
            // A chapter page may overlap prefetched post_page data.
            if hasNext == false || list.isEmpty || (fresh.isEmpty && (type != "chapter" || hasNext == nil)) { finished = true }
            error = nil
            if items.isEmpty { debug = "Сервер вернул пустой список комментариев." }
        } catch {
            guard generation.matches(ticket), !Task.isCancelled else { return }
            // A temporary connection failure must never mark the list exhausted.
            self.error = error.localizedDescription
            if items.isEmpty { debug = APIError.diagnostic(error) }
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
            if error != nil || Task.isCancelled { return }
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
        for pp in Array(loadingPages) { finishPage(pp) }
        nextBatch = [:]
        pageErrors = []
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
                        if showsChapterStatus && vm.error == nil && c.id == vm.items.last?.id { Task { await vm.loadMore() } }
                    }
            }
            if showsChapterStatus && vm.isLoading { ProgressView().padding() }
            if showsChapterStatus, let e = vm.error {
                Text(e).font(.footnote).foregroundStyle(.red).padding(.top, 30)
                Button("Повторить") { Task { await vm.loadMore() } }
                    .frame(minHeight: 44).disabled(vm.isLoading)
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

    static func detail(id: Int, token: String?, site: LibSite = .current) async -> Friend? {
        guard let data = try? await AnimelibAPI.shared.rawData("/user/\(id)", token: token, site: site),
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
    private let scope = AuthStore.shared.profileScope
    private let site = LibSite.current
    private var revision = UUID()
    private var isCurrent: Bool {
        scope != nil && scope == AuthStore.shared.profileScope && !Task.isCancelled
    }

    init() {
        if let scope, let d = UserDefaults.standard.data(forKey: scope.friends),
           let v = try? JSONDecoder().decode([Friend].self, from: d) { friends = v }
    }

    func beginSync() { revision = UUID() }

    private func publish(_ incoming: [Friend], complete: Bool) {
        guard let scope, isCurrent, !incoming.isEmpty else { return }
        var merged = FriendCachePolicy.base(friends, incomingCount: incoming.count, complete: complete)
        var indices = Dictionary(merged.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        for friend in incoming {
            if let i = indices[friend.id] { merged[i].merge(friend) }
            else { indices[friend.id] = merged.count; merged.append(friend) }
        }
        friends = merged
        if let bytes = try? JSONEncoder().encode(merged) {
            UserDefaults.standard.set(bytes, forKey: scope.friends)
        }
    }

    /// Друзья, пойманные из запросов сайта. Адрес запроса запоминаем, чтобы дальше брать список напрямую.
    func absorb(_ list: [Friend], endpoint: String) {
        guard isCurrent, let scope else { return }
        revision = UUID()
        guard !list.isEmpty else { return }
        publish(list, complete: false)
        UserDefaults.standard.set(endpoint, forKey: scope.endpoint)
        debug = ""
        loaded = true
    }

    /// Превращает пойманный адрес вида https://api…/api/путь?параметры в путь и параметры для нашего клиента.
    private static func savedEndpoint(_ endpointKey: String) -> (String, [URLQueryItem])? {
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

    private static func confirmedEnd(_ data: Data, parsed: Int) -> Bool {
        guard let root = J.obj(data) as? [String: Any], let meta = root["meta"] as? [String: Any],
              let raw = root["data"] as? [[String: Any]], raw.count == parsed else { return false }
        return meta["has_next_page"] as? Bool == false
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
        guard !isLoading, isCurrent, let scope, scope.owner == userID, token == AuthStore.shared.token else { return }
        revision = UUID()
        let ticket = revision
        isLoading = true
        defer { isLoading = false; if isCurrent { loaded = true } }
        let uid = String(userID)
        let u = URLQueryItem(name: "user_id", value: uid)
        let p1 = URLQueryItem(name: "page", value: "1")
        var candidates: [(String, [URLQueryItem])] = [
            ("/user/friends", [p1]), ("/user/friends", [u, p1]), ("/user/\(uid)/friends", [p1])
        ]
        if let saved = Self.savedEndpoint(scope.endpoint) {
            candidates.insert((saved.0, saved.1 + [p1]), at: 0)
        }
        var complete = false
        var log: [String] = []
        var result: [Friend]?
        var usedPath: (String, [URLQueryItem])?
        for (path, q) in candidates {
            guard isCurrent, ticket == revision else { return }
            let tag = path + (q.isEmpty ? "" : "?" + q.map { $0.name }.joined(separator: "&"))
            do {
                let data = try await AnimelibAPI.shared.rawData(path, query: q, token: token, site: site)
                if let list = parseList(data) {
                    if list.isEmpty { break }
                    complete = Self.confirmedEnd(data, parsed: list.count)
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
        guard isCurrent, ticket == revision else { return }
        if let r = result {
            var all = r
            if let (path, q) = usedPath, !all.isEmpty {
                var page = 2
                while !complete && page <= 8 {
                    let base = q.filter { $0.name != "page" }
                    let qq = base + [URLQueryItem(name: "page", value: String(page))]
                    guard let data = try? await AnimelibAPI.shared.rawData(path, query: qq, token: token, site: site),
                          isCurrent, ticket == revision,
                          let more = parseList(data) else { break }
                    let known = Set(all.map { $0.id })
                    let fresh = more.filter { !known.contains($0.id) }
                    if fresh.isEmpty { break }
                    all += fresh
                    complete = Self.confirmedEnd(data, parsed: more.count) && fresh.count == more.count
                    page += 1
                }
            }
            guard isCurrent, ticket == revision else { return }
            publish(all, complete: complete)
            debug = ""
            await enrich(token: token)
            guard isCurrent, ticket == revision else { return }
            if let d = try? JSONEncoder().encode(friends) { UserDefaults.standard.set(d, forKey: scope.friends) }
        } else {
            debug = friends.isEmpty ? log.joined(separator: "\n") : "Сайт не подтвердил список. Показаны сохранённые друзья."
        }
    }

    /// Если список не сообщил, кто в сети, спрашиваем профили по одному.
    func enrich(token: String) async {
        guard isCurrent, token == AuthStore.shared.token else { return }
        let ticket = revision
        let platform = site
        let need = friends.filter { $0.online == nil }.prefix(40).map { $0.id }
        var i = 0
        while i < need.count {
            guard isCurrent, ticket == revision else { return }
            let chunk = Array(need[i..<min(i + 4, need.count)])
            i += 4
            await withTaskGroup(of: Friend?.self) { group in
                for id in chunk { group.addTask { await RequestGate.inBackground { await FriendParser.detail(id: id, token: token, site: platform) } } }
                for await d in group {
                    guard isCurrent, ticket == revision else { group.cancelAll(); return }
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
                .foregroundStyle(on ? Theme.onAccent : Color.primary)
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
        .task(id: friend.id) {
            guard let scope = auth.profileScope, let t = auth.token else { return }
            let target = friend.id
            let detail = await FriendParser.detail(id: target, token: t, site: LibSite.current)
            guard !Task.isCancelled, auth.profileScope == scope, friend.id == target else { return }
            if let detail, detail.id == target { friend.merge(detail) }
            await vm.loadFolders(for: target, scope: scope, loadItems: true)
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
            if let c = AnimatedLoader.cached(url, 2400, referer: LibSite.current.referer) {
                image = c
                ratio?.wrappedValue = c.size.width / max(c.size.height, 1)
                return
            }
            if let img = await AnimatedLoader.load(url, maxPixel: 2400, referer: LibSite.current.referer), !Task.isCancelled {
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

    var body: some View {
        ProfileContent().id(auth.profileScope)
    }
}

private struct ProfileContent: View {
    @ObservedObject private var privacy = PrivacyStore.shared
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
    @Environment(\.accessibilityReduceTransparency) private var opaqueProfile
    @Environment(\.colorSchemeContrast) private var profileContrast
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
    @StateObject private var genreStats = UserGenreStats()
    @ObservedObject private var readStore = ReadStore.shared
    @ObservedObject private var favMeta = FavMetaStore.shared
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: YumeDesign.catalogMinimum(accessibility: dynamicTypeSize.isAccessibilitySize)), spacing: YumeDesign.gridGap, alignment: .top)]
    }

    /// Папка «Прочитано/Просмотрено», если она есть
    private var doneFolder: BookmarkFolder? {
        vm.folders.first {
            let n = $0.name.lowercased()
            return n.contains("прочитан") || n.contains("просмотрен")
        }
    }

    @Environment(\.yumeTopInset) private var topInset

    /// Круглая кнопка из нейтрального стекла с белой иконкой — не окрашивается баннером
    private func glassCircle(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 17, weight: .semibold))
            .yumeCircleControl()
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
        if opaqueProfile || profileContrast == .increased { return AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)) }
        return scheme == .dark ? AnyShapeStyle(Theme.card) : AnyShapeStyle(Color.white.opacity(0.72))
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
            .foregroundStyle(.primary)
            .labelStyle(ProfileStatStyle(tint: tint))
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
        let favs = privacy.visible(favoriteTitles, site: .current)
        if !privacy.rules.hides("favorites"), !favs.isEmpty {
            showcaseHeader("Любимые") { AppRouter.shared.openFavorites(folder: siteFolders.favorite?.id) }
                .padding(.top, 6)
            coverRail(Array(favs.prefix(15)))
        }

        let recent = Array(history.items.lazy.filter { !self.privacy.rules.hidden($0.id, site: LibSite.current.key) }.prefix(10))
        if !privacy.rules.hides("history"), !recent.isEmpty {
            showcaseHeader(book ? "Сейчас читаю" : "Сейчас смотрю").padding(.top, 6)
            recentRail(recent)
        }

        if genreList.count >= 3 {
            showcaseHeader("Жанры").padding(.top, 6)
            genresCard
        }

        if !privacy.rules.hides("activity") {
            showcaseHeader("Календарь активности").padding(.top, 6)
            ActivityCalendar()
        }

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

                        if !privacy.rules.hides("friends") { friendsTile(userID: u.id) }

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
                                .foregroundStyle(Theme.onAccent)
                        }
                        .buttonStyle(.pressable)
                    }
                    .padding(24)
                    .padding(.top, 40)
                    if !privacy.rules.hides("activity") { ActivityCalendar().padding(.horizontal, 14) }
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
            .yumeTabEdges(profileArtwork: auth.user != nil)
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
                guard let scope = auth.profileScope, let t = auth.token else { return }
                if !friendsVM.loaded { Task { await RequestGate.inBackground { await friendsVM.load(userID: scope.owner, token: t) } } }
                await vm.loadFolders(for: scope.owner, scope: scope, loadItems: false)
                guard !Task.isCancelled, auth.profileScope == scope else { return }
                await SiteListSync.syncIfDue()
                guard !Task.isCancelled, auth.profileScope == scope else { return }
                await genreStats.load(userID: scope.owner, token: t)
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
    var readKey: Int { DownloadQueuePolicy.readKey(title: id, site: LibSite.current.key) }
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
@MainActor
enum SiteSync {
    private static var sent = ChapterViewRegistry()

    static func view(novelID: Int, chapterID: Int) {
        let session = AuthStore.shared.sessionStamp
        let site = LibSite.current
        guard site.isBook, let token = session.token, !token.isEmpty,
              let receipt = sent.begin(session: session, site: site.key, title: novelID, chapter: chapterID) else { return }
        let path = "\(site.apiPath)/\(novelID)/chapters/\(chapterID)/view"
        Task(priority: .utility) {
            guard AuthStore.shared.matches(session) else { return }
            do {
                _ = try await AnimelibAPI.shared.rawData(path, token: token, method: "POST", json: [:], site: site)
            } catch {
                sent.retry(receipt)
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
        EcosystemSync.shared.libraryChanged()
        if let d = try? JSONEncoder().encode(read) { UserDefaults.standard.set(d, forKey: "read.v1") }
        if let d = try? JSONEncoder().encode(last) { UserDefaults.standard.set(d, forKey: "readlast.v1") }
    }

    func clear() {
        read = [:]; last = [:]
        UserDefaults.standard.removeObject(forKey: "read.v1")
        UserDefaults.standard.removeObject(forKey: "readlast.v1")
        EcosystemSync.shared.libraryChanged()
    }
    /// Import distinct opened chapters without inventing timestamps or adding activity counters.
    func importEcosystem(_ updates: [(Int, Set<Int>?)]) throws {
        guard !updates.isEmpty else { return }
        var next = read, lastNext = last
        for (key, ids) in updates {
            let name = String(key)
            if let ids { next[name] = ids }
            else { next.removeValue(forKey: name); lastNext.removeValue(forKey: name) }
        }
        let bytes = try JSONEncoder().encode(next)
        let lastBytes = try JSONEncoder().encode(lastNext)
        UserDefaults.standard.set(bytes, forKey: "read.v1")
        UserDefaults.standard.set(lastBytes, forKey: "readlast.v1")
        read = next; last = lastNext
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
        let key = ImageCache.key(url, 1600, referer: LibSite.ranobe.referer)
        if let c = ImageCache.shared.object(forKey: key) { image = c; return }
        if let img = await ImageLoader.shared.image(url, referer: LibSite.ranobe.referer, maxPixel: 1600) {
            ImageCache.store(img, key)
            withAnimation(.easeOut(duration: 0.25)) { image = img }
        } else if !Task.isCancelled {
            failed = true
        }
    }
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
        SavedDownloadsView(scope: .all)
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
        let site = LibSite.current
        let store = OfflineStore.current
        let session = AuthStore.shared.sessionStamp
        guard let slug = anime.slugUrl else {
            let saved = store.accepts(anime, site: site) ? await store.savedChapters(anime.id) : []
            guard !Task.isCancelled, site == LibSite.current else { isLoading = false; return }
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
            guard !Task.isCancelled, site == LibSite.current else { isLoading = false; return }
            await store.refresh(novel: anime, chapters: list, site: site)
            guard !Task.isCancelled, site == LibSite.current else { isLoading = false; return }
            DownloadManager.shared.observedChapters(novel: anime, chapters: list, site: site, session: session)
        } catch {
            let saved = store.accepts(anime, site: site) ? await store.savedChapters(anime.id) : []
            guard !Task.isCancelled, site == LibSite.current else { isLoading = false; return }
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
    @State private var showVisits = false
    @State private var requestedPart: Int?
    @State private var onlyNew = false
    @State private var volume: String?
    @State private var collapsedVolumes: Set<String> = []
    @State private var reader: ReaderStart?
    @State private var showComments = false
    @State private var showBookmark = false
    @ObservedObject private var store = OfflineStore.current
    @ObservedObject private var dl = DownloadManager.shared
    @State private var confirmRemove = false
    @State private var showEstimate = false
    @State private var estimateMsg = ""
    @State private var estimateTargets: [NovelChapter] = []
    @State private var estimateAll: [NovelChapter] = []
    @State private var estimateNovel: Anime?
    @State private var estimateSite: LibSite?
    private var isManga: Bool { LibSite.current.isManga }
    private let autoContinue: Bool
    @State private var didAutoContinue = false

    private let offerNext: Bool
    @State private var offerChapter = false

    init(novel: Novel, autoContinue: Bool = false, offerNext: Bool = false) {
        self.offerNext = offerNext
        _vm = StateObject(wrappedValue: NovelDetailViewModel(anime: novel.anime))
        self.autoContinue = autoContinue
    }

    private var chapterPosition: LibraryPosition? {
        guard let last = read.lastChapter(vm.anime.readKey),
              vm.chapters.indices.contains(resumeIndex), vm.chapters[resumeIndex].id == last else { return nil }
        return .reading(ReadPosStore.shared.get(vm.anime.readKey), chapter: last,
                        title: vm.chapters[resumeIndex].title)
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

    private func queue(_ idx: [Int], preview: Bool = false, coverage: Int? = nil) {
        let site = LibSite.current
        let waiting = Set(dl.jobs.filter {
            $0.site == site && $0.novel.id == vm.anime.id && $0.state != .failed
        }.map { $0.chapter.id })
        let todo = idx.filter { i in
            guard vm.chapters.indices.contains(i) else { return false }
            let id = vm.chapters[i].id
            return !store.isDownloaded(vm.anime.id, id) && !waiting.contains(id)
        }
        if todo.isEmpty {
            if preview { dl.notice = coverage == 0 ? "Нет следующих непрочитанных глав." : "Все главы этого запаса уже скачаны или стоят в очереди." }
            return
        }
        let average: Int?
        if let files = store.entries[vm.anime.id]?.files.values, !files.isEmpty {
            average = files.reduce(0, +) / files.count
        } else { average = store.avgChapterBytes }
        let est = SmartDownloadPolicy.estimate(average: average, count: todo.count)
        let used = OfflineStore.usedBytes
        let limit = OfflineStore.limitBytes
        let over = limit > 0 && (est.map { $0 > max(0, limit - used) } ?? (used >= limit))
        if preview || over || todo.count > 1 {
            var m = coverage.map { "Запас: \($0) гл., новых загрузок: \(todo.count). " } ?? ""
            m += est.map { "Около \(fmtBytes($0)) по ранее скачанным главам. " } ?? "Размер заранее неизвестен. "
            m += "Занято \(fmtBytes(used))" + (limit > 0 ? " из \(fmtBytes(limit))." : ".")
            if over { m += OfflineStore.purgeMode ? " Возможна очистка подтверждённо прочитанных незащищённых глав." : " Очередь остановится при достижении лимита." }
            estimateMsg = m
            estimateTargets = todo.map { vm.chapters[$0] }
            estimateAll = vm.chapters
            estimateNovel = vm.anime
            estimateSite = site
            showEstimate = true
        } else { doQueue(todo) }
    }

    private func prepareTrip(_ count: Int) {
        let site = LibSite.current
        let ids = vm.chapters.map(\.id)
        let completed = Set(ids.filter { OfflineReadCompletion.contains(title: vm.anime.id, chapter: $0, site: site) })
        let saved = Set(ids.filter { store.isDownloaded(vm.anime.id, $0) })
        let queued = Set(dl.jobs.filter { $0.site == site && $0.novel.id == vm.anime.id && $0.state != .failed }.map { $0.chapter.id })
        let plan = SmartDownloadPolicy.trip(ids: ids, start: resumeIndex, count: count, completed: completed, saved: saved, queued: queued)
        let targets = Set(plan.targets)
        queue(vm.chapters.indices.filter { targets.contains(vm.chapters[$0].id) }, preview: true, coverage: plan.coverage.count)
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
            }.disabled(vm.offline || vm.chapters.isEmpty)
            Button {
                dl.toggleKeepTitle(novel: vm.anime.id, site: .current)
            } label: {
                Label("Всегда хранить на устройстве", systemImage: dl.keepsTitle(novel: vm.anime.id, site: .current) ? "lock.fill" : "lock.open")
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
                ForEach([5, 10, 20], id: \.self) { count in
                    Button("\(count) непрочитанных глав") { prepareTrip(count) }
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
                            Text((isRead ? "Открывали · " : "Не открыта · ") + ChapterAge.full(dt))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        } else {
                            Text(isRead ? "Открывали" : "Не открыта").font(.caption2).foregroundStyle(.secondary)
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
                Button(role: .destructive) { Task { await store.remove(novel: vm.anime.id, chapter: c.id) } } label: {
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
                TitleHero(anime: vm.anime, pills: novelPills, position: chapterPosition,
                          favorite: favorites.contains(vm.anime),
                          toggleFavorite: { favorites.toggle(vm.anime) },
                          editStatus: { showBookmark = true }, comments: { showComments = true })

                if !vm.chapters.isEmpty {
                    PrimaryActionButton(icon: "book.fill",
                                        title: chapterPosition == nil
                                            ? "Начать читать"
                                            : "Читать · глава \(vm.chapters[resumeIndex].number)") {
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
                    HStack {
                        Menu {
                            Button("Все тома") { volume = nil }
                            ForEach(vm.volumeGroups.map { $0.volume }, id: \.self) { value in
                                Button("Том \(value)") { volume = value; collapsedVolumes.remove(value) }
                            }
                        } label: { Label(volume.map { "Том \($0)" } ?? "Все тома", systemImage: "books.vertical") }
                        Spacer()
                        Toggle("Не открыты", isOn: $onlyNew).toggleStyle(.button)
                        Spacer()
                        Button { showVisits = true } label: { Image(systemName: "clock").frame(width: 44, height: 44) }
                            .accessibilityLabel("История чтения")
                    }.font(.subheadline)
                    if chapterPosition != nil {
                        Button {
                            volume = nil
                            onlyNew = false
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
                    let groups = (reversed ? Array(vm.volumeGroups.reversed()) : vm.volumeGroups).filter { volume == nil || volume == $0.volume }
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, g in
                        let key = String(describing: g.volume)
                        let term = chapterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                        let indices = (reversed ? Array(g.indices.reversed()) : g.indices).filter { i in
                            if onlyNew && read.isRead(vm.anime.readKey, vm.chapters[i].id) { return false }
                            return term.isEmpty || vm.chapters[i].number.localizedStandardContains(term) || vm.chapters[i].name.localizedStandardContains(term)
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
        .background(Theme.base.ignoresSafeArea())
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
                let index = resumeIndex
                let saved = ReadPosStore.shared.get(vm.anime.readKey)
                if offerNext && HomeFeedPolicy.offerNext(savedID: saved?.c, currentID: vm.chapters[index].id,
                                                          percent: saved?.pct ?? 0, hasNext: index + 1 < vm.chapters.count,
                                                          offline: vm.offline) {
                    offerChapter = true
                } else {
                    reader = ReaderStart(id: index)
                }
            }
        }
        .confirmationDialog("Глава прочитана. Где продолжить?", isPresented: $offerChapter, titleVisibility: .visible) {
            if vm.chapters.indices.contains(resumeIndex + 1) {
                Button("Следующая глава · \(vm.chapters[resumeIndex + 1].number)") {
                    reader = ReaderStart(id: resumeIndex + 1)
                }
            }
            Button("Последнее место") { reader = ReaderStart(id: resumeIndex) }
            Button("Отмена", role: .cancel) {}
        }
        .sheet(isPresented: $showVisits, onDismiss: {
            defer { requestedPart = nil }
            guard let id = requestedPart, let index = vm.chapters.firstIndex(where: { $0.id == id }) else { return }
            reader = ReaderStart(id: index)
        }) {
            PartHistory(title: vm.anime.id, parts: vm.chapters.map { ($0.id, $0.title) }) { requestedPart = $0 }
        }
        .sheet(isPresented: $showComments) { CommentsView(anime: vm.anime) }
        .sheet(isPresented: $showBookmark) { BookmarkSheet(anime: vm.anime) }
        .confirmationDialog("Скачать \(estimateTargets.count) гл.?", isPresented: $showEstimate, titleVisibility: .visible) {
            Button("Скачать") {
                if let novel = estimateNovel, let site = estimateSite, site == LibSite.current {
                    dl.enqueue(novel: novel, all: estimateAll, targets: estimateTargets, site: site)
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text(estimateMsg)
        }
        .confirmationDialog("Удалить загруженные главы этого тайтла?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                let id = vm.anime.id
                let site = LibSite.current
                guard store.accepts(vm.anime, site: site) else { return }
                let key = OfflineTitleKey(storage: site.isManga ? .manga : .ranobe, title: id)
                Task {
                    let errors = await dl.deleteSavedTitles([key])
                    if !errors.isEmpty { dl.notice = errors.joined(separator: "\n") }
                    else if vm.offline { vm.chapters = [] }
                }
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
    @State private var imageOwner: String?
    private var pageOwner: String { "\(page.url.absoluteString)-\(page.id)" }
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
        if imageOwner == pageOwner, let image {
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
        if let image = (imageOwner == pageOwner ? image : nil) ?? ReaderPageCache.cachedImage(page) {
            let displayed = options.crop && imageOwner == pageOwner ? (cropped ?? image) : image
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
        // A decoded image is owned by the mounted page, not by NSCache.
        // Cache eviction/restarting the task must not blank an already visible page.
        let owner = pageOwner
        let prepared = (imageOwner == owner ? image : nil) ?? (vertical ? nil : ReaderPageCache.cachedImage(page))
        imageOwner = owner
        if image !== prepared {
            cropped = nil
            bg = nil
        }
        image = prepared
        if prepared == nil { onPagingBlocked?(false) }
        failed = false
        note = ""
        if let prepared {
            if prepared.size.width > 0 { onRatio?(prepared.size.height / prepared.size.width) }
            if autoBG { await updateBackground(for: prepared) }
            if options.crop && !vertical { await updateCrop(for: prepared) }
            return
        }
        let result = await MangaImageStore.shared.result(for: page)
        if let img = result.image {
            guard !Task.isCancelled, imageOwner == owner else { return }
            image = img
            ReaderDiagnostics.event("PageImageAssigned")
            if img.size.width > 0 { onRatio?(img.size.height / img.size.width) }
            // Цвет полей считается в фоне: для длинной страницы это заметная работа.
            if autoBG { await updateBackground(for: img) }
            if options.crop && !vertical { await updateCrop(for: img) }
            return
        }
        if Task.isCancelled || imageOwner != owner { return }
        // If a refresh failed, retain the readable image; otherwise expose retry.
        if image == nil {
            note = result.note
            failed = true
        }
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


}

struct MangaCommentButton: View {
    @ObservedObject var vm: CommentsViewModel
    let page: Int
    let preload: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "bubble.left").font(.system(size: 16, weight: .semibold))
                if let count = vm.pageCountLabel(page) {
                    Text(count).font(.caption.weight(.semibold).monospacedDigit()).lineLimit(1)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Комментарии к странице \(page)")
        .accessibilityValue(vm.pageCountLabel(page) ?? "Количество неизвестно")
        .task(id: page) {
            guard preload, vm.pageIDs[page] == nil else { return }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            await vm.loadPostPage(page)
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
        })
    }

    private func syncPostPage() { vm.postPage = selection.postPage }

    private func movePage(by offset: Int) {
        let previous = selection.page
        selection.move(by: offset)
        guard previous != selection.page else { return }
        syncPostPage()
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
                                    .task(id: "\(p)-\(vm.nextBatch[p] ?? 0)") {
                                        guard let batch = vm.nextBatch[p], batch <= 5, !vm.pageErrors.contains(p) else { return }
                                        await vm.loadPostPage(p, more: true)
                                    }
                                if vm.loadingPages.contains(p) {
                                    ProgressView().padding(.top, 30)
                                } else if vm.nextBatch[p] != nil {
                                    Button(vm.pageErrors.contains(p) ? "Повторить загрузку" : "Ещё комментарии") {
                                        Task { await vm.loadPostPage(p, more: true) }
                                    }
                                    .frame(minHeight: 44)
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
            .task(id: selection.postPage) {
                syncPostPage()
                if let p = selection.postPage { await vm.loadPostPage(p) }
                else { await vm.loadChapterStartIfNeeded() }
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
                    Text("\(chapters.count) всего · открыто \(chapters.filter { read.isRead(readKey, $0.id) }.count)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.primary).frame(width: 46, height: 46).glassShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Закрыть список глав")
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
                .accessibilityLabel(newestFirst ? "Показать сначала ранние главы" : "Показать сначала новые главы")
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
    private let sourceSite: LibSite
    private let offlineOrder: [Int]
    private var readKey: Int { DownloadQueuePolicy.readKey(title: novel.id, site: sourceSite.key) }
    @State private var index: Int
    @State private var chapterPages = MangaChapterPages([])
    private var pages: [MangaPage] { chapterPages.pages }
    @State private var chapterWindow: [Int: [MangaPage]] = [:]
    @State private var stripProjection = ReaderStripProjection<MangaPage>()
    @State private var loadEpoch = 0
    @State private var seamlessSession = false
    @State private var pendingComments: ReaderCommentContext?
    @State private var commentsContext: ReaderCommentContext?
    @State private var loading = true
    @State private var error: String?
    @State private var chromeHidden = false
    @State private var current = 0
    @State private var scrollPage = 0
    @State private var historyTask: Task<Void, Never>?
    @State private var showChapters = false
    @State private var jumpChapter: Int?
    @State private var pageInput = ""
    @State private var stripPosition = MangaStripPosition()
    @State private var loadedChapterID: Int?
    @State private var chapterPositions: [Int: ReadPos] = [:]
    @State private var jumpTick = 0
    /// Комментарии глав подгружаются заранее, чтобы открывались сразу
    @State private var commentsCache = ChapterCommentsCache()
    @State private var prefetchWindow = ReaderPrefetchWindow<Int>()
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

    init(novel: Anime, chapters: [NovelChapter], start: Int, offlineOnly: Bool = false, sourceSite: LibSite = .current) {
        self.novel = novel
        self.chapters = chapters
        self.offlineOnly = offlineOnly
        self.sourceSite = sourceSite
        self.offlineOrder = offlineOnly ? (OfflineStore.manga.entries[novel.id]?.chapters.map(\.id) ?? []) : []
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

    private func canStep(from: Int, to: Int) -> Bool {
        guard chapters.indices.contains(from), chapters.indices.contains(to) else { return false }
        return !offlineOnly || OfflineChapterPolicy.adjacent(from: chapters[from].id, to: chapters[to].id, order: offlineOrder)
    }
    private func hasKnownNext(_ at: Int) -> Bool {
        guard chapters.indices.contains(at), let i = offlineOrder.firstIndex(of: chapters[at].id) else { return false }
        return i + 1 < offlineOrder.count
    }

    private var chapter: NovelChapter? { chapters.indices.contains(index) ? chapters[index] : nil }

    /// Манхву, маньхуа и длинные полосы читаем лентой, обычную мангу листаем.
    private var autoVertical: Bool {
        let t = [novel.type?.title, novel.type?.slug].compactMap { $0 }.joined(separator: " ").lowercased()
        if ["манхв", "маньхуа", "манхуа", "веб", "manhwa", "manhua", "webtoon"].contains(where: { t.contains($0) }) { return true }
        return chapterPages.layout.tall
    }

    private var shown: Int { vertical ? scrollPage : current }

    private var spreadPlan: ReaderSpreadPlan {
        chapterPages.layout.plan(enabled: options.spreadsEnabled)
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

    private func flatPosition(in strip: ReaderStripProjection<MangaPage>.Snapshot) -> MangaStripPosition {
        let key = ReaderStripKey(chapterID: chapter?.id ?? -1, sourceIndex: stripPosition.page)
        return .init(page: strip.offsets[key] ?? 0, fraction: stripPosition.fraction)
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
        for i in [origin + 1, origin - 1] where canStep(from: origin, to: i) {
            if Task.isCancelled || scenePhase != .active || index != origin || loadEpoch != epoch { return }
            if chapterWindow[i] != nil { continue }
            do {
                let ch = chapters[i]
                let result: [MangaPage]
                if let local = await MangaService.localPages(novel: novel.id, chapter: ch.id, site: sourceSite) { result = local }
                else if !offlineOnly, let slug = novel.slugUrl { result = try await MangaService.pages(slug: slug, chapter: ch) }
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
        ReadPosStore.shared.set(readKey, pos)
        if target == index && (vertical ? reachedEnd : shown >= pages.count),
           !list.contains(where: { $0.missingLocal }) {
            OfflineReadCompletion.mark(title: novel.id, chapter: chapters[target].id, site: sourceSite)
        }
    }

    private func updateStrip(_ key: ReaderStripKey, fraction: Double, end: Bool) {
        guard chapter?.id == loadedChapterID, !loading, vertical,
              let target = chapters.firstIndex(where: { $0.id == key.chapterID }) else { return }
        if target != index {
            guard options.seamlessEnabled, abs(target - index) == 1, canStep(from: index, to: target), let next = chapterWindow[target], !next.isEmpty else { return }
            // Commit the source chapter only when its page reaches the top
            // of the viewport, not when it is prefetched.
            persistPos()
            ReadPosStore.shared.flush()
            chapterWindow[index] = pages
            seamlessSession = true
            index = target
            prefetchWindow.cancel() // indices belong to the previous chapter
            chapterPages = MangaChapterPages(next)
            loadedChapterID = chapters[target].id
            chapterWindow = chapterWindow.filter { abs($0.key - target) <= 1 }
            ReadStore.shared.mark(readKey, chapters[target].id)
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

    private func changeChapter(_ n: Int, keepAuto: Bool = false, explicitSelection: Bool = false) {
        guard chapters.indices.contains(n), n != index else { return }
        guard explicitSelection || canStep(from: index, to: n) else {
            if autoOn { setAuto(false) }
            chromeHidden = false
            if !keepAuto { showChapters = true }
            return
        }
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
        chromeHidden && !sliding && !showSettings && commentsContext == nil && !showChapters && jumpChapter == nil &&
        !showBookmarks && !savingPage && zoomPage == nil && visionSession == nil
    }

    private func setAuto(_ on: Bool) {
        if on && (!vertical || loading || pages.isEmpty || scenePhase != .active) { return }
        if on && pages.contains(where: { $0.missingLocal }) {
            autoNote = "Автопрокрутка остановлена: часть страниц отсутствует."
            return
        }
        autoOn = on
        if on {
            scroller.speed = CGFloat(effSpeed)
            scroller.canRun = { autoMayRun }
            scroller.imagesReady = { pagesReady() }
            scroller.onEnd = {
                guard autoMayRun, reachedEnd else { return false }
                if effAutoNext && canStep(from: index, to: index + 1) {
                    Haptics.tap()
                    changeChapter(index + 1, keepAuto: true)
                } else {
                    setAuto(false)
                    chromeHidden = false
                    if offlineOnly && effAutoNext && (index + 1 < chapters.count || hasKnownNext(index)) {
                        autoNote = "Следующая глава недоступна офлайн. Выберите скачанную главу."
                    }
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
        // Downloaded chapters have only file URLs. Warming them would create
        // a task for every file even though warm() immediately returns.
        let window = resourceBudget.prefetchWindow(current: first, count: list.count,
                                                 requestedDecoded: options.decodedAhead(strip: vertical),
                                                 requestedDisk: chapterPages.local ? 0 : options.diskAhead(cellular: DownloadManager.shared.expensive, count: list.count),
                                                 backwardWarm: !chapterPages.local && !DownloadManager.shared.expensive && options.prefetch == "extended")
        // The visible cell/pager owns the current request. Keep overlapping
        // speculative subscriptions rather than cancelling the whole queue.
        prefetchWindow.update(near: window.near, disk: window.disk, batch: window.batchSize,
                              decode: { i in
            _ = await MangaImageStore.shared.image(for: list[i], priority: .near)
        }, warm: { i in
            await MangaImageStore.shared.warm(list[i])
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
            Text(offlineOnly && !canStep(from: endIndex, to: endIndex + 1) && (hasKnownNext(endIndex) || endIndex + 1 < chapters.count)
                 ? "Следующая глава не скачана или порядок не подтверждён"
                 : endIndex + 1 < chapters.count ? "Глава закончилась" : (offlineOnly ? "Это последняя скачанная глава" : "Это последняя глава"))
                .font(.subheadline).foregroundStyle(.white.opacity(0.7))
            if endIndex + 1 < chapters.count {
                Button { Haptics.tap(); changeChapter(endIndex + 1) } label: {
                    Label(offlineOnly && !canStep(from: endIndex, to: endIndex + 1) ? "Выбрать скачанную главу" : "Следующая глава", systemImage: "chevron.right.circle.fill")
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
        if let c = chapter, loadedChapterID == c.id, !pages.isEmpty, !loading {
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
                MangaCommentButton(vm: commentsCache.vm(c, novel: novel), page: p, preload: !offlineOnly,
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
        return bookmarks.forTitle(readKey).first {
            !$0.isText && $0.chapterID == ch.id &&
            ($0.mangaSourcePage ?? $0.position + 1) == page.commentPage &&
            abs(($0.mangaFraction ?? 0) - fraction) < (vertical ? 0.015 : 1)
        }
    }

    private func toggleBookmark(source: Int? = nil) {
        guard let ch = chapter, !loading, !pages.isEmpty else { return }
        let anchor = vertical ? measuredStripPosition : MangaStripPosition(page: min(source ?? current, pages.count - 1))
        let page = pages[min(max(anchor.page, 0), pages.count - 1)]
        if let existing = bookmarks.forTitle(readKey).first(where: {
            !$0.isText && $0.chapterID == ch.id &&
            ($0.mangaSourcePage ?? $0.position + 1) == page.commentPage &&
            abs(($0.mangaFraction ?? 0) - anchor.fraction) < (vertical ? 0.015 : 1)
        }) { bookmarks.remove(existing.id) }
        else {
            bookmarks.add(Bookmark(titleKey: readKey, chapterID: ch.id,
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
            changeChapter(target, explicitSelection: true)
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
        let referer = sourceSite.referer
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
                                            referer: sourceSite.referer)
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
                        let marked = bookmarks.forTitle(readKey).contains {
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
        bottomBar.foregroundStyle(.primary)
    }

    private var progressText: String {
        pages.isEmpty ? "…" : "\(sliding ? Int(sliderValue) + 1 : min(shown + 1, pages.count)) / \(pages.count)"
    }

    private var pageReadout: some View {
        Button {
            guard !sliding, !loading, let id = chapter?.id, loadedChapterID == id else { return }
            pauseForInteraction()
            pageInput = ""
            jumpChapter = id
        } label: {
            Text(progressText)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .disabled(loading || pages.count < 2 || sliding)
        .accessibilityLabel("Перейти к странице")
        .accessibilityValue(progressText)
        .alert("Номер страницы", isPresented: Binding(get: { jumpChapter != nil }, set: { value in
            if !value { jumpChapter = nil }
        }), presenting: jumpChapter) { id in
            TextField("От 1 до \(pages.count)", text: $pageInput).keyboardType(.numberPad)
            Button("Перейти") {
                guard !loading, loadedChapterID == id, chapter?.id == id,
                      let target = ReaderChromePolicy.pageIndex(pageInput, count: pages.count) else { return }
                sliderValue = Double(target)
                seek(target)
            }.disabled(ReaderChromePolicy.pageIndex(pageInput, count: pages.count) == nil)
            Button("Отмена", role: .cancel) {}
        } message: { _ in
            Text("В главе страниц — \(pages.count)")
        }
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
            if !sliding { sliderValue = Double(min(max(0, v), max(0, pages.count - 1))) }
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
            commentControl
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
                    let indices = stripChapterIndices
                    let strip = stripProjection.resolve(indices.map { i in
                        .init(id: chapters[i].id, pages: pagesForChapter(i))
                    })
                    MangaStrip(strip: strip, position: flatPosition(in: strip), jump: jumpTick,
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
                               }, end: AnyView(endCard(onTap: handleTap, chapterIndex: indices.last)))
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
                if !chromeHidden {
                    topBar.transition(reduceMotion ? .identity : .move(edge: .top).combined(with: .opacity))
                    if offlineOnly, pages.contains(where: { $0.missingLocal }) {
                        Label("Часть страниц отсутствует. Остальные доступны.", systemImage: "exclamationmark.triangle")
                            .font(.caption).padding(8).mangaReaderGlass(Capsule())
                    }
                }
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
            if !v { stripProjection.clear() }
            if !v && autoOn { setAuto(false) }
            preload(from: shown)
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
            MangaChapterPicker(chapters: chapters, current: index, readKey: readKey) { i in
                guard i != index else { return }
                Haptics.tap()
                changeChapter(i, explicitSelection: true)
            }
        }
        .alert("Комментарии к скачанной главе", isPresented: Binding(
            get: { pendingComments != nil }, set: { if !$0 { pendingComments = nil } }
        ), presenting: pendingComments) { request in
            if LibSite.current == sourceSite {
                Button("Загрузить комментарии") {
                    guard request.chapterID == loadedChapterID, !loading else { return }
                    commentsContext = request
                }
            }
            Button("Закрыть", role: .cancel) {}
        } message: { _ in
            Text(LibSite.current == sourceSite
                 ? "Для комментариев нужен интернет. Источник — \(sourceSite.title). Страницы останутся на устройстве."
                 : "Для комментариев переключитесь на исходную платформу. Скачанная глава доступна без переключения.")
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
            BookmarksSheet(titleKey: readKey, titleName: novel.displayTitle, showHighlights: false,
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
        .onAppear {
            refreshResources()
            UIApplication.shared.isIdleTimerDisabled = options.keepAwake
            MangaOrientationDelegate.apply(options.orientation)
        }
        .modifier(EcosystemReaderGuard())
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
            stripProjection.clear()
            ReaderPageCache.clear()
        }
    }

    /// Only the visible lower control opens comments; freeze the source page while the sheet is open.
    private func openComments(page: Int, chapterID: Int) {
        guard !chromeHidden, commentsContext == nil, pendingComments == nil, !loading, loadedChapterID == chapterID,
              chapter?.id == chapterID,
              let context = ReaderCommentContext(chapterID: chapterID,
                                                  pageNumbers: pages.map(\.commentPage),
                                                  initialPage: page) else { return }
        pauseForInteraction()
        Haptics.tap()
        if offlineOnly { pendingComments = context } else { commentsContext = context }
    }

    private func scheduleHistory(_ ch: NovelChapter) {
        historyTask?.cancel()
        HistoryStore.store(for: sourceSite).recordChapter(anime: novel, chapterID: ch.id, title: ch.title, site: sourceSite)
    }

    private func load() async {
        guard let ch = chapter else { return }
        let token = ReaderChapterLoadToken(epoch: loadEpoch, chapterID: ch.id)
        let span = ReaderDiagnostics.begin("ChapterLoad")
        defer { ReaderDiagnostics.end("ChapterLoad", span) }
        let bookmark = pendingBookmark?.chapterID == ch.id ? pendingBookmark : nil
        let saved = bookmark.map { ReadPos(c: ch.id, p: $0.position, b: 0, pct: 0, t: 0,
                                            mangaFraction: $0.mangaFraction, mangaSourcePage: $0.mangaSourcePage) }
            ?? chapterPositions[ch.id] ?? ReadPosStore.shared.get(readKey).flatMap { $0.c == ch.id ? $0 : nil }
        prefetchWindow.cancel()
        stripProjection.clear()
        loading = true
        loadedChapterID = nil
        error = nil
        chapterPages = MangaChapterPages([])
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
            if let local = await MangaService.localPages(novel: novel.id, chapter: ch.id, site: sourceSite, allowPartial: offlineOnly) { result = local }
            else if offlineOnly { throw OfflineChapterPolicy.LocalError.unavailable }
            else if let slug = novel.slugUrl { result = try await MangaService.pages(slug: slug, chapter: ch) }
            else { throw APIError.badURL }
            guard !Task.isCancelled, token.matches(epoch: loadEpoch, chapterID: chapter?.id) else { return }
            chapterPages = MangaChapterPages(result)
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
                ReadStore.shared.mark(readKey, ch.id)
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
        if !title.isEmpty { add(title + "\n", font(fontSize + 6, serif: serif, bold: true), style(spacing: fontSize)) }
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

func readerTextColor(_ value: String, fallback: UIColor) -> UIColor {
    guard value.count == 6, let rgb = UInt32(value, radix: 16) else { return fallback }
    return UIColor(red: CGFloat((rgb >> 16) & 255) / 255,
                   green: CGFloat((rgb >> 8) & 255) / 255,
                   blue: CGFloat(rgb & 255) / 255, alpha: 1)
}

func readerColorHex(_ color: UIColor) -> String {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "" }
    func byte(_ c: CGFloat) -> Int { Int((min(1, max(0, c)) * 255).rounded()) }
    return String(format: "%02X%02X%02X", byte(r), byte(g), byte(b))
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
    var allowsDownload = true
    let onSearch: () -> Void
    let onBookmarks: () -> Void
    let onDownload: () -> Void

    struct Snap {
        var fs = 18.0, lg = 0.4, serif = true, family = "", bold = false, margin = 24.0
        var justify = false, indent = false, theme = "dark", mode = "pages", anim = "book"
        var dim = 0.0, warm = 0.0
    }

    @AppStorage("reader.textColor") private var textColor = ""
    @State private var savedTextColor = ""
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
                savedTextColor = textColor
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
            textColor = ""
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
        lg = snap.lg; mg = snap.margin; textColor = savedTextColor
    }

    private func reset() {
        fontSize = 18; lineGap = 0.4; serif = true; family = ""; bold = false
        margin = 24; justify = false; indent = false; theme = "auto"
        dim = 0; warm = 0; textColor = ""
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
                    .accessibilityLabel("Закрыть список глав")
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
                            .foregroundStyle(Color(readerTextColor(textColor, fallback: p.fg)))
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
                        Divider()
                        ColorPicker("Цвет текста", selection: Binding(
                            get: { Color(readerTextColor(textColor, fallback: p.fg)) },
                            set: { textColor = readerColorHex(UIColor($0)) }
                        ), supportsOpacity: false).frame(minHeight: 54)
                        if !textColor.isEmpty {
                            Button("Цвет по умолчанию") { textColor = "" }.frame(minHeight: 44)
                        }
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
                        actionRow(allowsDownload ? "Поиск по главе" : "Поиск по книге", "magnifyingglass", enabled: canSearch) {
                            showCustom = false
                            onSearch()
                        }
                        Divider().padding(.leading, 40)
                        actionRow("Закладки и заметки", "bookmark") {
                            showCustom = false
                            onBookmarks()
                        }
                        if allowsDownload {
                            Divider().padding(.leading, 40)
                            actionRow(downloaded ? "Удалить главу с телефона" : "Скачать главу",
                                      downloaded ? "trash" : "arrow.down.circle",
                                      tint: downloaded ? .red : .primary) {
                                onDownload()
                                Haptics.tap()
                            }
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
    @State private var listPresented = false
    @Environment(\.accessibilityReduceMotion) private var reduceReaderMotion
    let novel: Anime?
    private let localBook: LocalVolume?
    private let localSections: [LocalNovelSection]
    private let localStart: LocalNovelStart?
    @State private var readerSlider: Double?
    private var titleKey: Int { novel?.id ?? 0 }
    private var displayTitle: String {
        if let book = localBook { return LocalBooks.shared.state(book).title ?? book.title }
        return novel?.displayTitle ?? ""
    }
    private var isLocal: Bool { localBook != nil }
    private var isAdaptivePDF: Bool { localBook?.kind == .pdf }
    let chapters: [NovelChapter]
    private let offlineOnly: Bool
    private let offlineOrder: [Int]
    @State private var index: Int
    @State private var blocks: [ReaderBlock] = []
    @State private var loading = true
    @State private var error: String?
    @State private var debug = ""
    @AppStorage("reader.font") private var fontSize = 18.0
    @AppStorage("reader.theme") private var theme = "dark"
    @AppStorage("reader.textColor") private var textColor = ""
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
    @StateObject private var bms: BookmarkStore
    @StateObject private var hls: HighlightStore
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
        self.localBook = nil
        self.localSections = []
        self.localStart = nil
        _bms = StateObject(wrappedValue: BookmarkStore.shared)
        _hls = StateObject(wrappedValue: HighlightStore.shared)
        self.chapters = chapters
        self.offlineOnly = offlineOnly
        self.offlineOrder = offlineOnly ? (OfflineStore.shared.entries[novel.id]?.chapters.map(\.id) ?? []) : []
        _index = State(initialValue: min(max(start, 0), max(chapters.count - 1, 0)))
    }

    init(localBook book: LocalVolume, start: LocalNovelStart? = nil) {
        novel = nil
        localBook = book
        localStart = start
        offlineOnly = true
        offlineOrder = []
        let sections = LocalNovelSection.sections(for: book)
        localSections = sections
        chapters = sections.enumerated().map { index, section in
            NovelChapter(id: section.start, volume: "1", number: String(index + 1), name: section.label)
        }
        let saved = LocalBooks.shared.state(book)
        _index = State(initialValue: start.flatMap { value in sections.firstIndex { $0.start == value.section } } ?? LocalNovelSection.index(containing: saved.page, in: sections))
        _requestedAnchor = State(initialValue: start?.anchor)
        _bms = StateObject(wrappedValue: BookmarkStore(localURL: book.folder.appendingPathComponent("text-bookmarks.json")))
        _hls = StateObject(wrappedValue: HighlightStore(localURL: book.folder.appendingPathComponent("text-highlights.json")))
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
    private var fg: Color { Color(fgUI) }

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

    private var fgUI: UIColor { readerTextColor(textColor, fallback: readerPalette(activeTheme).fg) }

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
        withAnimation(reduceReaderMotion ? nil : .easeOut(duration: 0.2)) { pageIndex = n }
    }

    private func handleTap(_ x: CGFloat) {
        // после долгого нажатия палец отпускается: этот «тап» игнорируем
        if Date().timeIntervalSince(lastLongPress) < 0.8 { return }
        if x < 0.3 { turn(-1) }
        else if x > 0.7 { turn(1) }
        else { withAnimation(reduceReaderMotion ? nil : .easeInOut(duration: 0.2)) { chromeHidden.toggle() } }
    }

    private var chapterID: Int { chapters.indices.contains(index) ? chapters[index].id : 0 }
    private var chapterReady: Bool { loadedChapterID == chapterID && !loading && !blocks.isEmpty }
    private var chapterToken: NovelChapterEpoch { NovelChapterEpoch(generation: loadEpoch, chapterID: chapterID) }

    private func accepts(_ token: NovelChapterEpoch) -> Bool {
        !Task.isCancelled && token.matches(generation: loadEpoch, chapterID: chapterID)
    }

    private func sourceMap(_ list: [ReaderBlock], title: String) -> [NovelSourceSpan] {
        LocalNovelIndex.spans(list, title: title)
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
        if let book = localBook {
            guard localSections.indices.contains(index) else { return }
            let section = localSections[index]
            let source: Int
            if readingAnchor == .end { source = section.end - 1 }
            else if readingAnchor == .start { source = section.start }
            else {
                let blockPage = isAdaptivePDF ? LocalPDFBlockID.page(fields.block) : fields.block
                source = max(section.start, blockPage)
            }
            let data = try? JSONEncoder().encode(readingAnchor)
            LocalBooks.shared.edit(book) { state in
                state.page = min(section.end - 1, source)
                state.novelSection = section.start
                state.novelAnchorData = data
                if isAdaptivePDF { state.pdfReadMode = "adaptive" }
            }
        } else {
            ReadPosStore.shared.set(titleKey, ReadPos(c: chapterID, p: fields.offset, b: fields.block,
                                                     pct: pct, t: Int(Date().timeIntervalSince1970), novelAnchor: readingAnchor))
            if readingAnchor == .end { OfflineReadCompletion.mark(title: titleKey, chapter: chapterID, site: .ranobe) }
        }
    }

    private var hasKnownNext: Bool {
        guard chapters.indices.contains(index), let i = offlineOrder.firstIndex(of: chapters[index].id) else { return false }
        return i + 1 < offlineOrder.count
    }

    private func canStep(to target: Int) -> Bool {
        guard chapters.indices.contains(index), chapters.indices.contains(target) else { return false }
        return isLocal || !offlineOnly || OfflineChapterPolicy.adjacent(from: chapters[index].id, to: chapters[target].id, order: offlineOrder)
    }

    private func changeChapter(_ target: Int, anchor: NovelReadingAnchor? = nil, explicitSelection: Bool = false) {
        guard chapters.indices.contains(target), target != index else { return }
        guard explicitSelection || canStep(to: target) else { listPresented = true; return }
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
        readerSlider = nil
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

    private var localMarkAnchor: NovelReadingAnchor {
        let anchor = mode == "pages" ? NovelAnchorPolicy.anchor(at: pageIndex, pages: pageSpans) : readingAnchor
        if anchor == .start, let first = sourceSpans.first {
            return first.illustration ? .illustration(first.blockID) : .block(first.blockID)
        }
        return anchor
    }

    private var currentBookmark: Bookmark? {
        if isLocal && chapterReady {
            let anchor = localMarkAnchor
            if let exact = bms.forTitle(titleKey).first(where: { $0.chapterID == chapterID && $0.novelSourceAnchor == anchor }) { return exact }
            if mode == "scroll" {
                let fields = NovelAnchorPolicy.legacyFields(for: anchor, blocks: sourceSpans)
                if let span = sourceSpans.first(where: { $0.blockID == fields.block }), !span.illustration {
                    return bms.forTitle(titleKey).first { $0.isText && $0.chapterID == chapterID && $0.position >= span.start && $0.position < span.start + span.length }
                }
                return nil
            }
        }
        guard let r = pageRange(pageIndex) else { return nil }
        if isLocal { return bms.forTitle(titleKey).first { $0.isText && $0.chapterID == chapterID && $0.position >= r.0 && $0.position < r.1 } }
        return bms.find(titleKey: titleKey, chapterID: chapterID, from: r.0, to: r.1)
    }

    private func toggleBookmark() {
        if isLocal {
            guard chapterReady, !paginating else { return }
            if let existing = currentBookmark { bms.remove(existing.id); Haptics.tap(); return }
            let anchor = localMarkAnchor
            guard anchor != .end else { return }
            let fields = NovelAnchorPolicy.legacyFields(for: anchor, blocks: sourceSpans)
            let block = blocks.first { $0.id == fields.block }
            let picture = sourceSpans.first { $0.blockID == fields.block }?.illustration == true
            let snippet: String
            if mode == "pages", pages.indices.contains(pageIndex), !pages[pageIndex].plainText.isEmpty {
                snippet = String(pages[pageIndex].plainText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
            } else {
                snippet = block.flatMap(LocalNovelIndex.text).map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)) } ?? "Иллюстрация"
            }
            var mark = Bookmark(titleKey: titleKey, chapterID: chapterID, chapterLabel: chapterLabel,
                                position: fields.offset, isText: !picture, snippet: snippet, note: "", created: Date())
            mark.novelSourceAnchor = anchor
            bms.add(mark)
            Haptics.success()
            return
        }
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
        bms.add(Bookmark(titleKey: titleKey, chapterID: chapterID, chapterLabel: chapterLabel,
                         position: r.0, isText: true, snippet: snip, note: "", created: Date()))
        Haptics.success()
    }

    private func jumpTo(offset: Int, chapterID cid: Int) {
        jumpTo(anchor: .textOffset(max(0, offset)), chapterID: cid)
    }

    private func jumpTo(anchor: NovelReadingAnchor, chapterID cid: Int) {
        guard let ci = chapters.firstIndex(where: { $0.id == cid }) else { return }
        if ci == index {
            setMode("pages", anchor: anchor)
        } else {
            changeChapter(ci, anchor: anchor, explicitSelection: true)
            mode = "pages"
        }
    }

    private func handleLong(_ r: NSRange, _ text: String) {
        lastLongPress = Date()
        Haptics.bump()
        pendingSel = ReaderSelection(range: r, text: text)
    }

    private func applyHighlight(_ sel: ReaderSelection, color: Int) {
        hls.set(titleKey: titleKey, chapterID: chapterID, label: chapterLabel,
                range: sel.range, snippet: sel.text, color: color, note: nil)
        hlRev += 1
        Haptics.success()
    }

    private func removeHighlight(_ sel: ReaderSelection) {
        if let h = hls.exact(titleKey, chapterID, sel.range) {
            hls.remove(h.id)
            hlRev += 1
        }
    }

    private func openNote(_ sel: ReaderSelection) {
        let existing = hls.exact(titleKey, chapterID, sel.range)
        let key = titleKey, cid = chapterID, label = chapterLabel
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
        let title = isLocal ? "" : chapters[index].title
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
            Text(offlineOnly && !isLocal && !canStep(to: index + 1) && (hasKnownNext || index + 1 < chapters.count)
                 ? "Следующая глава не скачана или порядок не подтверждён"
                 : index + 1 < chapters.count ? "Глава закончилась" : (offlineOnly ? "Это последняя скачанная глава" : "Это последняя глава"))
                .font(.subheadline).opacity(0.7)
            if index + 1 < chapters.count {
                Button { Haptics.tap(); changeChapter(index + 1) } label: {
                    Text(offlineOnly && !isLocal && !canStep(to: index + 1) ? "Выбрать скачанную главу" : "Следующая глава")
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
                          highlights: hls.forChapter(titleKey, chapterID),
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
                    if isAdaptivePDF && loading {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("Подготовка страниц PDF…").font(.subheadline)
                            Text("Извлечение текста и локальное OCR").font(.caption).foregroundStyle(.secondary)
                            Button("Закрыть") { dismiss() }.padding(8)
                        }.foregroundStyle(fg)
                    } else { ProgressView() }
                } else if let e = error {
                    Text(e).font(.footnote).foregroundStyle(.orange).padding(24)
                } else if !pages.isEmpty {
                    let count = pages.count + 1
                    switch reduceReaderMotion ? "instant" : novelAnim {
                    case "instant":
                        pageContent(pageIndex, margins: m)
                            .id(pageIndex)
                            .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                                if abs(v.translation.width) > abs(v.translation.height) { turn(v.translation.width < 0 ? 1 : -1) }
                            })
                    case "book":
                        BookPager(count: count, current: $pageIndex, backColor: UIColor(bg)) { i in
                            AnyView(pageContent(i, margins: m))
                        }
                        .id(paginationRevision)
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
            .task(id: "\(loadEpoch)-\(loading)-\(blocks.count)-\(fontSize)-\(serif)-\(family)-\(boldOn)-\(lineGap)-\(margin)-\(justify)-\(indentOn)-\(activeTheme)-\(textColor)-\(Int(geo.size.width))x\(Int(geo.size.height))") {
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
                        if !isLocal && chapters.indices.contains(index) {
                            Text(chapters[index].title)
                                .font(rf(fontSize + 6, heavy: true))
                        }
                        if !loading && !blocks.isEmpty {
                            Text("≈ \(readMinutes) мин чтения")
                                .font(.caption)
                                .opacity(0.55)
                        }
                        if loading {
                            VStack(spacing: 8) {
                                ProgressView()
                                if isAdaptivePDF { Text("Подготовка PDF и OCR…").font(.caption) }
                            }.frame(maxWidth: .infinity).padding(.top, 40)
                        }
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
                                        Text(offlineOnly && !isLocal && !canStep(to: index + 1) ? "Выбрать скачанную главу" : "Следующая глава")
                                            .font(.subheadline.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Theme.accent.opacity(0.25), in: Capsule())
                                    }
                                    .padding(.top, 16)
                                }
                                if offlineOnly && !isLocal && !canStep(to: index + 1) && (hasKnownNext || index + 1 < chapters.count) {
                                    Text("Следующая глава не скачана или порядок не подтверждён")
                                        .font(.caption).foregroundStyle(.secondary).padding(.top, 12)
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
                    .onTapGesture { withAnimation(reduceReaderMotion ? nil : .easeInOut(duration: 0.2)) { chromeHidden.toggle() } }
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

    private var localProgressBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Button {
                    if mode == "pages" && pageIndex > 0 { turn(-1) }
                    else { changeChapter(index - 1, explicitSelection: true) }
                } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .disabled(index == 0 && (mode != "pages" || pageIndex == 0))
                    .accessibilityLabel("Назад")
                if mode == "pages" && pages.count > 1 {
                    Slider(value: Binding(get: { min(Double(max(0, pages.count - 1)), max(0, readerSlider ?? Double(pageIndex))) }, set: { readerSlider = $0 }),
                           in: 0...Double(pages.count - 1), step: 1) { moving in
                        if !moving, let readerSlider {
                            pageIndex = min(pages.count - 1, max(0, Int(readerSlider)))
                            self.readerSlider = nil
                        }
                    }.accessibilityLabel("Страница раздела")
                    Text("\(min(Int(readerSlider ?? Double(pageIndex)) + 1, pages.count)) / \(pages.count)")
                        .font(.caption.monospacedDigit())
                } else {
                    Button { listPresented = true } label: {
                        Text(chapters.indices.contains(index) ? localSections[index].label : "Содержание")
                            .font(.caption.weight(.medium)).lineLimit(1).frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                Button {
                    if mode == "pages" && pageIndex < pages.count - 1 { turn(1) }
                    else if index < chapters.count - 1 { changeChapter(index + 1, explicitSelection: true) }
                    else { turn(1) }
                } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .disabled(index >= chapters.count - 1 && (mode != "pages" || pageIndex >= pages.count))
                    .accessibilityLabel("Вперёд")
            }.padding(.horizontal, 6).liquidGlass(Capsule())

        }.foregroundStyle(fg).padding(.horizontal, 12).padding(.bottom, 4)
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
                if isLocal { localProgressBar } else {
                HStack {
                    Button { Haptics.tap(); changeChapter(index - 1) } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }.disabled(index <= 0).accessibilityLabel("Предыдущая глава")
                    Spacer()
                    Button { listPresented = true } label: {
                        Label(isLocal && mode == "pages" && !pages.isEmpty ? "\(min(pageIndex + 1, pages.count)) / \(pages.count)" : "\(index + 1) из \(chapters.count)", systemImage: "list.bullet")
                            .font(.footnote.weight(.semibold)).frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Список глав")
                    .accessibilityValue("Глава \(index + 1) из \(chapters.count)")
                    Spacer()
                    Button { Haptics.tap(); changeChapter(index + 1) } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }.disabled(index >= chapters.count - 1).accessibilityLabel("Следующая глава")
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .liquidGlass(Capsule())
                .foregroundStyle(fg)
                .padding(.horizontal, 24).padding(.bottom, 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                }
            }
            .toolbar(chromeHidden ? .hidden : .visible, for: .navigationBar)
            .onChange(of: pageIndex) { _ in persistPos() }
            .statusBarHidden(chromeHidden)
            .navigationTitle(displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(readerThemeIsDark(activeTheme) ? .dark : .light, for: .navigationBar)
            .modifier(ReaderBarBackground())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isLocal { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Закрыть") }
                    else { Button("Закрыть") { dismiss() } }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if isLocal {
                        Menu {
                            Button { listPresented = true } label: { Label("Содержание", systemImage: "list.bullet") }
                            Button { showSearch = true } label: { Label("Поиск по книге", systemImage: "magnifyingglass") }
                            Button { showBookmarks = true } label: { Label("Закладки и заметки", systemImage: "bookmark.circle") }
                        } label: { Image(systemName: "list.bullet") }.accessibilityLabel("Навигация по книге")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if mode == "pages" || isLocal {
                        Button { toggleBookmark() } label: {
                            Image(systemName: currentBookmark == nil ? "bookmark" : "bookmark.fill")
                        }.accessibilityLabel(currentBookmark == nil ? "Добавить закладку" : "Удалить закладку")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showReaderSettings = true } label: { Image(systemName: "textformat.size") }.accessibilityLabel("Настройки чтения")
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
        .sheet(isPresented: $listPresented) {
            if let book = localBook {
                NavigationStack {
                    List {
                        Section("Содержание") {
                            ForEach(localSections.indices, id: \.self) { target in
                                Button {
                                    listPresented = false
                                    changeChapter(target, explicitSelection: true)
                                } label: {
                                    HStack {
                                        Text(localSections[target].label)
                                        Spacer()
                                        if target == index { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                        }
                        Section("Ранее сохранённые закладки и заметки") {
                            let saved = LocalBooks.shared.state(book)
                            let marks = saved.bookmarks.union(saved.notes.keys)
                            ForEach((isAdaptivePDF ? marks : marks.subtracting(saved.migratedLegacyMarks ?? [])).sorted(), id: \.self) { p in
                                Button {
                                    listPresented = false
                                    let target = LocalNovelSection.index(containing: p, in: localSections)
                                    let anchor: NovelReadingAnchor
                                    if isAdaptivePDF { anchor = .block(LocalPDFBlockID.make(page: p, ordinal: 0)) }
                                    else { anchor = book.illustrations?.contains(p) == true ? .illustration(p) : .block(p) }
                                    if target == index { setMode("pages", anchor: anchor) }
                                    else { changeChapter(target, anchor: anchor, explicitSelection: true); mode = "pages" }
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text("Исходный фрагмент \(p + 1)")
                                        if let note = saved.notes[p] { Text(note).foregroundStyle(.secondary) }
                                    }
                                }
                            }
                        }
                    }
                    .navigationTitle("Содержание")
                    .toolbar { Button("Готово") { listPresented = false } }
                }
            } else {
                MangaChapterPicker(chapters: chapters, current: index, readKey: titleKey) { target in
                    changeChapter(target, explicitSelection: true)
                }
            }
        }
        .sheet(isPresented: $showReaderSettings) {
            NovelReaderSettings(fontSize: $fontSize, lineGap: $lineGap, serif: $serif, family: $family,
                                bold: $bold, theme: $theme, margin: $margin, justify: $justify,
                                indent: $indentOn, dim: $dimV, warm: $warmV, mode: modeBinding, anim: $novelAnim,
                                activeTheme: activeTheme,
                                canSearch: isLocal || mode == "pages",
                                downloaded: !isLocal && chapters.indices.contains(index) && store.isDownloaded(titleKey, chapters[index].id),
                                allowsDownload: !isLocal,
                                onSearch: {
                                    showReaderSettings = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showSearch = true }
                                },
                                onBookmarks: {
                                    showReaderSettings = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showBookmarks = true }
                                },
                                onDownload: {
                                    guard let novel, !isLocal, chapters.indices.contains(index) else { return }
                                    let cur = chapters[index]
                                    if store.isDownloaded(titleKey, cur.id) {
                                        Task { await store.remove(novel: titleKey, chapter: cur.id) }
                                    } else {
                                        DownloadManager.shared.enqueue(novel: novel, all: chapters, targets: [cur], site: .ranobe)
                                    }
                                })
        }
        .sheet(isPresented: $showBookmarks) {
            if let book = localBook {
                LocalMarksSheet(book: book, bms: bms, hls: hls,
                                onBookmark: { jumpTo(anchor: $0.novelSourceAnchor ?? .textOffset($0.position), chapterID: $0.chapterID) },
                                onHighlight: { jumpTo(offset: $0.start, chapterID: $0.chapterID) },
                                onSourcePage: { p in
                    let target = LocalNovelSection.index(containing: p, in: localSections)
                    guard localSections.indices.contains(target) else { return }
                    let anchor: NovelReadingAnchor = isAdaptivePDF ? .block(LocalPDFBlockID.make(page: p, ordinal: 0))
                        : (book.illustrations?.contains(p) == true ? .illustration(p) : .block(p))
                    jumpTo(anchor: anchor, chapterID: localSections[target].start)
                })
            } else {
                BookmarksSheet(titleKey: titleKey, titleName: displayTitle, showHighlights: true,
                               onBookmark: { jumpTo(offset: $0.position, chapterID: $0.chapterID) },
                               onHighlight: { jumpTo(offset: $0.start, chapterID: $0.chapterID) },
                               bms: bms, hls: hls)
            }
        }
        .sheet(isPresented: $showSearch) {
            if let book = localBook {
                LocalBookSearchSheet(book: book) { hit in jumpTo(offset: hit.offset, chapterID: hit.section) }
            } else {
                ChapterSearchSheet(pages: pages) { p in withAnimation { pageIndex = p } }
            }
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
            if hls.exact(titleKey, chapterID, sel.range) != nil {
                Button("Убрать выделение", role: .destructive) { removeHighlight(sel) }
            }
            Button("Копировать текст") { UIPasteboard.general.string = sel.text }
            Button("Отмена", role: .cancel) {}
        } message: { sel in
            Text(String(sel.text.prefix(120)))
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = Settings.bool("set.keepAwake", true)
            if let book = localBook {
                LocalBooks.shared.edit(book) { $0.opened = Date() }
                if localStart != nil { mode = "pages" }
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { persistPos(); ReadPosStore.shared.flush() }
        }
        .modifier(EcosystemReaderGuard())
        .onDisappear {
            persistPos()
            ReadPosStore.shared.flush()
            UIApplication.shared.isIdleTimerDisabled = false
            historyTask?.cancel()
        }
    }

    private func scheduleHistory(_ ch: NovelChapter) {
        historyTask?.cancel()
        guard let novel else { return }
        HistoryStore.novels.recordChapter(anime: novel, chapterID: ch.id, title: ch.title, site: .ranobe)
    }

    private func load() async {
        guard !Task.isCancelled, chapters.indices.contains(index), !chapterReady else { return }
        let ch = chapters[index]
        let token = chapterToken
        let storedAnchor: NovelReadingAnchor?
        if let book = localBook {
            let saved = LocalBooks.shared.state(book)
            if saved.novelSection == ch.id, let data = saved.novelAnchorData,
               let anchor = try? JSONDecoder().decode(NovelReadingAnchor.self, from: data) {
                storedAnchor = anchor
            } else if localSections.indices.contains(index), (localSections[index].start..<localSections[index].end).contains(saved.page) {
                if isAdaptivePDF { storedAnchor = .block(LocalPDFBlockID.make(page: saved.page, ordinal: 0)) }
                else { storedAnchor = book.illustrations?.contains(saved.page) == true ? .illustration(saved.page) : .block(saved.page) }
            } else { storedAnchor = nil }
        } else {
            storedAnchor = ReadPosStore.shared.get(titleKey).flatMap { $0.c == ch.id ? NovelAnchorPolicy.legacy($0) : nil }
        }
        let startAnchor = requestedAnchor ?? chapterAnchors[ch.id] ?? storedAnchor ?? .start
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
            if let book = localBook {
                guard localSections.indices.contains(index) else { throw LocalIssue.missing }
                let section = localSections[index]
                if isAdaptivePDF {
                    result = try await LocalPDFReflow.blocks(book: book, section: section)
                } else {
                    result = try await StorageIO.perform(on: LocalDecoder.renderQueue) {
                        try LocalNovelContent.blocks(book: book, section: section)
                    }
                }
            } else if let local = await store.blocks(novel: titleKey, chapter: ch.id, localOnly: offlineOnly) {
                result = local
            } else if offlineOnly {
                throw OfflineChapterPolicy.LocalError.unavailable
            } else if let slug = novel?.slugUrl {
                try Task.checkCancellation()
                result = try await NovelService.content(slug: slug, chapter: ch)
            } else {
                throw APIError.badURL
            }
            guard accepts(token) else { return }
            if result.isEmpty {
                error = "Текст главы пуст или недоступен."
                if !offlineOnly { debug = "В ответе нет доступных блоков текста." }
            } else {
                if let requestedAnchor { readingAnchor = requestedAnchor }
                requestedAnchor = nil
                blocks = result
                sourceSpans = sourceMap(result, title: isLocal ? "" : ch.title)
                loadedChapterID = ch.id
                if let novel {
                    ReadStore.shared.mark(titleKey, ch.id)
                    if !offlineOnly { SiteSync.view(novelID: titleKey, chapterID: ch.id) }
                    scheduleHistory(ch)
                    if !offlineOnly { DownloadManager.shared.prefetch(novel: novel, chapters: chapters, index: index) }
                }
                if mode == "scroll" { requestScrollRestore() }
            }
        } catch {
            guard accepts(token) else { return }
            self.error = error.localizedDescription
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
    private let localURL: URL?

    init(localURL: URL? = nil) {
        self.localURL = localURL
        let data: Data?
        if let localURL { data = try? Data(contentsOf: localURL) }
        else { data = UserDefaults.standard.data(forKey: key) }
        if let data, let value = try? JSONDecoder().decode([Bookmark].self, from: data) { items = value }
    }

    func forTitle(_ k: Int) -> [Bookmark] {
        items.filter { $0.titleKey == k }.sorted { $0.created > $1.created }
    }

    func find(titleKey: Int, chapterID: Int, from: Int, to: Int) -> Bookmark? {
        items.first { $0.titleKey == titleKey && $0.chapterID == chapterID && $0.position >= from && $0.position < to }
    }

    func add(_ b: Bookmark) {
        var next = items
        next.append(b)
        replace(next)
    }

    func remove(_ id: UUID) {
        replace(items.filter { $0.id != id })
    }

    func setNote(_ id: UUID, _ note: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var next = items
        next[i].note = note
        replace(next)
    }

    @discardableResult
    private func replace(_ next: [Bookmark]) -> Bool {
        if let localURL {
            do {
                try LocalFiles.save(next, at: localURL)
                items = next
                return true
            } catch {
                LocalBooks.shared.issue = "Не удалось сохранить закладки: " + error.localizedDescription
                return false
            }
        }
        items = next
        save()
        return true
    }

    /// The caller records migrated indices only after the new file is committed.
    func importLegacy(_ marks: [Bookmark]) -> Bool {
        guard localURL != nil else { return false }
        var next = items
        for mark in marks {
            if let source = mark.legacySourcePage, next.contains(where: { $0.legacySourcePage == source }) { continue }
            next.append(mark)
        }
        return replace(next)
    }

    func reloadLocal() {
        guard let localURL else { return }
        if let data = try? Data(contentsOf: localURL),
           let values = try? JSONDecoder().decode([Bookmark].self, from: data) { items = values }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        if let localURL {
            do { try data.write(to: localURL, options: .atomic) }
            catch { LocalBooks.shared.issue = "Не удалось сохранить отметки: " + error.localizedDescription }
            return
        }
        UserDefaults.standard.set(data, forKey: key)
        EcosystemSync.shared.libraryChanged()
    }
    func importEcosystem(_ updates: [(UUID, Bookmark?)]) throws {
        guard !updates.isEmpty else { return }
        var next = items
        for (id, value) in updates {
            if let value {
                if let index = next.firstIndex(where: { $0.id == id }) { next[index] = value }
                else { next.append(value) }
            } else { next.removeAll { $0.id == id } }
        }
        let bytes = try JSONEncoder().encode(next)
        UserDefaults.standard.set(bytes, forKey: key)
        items = next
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
    private let localURL: URL?

    init(localURL: URL? = nil) {
        self.localURL = localURL
        let data: Data?
        if let localURL { data = try? Data(contentsOf: localURL) }
        else { data = UserDefaults.standard.data(forKey: key) }
        if let data, let value = try? JSONDecoder().decode([Highlight].self, from: data) { items = value }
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
            var next = items
            if let c = color { next[i].color = c }
            if let n = note { next[i].note = n }
            if replace(next) { return next[i] }
            return items[i]
        }
        let h = Highlight(titleKey: titleKey, chapterID: chapterID, chapterLabel: label,
                          start: range.location, length: range.length, color: color ?? 0,
                          note: note ?? "", snippet: String(snippet.prefix(160)), created: Date())
        var next = items
        next.append(h)
        _ = replace(next)
        return h
    }

    func remove(_ id: UUID) {
        _ = replace(items.filter { $0.id != id })
    }

    func setNote(_ id: UUID, _ note: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var next = items
        next[i].note = note
        _ = replace(next)
    }

    @discardableResult
    private func replace(_ next: [Highlight]) -> Bool {
        if let localURL {
            do {
                try LocalFiles.save(next, at: localURL)
                items = next
                return true
            } catch {
                LocalBooks.shared.issue = "Не удалось сохранить выделения: " + error.localizedDescription
                return false
            }
        }
        items = next
        save()
        return true
    }

    func reloadLocal() {
        guard let localURL else { return }
        if let data = try? Data(contentsOf: localURL),
           let values = try? JSONDecoder().decode([Highlight].self, from: data) { items = values }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        if let localURL {
            do { try data.write(to: localURL, options: .atomic) }
            catch { LocalBooks.shared.issue = "Не удалось сохранить отметки: " + error.localizedDescription }
            return
        }
        UserDefaults.standard.set(data, forKey: key)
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
    @ObservedObject var bms = BookmarkStore.shared
    @ObservedObject var hls = HighlightStore.shared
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
    let covers = CoverPrefetch()
    @Published var similar: [Anime] = []
    @Published var related: [Anime] = []
    @Published var adapt: [Anime] = []
    @Published var note = ""
    @Published var loaded = false
    private var loadedFor: Int?

    func load(_ a: Anime) async {
        guard loadedFor != a.id, let slug = a.slugUrl else { return }
        let site = LibSite.current
        loadedFor = a.id
        let r = await AnimelibAPI.shared.similarTitles(slug: slug)
        guard loadedFor == a.id else { return }
        guard !Task.isCancelled, LibSite.current == site else { loadedFor = nil; return }
        similar = r.similar
        related = r.related
        adapt = r.adapt
        note = r.note
        loaded = true
        covers.start((r.similar + r.related + r.adapt).compactMap { $0.imageURL }, maxPixel: 320, site: site)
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
        // Liquid Glass adapts inactive labels to the covers beneath the native bar.
        if #unavailable(iOS 26.0) {
            UITabBar.appearance().unselectedItemTintColor = UIColor(Theme.muted)
        }
        // Только выбираем режим «воспроизведение видео». Саму аудиосессию iOS включит при старте плеера:
        // музыка из других приложений не обрывается, пока ты просто листаешь каталог или читаешь.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            YumeWindowRoot()
                .onAppear { DownloadManager.shared.refreshScheduling() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    DownloadManager.shared.refreshScheduling()
                }
        }
    }
}
