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
    @State private var leftBlocked = false
    @State private var rightBlocked = false

    private var physical: [MangaPage] { options.rtl ? Array(pages.reversed()) : pages }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(physical.indices, id: \.self) { side in
                let page = physical[side]
                MangaPageView(page: page, dim: dim, autoBG: autoBG,
                              onTap: { x in onTap((CGFloat(side) + x) / 2) },
                              options: options, onPagingBlocked: { blocked in
                                  if side == 0 { leftBlocked = blocked }
                                  else { rightBlocked = blocked }
                                  onPagingBlocked(leftBlocked || rightBlocked)
                              })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(.black)
    }
}
