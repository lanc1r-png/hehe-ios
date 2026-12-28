import Foundation

@main
struct LibraryCollectionPolicyTests {
    static func main() throws {
        var rule = LibraryRule()
        rule.genre = "Фэнтези"
        rule.yearFrom = 2015
        rule.yearTo = 2026
        rule.personalTag = "Любимое"
        rule.status = "active"
        rule.minimumRating = 8
        var item = LibraryFacts(title: "Название", genres: ["Темное фэнтези"], personalTags: ["Любимое"], status: "active", year: 2020, rating: 9)
        precondition(rule.matches(item))
        item.year = nil
        precondition(!rule.matches(item))
        item.year = 2020; item.rating = nil
        precondition(!rule.matches(item))
        item.rating = 10
        rule.offlineOnly = true
        precondition(!rule.matches(item))
        item.offline = true
        precondition(rule.matches(item))
        let now = Date()
        item.lastOpened = now.addingTimeInterval(-31 * 86400)
        precondition(LibraryPreset.resume.matches(item, now: now))
        item.readingProgress = 0.9
        precondition(LibraryPreset.nearEnd.matches(item))
        precondition(LibraryPreset.offline.matches(item))
        item.status = "planned"
        precondition(LibraryPreset.planned.matches(item))
        precondition(!LibraryPreset.resume.matches(item, now: now))
        item.status = "done"
        precondition(LibraryPreset.finished.matches(item))
        precondition(!LibraryPreset.nearEnd.matches(item))
        item.status = nil
        precondition(LibraryPreset.resume.matches(item, now: now))
        item.readingProgress = nil
        precondition(!LibraryPreset.nearEnd.matches(item))
        precondition(LibrarySnapshot.key(site: "manga", title: 1) != LibrarySnapshot.key(site: "anime", title: 1))
        precondition(LibraryCollectionPolicy.normalizedTags(" A, a, Б, ,") == ["A", "Б"])
        let collection = LibraryCollection(site: "manga", name: "Фэнтези", rule: rule, members: [1,2])
        let snapshot = LibrarySnapshot(collections: [collection])
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: JSONEncoder().encode(snapshot))
        precondition(decoded == snapshot)
        print("Library collection policy tests passed")
    }
}
