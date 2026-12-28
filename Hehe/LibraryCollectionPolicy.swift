import Foundation

struct LibraryRule: Codable, Equatable {
    var query = ""
    var genre = ""
    var tag = ""
    var personalTag = ""
    var status = ""
    var yearFrom: Int? = nil
    var yearTo: Int? = nil
    var minimumRating = 0
    var offlineOnly = false
    var newOnly = false
    var rereadOnly = false

    func matches(_ item: LibraryFacts) -> Bool {
        func contains(_ value: String, _ term: String) -> Bool {
            term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            value.localizedStandardContains(term.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard contains(item.title, query),
              genre.isEmpty || item.genres.contains(where: { contains($0, genre) }),
              tag.isEmpty || item.tags.contains(where: { contains($0, tag) }),
              personalTag.isEmpty || item.personalTags.contains(where: { contains($0, personalTag) }),
              status.isEmpty || status == item.status,
              minimumRating == 0 || (item.rating ?? 0) >= minimumRating,
              !offlineOnly || item.offline,
              !newOnly || item.hasNew,
              !rereadOnly || item.rereading else { return false }
        if let yearFrom, (item.year ?? Int.min) < yearFrom { return false }
        if let yearTo, (item.year ?? Int.max) > yearTo { return false }
        return true
    }
}

struct LibraryFacts {
    var title: String
    var genres: [String] = []
    var tags: [String] = []
    var personalTags: [String] = []
    var status: String? = nil
    var year: Int? = nil
    var rating: Int? = nil
    var offline = false
    var hasNew = false
    var rereading = false
    var lastOpened: Date? = nil
    var readingProgress: Double? = nil
}

enum LibraryPreset: String, CaseIterable, Identifiable {
    case new, resume, planned, nearEnd, offline, finished, reread
    var id: String { rawValue }
    func matches(_ item: LibraryFacts, now: Date = Date()) -> Bool {
        switch self {
        case .new: return item.hasNew
        case .resume:
            guard item.status != "done", item.status != "dropped", item.status != "planned",
                  let d = item.lastOpened else { return false }
            return d <= now && (item.readingProgress ?? 0) < 1
        case .planned: return item.status == "planned"
        case .nearEnd:
            guard item.status != "done", item.status != "dropped", item.status != "planned",
                  let p = item.readingProgress else { return false }
            return p >= 0.8 && p < 1
        case .offline: return item.offline
        case .finished: return item.status == "done"
        case .reread: return item.rereading
        }
    }
}

struct LibraryCollection: Identifiable, Codable, Equatable {
    var id = UUID()
    var site: String
    var name: String
    var rule: LibraryRule? = nil
    var members: Set<Int> = []
}

struct LibraryPersonal: Codable, Equatable {
    var tags: [String] = []
    var rating: Int? = nil
    var rereading = false
    var hiddenFromRecommendations = false
}

struct LibrarySnapshot: Codable, Equatable {
    var collections: [LibraryCollection] = []
    var personal: [String: LibraryPersonal] = [:]
    static func key(site: String, title: Int) -> String { "\(site):\(title)" }
}

enum LibraryCollectionPolicy {
    static func normalizedTags(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(separator: ",").compactMap {
            let tag = String($0).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { return nil }
            return String(tag.prefix(50))
        }
    }
}
