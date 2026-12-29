import SwiftUI

struct TitleHero: View {
    let anime: Anime
    let pills: [(String, String)]
    let position: LibraryPosition?
    let favorite: Bool
    let toggleFavorite: () -> Void
    let editStatus: () -> Void
    let comments: () -> Void

    @State private var showCover = false
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var cover: URL? { anime.largeImageURL ?? anime.imageURL }
    private var canOpen: Bool { cover != nil || !anime.fullSizeCoverURLs.isEmpty }

    private func openCover() {
        guard canOpen else { return }
        Haptics.tap()
        showCover = true
    }

    private var poster: some View {
        RemoteImage(url: cover, maxPixel: 700)
            .frame(width: 128, height: 192)
            .clipShape(RoundedRectangle(cornerRadius: YumeDesign.panelRadius, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            .onTapGesture(count: 2) { openCover() }
            .contextMenu {
                PrivacyTitleAction(anime: anime, site: .current)
                if canOpen {
                    Button(action: openCover) { Label("Открыть обложку", systemImage: "photo") }
                }
                Button(action: toggleFavorite) {
                    Label(favorite ? "Убрать из избранного" : "В избранное", systemImage: favorite ? "heart.slash" : "heart")
                }
                Button(action: editStatus) { Label("Статус в библиотеке", systemImage: "bookmark") }
                Button(action: comments) { Label("Комментарии", systemImage: "bubble.left") }
                if let url = titleURL(anime) { ShareLink(item: url) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Обложка: \(anime.displayTitle)")
            .accessibilityHint("Открыть в полном размере")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { openCover() }
            .accessibilityHidden(!canOpen)
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(anime.displayTitle)
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            if let original = anime.name, !original.isEmpty, original != anime.displayTitle {
                Text(original).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if favorite { TitleLibraryInfo(anime: anime) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if type >= .xxLarge || anime.displayTitle.count > 46 {
                poster.frame(maxWidth: .infinity)
                titles
            } else {
                HStack(alignment: .center, spacing: 16) { poster; titles }
            }
            if !pills.isEmpty {
                FlowLayout(spacing: 6, wrapLongItems: true) { metadata }
            }
            if let position, let label = position.label, !label.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Последнее место").font(.caption).foregroundStyle(.secondary)
                    Text(label).font(.subheadline.weight(.medium)).monospacedDigit()
                    if let fraction = YumeDesign.progress(position.fraction) {
                        ProgressView(value: fraction).tint(Theme.accent)
                            .accessibilityLabel("Позиция в главе или серии")
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .background {
            if !opaque && contrast != .increased {
                CoverTintLayer(url: anime.imageURL, strength: 0.18)
                    .padding([.top, .horizontal], -16)
                    .transaction { if reduceMotion { $0.disablesAnimations = true } }
                    .accessibilityHidden(true)
            }
        }
        .fullScreenCover(isPresented: $showCover) {
            TitleCoverViewer(title: anime.displayTitle, urls: anime.fullSizeCoverURLs + [cover].compactMap { $0 },
                             referer: LibSite.current.referer)
        }
    }

    private var metadata: some View {
        ForEach(Array(pills.enumerated()), id: \.offset) { _, pill in
            TitleMetadataLabel(icon: pill.0, text: pill.1, tint: pill.0 == "star.fill" ? .yellow : nil)
        }
    }
}

private struct TitleLibraryInfo: View {
    let anime: Anime
    @ObservedObject private var meta = FavMetaStore.shared

    var body: some View {
        let book = LibSite.current.isBook
        let count = meta.newCount(anime)
        if let status = meta.status(anime) {
            Label(status.title(book: book), systemImage: status.badgeIcon(book: book))
                .font(.subheadline.weight(.medium))
        }
        if count > 0 {
            Label("+\(count) " + (book ? "гл." : "сер."), systemImage: "bell.badge")
                .font(.subheadline.bold()).monospacedDigit()
        }
    }
}
