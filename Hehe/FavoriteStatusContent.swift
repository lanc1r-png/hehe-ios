import SwiftUI
import Combine

@MainActor
struct FavoriteStatusContent<Content: View>: View {
    private let updates: AnyPublisher<ListStatus?, Never>
    private let content: (ListStatus?) -> Content
    @State private var status: ListStatus?

    init(_ anime: Anime, @ViewBuilder content: @escaping (ListStatus?) -> Content) {
        let site = LibSite.current
        let favorites = FavoritesStore.store(for: site)
        let meta = FavMetaStore.shared
        self.content = content
        _status = State(initialValue: favorites.contains(anime) ? meta.status(anime, site: site) : nil)
        updates = ScreenProjections.status(
            id: anime.id, key: FavMetaStore.key(anime, site: site),
            membership: favorites.membership, metadata: meta.$items
        ) { $0.status.flatMap(ListStatus.init(rawValue:)) }
    }

    var body: some View {
        content(status).onReceive(updates) { if status != $0 { status = $0 } }
    }
}
