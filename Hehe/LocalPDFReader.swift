import SwiftUI
import PDFKit

/// Native PDF rendering. All box modifications are in-memory only.
struct LocalPDFReader: View {
    let book: LocalVolume
    @ObservedObject private var library = LocalBooks.shared
    @Environment(\.dismiss) private var dismiss
    @State private var outline = false
    @State private var search = false
    @State private var writing = false
    @State private var curl = false
    @State private var adaptive = false
    @State private var split = false
    @State private var marks = false
    @State private var fullSearch = false
    @State private var adaptiveStart: LocalNovelStart?
    @State private var didRestoreMode = false
    @StateObject private var textBookmarks: BookmarkStore
    @StateObject private var textHighlights: HighlightStore
    @State private var notePage = 0
    @State private var note = ""
    @State private var slider: Double?
    @State private var selection: LocalPDFHit?
    @State private var jumpID = UUID()
    @State private var crops = [Int: CGRect]()
    @State private var scanning = false
    init(book: LocalVolume) {
        self.book = book
        _textBookmarks = StateObject(wrappedValue: BookmarkStore(localURL: book.folder.appendingPathComponent("text-bookmarks.json")))
        _textHighlights = StateObject(wrappedValue: HighlightStore(localURL: book.folder.appendingPathComponent("text-highlights.json")))
    }
    private var state: LocalReading { library.state(book) }
    private var page: Int { state.page }
    private var source: URL { book.folder.appendingPathComponent("source.pdf") }
    private var crop: String { state.pdfCrop ?? "original" }
    private var fit: String { state.pdfFit ?? "width" }
    private var margin: Double { min(15, max(0, state.pdfMargin ?? 5)) }
    private var binding: Binding<Int> {
        Binding(get: { page }, set: { value in
            if !adaptive && !split && !curl, (0..<book.pages).contains(value), value != page {
                library.edit(book) {
                    $0.page = value
                    $0.novelSection = nil
                    $0.novelAnchorData = nil
                    $0.pdfSlice = nil
                }
            }
        })
    }
    private func go(_ value: Int) {
        selection = nil
        binding.wrappedValue = min(book.pages - 1, max(0, value))
        jumpID = UUID()
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Label("Оригинал", systemImage: "doc").font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .liquidGlass(Capsule())
                    Button { split = true } label: {
                        Label("Фрагменты", systemImage: "rectangle.split.1x2").font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    Button { adaptiveStart = nil; adaptive = true } label: {
                        Label("Текст", systemImage: "textformat").font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }.buttonStyle(.plain).padding(.horizontal, 8).padding(.vertical, 3)
                LocalNativePDF(url: source, page: binding, scrolling: state.mode == "scroll",
                               spread: state.spread && state.mode != "scroll", rtl: state.rtl,
                               fit: fit, crop: crop, margin: margin, crops: crops,
                               selection: selection, jumpID: jumpID)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .topTrailing) {
                        if scanning {
                            ProgressView().padding(10).background(.ultraThinMaterial, in: Capsule())
                                .padding(8).accessibilityLabel("Определение полей")
                        }
                    }
                HStack(spacing: 4) {
                    Button { go(page - (state.spread && state.mode != "scroll" ? 2 : 1)) } label: { Image(systemName: state.rtl ? "chevron.right" : "chevron.left").frame(width: 44, height: 44) }
                        .disabled(page == 0).accessibilityLabel("Предыдущая страница")
                    if book.pages > 1 {
                        Slider(value: Binding(get: { slider ?? Double(page) }, set: { slider = $0 }),
                               in: 0...Double(book.pages - 1), step: 1) { moving in
                            if !moving, let slider { go(Int(slider)); self.slider = nil }
                        }.accessibilityLabel("Переход по страницам")
                    }
                    Text("\(Int(slider ?? Double(page)) + 1) / \(book.pages)").font(.caption.monospacedDigit())
                    Button { go(page + (state.spread && state.mode != "scroll" ? 2 : 1)) } label: { Image(systemName: state.rtl ? "chevron.left" : "chevron.right").frame(width: 44, height: 44) }
                        .disabled(page >= book.pages - 1).accessibilityLabel("Следующая страница")
                }.padding(.horizontal, 8).liquidGlass(Capsule()).padding(.horizontal, 10).padding(.bottom, 4)
            }
            .navigationTitle(state.title ?? book.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Закрыть")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { outline = true } label: { Image(systemName: "list.bullet") }.accessibilityLabel("Содержание")
                    Button { search = true } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel("Поиск по PDF")
                    Button {
                        let current = page
                        library.edit(book) { if !$0.bookmarks.insert(current).inserted { $0.bookmarks.remove(current) } }
                    } label: { Image(systemName: state.bookmarks.contains(page) ? "bookmark.fill" : "bookmark") }
                        .accessibilityLabel("Закладка")
                    options
                }
            }
            .sheet(isPresented: $outline) { contents }
            .sheet(isPresented: $marks, onDismiss: openPendingText) {
                LocalMarksSheet(book: book, bms: textBookmarks, hls: textHighlights,
                                onBookmark: { mark in adaptiveStart = LocalNovelStart(section: mark.chapterID, anchor: mark.novelSourceAnchor ?? .textOffset(mark.position)); marks = false },
                                onHighlight: { mark in adaptiveStart = LocalNovelStart(section: mark.chapterID, anchor: .textOffset(mark.start)); marks = false },
                                onSourcePage: { go($0); marks = false })
            }
            .sheet(isPresented: $fullSearch, onDismiss: openPendingText) {
                LocalBookSearchSheet(book: book) { hit in
                    adaptiveStart = LocalNovelStart(section: hit.section, anchor: .textOffset(hit.offset)); fullSearch = false
                }
            }
            .sheet(isPresented: $search) {
                LocalPDFSearch(url: source) { hit in
                    search = false
                    binding.wrappedValue = hit.page
                    selection = hit
                    jumpID = UUID()
                }
            }
            .sheet(isPresented: $writing) {
                NavigationStack {
                    TextEditor(text: $note).padding().navigationTitle("Заметка · \(notePage + 1)")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { writing = false } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Готово") {
                                    let value = note.trimmingCharacters(in: .whitespacesAndNewlines)
                                    library.edit(book) { $0.notes[notePage] = value.isEmpty ? nil : value }
                                    writing = false
                                }
                            }
                        }
                }
            }
            .fullScreenCover(isPresented: $curl) { LocalReader(book: book, forceFixedLayout: true) }
            .fullScreenCover(isPresented: $adaptive, onDismiss: {
                textBookmarks.reloadLocal(); textHighlights.reloadLocal()
                adaptiveStart = nil
                library.edit(book) { $0.pdfReadMode = "native" }
            }) {
                NovelReaderView(localBook: book, start: adaptiveStart)
            }
            .fullScreenCover(isPresented: $split, onDismiss: {
                library.edit(book) { $0.pdfReadMode = "native" }
            }) {
                LocalPDFSplitReader(book: book)
            }
            .task(id: "\(crop)-\(page)") { await analyze() }
            .onAppear {
                library.edit(book) { $0.opened = Date() }
                if !didRestoreMode {
                    didRestoreMode = true
                    if state.pdfReadMode == "adaptive" { adaptive = true }
                    else if state.pdfReadMode == "split" { split = true }
                }
            }
        }.tint(Theme.accent)
    }
    private func openPendingText() {
        if adaptiveStart != nil { adaptive = true }
    }
    private var options: some View {
        Menu {
            Button { adaptiveStart = nil; adaptive = true } label: { Label("Адаптивное чтение · OCR", systemImage: "textformat.size") }
            Button { adaptiveStart = nil; fullSearch = true } label: { Label("Поиск по тексту и OCR", systemImage: "magnifyingglass") }
            Button { adaptiveStart = nil; textBookmarks.reloadLocal(); textHighlights.reloadLocal(); marks = true } label: { Label("Все закладки и заметки", systemImage: "bookmark.circle") }
            Button { split = true } label: { Label("Разделение страниц", systemImage: "rectangle.split.1x2") }
            Divider()
            Picker("Масштаб", selection: Binding(get: { fit }, set: { value in library.edit(book) { $0.pdfFit = value } })) {
                Text("По ширине").tag("width")
                Text("Вся страница").tag("page")
            }
            Picker("Поля PDF", selection: Binding(get: { crop }, set: { value in library.edit(book) { $0.pdfCrop = value } })) {
                Text("Оригинал").tag("original")
                Text("Умная обрезка").tag("auto")
                Text("Ручная обрезка").tag("manual")
            }
            if crop == "manual" {
                Picker("Обрезать с каждой стороны", selection: Binding(get: { margin }, set: { value in library.edit(book) { $0.pdfMargin = value } })) {
                    ForEach([0.0, 3, 5, 8, 10, 15], id: \.self) { value in Text("\(Int(value))%").tag(value) }
                }
            }
            Picker("Режим чтения", selection: Binding(get: { state.mode == "scroll" ? "scroll" : "pages" }, set: { value in library.edit(book) { $0.mode = value } })) {
                Text("По страницам").tag("pages")
                Text("Лента").tag("scroll")
            }
            if state.mode != "scroll" {
                Toggle("Развороты", isOn: Binding(get: { state.spread }, set: { value in library.edit(book) { $0.spread = value } }))
                Toggle("Справа налево", isOn: Binding(get: { state.rtl }, set: { value in library.edit(book) { $0.rtl = value } }))
            }
            Button { notePage = page; note = state.notes[page] ?? ""; writing = true } label: {
                Label("Заметка", systemImage: "square.and.pencil")
            }
            Button {
                library.edit(book) { $0.mode = "book" }
                curl = true
            } label: { Label("Как в книге (совместимый режим)", systemImage: "book") }
        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Настройки PDF")
    }
    private var contents: some View {
        NavigationStack {
            List {
                Section("Закладки и заметки") {
                    let marks = state.bookmarks.union(state.notes.keys).sorted()
                    if marks.isEmpty { Text("Нет отметок").foregroundStyle(.secondary) }
                    ForEach(marks, id: \.self) { p in
                        Button { go(p); outline = false } label: {
                            VStack(alignment: .leading) {
                                Text("Страница \(p + 1)")
                                if let note = state.notes[p] { Text(note).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                Section("Содержание") {
                    Button("Начало") { go(0); outline = false }
                    ForEach(book.chapters.indices, id: \.self) { i in
                        Button(book.chapters[i].title) { go(book.chapters[i].page); outline = false }
                    }
                }
            }.navigationTitle("По документу").toolbar { Button("Готово") { outline = false } }
        }
    }
    private func analyze() async {
        guard crop == "auto" else { scanning = false; return }
        let missing = Array(max(0, page - 3)...min(book.pages - 1, page + 5)).filter { crops[$0] == nil }
        guard !missing.isEmpty else { scanning = false; return }
        scanning = true
        let url = source
        let result = await StorageIO.run(on: LocalDecoder.renderQueue) {
            LocalPDFCrop.measure(url: url, indices: missing)
        }
        guard !Task.isCancelled, crop == "auto" else { return }
        crops.merge(result) { _, value in value }
        scanning = false
    }
}

struct LocalPDFHit: Identifiable, Sendable {
    let id: Int
    let page: Int
    let location: Int
    let length: Int
    let snippet: String
}

private final class LocalPDFSearchTicket: @unchecked Sendable {
    private let lock = NSLock()
    private var stopped = false
    func cancel() { lock.lock(); stopped = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
}

private struct LocalPDFSearch: View {
    let url: URL
    let onPick: (LocalPDFHit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results = [LocalPDFHit]()
    @State private var searching = false
    var body: some View {
        NavigationStack {
            List {
                if searching { ProgressView("Поиск…") }
                else if query.count >= 2 && results.isEmpty { Text("Ничего не найдено. Для сканов требуется OCR.").foregroundStyle(.secondary) }
                ForEach(results) { hit in
                    Button { onPick(hit); dismiss() } label: {
                        VStack(alignment: .leading) {
                            Text("Страница \(hit.page + 1)").font(.caption).foregroundStyle(Theme.accent)
                            Text(hit.snippet).lineLimit(3)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Текст документа")
            .navigationTitle("Поиск по PDF")
            .toolbar { Button("Закрыть") { dismiss() } }
            .task(id: query) {
                let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
                results = []
                guard needle.count >= 2 else { searching = false; return }
                searching = true
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                let ticket = LocalPDFSearchTicket()
                let found = await withTaskCancellationHandler(operation: {
                    await StorageIO.run(on: .global(qos: .userInitiated)) {
                    guard let doc = PDFDocument(url: url) else { return [LocalPDFHit]() }
                    var hits = [LocalPDFHit]()
                    for i in 0..<doc.pageCount {
                        guard hits.count < 250, !ticket.cancelled else { break }
                        autoreleasepool {
                            guard let text = doc.page(at: i)?.string else { return }
                            let ns = text as NSString
                            var offset = 0
                            while offset < ns.length && hits.count < 250 && !ticket.cancelled {
                                let range = ns.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: NSRange(location: offset, length: ns.length - offset))
                                guard range.location != NSNotFound else { break }
                                let begin = max(0, range.location - 30)
                                let end = min(ns.length, NSMaxRange(range) + 60)
                                hits.append(LocalPDFHit(id: hits.count, page: i, location: range.location, length: range.length,
                                                       snippet: ns.substring(with: NSRange(location: begin, length: end - begin)).replacingOccurrences(of: "\n", with: " ")))
                                offset = NSMaxRange(range)
                            }
                        }
                    }
                        return hits
                    }
                }, onCancel: { ticket.cancel() })
                guard !Task.isCancelled else { return }
                results = found; searching = false
            }
        }
    }
}

private struct LocalNativePDF: UIViewRepresentable {
    let url: URL
    @Binding var page: Int
    let scrolling: Bool
    let spread: Bool
    let rtl: Bool
    let fit: String
    let crop: String
    let margin: Double
    let crops: [Int: CGRect]
    let selection: LocalPDFHit?
    let jumpID: UUID

    final class Coordinator: NSObject {
        var parent: LocalNativePDF
        var doc: PDFDocument?
        var original = [Int: CGRect]()
        var applied = [Int: CGRect]()
        var config = ""
        var jump: UUID?
        var suppress = false
        var pageController: Bool?
        init(_ value: LocalNativePDF) { parent = value }
        @objc func changed(_ note: Notification) {
            guard !suppress, let view = note.object as? PDFView,
                  let pdfPage = view.currentPage, let doc else { return }
            let index = doc.index(for: pdfPage)
            guard (0..<doc.pageCount).contains(index) else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, !self.suppress,
                      let active = view.currentPage, self.doc?.index(for: active) == index else { return }
                if self.parent.page != index { self.parent.page = index }
            }
        }
        deinit { NotificationCenter.default.removeObserver(self) }
    }

    final class NativeView: PDFView {
        var fitMode = "width"
        var previousSize = CGSize.zero
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != previousSize, bounds.width > 0 else { return }
            previousSize = bounds.size
            fitDocument()
        }
        func fitDocument() {
            guard bounds.width > 0, let p = currentPage else { return }
            let fitPage = scaleFactorForSizeToFit
            let row = rowSize(for: p)
            guard fitPage.isFinite, fitPage > 0, row.width > 0 else { return }
            let fitWidth = max(0.05, (bounds.width - 12) / row.width)
            let desired = fitMode == "width" ? fitWidth : fitPage
            autoScales = false
            minScaleFactor = min(fitPage, desired) * 0.7
            maxScaleFactor = max(fitPage, desired) * 6
            scaleFactor = desired
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> NativeView {
        let view = NativeView()
        view.backgroundColor = .systemBackground
        view.displayBox = .cropBox
        view.displaysPageBreaks = true
        let doc = PDFDocument(url: url)
        context.coordinator.doc = doc
        view.document = doc
        if doc == nil {
            let error = UILabel()
            error.text = "Не удалось открыть PDF"
            error.textColor = .secondaryLabel
            error.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(error)
            NSLayoutConstraint.activate([error.centerXAnchor.constraint(equalTo: view.centerXAnchor), error.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        }
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.changed(_:)), name: .PDFViewPageChanged, object: view)
        if let page = doc?.page(at: self.page) { view.go(to: page) }
        return view
    }
    func updateUIView(_ view: NativeView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let doc = c.doc, doc.pageCount > 0 else { return }
        let key = "\(scrolling)-\(spread)-\(rtl)-\(fit)-\(crop)-\(margin)"
        let changed = c.config != key
        let requested = min(doc.pageCount - 1, max(0, page))
        let explicit = c.jump != jumpID
        c.suppress = true
        defer { c.suppress = false }
        if changed {
            c.config = key
            view.fitMode = fit
            if c.pageController != !scrolling {
                view.usePageViewController(!scrolling, withViewOptions: nil)
                c.pageController = !scrolling
            }
            view.displayDirection = scrolling ? .vertical : .horizontal
            view.displayMode = scrolling ? .singlePageContinuous : (spread ? .twoUp : .singlePage)
            view.displaysRTL = rtl
            // Restore every previously altered CropBox before applying the new policy.
            for (i, box) in c.original { doc.page(at: i)?.setBounds(box, for: .cropBox) }
            c.applied = [:]
        }
        var relayout = changed
        var currentBoxChanged = false
        let nearby = max(0, requested - 4)...min(doc.pageCount - 1, requested + 6)
        for i in nearby {
            guard crop != "original", let p = doc.page(at: i) else { continue }
            let original = c.original[i] ?? p.bounds(for: .cropBox)
            c.original[i] = original
            let target: CGRect
            if crop == "auto" { target = crops[i] ?? original }
            else { target = original.insetBy(dx: original.width * CGFloat(margin / 100), dy: original.height * CGFloat(margin / 100)) }
            guard !target.isEmpty, c.applied[i] != target else { continue }
            c.applied[i] = target
            if p.bounds(for: .cropBox) != target {
                p.setBounds(target, for: .cropBox)
                relayout = true
                if i == requested { currentBoxChanged = true }
            }
        }
        if relayout { view.layoutDocumentView() }
        let current = view.currentPage.map { doc.index(for: $0) }
        if changed || explicit || (current != requested && !spread), let p = doc.page(at: requested) {
            view.go(to: p)
        }
        if changed || currentBoxChanged {
            view.fitDocument()
        }
        if explicit, let selection, selection.page == requested, let p = doc.page(at: requested),
           let text = p.string, selection.location >= 0, selection.length > 0,
           selection.location + selection.length <= min(p.numberOfCharacters, (text as NSString).length),
           let mark = p.selection(for: NSRange(location: selection.location, length: selection.length)) {
            view.setCurrentSelection(mark, animate: true)
            view.go(to: mark)
        }
        c.jump = jumpID
    }
}

/// Conservative, symmetric ink bounds retain images and avoid coordinate errors
/// on scanned or rotated documents. Only white-margin pages qualify.
enum LocalPDFCrop {
    static func measure(url: URL, indices: [Int]) -> [Int: CGRect] {
        guard let doc = PDFDocument(url: url) else { return [:] }
        var result = [Int: CGRect]()
        for index in indices {
            guard let page = doc.page(at: index) else { continue }
            result[index] = autoreleasepool { box(page) }
        }
        return result
    }
    private static func box(_ page: PDFPage) -> CGRect {
        let original = page.bounds(for: .cropBox)
        guard page.rotation == 0, original.width > 0, original.height > 0 else { return original }
        let scale = min(360 / original.width, 460 / original.height)
        guard let image = page.thumbnail(of: CGSize(width: original.width * scale, height: original.height * scale), for: .cropBox).cgImage else { return original }
        let w = image.width, h = image.height
        guard w > 10, h > 10, w <= 1500, h <= 1500 else { return original }
        var bytes = [UInt8](repeating: 255, count: w * h * 4)
        let bounds = bytes.withUnsafeMutableBytes { raw -> CGRect? in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.setFillColor(UIColor.white.cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
            guard let data = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            var left = w, right = -1, top = h, bottom = -1
            for y in 0..<h {
                for x in 0..<w {
                    let offset = (y * w + x) * 4
                    if min(data[offset], min(data[offset+1], data[offset+2])) < 232 {
                        left = min(left, x); right = max(right, x)
                        top = min(top, y); bottom = max(bottom, y)
                    }
                }
            }
            guard right >= left, bottom >= top else { return nil }
            return LocalPDFCropPolicy.fractions(width: w, height: h, left: left, right: right, top: top, bottom: bottom)
        }
        guard let bounds else { return original }
        return original.insetBy(dx: original.width * bounds.width, dy: original.height * bounds.height)
    }
}
