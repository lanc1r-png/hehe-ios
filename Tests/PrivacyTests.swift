import Foundation

@main struct PrivacyTests {
    static func main() throws {
        var rules = PrivacyRules()
        rules.titles["manga:7"] = "Example"
        rules.sections.insert("friends")
        precondition(!rules.hidden(7, site: "manga") && !rules.hides("friends"))
        precondition(rules.allowsWidgets(optedIn: true) && !rules.allowsWidgets(optedIn: false))
        rules.enabled = true
        precondition(!rules.allowsWidgets(optedIn: true))
        let restored = try JSONDecoder().decode(PrivacyRules.self, from: JSONEncoder().encode(rules))
        precondition(restored == rules && restored.hides("friends") && !restored.hides("history"))
        precondition(restored.hiddenIDs(site: "manga") == [7] && !restored.hidden(7, site: "anime"))
        precondition(SettingsCategory.results("WI‑FI", platform: "manga") == [.downloads])
        precondition(SettingsCategory.results("  КЭШ ", platform: "anime") == [.data])
        precondition(SettingsCategory.results("kodik", platform: "manga").isEmpty)
        precondition(SettingsCategory.results("листание", platform: "anime").isEmpty)
        precondition(SettingsCategory.results("листание", platform: "manga") == [.reader])
        precondition(SettingsCategory.results("файл копии", platform: "ranobe") == [.backup])
        print("Privacy and settings passed")
    }
}
