import Foundation

@main struct SettingsLayoutTests {
    static func main() {
        precondition(SettingsPlatform.all.map(\.id) == ["anime", "ranobe", "manga", "hentai"])
        precondition(SettingsPlatform.swipe(x: 8, y: 1, width: 320, rtl: false) == nil)
        precondition(SettingsPlatform.swipe(x: 70, y: 90, width: 320, rtl: false) == nil)
        precondition(SettingsPlatform.swipe(x: 65, y: 4, width: 320, rtl: false) == 1)
        precondition(SettingsPlatform.swipe(x: 165, y: 4, width: 320, rtl: true) == -2)
        precondition(SettingsPlatform.swipe(x: -70, y: 4, width: 320, rtl: false) == -1)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 86400 * 10 + 60)
        func status(_ date: Date?, _ failure: Bool = false, _ pending: Bool = false,
                    _ external: Bool = false) -> SettingsBackupStatus {
            SettingsBackupStatus.resolve(date: date, failed: failure, pending: pending,
                                         external: external, now: now, calendar: calendar)
        }
        precondition(status(nil) == .missing)
        precondition(status(now) == .today)
        precondition(status(now.addingTimeInterval(-120)) == .yesterday)
        precondition(status(.distantPast) == .dated(.distantPast))
        precondition(status(now, false, false, true) == .external)
        precondition(status(now, false, true, true) == .pending)
        precondition(status(now, true, true, true) == .failed)
        precondition(SettingsPlatform.defaultAccentHex("ranobe") == "E5BC80")
        precondition(SettingsPlatform.accentHex(for: "manga", current: "manga", currentHex: "123456", savedHex: "654321") == "123456")
        precondition(SettingsPlatform.accentHex(for: "ranobe", current: "manga", currentHex: "123456", savedHex: "ABCDEF") == "ABCDEF")
        precondition(SettingsPlatform.accentHex(for: "ranobe", current: "manga", currentHex: "123456", savedHex: nil) == "E5BC80")
        precondition(SettingsGroup.group(for: .reader) == .media)
        precondition(SettingsGroup.group(for: .ecosystem) == .ecosystem)
        precondition(SettingsCategory.reader.title(platform: "ranobe") == "Читалка ранобэ")
        precondition(SettingsShortcut.results("размер шрифта", platform: "ranobe") == [.fontSize])
        precondition(SettingsShortcut.results("межстрочный интервал", platform: "ranobe") == [.lineGap])
        precondition(SettingsShortcut.results("шрифт", platform: "manga").isEmpty)
        precondition(SettingsShortcut.results("листание", platform: "anime").isEmpty)
        precondition(SettingsShortcut.results("листание", platform: "manga") == [.pageAnimation])
        precondition(SettingsCategory.results("размер шрифта", platform: "ranobe") == [.reader])
        precondition(!SettingsCategory.results("тап по краям", platform: "ranobe").contains(.reader))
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
        precondition(SettingsCategory.results("Telegram", platform: "anime") == [.ecosystem])
        precondition(SettingsCategory.results("Yume Sync", platform: "manga") == [.ecosystem])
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
                    precondition(rows.contains(.backup) && rows.contains(.privacy) && rows.contains(.ecosystem))
                }
            }
        }
        print("Settings categories and platform coverage passed")
    }
}
