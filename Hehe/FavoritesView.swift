import SwiftUI
import Combine

struct FavoritesView: View {
    @ObservedObject private var privacy = PrivacyStore.shared
    @ObservedObject private var favorites: FavoritesStore = FavoritesStore.current
    @ObservedObject private var meta = FavMetaStore.shared
    @ObservedObject private var history: HistoryStore = HistoryStore.current
    @ObservedObject private var readStore = ReadStore.shared
    @AppStorage("fav.sort") private var sortRaw = FavSort.added.rawValue
    @AppStorage("set.favorites.list") private var listMode = false
    @State private var query = ""
    @State private var showCollections = false
    @State private var showBulk = false
    @State private var personalAnime: Anime?
    @State private var savedFilter: LibraryCollection?
    @ObservedObject private var library = LibraryCollectionsStore.shared
    private let librarySite = LibSite.current
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var filter: ListStatus?
    /// Своя папка сайта («Любимые»…) — вместо статуса
    @State private var folderFilter: Int?
    @ObservedObject private var siteFolders = SiteFolders.shared
    @ObservedObject private var favRouter = AppRouter.shared
    @ObservedObject private var folderStyles = FolderStyles.shared
    @State private var continueAnime: Anime?
    @State private var pushContinue = false
    @State private var refreshing = false
    @State private var showNew = false
    @State private var renaming: ListStatus?
    @State private var renameText = ""
    @State private var namesTick = 0
    private let book = LibSite.current.isBook
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: YumeDesign.catalogMinimum(accessibility: dynamicTypeSize.isAccessibilitySize)), spacing: YumeDesign.gridGap, alignment: .top)]
    }

    private var sort: FavSort { FavSort(rawValue: sortRaw) ?? .added }

    private var libraryItems: [Anime] { privacy.visible(favorites.items, site: librarySite) }
    private var visibleHistory: [HistoryItem] {
        guard privacy.rules.enabled else { return history.items }
        return history.items.filter { !privacy.rules.hidden($0.id, site: librarySite.key) }
    }

    private func filteredItems(historyByID: [Int: HistoryItem]) -> [Anime] {
        var list = libraryItems
        if let f = filter { list = list.filter { meta.status($0) == f } }
        if let fid = folderFilter, let folder = siteFolders.current.first(where: { $0.id == fid }) {
            let ids = Set(folder.ids)
            list = list.filter { ids.contains($0.id) }
        }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty {
            list = list.filter { a in
                a.displayTitle.localizedStandardContains(term) ||
                ([a.name, a.engName].compactMap { $0 } + (a.otherNames ?? [])).contains { $0.localizedStandardContains(term) } ||
                library.personal(a.id, site: librarySite).tags.contains { $0.localizedStandardContains(term) }
            }
        }
        switch sort {
        case .added:
            break
        case .updated:
            return ScreenProjections.descending(list) { meta.updateDate($0) ?? Date.distantPast }
        case .opened:
            return ScreenProjections.descending(list) { historyByID[$0.id]?.updated ?? Date.distantPast }
        case .title:
            list.sort { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        case .rating:
            return ScreenProjections.descending(list) { Double($0.rateAvg ?? "") ?? 0 }
        case .personalRating:
            return ScreenProjections.descending(list) { library.personal($0.id, site: librarySite).rating ?? 0 }
        }
        return list
    }

    private func chip(_ title: String, _ count: Int, _ on: Bool, dot: Color? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // цветная точка статуса
                if let dot {
                    Circle().fill(on ? Theme.onAccent : dot).frame(width: 8, height: 8)
                }
                Text("\(title) \(count)")
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(on ? Theme.accent : Theme.chip, in: Capsule())
            .foregroundStyle(on ? Theme.onAccent : Color.primary)
            .frame(minHeight: YumeDesign.control)
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var chips: some View {
        let counts = ScreenProjections.counts(libraryItems) { meta.status($0) }
        let have = favorites.membership.value.subtracting(privacy.rules.hiddenIDs(site: librarySite.key))
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Все", libraryItems.count, filter == nil && folderFilter == nil) { filter = nil; folderFilter = nil }
                // пустые списки не показываем (кроме выбранного)
                ForEach(ListStatus.allCases.filter { st in filter == st || counts[st] != nil }, id: \.self) { st in
                    chip(st.title(book: book), counts[st] ?? 0, filter == st, dot: st.color) {
                        filter = st
                        folderFilter = nil
                    }
                    .contextMenu {
                        Button {
                            renameText = st.title(book: book)
                            renaming = st
                        } label: { Label("Переименовать", systemImage: "pencil") }
                        if FavNames.get(st, book: book) != nil {
                            Button {
                                FavNames.set(st, book: book, nil)
                                namesTick += 1
                            } label: { Label("Вернуть название", systemImage: "arrow.uturn.backward") }
                        }
                    }
                }
                // свои папки с сайта — после статусов
                ForEach(siteFolders.current.filter { !$0.ids.isEmpty || folderFilter == $0.id }) { f in
                    chip(f.name, f.ids.filter { have.contains($0) }.count, folderFilter == f.id,
                         dot: folderStyles.style(f.id)?.color ?? (f.name.lowercased().contains("любим") ? Color(red: 1, green: 0.42, blue: 0.62) : Theme.accent)) {
                        folderFilter = f.id
                        filter = nil
                    }
                }
            }
            .padding(.horizontal, 14)
        }
    }

    /// Пришли из профиля по нажатию на плитку списка
    private func applyPending() {
        if favRouter.pendingFavStatus != nil || favRouter.pendingFavFolder != nil {
            showCollections = false
            filter = favRouter.pendingFavStatus
            folderFilter = favRouter.pendingFavFolder
            favRouter.pendingFavStatus = nil
            favRouter.pendingFavFolder = nil
        }
    }

    private func refresh(force: Bool) async {
        refreshing = true
        defer { refreshing = false }
        let site = librarySite
        let session = AuthStore.shared.sessionStamp
        await SiteListSync.syncIfDue(force: force, site: site)
        guard !Task.isCancelled, AuthStore.shared.matches(session) else { return }
        await FavUpdater.refresh(FavoritesStore.store(for: site).items, force: force, site: site, session: session)
    }

    private func position(_ anime: Anime, last: HistoryItem?) -> LibraryPosition {
        if book {
            let chapter = readStore.lastChapter(anime.readKey) ?? last?.episodeID
            let title = chapter == last?.episodeID ? last?.episodeTitle : nil
            return .reading(ReadPosStore.shared.get(anime.readKey), chapter: chapter, title: title)
        }
        let watch = last.flatMap { ProgressStore.shared.get($0.episodeID) }
        return .watching(title: last?.episodeTitle, position: watch?.position, duration: watch?.duration)
    }

    private func started(_ anime: Anime, last: HistoryItem?) -> Bool {
        last != nil || (book && readStore.lastChapter(anime.readKey) != nil)
    }

    private var updatesLink: some View {
        let count = meta.totalNew(libraryItems)
        return Button { showNew = true } label: {
            HStack(spacing: 10) {
                Image(systemName: count > 0 ? "bell.badge.fill" : "bell").foregroundStyle(Theme.accent)
                Text(book ? "Новые главы" : "Новые серии").font(.headline)
                Spacer()
                if count > 0 { Text("Тайтлов: \(count)").font(.subheadline.monospacedDigit()) }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).frame(minHeight: 48).yumePanel()
        }.buttonStyle(.pressable).padding(.horizontal, YumeDesign.gutter)
    }

    private func headerButton(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.headline)
            .yumeCircleControl()
    }

    /// Шапка как в «Каталоге»: заголовок слева, кнопки на той же строке
    private var header: some View {
        return HStack(spacing: YumeDesign.rowGap) {
            Text("Избранное").font(.largeTitle.bold())
            Spacer()
            Menu {
                Picker("Сортировка", selection: $sortRaw) {
                    ForEach(FavSort.allCases, id: \.rawValue) { o in
                        Text(o.title).tag(o.rawValue)
                    }
                }
                if folderFilter == nil && !showCollections {
                    Button {
                        var rule = LibraryRule()
                        rule.query = query
                        rule.status = filter?.rawValue ?? ""
                        savedFilter = LibraryCollection(site: librarySite.key, name: "", rule: rule)
                    } label: { Label("Сохранить текущий фильтр", systemImage: "bookmark") }
                }
            } label: { headerButton("arrow.up.arrow.down") }
            .accessibilityLabel("Сортировка и фильтры")
        }
        .padding(.horizontal, 14)
    }

    @ViewBuilder
    private var continueDestination: some View {
        if let a = continueAnime {
            if book {
                NovelDetailView(novel: Novel(a), autoContinue: true)
            } else {
                DetailView(anime: a, autoContinue: true)
            }
        }
    }

    private func favoriteRow(_ anime: Anime, last: HistoryItem?) -> some View {
        let saved = position(anime, last: last)
        return HStack(spacing: 12) {
            TitleLink(anime: anime) {
                HStack(spacing: 12) {
                    RemoteImage(url: anime.posterURL ?? anime.imageURL, maxPixel: 240)
                        .frame(width: 60, height: 90)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(anime.displayTitle).font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary).lineLimit(3)
                        if let status = meta.status(anime) {
                            Label(status.title(book: book), systemImage: status.badgeIcon(book: book))
                                .font(.caption.weight(.medium))
                        }
                        Text(saved.label ?? "Нет сохранённой позиции")
                            .font(.caption).foregroundStyle(.secondary)
                        if let rating = library.personal(anime.id, site: librarySite).rating {
                            Label("\(rating)/10", systemImage: "star.fill").font(.caption).foregroundStyle(Theme.accent)
                        }
                        if let progress = saved.fraction {
                            ProgressView(value: progress).tint(Theme.accent)
                        }
                        if meta.newCount(anime) > 0 {
                            Text("+\(meta.newCount(anime)) новых").font(.caption).foregroundStyle(Theme.accent)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }.buttonStyle(.plain)
            VStack(spacing: 4) {
                Menu {
                    ForEach(ListStatus.allCases, id: \.self) { st in
                        Button { meta.setStatus(anime, st); Haptics.select() } label: {
                            Label(st.title(book: book), systemImage: st.icon(book: book))
                        }
                    }
                    Button("Без статуса") { meta.setStatus(anime, nil) }
                } label: {
                    headerButton(meta.status(anime)?.badgeIcon(book: book) ?? "tag")
                }.accessibilityLabel("Статус произведения")
                if started(anime, last: last) {
                    Button {
                        continueAnime = anime
                        pushContinue = true
                        Haptics.tap()
                    } label: { headerButton(book ? "book.fill" : "play.fill") }
                    .accessibilityLabel(book ? "Продолжить чтение" : "Продолжить просмотр")
                }
            }
        }
    }

    var body: some View {
        let historyByID = ScreenProjections.firstByID(visibleHistory) { $0.anime.id }
        let visible = showCollections && !showBulk ? [] : filteredItems(historyByID: historyByID)
        return NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    header
                    OfflineLibraryShortcut(showWhenEmpty: true)
                    Picker("Раздел избранного", selection: $showCollections) {
                        Text("Библиотека").tag(false)
                        Text("Коллекции").tag(true)
                    }
                    .yumeAdaptivePicker()
                    .padding(.horizontal, 14)
                    if showCollections {
                        LibraryCollectionsPanel(site: librarySite, favorites: libraryItems, history: visibleHistory,
                                                meta: meta, read: readStore)
                    } else {
                    if !libraryItems.isEmpty {
                        if !privacy.rules.hides("updates") { updatesLink }
                        SearchBar(text: $query) {}.padding(.horizontal, 14)
                    }
                    if !libraryItems.isEmpty {
                        chips
                        HStack {
                            Text("\(visible.count) · " + sort.title).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button { showBulk = true } label: { headerButton("checklist") }
                                .accessibilityLabel("Выбрать произведения")
                                .disabled(visible.isEmpty)
                            Button { listMode.toggle(); Haptics.select() } label: {
                                headerButton(listMode ? "square.grid.2x2" : "list.bullet")
                            }
                            .accessibilityLabel(listMode ? "Показать сетку" : "Показать список")
                        }.padding(.horizontal, 14)
                    }
                    if let e = SiteListSync.lastError[LibSite.current.key], !refreshing {
                        Label("Списки с сайта не подтянулись: \(e). Потяни вниз, чтобы повторить.", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                            .font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 18)
                    }
                    if sort == .updated, !libraryItems.isEmpty,
                       libraryItems.allSatisfy({ meta.updateDate($0) == nil }) {
                        Text(refreshing ? "Проверяю обновления…"
                             : "Сайт не сообщил даты выхода: порядок по обновлению появится, когда приложение заметит новые серии или главы.")
                            .font(.caption2).foregroundStyle(.secondary)
                            .padding(.horizontal, 14)
                    }
                    if libraryItems.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "heart.slash").font(.largeTitle).foregroundStyle(.secondary)
                            Text("Пока пусто.\nОткройте тайтл и нажмите сердечко.")
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.top, 100)
                    } else if visible.isEmpty {
                        Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "В этом списке пока пусто.\nНажми значок ярлыка на обложке, чтобы задать статус." : "Ничего не найдено")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 60)
                    }
                    if listMode {
                        LazyVStack(spacing: 12) {
                            ForEach(visible) { anime in
                                favoriteRow(anime, last: historyByID[anime.id])
                                    .contextMenu {
                                    PrivacyTitleAction(anime: anime, site: librarySite)
                                    Button { personalAnime = anime } label: { Label("Личные данные и коллекции", systemImage: "tag") }
                                }
                            }
                        }.padding(.horizontal, 14)
                    } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(visible) { anime in
                            let saved = position(anime, last: historyByID[anime.id])
                            FavCard(anime: anime, status: meta.status(anime), book: book, newCount: meta.newCount(anime),
                                    subtitle: saved.label ?? "Нет сохранённой позиции", progress: saved.fraction,
                                    muted: filter != nil && filter == meta.status(anime),
                                    canContinue: started(anime, last: historyByID[anime.id]),
                                    onStatus: { st in
                                        meta.setStatus(anime, st)
                                        Haptics.select()
                                    },
                                    onContinue: {
                                        Haptics.tap()
                                        continueAnime = anime
                                        pushContinue = true
                                    })
                                .contextMenu {
                                    PrivacyTitleAction(anime: anime, site: librarySite)
                                    Button { personalAnime = anime } label: { Label("Личные данные и коллекции", systemImage: "tag") }
                                }
                        }
                    }
                    .padding(.horizontal, 14)
                    }
                    }
                    Color.clear.frame(height: 24)
                }
                .padding(.top, YumeDesign.tabTopGap)
            }
            .refreshable { await refresh(force: true) }
            .yumeTabEdges()
            .task { await refresh(force: false) }
            .onAppear { applyPending() }
            .onChange(of: favRouter.tab) { _ in applyPending() }
            .background(AppBackground())
            .alert("Название папки", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Название", text: $renameText)
                Button("Сохранить") {
                    if let st = renaming { FavNames.set(st, book: book, renameText); namesTick += 1 }
                    renaming = nil
                }
                Button("Отмена", role: .cancel) { renaming = nil }
            } message: {
                Text("Папка «\(renaming?.defaultTitle(book: book) ?? "")» будет называться так. Фильтр и статус не изменятся.")
            }
            .sheet(isPresented: $showBulk) { LibraryBulkView(items: visible, site: librarySite) }
            .sheet(item: $personalAnime) { anime in LibraryPersonalEditor(anime: anime, site: librarySite) }
            .sheet(item: $savedFilter) { value in LibraryCollectionEditor(collection: value, favorites: libraryItems, site: librarySite) }
            .id(namesTick)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Anime.self) { DetailView(anime: $0) }
            .navigationDestination(for: Novel.self) { NovelDetailView(novel: $0) }
            .navigationDestination(isPresented: $pushContinue) { continueDestination }
            .navigationDestination(isPresented: $showNew) { NewInFavoritesView() }
        }
    }
}
