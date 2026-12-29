import SwiftUI

struct LocalReader: View {
    let book: LocalVolume
    @ObservedObject private var library = LocalBooks.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var outline = false
    @State private var writing = false
    @State private var note = ""
    @State private var jump = UUID()
    @State private var slider: Double?
    @State private var zoom: Int?
    @AppStorage("local.reader.size") private var fontSize = 19.0
    private var state: LocalReading { library.state(book) }
    private var page: Int { state.page }
    private var step: Int { state.spread && state.mode != "scroll" && book.kind != .text ? 2 : 1 }
    private var binding: Binding<Int> {
        Binding(get: { page / step }, set: { go($0 * step) })
    }

    private func go(_ index: Int, scroll: Bool = true) {
        guard (0..<book.pages).contains(index) else { return }
        library.edit(book) { $0.page = index }
        if scroll && state.mode == "scroll" { jump = UUID() }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack {
                    Button { turn(-1) } label: { Image(systemName: state.rtl ? "chevron.right" : "chevron.left").frame(width: 44, height: 44) }
                        .disabled(page < step).accessibilityLabel("Назад")
                    if book.pages > 1 {
                        Slider(value: Binding(get: { slider ?? Double(page) }, set: { slider = $0 }),
                               in: 0...Double(book.pages - 1), step: 1, onEditingChanged: { moving in
                            if !moving, let value = slider { go(Int(value)); slider = nil }
                        }).accessibilityLabel("Страница")
                    }
                    Text("\(Int(slider ?? Double(page)) + 1) / \(book.pages)").font(.caption.monospacedDigit())
                    Button { turn(1) } label: { Image(systemName: state.rtl ? "chevron.left" : "chevron.right").frame(width: 44, height: 44) }
                        .disabled((page / step + 1) * step >= book.pages).accessibilityLabel("Вперёд")
                }.padding(.horizontal, 6).background(.ultraThinMaterial)
            }
            .navigationTitle(state.title ?? book.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Закрыть")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { outline = true } label: { Image(systemName: "list.bullet") }.accessibilityLabel("Содержание и заметки")
                    Button {
                        let p = page
                        library.edit(book) {
                            if !$0.bookmarks.insert(p).inserted { $0.bookmarks.remove(p) }
                        }
                    } label: { Image(systemName: state.bookmarks.contains(page) ? "bookmark.fill" : "bookmark") }
                    .accessibilityLabel(state.bookmarks.contains(page) ? "Удалить закладку" : "Добавить закладку")
                    options
                }
            }
            .sheet(isPresented: $outline) { contents }
            .sheet(isPresented: $writing) {
                NavigationStack {
                    TextEditor(text: $note).padding().navigationTitle("Заметка · \(page + 1)")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { writing = false } }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Готово") {
                                    let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
                                    let p = page
                                    library.edit(book) { $0.notes[p] = text.isEmpty ? nil : text }
                                    writing = false
                                }
                            }
                        }
                }
            }
            .fullScreenCover(isPresented: Binding(get: { zoom != nil }, set: { if !$0 { zoom = nil } })) {
                if let p = zoom {
                    ZStack(alignment: .topTrailing) {
                        Color.black.ignoresSafeArea()
                        LocalPage(book: book, index: p, zoomable: true)
                        Button { zoom = nil } label: { Image(systemName: "xmark.circle.fill").font(.title).padding() }
                            .foregroundStyle(.white).accessibilityLabel("Закрыть")
                    }
                }
            }
            .onAppear { library.edit(book) { $0.opened = Date() } }
        }.tint(Theme.accent)
    }

    private func turn(_ direction: Int) { go((page / step + direction) * step) }

    @ViewBuilder private var content: some View {
        if state.mode == "scroll" {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<book.pages, id: \.self) { i in
                            item(i, continuous: true).id(i)
                                .background(GeometryReader { proxy in
                                    Color.clear.preference(key: LocalBounds.self, value: [i: proxy.frame(in: .named("reading"))])
                                })
                        }
                    }
                }
                .coordinateSpace(name: "reading")
                .onPreferenceChange(LocalBounds.self) { bounds in
                    if let p = bounds.first(where: { $0.value.minY <= 4 && $0.value.maxY > 4 })?.key, p != page {
                        go(p, scroll: false)
                    }
                }
                .onAppear { reader.scrollTo(page, anchor: .top) }
                .onChange(of: jump) { _ in reader.scrollTo(page, anchor: .top) }
            }
        } else if state.mode == "book" && !reduceMotion {
            BookPager(count: (book.pages + step - 1) / step, current: binding,
                      backColor: .systemBackground, rtl: state.rtl) { i in AnyView(spread(i)) }
                .id("\(step)-\(state.rtl)-\(fontSize)")
        } else {
            spread(page / step).id(page / step)
                .transition(.opacity).contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { v in
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    let delta = (v.translation.width < 0) != state.rtl ? 1 : -1
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { turn(delta) }
                })
        }
    }

    private func spread(_ index: Int) -> some View {
        let start = index * step
        let ids = Array(start..<min(start + step, book.pages))
        return HStack(spacing: 2) {
            ForEach(state.rtl ? Array(ids.reversed()) : ids, id: \.self) { i in
                item(i, continuous: false).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder private func item(_ i: Int, continuous: Bool) -> some View {
        if book.kind == .text && book.illustrations?.contains(i) != true {
            let text = LocalTextPage(url: book.pageURL(i), size: fontSize)
            if continuous { text } else { ScrollView { text } }
        } else {
            LocalPage(book: book, index: i).onTapGesture { zoom = i }
                .accessibilityLabel("Страница \(i + 1)").accessibilityHint("Увеличить")
        }
    }

    private var options: some View {
        Menu {
            Button { note = state.notes[page] ?? ""; writing = true } label: {
                Label(state.notes[page] == nil ? "Добавить заметку" : "Изменить заметку", systemImage: "square.and.pencil")
            }
            Picker("Листание", selection: Binding(get: { state.mode }, set: { value in library.edit(book) { $0.mode = value } })) {
                Text("По страницам").tag("pages")
                Text("Лента").tag("scroll")
                if !reduceMotion { Text("Как в книге").tag("book") }
            }
            if book.kind != .text {
                Toggle("Справа налево", isOn: Binding(get: { state.rtl }, set: { v in library.edit(book) { $0.rtl = v } }))
                if state.mode != "scroll" {
                    Toggle("Развороты", isOn: Binding(get: { state.spread }, set: { v in library.edit(book) { $0.spread = v } }))
                }
            } else {
                Picker("Размер текста", selection: $fontSize) {
                    ForEach([16,19,22,26,32], id: \.self) { n in Text("\(n)").tag(Double(n)) }
                }
            }
        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Настройки чтения")
    }

    private var contents: some View {
        NavigationStack {
            List {
                Section("Закладки и заметки") {
                    let marks = state.bookmarks.union(state.notes.keys).sorted()
                    if marks.isEmpty { Text("Здесь появятся отмеченные страницы").foregroundStyle(.secondary) }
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
                    ForEach(book.chapters.indices, id: \.self) { n in
                        Button(book.chapters[n].title) { go(book.chapters[n].page); outline = false }
                    }
                }
            }.navigationTitle("По книге").toolbar { Button("Готово") { outline = false } }
        }
    }
}

private struct LocalBounds: PreferenceKey {
    static var defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct LocalTextPage: View {
    let url: URL
    let size: Double
    @State private var text = ""
    var body: some View {
        Text(text).font(.system(size: size, design: .serif)).lineSpacing(6)
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding()
            .task(id: url) {
                text = await StorageIO.run(on: LocalDecoder.renderQueue) {
                    (try? String(contentsOf: url, encoding: .utf8)) ?? "Не удалось открыть текст"
                }
            }
    }
}

private struct LocalPage: View {
    let book: LocalVolume
    let index: Int
    var zoomable = false
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        Group {
            if let image {
                if zoomable { LocalZoom(image: image) }
                else { Image(uiImage: image).resizable().scaledToFit() }
            } else if failed { Text("Не удалось открыть страницу \(index + 1)").padding() }
            else { ProgressView().frame(maxWidth: .infinity, minHeight: 320) }
        }
        .task(id: index) {
            let result = await StorageIO.run(on: LocalDecoder.renderQueue) {
                autoreleasepool { LocalDecoder.page(book, index) }
            }
            guard !Task.isCancelled else { return }
            image = result
            failed = result == nil
        }
        .onDisappear { image = nil }
    }
}

private struct LocalZoom: UIViewRepresentable {
    let image: UIImage
    final class Coordinator: NSObject, UIScrollViewDelegate {
        let view = UIImageView()
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { view }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        let view = context.coordinator.view
        view.contentMode = .scaleAspectFit
        view.image = image
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.frame = scroll.bounds
        scroll.addSubview(view)
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 6
        return scroll
    }
    func updateUIView(_ uiView: UIScrollView, context: Context) {}
}
