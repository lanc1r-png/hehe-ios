import SwiftUI
import UniformTypeIdentifiers
import PhotosUI

struct LocalShelf: View {
    private enum Sort: String, CaseIterable {
        case added = "Сначала новые", opened = "Недавно читали", title = "По названию", size = "По размеру"
    }
    @ObservedObject private var library = LocalBooks.shared
    @Environment(\.dynamicTypeSize) private var type
    @State private var reader: LocalVolume?
    @State private var editing: LocalVolume?
    @State private var removing: LocalVolume?
    @State private var artwork: LocalVolume?
    @State private var photo: PhotosPickerItem?
    @State private var showingPhotos = false
    @State private var savingPhoto = false
    @State private var pickFolder = false
    @State private var importing = false
    @State private var query = ""
    @State private var collection = ""
    @State private var sort: Sort = .added

    private var collections: [String] {
        Set(library.states.values.map(\.collection).filter { !$0.isEmpty }).sorted(by: LocalFiles.ordered)
    }
    private func title(_ book: LocalVolume) -> String { library.state(book).title ?? book.title }
    private func author(_ book: LocalVolume) -> String { library.state(book).author ?? book.author }
    private var books: [LocalVolume] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.volumes.filter { b in
            let group = library.state(b).collection
            return (collection.isEmpty || collection == group) &&
                (term.isEmpty || [title(b),author(b),group,b.format].contains { $0.localizedStandardContains(term) })
        }.sorted { a, b in
            switch sort {
            case .added: break
            case .opened:
                let x = library.state(a).opened ?? .distantPast
                let y = library.state(b).opened ?? .distantPast
                if x != y { return x > y }
            case .title: return LocalFiles.ordered(title(a), title(b))
            case .size: if a.bytes != b.bytes { return a.bytes > b.bytes }
            }
            return a.added > b.added
        }
    }

    var body: some View {
        shelf
            .background(AppBackground())
            .navigationTitle("Офлайн-библиотека")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu { importActions } label: { Image(systemName: "plus") }
                        .accessibilityLabel("Импортировать").disabled(library.busy)
                }
            }
            .searchable(text: $query, prompt: "Название, автор или формат")
            .task { await library.load() }
            .onChange(of: collections) { names in
                if !names.contains(collection) { collection = "" }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: pickFolder ? [.folder] : [.data],
                          allowsMultipleSelection: !pickFolder) { result in
                do {
                    let urls = try result.get()
                    query = ""
                    collection = ""
                    sort = .added
                    library.add(urls)
                } catch {
                    if (error as NSError).code != NSUserCancelledError { library.issue = error.localizedDescription }
                }
            }
            .photosPicker(isPresented: $showingPhotos, selection: $photo, matching: .images)
            .onChange(of: photo) { item in
                guard let item, let book = artwork else { return }
                savingPhoto = true
                Task {
                    defer { photo = nil; artwork = nil; savingPhoto = false }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else { throw LocalIssue.invalid }
                        await library.replaceCover(data, for: book)
                    } catch { library.issue = "Не удалось загрузить фото. " + error.localizedDescription }
                }
            }
            .sheet(item: $editing) { book in
                LocalMetadataEditor(book: book, state: library.state(book), collections: collections)
            }
            .fullScreenCover(item: $reader) { LocalReader(book: $0) }
            .confirmationDialog("Удалить из «Моих файлов»?", isPresented: Binding(get: { removing != nil },
                set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { book in
                Button("Удалить копию", role: .destructive) { Task { await library.remove(book) } }
                Button("Отмена", role: .cancel) {}
            } message: { book in
                Text("«\(title(book))», обложка, заметки и прогресс будут удалены из Yume. Исходный файл останется на месте.")
            }
            .alert("Мои файлы", isPresented: Binding(get: { library.issue != nil }, set: { if !$0 { library.issue = nil } })) {
                Button("Понятно") { library.issue = nil }
            } message: { Text(library.issue ?? "") }
            .tint(Theme.accent)
    }

    private var shelf: some View {
        let items = books
        return ScrollView {
            VStack(spacing: 18) {
                if library.busy || savingPhoto {
                    HStack {
                        ProgressView()
                        Text(savingPhoto ? "Сохраняю обложку…" : library.activity).font(.subheadline).lineLimit(2)
                        Spacer()
                        if library.busy {
                            Button { library.stopAfterCurrent() } label: {
                                Image(systemName: "xmark").frame(width: 44, height: 44)
                            }.accessibilityLabel("Остановить после текущего файла")
                        }
                    }.padding(12).yumePanel()
                }
                if library.volumes.isEmpty && !library.busy {
                    welcome
                } else {
                    filters(items)
                    if items.isEmpty && !library.busy {
                        Text("Совпадений нет").foregroundStyle(.secondary)
                        Button("Сбросить фильтры") { collection = ""; query = "" }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: type.isAccessibilitySize ? 240 : 135), spacing: 16,
                                                alignment: .top)], spacing: 22) {
                        ForEach(items) { book in tile(book) }
                    }
                    if !items.isEmpty {
                        Text("Удерживай обложку, чтобы заменить её или изменить сведения о книге.")
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                }
            }
            .padding(.horizontal, YumeDesign.gutter).padding(.vertical, 12).padding(.bottom, 80)
        }
    }

    private func filters(_ items: [LocalVolume]) -> some View {
        HStack {
            Menu {
                Picker("Коллекция", selection: $collection) {
                    Text("Все книги").tag("")
                    ForEach(collections, id: \.self) { Text($0).tag($0) }
                }
                if collections.isEmpty { Text("Создай коллекцию через «Изменить сведения»") }
            } label: {
                HStack(spacing: 6) {
                    Text(collection.isEmpty ? "Все книги" : collection).font(.headline).lineLimit(1)
                    Text("\(items.count)").foregroundStyle(.secondary).monospacedDigit()
                    Image(systemName: "chevron.down").font(.caption.bold())
                }.frame(minHeight: 44)
            }.foregroundStyle(.primary)
            Spacer()
            Menu {
                Picker("Порядок", selection: $sort) {
                    ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: { Image(systemName: "arrow.up.arrow.down").yumeCircleControl() }
            .accessibilityLabel("Сортировка").accessibilityValue(sort.rawValue)
        }
    }

    private var welcome: some View {
        VStack(spacing: 18) {
            ZStack {
                ForEach(-1...1, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.accent.opacity(i == 0 ? 0.9 : 0.22).gradient)
                        .frame(width: 65, height: 88)
                        .overlay { if i == 0 { Image(systemName: "book.fill").font(.title).foregroundStyle(.white) } }
                        .rotationEffect(.degrees(Double(i) * 15)).offset(x: CGFloat(i * 35), y: i == 0 ? -6 : 5)
                        .zIndex(i == 0 ? 1 : 0)
                }
            }.frame(height: 110).accessibilityHidden(true)
            Text("Своя полка").font(.title2.bold())
            Text("Добавь мангу, ранобэ или книгу из «Файлов». Копия останется в Yume, и её можно будет читать без сети.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button { pick(false) } label: {
                Label("Выбрать файлы", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 32)
            }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
            Button { pick(true) } label: {
                Label("Папка со страницами", systemImage: "folder").frame(minHeight: 44)
            }
            Text("PDF, EPUB, FB2, TXT, HTML, MOBI, AZW3, DjVu, CBZ, ZIP, CBR, RAR, CB7, 7Z и изображения без защиты.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Text("Файлы и заметки хранятся на этом iPhone. Сохрани оригиналы отдельно.")
                .font(.footnote).multilineTextAlignment(.center)
        }.padding(20).yumePanel()
    }

    private func pick(_ folder: Bool) {
        Haptics.tap()
        pickFolder = folder
        importing = true
    }

    @ViewBuilder private var importActions: some View {
        Button { pick(false) } label: { Label("Книги и архивы", systemImage: "doc.badge.plus") }
        Button { pick(true) } label: { Label("Папка со страницами", systemImage: "folder.badge.plus") }
    }

    private func tile(_ book: LocalVolume) -> some View {
        let state = library.state(book)
        let badge = book.format == "folder" ? "ПАПКА" : book.format.uppercased()
        return VStack(alignment: .leading, spacing: 6) {
            Button { Haptics.tap(); reader = book } label: {
                LocalArtwork(book: book, name: title(book), custom: state.customCover,
                             revision: library.artworkVersion[book.id])
                    .overlay(alignment: .topLeading) {
                        Text(badge).font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.black.opacity(0.68), in: Capsule()).padding(8)
                    }
                    .overlay(alignment: .bottom) {
                        if state.opened != nil {
                            ProgressView(value: Double(state.page + 1), total: Double(book.pages))
                                .tint(Theme.accent).background(.black.opacity(0.65)).padding(8)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Читать «\(title(book))», \(badge)")
            .contextMenu { actions(book) }
            HStack(alignment: .top, spacing: 0) {
                Button { reader = book } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title(book)).font(.subheadline.bold()).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        if !author(book).isEmpty { Text(author(book)).font(.caption).lineLimit(1).foregroundStyle(.secondary) }
                        Text(state.opened == nil ? fmtBytes(book.bytes) : "\(state.page + 1) из \(book.pages)")
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }.buttonStyle(.plain)
                Menu { actions(book) } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Действия с книгой «\(title(book))»")
            }
        }
    }

    @ViewBuilder private func actions(_ book: LocalVolume) -> some View {
        Button { artwork = book; showingPhotos = true } label: {
            Label("Выбрать обложку из Фото", systemImage: "photo.on.rectangle")
        }.disabled(savingPhoto)
        if library.state(book).customCover {
            Button { Task { await library.replaceCover(nil, for: book) } } label: {
                Label("Вернуть исходную обложку", systemImage: "arrow.uturn.backward")
            }.disabled(savingPhoto)
        }
        Button { editing = book } label: { Label("Изменить сведения", systemImage: "pencil") }
        Button(role: .destructive) { removing = book } label: { Label("Удалить из Yume", systemImage: "trash") }
    }
}

private struct LocalArtwork: View {
    let book: LocalVolume
    let name: String
    let custom: Bool
    let revision: UUID?
    @State private var image: UIImage?
    private static let queue = DispatchQueue(label: "yume.local.covers", qos: .userInitiated)
    var body: some View {
        let file = book.folder.appendingPathComponent(custom ? "custom.jpg" : "cover.jpg")
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        shape.fill(Theme.accent.opacity(0.18).gradient)
            .aspectRatio(0.7, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: book.kind == .text ? "text.book.closed.fill" : "books.vertical.fill")
                                .font(.largeTitle).foregroundStyle(Theme.accent)
                            Text(name).font(.system(.headline, design: .serif)).multilineTextAlignment(.center).lineLimit(4)
                        }.padding(12).frame(width: geo.size.width, height: geo.size.height)
                    }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.17), radius: 5, y: 3)
            .task(id: file.path + (revision?.uuidString ?? "")) {
                let result = await StorageIO.run(on: Self.queue) { LocalDecoder.thumbnail(file, side: 540) }
                guard !Task.isCancelled else { return }
                image = result
            }
    }
}

private struct LocalMetadataEditor: View {
    @Environment(\.dismiss) private var dismiss
    let book: LocalVolume
    let collections: [String]
    @State private var title: String
    @State private var author: String
    @State private var group: String
    init(book: LocalVolume, state: LocalReading, collections: [String]) {
        self.book = book
        self.collections = collections
        _title = State(initialValue: state.title ?? book.title)
        _author = State(initialValue: state.author ?? book.author)
        _group = State(initialValue: state.collection)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Книга") {
                    TextField("Название", text: $title)
                    TextField("Автор", text: $author)
                }
                Section("Коллекция") {
                    TextField("Например, «Пять невест»", text: $group)
                    if !collections.isEmpty {
                        Picker("Выбрать", selection: $group) {
                            Text("Без коллекции").tag("")
                            ForEach(collections, id: \.self) { Text($0).tag($0) }
                            if !group.isEmpty && !collections.contains(group) { Text(group).tag(group) }
                        }
                    }
                }
                Section {
                    LabeledContent("Формат", value: book.format == "folder" ? "Папка" : book.format.uppercased())
                    LabeledContent("Страниц", value: String(book.pages))
                    LabeledContent("Размер", value: fmtBytes(book.bytes))
                } footer: { Text("Изменения сохраняются только в Yume на этом iPhone.") }
            }
            .navigationTitle("Сведения").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        LocalBooks.shared.edit(book) { state in
                            state.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
                            state.author = author.trimmingCharacters(in: .whitespacesAndNewlines)
                            state.collection = group.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        dismiss()
                    }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
