import Foundation

@main struct SettingsLayoutTests {
    static func main() {
        precondition(SettingsPlatform.all.map(\.id) == ["anime", "ranobe", "manga", "hentai"])
        precondition(SettingsPlatform.swipe(x: 8, y: 1, width: 320, rtl: false) == nil)
        precondition(SettingsPlatform.swipe(x: 70, y: 90, width: 320, rtl: false) == nil)
        precondition(SettingsPlatform.swipe(x: 65, y: 4, width: 320, rtl: false) == 1)
        precondition(SettingsPlatform.swipe(x: 165, y: 4, width: 320, rtl: true) == -2)
        precondition(SettingsPlatform.swipe(x: -70, y: 4, width: 320, rtl: false) == -1)
        let sections = SettingsGroup.allCases
        precondition(SettingsUsage.chapters(1) == "1 глава")
        precondition(SettingsUsage.chapters(23) == "23 главы")
        precondition(SettingsUsage.chapters(111) == "111 глав")
        let usage = SettingsUsage(downloads: 50, covers: 20, pages: 25, backup: 5)
        precondition(usage.total == 100 && usage.cache == 45 && usage.fraction(0) == 0.5)
        precondition(SettingsUsage(downloads: 0, covers: 0, pages: 0, backup: 0).fraction(0) == 0)
        precondition(SettingsCategory.results("сеть", platform: "anime") == [.network])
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
