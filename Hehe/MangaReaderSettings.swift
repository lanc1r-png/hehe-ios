import SwiftUI

/// The settings screen edits the reader's existing bindings. Native controls
/// live on short themed detail screens; visual tiles are original Yume diagrams.
struct MangaReaderSettings: View {
    @Binding var titleMode: String
    @Binding var defaultMode: String
    @Binding var own: Bool
    @Binding var anim: String
    @Binding var autoBG: Bool
    @Binding var autoNext: Bool
    @Binding var speed: Double
    @Binding var dim: Double
    @Binding var warm: Double
    @Binding var gray: Bool
    @Binding var options: MangaReaderOptions
    let detected: String
    let resetTitle: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @AppStorage("set.theme") private var theme = "system"
    @State private var confirmReset = false

    private var mode: ReaderSettingsMode {
        ReaderSettingsPresentation.mode(own: own, title: titleMode, global: defaultMode)
    }

    private var strip: Bool {
        ReaderSettingsPresentation.isStrip(mode: mode, detectedStrip: detected == "лента")
    }

    private var scheme: ColorScheme? {
        theme == "light" ? .light : (theme == "dark" ? .dark : nil)
    }

    private func select(_ action: () -> Void) {
        if !reduceMotion { Haptics.select() }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18), action)
    }

    private func chooseMode(_ value: ReaderSettingsMode) {
        guard mode != value else { return }
        select {
            let result = ReaderSettingsPresentation.selecting(value, own: own, global: defaultMode)
            titleMode = result.title
            if !own { defaultMode = result.global }
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.headline.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 3)
    }

    private func icon(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }

    private func rowLabel(_ title: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            icon(symbol, color)
            Text(title).font(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func divider() -> some View {
        Divider().padding(.leading, 46).accessibilityHidden(true)
    }

    private func toggle(_ title: String, _ symbol: String, _ color: Color, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { rowLabel(title, symbol, color) }
            .tint(Theme.accent)
            .frame(minHeight: 52)
            .padding(.vertical, 4)
    }

    private func picker<C: View>(_ title: String, _ symbol: String, _ color: Color,
                                 _ value: Binding<String>, @ViewBuilder choices: () -> C) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            rowLabel(title, symbol, color)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Picker(title, selection: value, content: choices)
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minHeight: 44)
                .accessibilityLabel(title)
        }
        .frame(minHeight: 52)
        .padding(.vertical, 4)
    }

    private func range(_ title: String, _ symbol: String, _ color: Color,
                       _ value: Binding<Double>, bounds: ClosedRange<Double>, step: Double,
                       formatted: String) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 1) {
            layout {
                rowLabel(title, symbol, color)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(formatted).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .accessibilityHidden(true)
            Slider(value: value, in: bounds, step: step)
                .tint(Theme.accent)
                .frame(minHeight: 44)
                .accessibilityLabel(title)
                .accessibilityValue(formatted)
        }
        .padding(.vertical, 8)
    }

    private func selectionMark(_ selected: Bool) -> some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.body.weight(.medium))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .accessibilityHidden(true)
    }

    private func tileBackground(_ selected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return shape.fill(Color(uiColor: .secondarySystemGroupedBackground))
            .overlay {
                if selected { shape.fill(Theme.accent.opacity(0.12)) }
            }
            .overlay {
                shape.strokeBorder(selected ? Theme.accent : Color.primary.opacity(contrast == .increased ? 0.28 : 0.08),
                                   lineWidth: selected ? 2 : 1)
            }
            .allowsHitTesting(false)
    }

    private func scopeTile(_ title: String, symbol: String, individual: Bool) -> some View {
        let selected = own == individual
        return Button {
            guard !selected else { return }
            select { own = individual }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.body.weight(.medium))
                    .foregroundStyle(selected ? Theme.accent : .secondary)
                Text(title).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                selectionMark(selected)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(tileBackground(selected))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var scopeSection: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Область применения")
            layout {
                scopeTile("Для всех", symbol: "square.stack", individual: false)
                scopeTile("Для тайтла", symbol: "book.closed", individual: true)
            }
            note(own ? "Изменения только для этого произведения." : "Общие настройки для тайтлов без индивидуальных параметров.")
        }
    }

    private func choiceTile(_ title: String, detail: String, preview: ReaderChoicePreview.Kind,
                            selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack(alignment: .topTrailing) {
                    ReaderChoicePreview(kind: preview)
                    selectionMark(selected).padding(5)
                }
                Text(title).font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(9)
            .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? 132 : 174,
                   alignment: .topLeading)
            .background(tileBackground(selected))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var tileLayout: AnyLayout {
        // At larger text sizes preserve the complete labels, never shrink text.
        dynamicTypeSize >= .xLarge
            ? AnyLayout(VStackLayout(spacing: 9))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
    }

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Режим чтения")
            tileLayout {
                choiceTile("Авто", detail: "По типу тайтла", preview: .auto,
                           selected: mode == .auto) { chooseMode(.auto) }
                choiceTile("Страницы", detail: "Свайп по листам", preview: .pages,
                           selected: mode == .pages) { chooseMode(.pages) }
                choiceTile("Лента", detail: "Вертикально", preview: .scroll,
                           selected: mode == .scroll) { chooseMode(.scroll) }
            }
            note(mode == .auto ? "Автоматически определено: \(detected)." :
                    (strip ? "Непрерывная вертикальная лента." : "Постраничное чтение с выбранным направлением."))
        }
    }

    private func chooseAnimation(_ value: ReaderSettingsAnimation) {
        guard anim != value.rawValue else { return }
        select { anim = value.rawValue }
    }

    private var animationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Анимация перелистывания")
            tileLayout {
                choiceTile("Сдвиг", detail: "Листы движутся", preview: .slide,
                           selected: anim == ReaderSettingsAnimation.slide.rawValue) { chooseAnimation(.slide) }
                choiceTile("Плавно", detail: "Мягкая смена", preview: .fade,
                           selected: anim == ReaderSettingsAnimation.fade.rawValue) { chooseAnimation(.fade) }
                choiceTile("Как в книге", detail: "Загиб страницы", preview: .book,
                           selected: anim == ReaderSettingsAnimation.book.rawValue) { chooseAnimation(.book) }
            }
            if reduceMotion { note("При уменьшении движения анимации ограничиваются системой читалки.") }
        }
    }

    private func metadata(_ section: ReaderSettingsSection) -> (title: String, symbol: String, color: Color, summary: String) {
        switch section {
        case .image:
            return ("Изображение", "photo.on.rectangle", .blue,
                    strip ? "Ширина \(Int(options.stripWidth))% · фон и фильтры" : "Масштаб · обрезка · развороты")
        case .gestures:
            return ("Жесты", "hand.tap.fill", .orange,
                    strip ? "Увеличение и двойное касание" : (options.rtl ? "Справа налево · зоны касания" : "Слева направо · зоны касания"))
        case .screen:
            return ("Экран", "iphone", .indigo,
                    options.immersive ? "Полноэкранный режим" : "Ориентация · дисплей · прогресс")
        case .automaticReading:
            return ("Автоматическое чтение", "play.circle.fill", .green,
                    "\(Int(speed)) pt/с · бесшовные главы")
        case .performance:
            return ("Производительность", "bolt.fill", .teal, prefetchTitle)
        }
    }

    private var prefetchTitle: String {
        switch options.prefetch {
        case "off": return "Предзагрузка выключена"
        case "light": return "Минимальная предзагрузка"
        case "extended": return "Расширенная предзагрузка"
        default: return "Сбалансированная предзагрузка"
        }
    }

    private var navigationSections: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Параметры чтения")
            card {
                let sections = ReaderSettingsSection.visible(strip: strip)
                ForEach(sections, id: \.self) { section in
                    let info = metadata(section)
                    NavigationLink(value: section) {
                        HStack(spacing: 12) {
                            icon(info.symbol, info.color)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(info.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                                Text(info.summary).font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if section != sections.last { divider() }
                }
            }
        }
    }

    private func visionBinding(_ key: WritableKeyPath<MangaReaderOptions, Bool?>) -> Binding<Bool> {
        Binding(get: { options[keyPath: key] ?? true }, set: { options[keyPath: key] = $0 })
    }

    private var visionContent: some View {
        scrollContent {
            card {
                toggle("Инструменты Reader Vision", "sparkles", .purple, visionBinding(\.visionTools))
                divider()
                Group {
                    toggle("Умная лупа", "magnifyingglass", .blue, visionBinding(\.visionMagnifier))
                    divider()
                    toggle("Панельное чтение", "rectangle.split.2x2", .indigo, visionBinding(\.visionPanels))
                    divider()
                    toggle("Smart Bubble 2.0", "text.bubble", .orange, visionBinding(\.visionBubbles))
                    divider()
                    toggle("Навигатор страниц", "square.grid.3x3", .teal, visionBinding(\.visionNavigator))
                }.disabled(!options.visionEnabled)
            }
            note("Включённые инструменты находятся в одной кнопке Reader Vision в нижней панели. Если выключить все, кнопка исчезнет. Распознавание выполняется на устройстве только при открытии инструмента.")
        }
        .navigationTitle("Reader Vision")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var visionSection: some View {
        card {
            NavigationLink {
                visionContent
            } label: {
                HStack(spacing: 12) {
                    icon("sparkles", .purple)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Reader Vision").font(.body.weight(.medium)).foregroundStyle(.primary)
                        Text(options.hasVisionTools ? "Лупа · кадры · облачка · страницы" : "Инструменты выключены")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.frame(minHeight: 58).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private var rootContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            scopeSection
            modeSection
            if !strip { animationSection }
            navigationSections
            visionSection
            card {
                rowLabel("Закладки и сохранение страницы", "bookmark", .purple)
                    .frame(minHeight: 52)
                note("Кнопка загрузки в нижней панели сохраняет текущую страницу в исходном качестве в Фото. Для разворота можно выбрать страницу.")
                    .padding(.bottom, 12)
                if own {
                    divider()
                    Button(role: .destructive) { confirmReset = true } label: {
                        Label("Сбросить настройки тайтла", systemImage: "arrow.counterclockwise")
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    }
                }
            }
        }
    }

    private var imageContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Полотно")
            card {
                if strip {
                    range("Ширина изображения", "arrow.left.and.right", .blue, $options.stripWidth,
                          bounds: 50...100, step: 5, formatted: "\(Int(options.stripWidth))%")
                    divider()
                    range("Отступ между страницами", "rectangle.compress.vertical", .teal, $options.stripGap,
                          bounds: 0...24, step: 2, formatted: "\(Int(options.stripGap)) pt")
                } else {
                    picker("Масштаб", "arrow.up.left.and.arrow.down.right", .blue, $options.fit) {
                        Text("По экрану").tag("screen")
                        Text("По ширине").tag("width")
                        Text("По высоте").tag("height")
                        Text("1:1 (изображение)").tag("original")
                    }
                    divider()
                    toggle("Умная обрезка полей", "crop", .teal, $options.crop)
                    divider()
                    toggle("Две страницы", "book.fill", .indigo,
                           Binding(get: { options.spreadsEnabled }, set: { options.doublePages = $0 }))
                }
            }
            if !strip { note("Обрезка не меняет исходный файл. Широкие страницы могут показываться отдельно.") }
            sectionTitle("Освещение и цвет")
            card {
                toggle("Адаптивный фон", "rectangle.inset.filled", .teal, $autoBG)
                divider()
                range("Затемнение", "moon.fill", .indigo, $dim,
                      bounds: 0...0.7, step: 0.01, formatted: "\(Int(dim * 100))%")
                divider()
                range("Тёплый свет", "sun.horizon.fill", .orange, $warm,
                      bounds: 0...0.5, step: 0.01, formatted: "\(Int(warm * 200))%")
                divider()
                toggle("Чёрно-белый режим", "circle.lefthalf.filled", .gray, $gray)
            }
        }
    }

    private var gestureContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !strip {
                sectionTitle("Перелистывание")
                card {
                    picker("Направление", "arrow.left.arrow.right", .blue, $options.direction) {
                        Text("Слева направо").tag("ltr")
                        Text("Справа налево").tag("rtl")
                    }
                    divider()
                    picker("Зоны касания", "hand.tap.fill", .orange, $options.tapMode) {
                        Text("По краям").tag("edges")
                        Text("Широкие зоны").tag("wide")
                        Text("Только меню").tag("center")
                    }
                    ReaderTapZonePreview(options: options).padding(.bottom, 14)
                }
                note("Центр открывает меню, края листают в выбранном направлении. Щипок всегда доступен.")
            }
            sectionTitle("Увеличение")
            card {
                if strip {
                    toggle("Увеличение внутри ленты", "arrow.up.left.and.arrow.down.right", .blue,
                           Binding(get: { options.inlineZoomEnabled }, set: { options.inlineStripZoom = $0 }))
                    divider()
                }
                toggle("Двойное касание", "plus.magnifyingglass", .purple, $options.doubleTap)
                if options.doubleTap {
                    divider()
                    range("Приближение", "magnifyingglass", .purple, $options.doubleTapScale,
                          bounds: 1.5...4, step: 0.1, formatted: String(format: "%.1f×", options.doubleTapScale))
                }
            }
            if strip {
                note(options.inlineZoomEnabled ? "Щипок или двойное касание меняет масштаб ленты. При увеличении можно двигать изображение по горизонтали." : "Двойное касание открывает увеличение страницы отдельно, не сдвигая ленту.")
            }
        }
    }

    private var screenContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                picker("Ориентация", "iphone", .indigo, $options.orientation) {
                    Text("Авто").tag("auto")
                    Text("Вертикально").tag("portrait")
                    Text("Горизонтально").tag("landscape")
                }
                divider()
                toggle("Не выключать экран", "sun.max.fill", .orange, $options.keepAwake)
                divider()
                toggle("Полноэкранный режим", "rectangle.expand.vertical", .blue, $options.immersive)
                divider()
                toggle("Счётчик страниц при скрытом меню", "textformat.123", .teal, $options.showProgress)
            }
            note("Полноэкранный режим скрывает строку состояния вместе с меню. Счётчик оставляет небольшую капсулу с номером страницы внизу экрана.")
        }
    }

    private var autoContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("Автопрокрутка")
            card {
                range("Скорость", "speedometer", .green, $speed,
                      bounds: 15...240, step: 5, formatted: "\(Int(speed)) pt/с")
                divider()
                toggle("Следующая глава автоматически", "forward.end.fill", .blue, $autoNext)
            }
            note("Запуск — кнопкой внизу читалки. Касание останавливает прокрутку.")
            sectionTitle("Переход между главами")
            card {
                toggle("Бесшовные главы", "arrow.down.to.line", .teal,
                       Binding(get: { options.seamlessEnabled }, set: { options.seamlessChapters = $0 }))
            }
            note("Соседние главы образуют одну непрерывную ленту, когда доступны.")
        }
    }

    private var performanceContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            card {
                picker("Предзагрузка", "arrow.down.circle.fill", .teal, $options.prefetch) {
                    Text("Выключена").tag("off")
                    Text("Минимальная").tag("light")
                    Text("Сбалансированная").tag("balanced")
                    Text("Расширенная").tag("extended")
                }
                divider()
                VStack(alignment: .leading, spacing: 10) {
                    Text(prefetchTitle).font(.subheadline.weight(.semibold))
                    Text(prefetchExplanation).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.vertical, 12)
            }
            note("Читалка адаптирует предзагрузку к доступной памяти, энергосбережению и температуре устройства. Скачанные главы остаются доступны офлайн.")
        }
    }

    private var prefetchExplanation: String {
        switch options.prefetch {
        case "off": return "Страницы запрашиваются по мере чтения, без дополнительной спекулятивной загрузки."
        case "light": return "Небольшое окно предзагрузки: меньше дополнительных запросов и расхода ресурсов."
        case "extended": return "Больше страниц заранее сохраняется на диске. Это может увеличить сетевой трафик; окно декодированных изображений остаётся ограниченным."
        default: return "Подготавливает соседние страницы и ограниченное окно на диске. Подходит для большинства подключений."
        }
    }

    private func scrollContent<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ScrollView {
            content()
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 30)
                .frame(maxWidth: 650)
                .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }

    private func detail(_ section: ReaderSettingsSection) -> some View {
        scrollContent {
            switch section {
            case .image: imageContent
            case .gestures: gestureContent
            case .screen: screenContent
            case .automaticReading: autoContent
            case .performance: performanceContent
            }
        }
        .navigationTitle(metadata(section).title)
        .navigationBarTitleDisplayMode(.inline)
    }

    var body: some View {
        NavigationStack {
            scrollContent { rootContent }
                .navigationTitle("Настройки чтения")
                .navigationBarTitleDisplayMode(.inline)
                .navigationDestination(for: ReaderSettingsSection.self) { detail($0) }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: {
                            Image(systemName: "checkmark").frame(minWidth: 44, minHeight: 44)
                        }
                        .accessibilityLabel("Готово")
                    }
                }
                .confirmationDialog("Вернуть общие настройки?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Сбросить", role: .destructive, action: resetTitle)
                    Button("Отмена", role: .cancel) {}
                }
        }
        .tint(Theme.accent)
        .preferredColorScheme(scheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

/// Small explanatory schematics, not an imitation of the real pager or a
/// screenshot from another reader. The actual three animations are untouched.
private struct ReaderChoicePreview: View {
    enum Kind { case auto, pages, scroll, slide, fade, book }
    let kind: Kind

    private func page(_ width: CGFloat, _ height: CGFloat, secondary: Bool = false) -> some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.accent.opacity(secondary ? 0.13 : 0.40))
            HStack(spacing: 3) {
                RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.14))
                RoundedRectangle(cornerRadius: 2).fill(Theme.accent.opacity(0.20))
            }
            RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.10))
        }
        .padding(4)
        .frame(width: width, height: height)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.22), lineWidth: 1))
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.045))
            switch kind {
            case .auto:
                HStack(spacing: 4) {
                    page(25, 50)
                    Image(systemName: "sparkles").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                    VStack(spacing: 2) { page(17, 26); page(17, 17) }
                }
            case .pages:
                HStack(spacing: 5) {
                    page(35, 57)
                    Image(systemName: "arrow.left.and.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                }
            case .scroll:
                HStack(spacing: 5) {
                    VStack(spacing: 3) { page(28, 33); page(28, 22) }
                    Image(systemName: "arrow.down").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
                }
            case .slide:
                HStack(spacing: 3) {
                    page(24, 48, secondary: true)
                    Image(systemName: "arrow.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                    page(24, 48)
                }
            case .fade:
                ZStack {
                    page(34, 52, secondary: true).opacity(0.45).offset(x: -10, y: -3)
                    page(34, 52).opacity(0.82).offset(x: 10, y: 3)
                }
            case .book:
                ZStack(alignment: .bottomTrailing) {
                    page(39, 57)
                    Path { p in
                        p.move(to: .zero)
                        p.addQuadCurve(to: CGPoint(x: 17, y: 17), control: CGPoint(x: 15, y: 2))
                        p.addLine(to: CGPoint(x: 0, y: 17))
                        p.closeSubpath()
                    }
                    .fill(Theme.accent.opacity(0.85))
                    .frame(width: 17, height: 17)
                }
            }
        }
        .frame(height: 80)
        .accessibilityHidden(true)
    }
}

/// Widths and physical arrows follow the active tap policy, including RTL.
private struct ReaderTapZonePreview: View {
    let options: MangaReaderOptions

    private func area(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(.title3.weight(.medium))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(tint.opacity(0.16))
    }

    var body: some View {
        let zones = ReaderSettingsPresentation.tapZones(options: options)
        VStack(spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    if zones.edge > 0 {
                        area(zones.left < 0 ? "chevron.backward" : "chevron.forward", tint: Theme.accent)
                            .frame(width: geo.size.width * zones.edge)
                    }
                    area("line.3.horizontal", tint: .gray)
                    if zones.edge > 0 {
                        area(zones.right < 0 ? "chevron.backward" : "chevron.forward", tint: Theme.accent)
                            .frame(width: geo.size.width * zones.edge)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12)))
            }
            .frame(height: 62)
            .accessibilityHidden(true)
            Text(zones.edge == 0 ? "Вся область — меню" :
                    (options.rtl ? "Слева — следующая · центр — меню · справа — предыдущая" :
                        "Слева — предыдущая · центр — меню · справа — следующая"))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
