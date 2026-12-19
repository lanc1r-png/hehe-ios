import SwiftUI

/// The host is still one native pager slot, but each image retains its own
/// loading, crop, zoom, accessibility label and original source identity.
struct MangaSpreadView: View {
    let pages: [MangaPage]
    let options: MangaReaderOptions
    let dim: CGFloat
    let autoBG: Bool
    let onTap: (CGFloat) -> Void
    let onPagingBlocked: (Bool) -> Void
    var bookSurface = false
    var onBookImageSize: ((Int, CGSize) -> Void)? = nil
    var onSmartBubble: SmartBubbleHandler? = nil
    @State private var leftBlocked = false
    @State private var rightBlocked = false
    @State private var bookSizes: [Int: CGSize] = [:]

    private var physical: [MangaPage] { options.rtl ? Array(pages.reversed()) : pages }

    var body: some View {
        if bookSurface && options.fit == "screen" {
            GeometryReader { geo in
                let sizes = physical.indices.map { side in
                    bookSizes[side] ?? ReaderPageCache.cachedImage(physical[side])?.size
                        ?? CGSize(width: physical[side].width, height: physical[side].height)
                }
                let fractions = ReaderBookGeometry.fractions(sizes)
                HStack(spacing: 0) {
                    ForEach(physical.indices, id: \.self) { side in
                        pageView(side, x: fractions.prefix(side).reduce(0, +), width: fractions[side])
                            .frame(width: geo.size.width * fractions[side], height: geo.size.height)
                    }
                }
            }
            .background(.black)
        } else {
            HStack(spacing: 0) {
                ForEach(physical.indices, id: \.self) { side in
                    pageView(side, x: CGFloat(side) / 2, width: 0.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(.black)
        }
    }

    private func pageView(_ side: Int, x: CGFloat, width: CGFloat) -> some View {
        let page = physical[side]
        return MangaPageView(page: page, dim: dim, autoBG: autoBG,
                             onTap: { onTap(x + $0 * width) }, options: options,
                             onPagingBlocked: { blocked in
                                 if side == 0 { leftBlocked = blocked }
                                 else { rightBlocked = blocked }
                                 onPagingBlocked(leftBlocked || rightBlocked)
                             }, onBookImageSize: bookSurface ? { size in
                                 // Defer SwiftUI state updates out of the layout callback.
                                 DispatchQueue.main.async {
                                     if bookSizes[side] != size { bookSizes[side] = size }
                                     onBookImageSize?(side, size)
                                 }
                             } : nil, onSmartBubble: onSmartBubble)
    }
}
