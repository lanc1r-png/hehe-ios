import SwiftUI
import Combine
import CoreImage

// MARK: - Главная
@MainActor
final class HomeViewModel: ObservableObject {
    let covers = CoverPrefetch()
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
        covers.cancel()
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
                guard !Task.isCancelled, networkSite == LibSite.current else { group.cancelAll(); break }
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
                    covers.start(list.prefix(14).compactMap { $0.imageURL }, maxPixel: 480, site: networkSite, lane: "fresh")
                case .newest:
                    covers.start(list.prefix(10).compactMap { $0.posterURL ?? $0.imageURL }, maxPixel: 420, site: networkSite, lane: "newest")
                case .popular:
                    covers.start(list.prefix(1).compactMap { $0.posterURL }, maxPixel: 720, site: networkSite, lane: "hero")
                    covers.start(list.dropFirst().prefix(14).compactMap { $0.posterURL }, maxPixel: AnimeRow.thumbPixels, site: networkSite, lane: "popular")
                case .top:
                    covers.start(list.prefix(10).compactMap { $0.imageURL }, maxPixel: 480, site: networkSite, lane: "top")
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

/// Сколько глав/серий и когда вышла последняя — для подписи в «Свежих главах». Один запрос на тайтл, с кэшем.
@MainActor
final class FreshInfo {
    struct Info { var count: Int?; var date: Date?; var num: String? }
    static let shared = FreshInfo()
    private let slots = CardValues<Info>()
    private var loading = Set<String>()
    private func key(_ a: Anime) -> String { "\(LibSite.current.key)-\(a.id)" }
    func slot(_ a: Anime) -> CardValue<Info> { slots.slot(key(a)) }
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
        let slot = slots.slot(k)
        guard !Task.isCancelled, slot.value == nil, !loading.contains(k) else { return }
        if let s = disk[k], Date().timeIntervalSince(s.at) < 6 * 3600 {
            slot.value = Info(count: s.count, date: s.date, num: s.num)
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
        slot.value = v
        if v.count != nil || v.date != nil || v.num != nil {
            disk[k] = Saved(count: v.count, date: v.date, num: v.num, at: Date())
            if let d = try? JSONEncoder().encode(disk) { UserDefaults.standard.set(d, forKey: "freshinfo.v2") }
        }
    }
}

@MainActor
struct PosterCard: View {
    private static let inactive = CardValue<FreshInfo.Info>()
    let anime: Anime
    var width: CGFloat = 124
    /// Необязательная пометка в правом верхнем углу («Новое» и т. п.)
    var mark: String? = nil
    /// Подпись под названием: тип и что вышло («Манхва · 87 гл. · сегодня»)
    var showFresh = false
    /// Число оценок под названием (в «Лучшем по рейтингу»)
    var showVotes = false
    @ObservedObject private var fresh: CardValue<FreshInfo.Info>

    init(anime: Anime, width: CGFloat = 124, mark: String? = nil, showFresh: Bool = false, showVotes: Bool = false) {
        self.anime = anime
        self.width = width
        self.mark = mark
        self.showFresh = showFresh
        self.showVotes = showVotes
        self.fresh = showFresh ? FreshInfo.shared.slot(anime) : Self.inactive
    }

    private var subtitle: String {
        var parts: [String] = []
        let book = LibSite.current.isBook
        if showFresh, let f = fresh.value {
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
        .task(id: anime.id) { if showFresh { await FreshInfo.shared.load(anime) } }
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
                        .shadow(color: .black.opacity(0.65), radius: 2, y: 1)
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
        let key = "\(LibSite.current.referer)#\(url.absoluteString)#blur\(Int(radius))" as NSString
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

@MainActor
struct TodayHero: View {
    let anime: Anime
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var fresh: CardValue<FreshInfo.Info>

    init(anime: Anime) {
        self.anime = anime
        self.fresh = FreshInfo.shared.slot(anime)
    }
    /// Строка в пустом месте карточки: описание, а без него — тип, сколько глав и когда обновлялось
    private var blurb: String {
        if let s = anime.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
        var parts: [String] = []
        if let t = anime.type?.title, !t.isEmpty { parts.append(t) }
        let book = LibSite.current.isBook
        if let f = fresh.value {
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
            await FreshInfo.shared.load(anime)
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
@MainActor
struct WideCard: View {
    let anime: Anime
    var mark: String? = nil
    @ObservedObject private var fresh: CardValue<FreshInfo.Info>

    init(anime: Anime, mark: String? = nil) {
        self.anime = anime
        self.mark = mark
        self.fresh = FreshInfo.shared.slot(anime)
    }

    private var meta: String {
        let g = (anime.genres ?? []).map { $0.title }.filter { !$0.isEmpty }.prefix(2)
        var parts: [String] = g.isEmpty ? [anime.status?.title].compactMap { $0 }.filter { !$0.isEmpty } : Array(g)
        if let n = fresh.value?.count, n > 0 { parts.append(LibSite.current.isBook ? "\(n) гл." : "\(n) эп.") }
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
        .task(id: anime.id) { await FreshInfo.shared.load(anime) }
    }
}

struct HomeView: View {
    @StateObject private var vm = HomeViewModel()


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
                                FavoriteStatusContent(a) { status in
                                    if let status { StatusBadge(status: status, book: LibSite.current.isBook) }
                                }
                            }
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 14)
        }
    }
    @ObservedObject private var history: HistoryStore = HistoryStore.current
    private let router = AppRouter.shared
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
                    VStack(alignment: .leading, spacing: YumeDesign.sectionGap) {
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
                                        TitleLink(anime: a) {
                                            FavoriteStatusContent(a) { AnimeRow(anime: a, rank: i + 1, light: true, status: $0) }
                                        }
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
                    .padding(.top, YumeDesign.tabTopGap)
                }
                .scrollDismissesKeyboard(.immediately)
                .refreshable { await RequestGate.$refreshMetadata.withValue(true) { await vm.load(force: true) } }
                .yumeTabEdges()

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
            .onDisappear { vm.covers.cancel() }
        }
    }
}
