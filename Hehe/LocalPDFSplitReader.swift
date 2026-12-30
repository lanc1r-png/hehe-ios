import SwiftUI
import PDFKit

/// Fixed-layout reading with vector PDFKit rendering of one viewport-sized slice.
struct LocalPDFSplitReader: View {
    let book: LocalVolume
    @ObservedObject private var library = LocalBooks.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pieces = [CGRect]()
    @State private var shown = 0
    @State private var loadedPage: Int?
    @State private var pendingLast = false
    @State private var loading = true
    @State private var error: String?
    @State private var slider: Double?
    @State private var density = 2
    private var page: Int { library.state(book).page }
    private var url: URL { book.folder.appendingPathComponent("source.pdf") }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                GeometryReader { geo in
                    ZStack {
                        Color(.systemBackground)
                        if loading { ProgressView("Разделение страницы…") }
                        else if let error { Text(error).padding() }
                        else if loadedPage == page, pieces.indices.contains(shown) {
                            LocalPDFSliceView(url: url, page: page, box: pieces[shown])
                        }
                    }
                    .task(id: "\(page)-\(density)-\(Int(geo.size.width))-\(Int(geo.size.height))") {
                        await prepare(size: geo.size)
                    }
                }
                HStack {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                        .disabled(loading || (page == 0 && shown == 0)).accessibilityLabel("Предыдущий фрагмент")
                    Spacer()
                    VStack(spacing: 2) {
                        Text("Страница \(page + 1) / \(book.pages)").font(.caption.monospacedDigit())
                        Text("Фрагмент \(min(shown + 1, max(pieces.count, 1))) / \(max(pieces.count, 1))")
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .disabled(loading || (page == book.pages - 1 && shown >= pieces.count - 1)).accessibilityLabel("Следующий фрагмент")
                }.padding(.horizontal, 12).liquidGlass(Capsule()).padding(.horizontal, 10).padding(.bottom, 4)
                if book.pages > 1 {
                    Slider(value: Binding(get: { slider ?? Double(page) }, set: { slider = $0 }),
                           in: 0...Double(book.pages - 1), step: 1) { moving in
                        if !moving, let slider {
                            let new = Int(slider)
                            self.slider = nil
                            if new != page { navigate(new, last: false) }
                        }
                    }
                    .padding(.horizontal, 20).accessibilityLabel("Страница документа")
                }
            }
            .navigationTitle("Фрагменты").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Оригинал PDF") }
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Picker("Размер фрагментов", selection: $density) {
                            Text("Крупные").tag(2)
                            Text("Средние").tag(3)
                            Text("Мелкие").tag(4)
                        }
                    } label: { Image(systemName: "rectangle.split.1x2") }.accessibilityLabel("Размер фрагментов")
                    Button {
                        let p = page
                        library.edit(book) { if !$0.bookmarks.insert(p).inserted { $0.bookmarks.remove(p) } }
                    } label: { Image(systemName: library.state(book).bookmarks.contains(page) ? "bookmark.fill" : "bookmark") }
                        .accessibilityLabel("Закладка")
                }
            }
        }.tint(Theme.accent)
    }

    private func navigate(_ target: Int, last: Bool) {
        guard (0..<book.pages).contains(target) else { return }
        pendingLast = last
        loading = true
        library.edit(book) {
            $0.page = target; $0.pdfSlice = nil; $0.pdfReadMode = "split"
            $0.novelSection = nil; $0.novelAnchorData = nil
        }
    }

    private func move(_ step: Int) {
        if pieces.indices.contains(shown + step) {
            shown += step
            library.edit(book) { $0.pdfSlice = shown; $0.pdfReadMode = "split" }
        } else { navigate(page + step, last: step < 0) }
    }

    private func prepare(size: CGSize) async {
        guard size.width > 20, size.height > 20 else { return }
        let current = page
        let ratio = size.height / size.width
        let source = url
        let parts = density
        loading = true; error = nil
        let result = await StorageIO.run(on: LocalDecoder.renderQueue) {
            LocalPDFSplitLayout.boxes(url: source, page: current, viewportRatio: ratio, density: parts)
        }
        guard !Task.isCancelled, page == current else { return }
        if result.isEmpty {
            error = "Не удалось открыть страницу PDF"; pieces = []; loading = false
            return
        }
        let saved = library.state(book).pdfSlice ?? 0
        pieces = result
        shown = pendingLast ? result.count - 1 : min(max(0, saved), result.count - 1)
        pendingLast = false
        loadedPage = current; loading = false
        library.edit(book) { $0.pdfSlice = shown; $0.pdfReadMode = "split" }
    }
}

enum LocalPDFSplitLayout {
    static func boxes(url: URL, page index: Int, viewportRatio: CGFloat, density: Int) -> [CGRect] {
        guard let doc = PDFDocument(url: url), let page = doc.page(at: index) else { return [] }
        let original = page.bounds(for: .cropBox)
        guard original.width > 0, original.height > 0 else { return [] }
        // Rotated pages remain intact rather than cutting in an uncertain orientation.
        guard page.rotation == 0 else { return [original] }
        let cropped = LocalPDFCrop.measure(url: url, indices: [index])[index] ?? original
        page.setBounds(cropped, for: .cropBox)
        guard let image = LocalPDFReflow.thumbnail(page, maxSide: 900)?.cgImage else { return [original] }
        let ink = LocalPDFRaster.rowInk(image)
        let preferred = min(1 / CGFloat(max(2, min(4, density))), cropped.width * viewportRatio / cropped.height)
        return LocalPDFReflowPolicy.slices(rowInk: ink, preferredHeight: preferred).map { span in
            CGRect(x: cropped.minX, y: cropped.maxY - span.upperBound * cropped.height,
                   width: cropped.width, height: (span.upperBound - span.lowerBound) * cropped.height)
        }
    }
}

private struct LocalPDFSliceView: UIViewRepresentable {
    let url: URL
    let page: Int
    let box: CGRect
    final class Coordinator {
        var doc: PDFDocument?
        var index: Int?
        var original: CGRect?
        var last: CGRect?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.backgroundColor = .systemBackground
        view.displayMode = .singlePage
        view.displayBox = .cropBox
        view.autoScales = true
        let doc = PDFDocument(url: url)
        context.coordinator.doc = doc
        view.document = doc
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        let state = context.coordinator
        guard state.index != page || state.last != box, let doc = state.doc,
              let target = doc.page(at: page) else { return }
        if let old = state.index, let original = state.original { doc.page(at: old)?.setBounds(original, for: .cropBox) }
        state.index = page; state.original = target.bounds(for: .cropBox)
        state.last = box
        target.setBounds(box, for: .cropBox)
        view.layoutDocumentView()
        view.go(to: target)
        view.autoScales = true
    }
}
