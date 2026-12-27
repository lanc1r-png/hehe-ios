import Foundation

@main struct SettingsLayoutTests {
    static func main() {
        let sections = SettingsGroup.allCases
        precondition(SettingsShortcut.results("Wi‑Fi", platform: "manga") == [.wifi])
        precondition(SettingsShortcut.results("вайфай", platform: "anime").isEmpty)
        precondition(SettingsShortcut.results("тап", platform: "ranobe").isEmpty)
        precondition(SettingsShortcut.results("KODIK", platform: "anime") == [.kodik])
        let all = sections.flatMap { $0.categories }
        precondition(Set(all) == Set(SettingsCategory.allCases))
        precondition(all.count == Set(all).count)
        precondition(Set(all.map { $0.symbol }).count == all.count)
        precondition(all.last == .developer)
        for platform in ["anime", "manga", "ranobe", "hentai"] {
            for query in ["", "КЭШ", "Wi-Fi", "листание", "Kodik", "резервная", "скрыть", "абракадабра"] {
                let matches = SettingsCategory.results(query, platform: platform)
                let rows = sections.flatMap { $0.rows(in: matches) }
                precondition(Set(rows) == Set(matches) && rows.count == matches.count)
                if query.isEmpty {
                    precondition(rows.contains(.player) == (platform == "anime"))
                    precondition(rows.contains(.reader) == (platform != "anime"))
                    precondition(rows.contains(.downloads) == (platform != "anime"))
                    precondition(rows.contains(.backup) && rows.contains(.privacy))
                }
            }
        }
        print("Settings categories and platform coverage passed")
    }
}
