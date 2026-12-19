import SwiftUI

/// Native grouped settings: only relevant mode-specific controls are shown.
/// Liquid Glass remains on navigation; content uses the system's adaptive Form.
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
    @AppStorage("set.theme") private var theme = "system"
    @State private var confirmReset = false

    private var modeBinding: Binding<String> {
        Binding(get: { own ? titleMode : defaultMode }, set: { v in
            titleMode = v
            if !own { defaultMode = v }
        })
    }

    private var strip: Bool {
        let v = own ? titleMode : defaultMode
        return v == "scroll" || (v == "auto" && detected == "лента")
    }

    private var scheme: ColorScheme? {
        theme == "light" ? .light : (theme == "dark" ? .dark : nil)
    }

    private func setting(_ text: String, _ symbol: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol).foregroundStyle(.secondary)
                .font(.body.weight(.medium))
        }
    }

    private func range(_ title: String, _ symbol: String, _ value: Binding<Double>,
                       bounds: ClosedRange<Double>, step: Double, formatted: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                setting(title, symbol)
                Spacer()
                Text(formatted).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: bounds, step: step)
                .accessibilityLabel(title)
                .accessibilityValue(formatted)
        }
        .padding(.vertical, 4)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Область настроек", selection: $own) {
                        Text("Для всех").tag(false)
                        Text("Для тайтла").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.vertical, 4)
                } footer: {
                    Text(own ? "Настройки только для этого произведения." : "Общие настройки для тайтлов без индивидуальных параметров.")
                }

                Section {
                    Picker(selection: modeBinding) {
                        Text("Авто").tag("auto")
                        Text("Страницы").tag("pages")
                        Text("Лента").tag("scroll")
                    } label: { setting("Режим чтения", "book") }
                    if strip {
                        range("Ширина изображения", "arrow.left.and.right", $options.stripWidth,
                              bounds: 50...100, step: 5, formatted: "\(Int(options.stripWidth))%")
                        range("Отступ между страницами", "rectangle.compress.vertical", $options.stripGap,
                              bounds: 0...24, step: 2, formatted: "\(Int(options.stripGap)) pt")
                    } else {
                        Picker(selection: $options.direction) {
                            Text("Слева направо").tag("ltr")
                            Text("Справа налево").tag("rtl")
                        } label: { setting("Направление", "arrow.left.arrow.right") }
                        Picker(selection: $anim) {
                            Text("Сдвиг").tag("slide")
                            Text("Плавно").tag("fade")
                            Text("Как в книге").tag("book")
                        } label: { setting("Листание", "book.pages") }
                        Picker(selection: $options.fit) {
                            Text("По экрану").tag("screen")
                            Text("По ширине").tag("width")
                            Text("По высоте").tag("height")
                            Text("1:1 (изображение)").tag("original")
                        } label: { setting("Масштаб", "arrow.up.left.and.arrow.down.right") }
                        Toggle(isOn: $options.crop) { setting("Умная обрезка полей", "crop") }
                    }
                    if strip {
                        Toggle(isOn: Binding(get: { options.seamlessEnabled }, set: { options.seamlessChapters = $0 })) {
                            setting("Бесшовные главы", "arrow.down.to.line")
                        }
                    } else {
                        Toggle(isOn: Binding(get: { options.spreadsEnabled }, set: { options.doublePages = $0 })) {
                            setting("Две страницы", "book")
                        }
                    }
                } header: {
                    Text("Чтение")
                } footer: {
                    Text(strip ? "Непрерывная вертикальная лента. В авто-режиме: \(detected)." :
                         "Авто определяет тип произведения: \(detected). Обрезка не меняет исходный файл.")
                }

                if !strip {
                    Section {
                        Picker(selection: $options.tapMode) {
                            Text("По краям").tag("edges")
                            Text("Широкие зоны").tag("wide")
                            Text("Только меню").tag("center")
                        } label: { setting("Зоны касания", "hand.tap") }
                        Toggle(isOn: $options.doubleTap) { setting("Двойное касание", "plus.magnifyingglass") }
                        if options.doubleTap {
                            range("Приближение", "magnifyingglass", $options.doubleTapScale,
                                  bounds: 1.5...4, step: 0.1, formatted: String(format: "%.1f×", options.doubleTapScale))
                        }
                    } header: { Text("Жесты") }
                    footer: { Text("Центр открывает меню, края листают в выбранном направлении. Щипок всегда доступен.") }
                } else {
                    Section {
                        Toggle(isOn: Binding(get: { options.inlineZoomEnabled }, set: { options.inlineStripZoom = $0 })) {
                            setting("Увеличение внутри ленты", "arrow.up.left.and.arrow.down.right")
                        }
                        Toggle(isOn: $options.doubleTap) { setting("Двойное касание", "plus.magnifyingglass") }
                        if options.doubleTap {
                            range("Приближение", "magnifyingglass", $options.doubleTapScale,
                                  bounds: 1.5...4, step: 0.1, formatted: String(format: "%.1f×", options.doubleTapScale))
                        }
                    } header: { Text("Жесты") }
                    footer: { Text(options.inlineZoomEnabled ? "Щипок или двойное касание меняет масштаб ленты. При увеличении можно двигать изображение по горизонтали." : "Двойное касание открывает увеличение страницы отдельно, не сдвигая ленту.") }
                    Section {
                        range("Скорость", "speedometer", $speed, bounds: 15...240, step: 5, formatted: "\(Int(speed)) pt/с")
                        Toggle(isOn: $autoNext) { setting("Следующая глава автоматически", "forward.end") }
                    } header: { Text("Автопрокрутка") }
                    footer: { Text("Запуск — кнопкой внизу читалки. Касание останавливает прокрутку.") }
                }

                Section {
                    Picker(selection: $options.orientation) {
                        Text("Авто").tag("auto")
                        Text("Вертикально").tag("portrait")
                        Text("Горизонтально").tag("landscape")
                    } label: { setting("Ориентация", "iphone.gen3") }
                    Toggle(isOn: $options.keepAwake) { setting("Не выключать экран", "sun.max") }
                    Toggle(isOn: $options.immersive) { setting("Полноэкранный режим", "rectangle.expand.vertical") }
                    Toggle(isOn: $options.showProgress) { setting("Индикатор при скрытом меню", "chart.bar.xaxis") }
                } header: { Text("Экран") }
                footer: { Text("Полноэкранный режим скрывает системную строку состояния вместе с меню.") }

                Section {
                    range("Затемнение", "moon", $dim, bounds: 0...0.7, step: 0.01, formatted: "\(Int(dim * 100))%")
                    range("Тёплый свет", "sun.horizon", $warm, bounds: 0...0.5, step: 0.01, formatted: "\(Int(warm * 200))%")
                    Toggle(isOn: $gray) { setting("Чёрно-белый режим", "circle.lefthalf.filled") }
                    Toggle(isOn: $autoBG) { setting("Адаптивный фон", "rectangle.inset.filled") }
                } header: { Text("Изображение") }

                Section {
                    Picker(selection: $options.prefetch) {
                        Text("Выключена").tag("off")
                        Text("Минимальная").tag("light")
                        Text("Сбалансированная").tag("balanced")
                        Text("Расширенная").tag("extended")
                    } label: { setting("Предзагрузка", "arrow.down.circle") }
                } header: { Text("Загрузка") }
                footer: { Text("Расширенный режим подготавливает больше страниц на диске, а не в оперативной памяти. Скачанные главы доступны офлайн.") }

                Section {
                    if own {
                        Button(role: .destructive) { confirmReset = true } label: {
                            setting("Сбросить настройки тайтла", "arrow.counterclockwise")
                        }
                    }
                    LabeledContent("Закладки и Live Text", value: "В панели читалки")
                } footer: {
                    Text("Live Text открывает отдельный экран текущей страницы для выделения, копирования и системного перевода текста; наличие перевода зависит от языка и устройства.")
                }
            }
            .formStyle(.grouped)
            .tint(Theme.accent)
            .navigationTitle("Настройки чтения")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "checkmark") }
                        .accessibilityLabel("Готово")
                }
            }
            .confirmationDialog("Вернуть общие настройки?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Сбросить", role: .destructive, action: resetTitle)
                Button("Отмена", role: .cancel) {}
            }
        }
        .preferredColorScheme(scheme)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}
