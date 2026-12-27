import SwiftUI

@MainActor
final class PrivacyStore: ObservableObject {
    static let shared = PrivacyStore()
    private static let key = "set.privacy.v1"
    @Published private(set) var rules: PrivacyRules

    private init() {
        rules = UserDefaults.standard.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode(PrivacyRules.self, from: $0)
        } ?? PrivacyRules()
    }

    func update(_ change: (inout PrivacyRules) -> Void) {
        var next = rules
        change(&next)
        guard next != rules, let data = try? JSONEncoder().encode(next) else { return }
        let refresh = next.enabled != rules.enabled
        UserDefaults.standard.set(data, forKey: Self.key)
        rules = next
        if refresh { WidgetBridge.shared.refresh(force: true) }
    }

    func visible(_ items: [Anime], site: LibSite) -> [Anime] {
        guard rules.enabled, !rules.titles.isEmpty else { return items }
        return items.filter { !rules.hidden($0.id, site: site.key) }
    }
}

struct PrivacyTitleAction: View {
    @ObservedObject private var store = PrivacyStore.shared
    let anime: Anime
    let site: LibSite
    var body: some View {
        let key = site.key + ":" + String(anime.id)
        let selected = store.rules.titles[key] != nil
        Button {
            store.update { rules in
                rules.titles[key] = selected ? nil : site.title + " · " + anime.displayTitle
            }
        } label: {
            Label(selected ? "Убрать из скрытых" : "Скрывать в режиме приватности",
                  systemImage: selected ? "eye" : "eye.slash")
        }
    }
}

struct PrivacyPanel: View {
    @ObservedObject private var store = PrivacyStore.shared
    @ObservedObject private var widgets = WidgetBridge.shared
    private let sections = [("history", "Продолжить и недавние в профиле"),
                            ("updates", "Обновления библиотеки"),
                            ("recommendations", "Рекомендации"),
                            ("releases", "Календарь релизов"),
                            ("friends", "Друзья в профиле"),
                            ("favorites", "Любимые в профиле"),
                            ("activity", "Календарь активности")]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Режим приватности", isOn: Binding(get: { store.rules.enabled }, set: { value in
                store.update { $0.enabled = value }
            }))
            Text("Удерживай обложку в карточке тайтла или запись в избранном. При включении выбранные тайтлы скрываются в ленте, избранном, профиле, каталоге и общем поиске. Виджеты приостановлены. При скрытии тайтлов также скрываются рекомендации и календарь релизов.")
                .font(.footnote).foregroundStyle(.secondary)
            Text("Это фильтр на устройстве. Загрузки, ссылки, другие экраны и данные на сайте остаются доступны. Отключение сохраняет выбор.")
                .font(.footnote).foregroundStyle(.secondary)
            if store.rules.enabled, let warning = widgets.warning { Text(warning).font(.footnote) }
            DisclosureGroup("Скрытые тайтлы (\(store.rules.titles.count))") {
                ForEach(store.rules.titles.keys.sorted(), id: \.self) { key in
                    Button {
                        store.update { $0.titles[key] = nil }
                    } label: {
                        Label(store.rules.titles[key] ?? key, systemImage: "eye")
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }.accessibilityHint("Убрать из скрытых")
                }
            }
            Text("Скрывать разделы").font(.headline)
            ForEach(sections, id: \.0) { item in
                Toggle(item.1, isOn: Binding(get: { store.rules.sections.contains(item.0) }, set: { value in
                    store.update { rules in
                        if value { rules.sections.insert(item.0) } else { rules.sections.remove(item.0) }
                    }
                }))
            }
        }.padding(16).background(Theme.card, in: RoundedRectangle(cornerRadius: 20))
    }
}
