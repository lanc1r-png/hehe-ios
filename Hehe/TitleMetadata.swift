import Foundation

/// Optional detail-only fields; deliberately not part of saved Anime/History records.
struct AnimeTitleMetadata: Decodable {
    struct Airing: Identifiable, Equatable {
        let episode: Int
        let date: Date
        let hasExactTime: Bool
        var id: Int { episode }
        var dateText: String { AnimeTitleMetadata.displayDate(date) }
    }
    let premiere: String?
    let premiereDate: Date?
    let premiereHasExactTime: Bool
    let duration: String?
    let country: String?
    let publisher: String?
    let total: Int?
    let uploaded: Int?
    let schedule: [Airing]
    let hasScheduleField: Bool

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(_ value: String) { stringValue = value }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { return nil }
    }
    private indirect enum Value: Decodable {
        case string(String), integer(Int), object([String: Value]), array([Value]), empty
        init(from decoder: Decoder) throws {
            if let c = try? decoder.container(keyedBy: Key.self) {
                var out: [String: Value] = [:]
                for key in c.allKeys { out[key.stringValue] = try? c.decode(Value.self, forKey: key) }
                self = .object(out)
            } else if var c = try? decoder.unkeyedContainer() {
                var out: [Value] = []
                while !c.isAtEnd { out.append(try c.decode(Value.self)) }
                self = .array(out)
            } else {
                let c = try decoder.singleValueContainer()
                if let s = try? c.decode(String.self) { self = .string(s) }
                else if let i = try? c.decode(Int.self) { self = .integer(i) }
                else { self = .empty }
            }
        }
        var object: [String: Value] {
            if case .object(let value) = self { return value }
            return [:]
        }
        var string: String? {
            guard case .string(let value) = self else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        var int: Int? {
            if case .integer(let value) = self { return value }
            return string.flatMap(Int.init)
        }
        var name: String? {
            if let s = string { return s }
            if case .array(let values) = self {
                let names = values.compactMap(\.name)
                return names.isEmpty ? nil : names.joined(separator: ", ")
            }
            return object["name"]?.string ?? object["label"]?.string ?? object["title"]?.string
        }
    }

    init(from decoder: Decoder) throws {
        let d = try Value(from: decoder).object
        let release = d["releaseDate"] ?? d["release_date"]
        premiere = Self.premiereText(release) ?? Self.premiereText(d["releaseDateString"])
        let candidate = release ?? d["releaseDateString"]
        let dateValue = candidate?.object["date"] ?? candidate
        if let date = Self.parseDate(dateValue) {
            premiereDate = date
            premiereHasExactTime = Self.exactTime(dateValue)
        } else if let y = candidate?.object["year"]?.int, let m = candidate?.object["month"]?.int,
                  let day = candidate?.object["day"]?.int {
            premiereDate = Self.parseDate(.string(String(format: "%04d-%02d-%02d", y, m, day)))
            premiereHasExactTime = false
        } else {
            premiereDate = nil
            premiereHasExactTime = false
        }
        let time = d["time"]
        duration = time?.object["formated"]?.string ?? time?.object["formatted"]?.string
            ?? Self.minutesText(d["duration_minutes"]?.int)
            ?? Self.minutesText(time?.object["minutes"]?.int)
        country = d["country"]?.name ?? d["countries"]?.name
        publisher = d["publisher"]?.name ?? d["publishers"]?.name
        let counts = d["items_count"]?.object ?? [:]
        total = Self.positive(counts["total"]?.int) ?? Self.positive(d["episodes_count"]?.int)
        let available = counts["uploaded"]?.int
        uploaded = available.flatMap { $0 >= 0 ? $0 : nil }
        hasScheduleField = d["episodesSchedule"] != nil || d["episodes_schedule"] != nil
        var rows: [Airing] = []
        Self.collect(d["episodesSchedule"] ?? d["episodes_schedule"], into: &rows, depth: 0)
        var unique: [Int: Airing] = [:]
        for row in rows.sorted(by: { $0.date < $1.date }) where unique[row.episode] == nil {
            unique[row.episode] = row
        }
        schedule = unique.values.sorted { $0.date == $1.date ? $0.episode < $1.episode : $0.date < $1.date }
    }

    func upcoming(now: Date = Date()) -> [Airing] {
        let start = Self.japanCalendar.startOfDay(for: now)
        return schedule.filter { $0.date >= start }
    }

    func episodeText(loadedCount: Int?) -> String? {
        let available = uploaded ?? loadedCount
        if let total, let available, available >= 0, available <= total {
            return "\(available) из \(total) серий"
        }
        if let available, available > 0 { return "\(available) серий на сайте" }
        if let total { return "\(total) серий всего" }
        return nil
    }

    private static func positive(_ n: Int?) -> Int? { n.flatMap { $0 > 0 ? $0 : nil } }
    private static func minutesText(_ n: Int?) -> String? {
        guard let n = positive(n), n <= 1440 else { return nil }
        return "\(n) мин."
    }
    private static var japanCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? TimeZone(secondsFromGMT: 32400)!
        return calendar
    }
    private static func formatter(_ format: String, locale: String = "en_US_POSIX") -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: locale)
        f.calendar = japanCalendar
        f.timeZone = japanCalendar.timeZone
        f.dateFormat = format
        f.isLenient = false
        return f
    }
    private static func displayDate(_ date: Date) -> String {
        formatter("d MMMM yyyy", locale: "ru_RU").string(from: date)
    }
    private static func parseDate(_ value: Value?) -> Date? {
        if let n = value?.int, n >= 946684800, n <= 4102444800 {
            return Date(timeIntervalSince1970: TimeInterval(n))
        }
        guard let s = value?.string else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: s) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: s) { return date }
        for format in ["yyyy-MM-dd", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "dd.MM.yyyy"] {
            let f = formatter(format)
            if let date = f.date(from: s), f.string(from: date) == s { return date }
        }
        return nil
    }
    /// Do not turn date-only or offset-free source values into precise alarms.
    private static func exactTime(_ value: Value?) -> Bool {
        if let n = value?.int, (946684800...4102444800).contains(n) { return true }
        guard let s = value?.string else { return false }
        let iso = ISO8601DateFormatter()
        if iso.date(from: s) != nil { return true }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: s) != nil
    }
    private static func premiereText(_ value: Value?) -> String? {
        if let date = parseDate(value) { return displayDate(date) }
        if let year = value?.int, (1900...2200).contains(year) { return String(year) }
        if let date = parseDate(value?.object["date"]) { return displayDate(date) }
        if let object = value?.object, let year = object["year"]?.int, (1900...2200).contains(year) {
            if let month = object["month"]?.int, let day = object["day"]?.int,
               let date = parseDate(.string(String(format: "%04d-%02d-%02d", year, month, day))) {
                return displayDate(date)
            }
            return String(year)
        }
        // Some providers supply a localized, already formatted date.
        if let s = value?.string, s.count <= 40, s.rangeOfCharacter(from: .decimalDigits) != nil,
           s.rangeOfCharacter(from: .letters) != nil, !s.contains("T"), !s.contains("<") { return s }
        return nil
    }

    private static func collect(_ value: Value?, into out: inout [Airing], depth: Int, episodeHint: Int? = nil) {
        guard let value, depth < 5, out.count < 1000 else { return }
        if case .array(let values) = value {
            for entry in values { collect(entry, into: &out, depth: depth + 1) }
            return
        }
        let d = value.object
        let numberKeys = ["episode", "episode_number", "number", "episodeNumber", "episode_num"]
        let rawNumber = numberKeys.compactMap { d[$0]?.int }.first ?? d["episode"]?.object["number"]?.int
        let number = positive(rawNumber ?? episodeHint)
        let dateKeys = ["date", "release_date", "releaseDate", "air_date", "airing_at",
                        "scheduled_at", "datetime", "dateTime", "time"]
        let rawDate = dateKeys.compactMap { d[$0] }.first
        if let number, let date = parseDate(rawDate ?? (d.isEmpty ? value : nil)) {
            out.append(Airing(episode: number, date: date, hasExactTime: exactTime(rawDate ?? (d.isEmpty ? value : nil))))
            return
        }
        // Only the explicit schedule field is traversed, never episode upload timestamps.
        for (key, entry) in d where ["data", "items", "episodes", "schedule", "dates"].contains(key) || Int(key) != nil {
            collect(entry, into: &out, depth: depth + 1, episodeHint: Int(key))
        }
    }
}

/// Bound interpolation to one poster, never the reader or the thumbnail pipeline.
enum TitleCoverQuality {
    static func upscaleFactor(longSide: Int) -> Double {
        guard longSide > 0, longSide < 1800 else { return 1 }
        return min(2, 2400 / Double(longSide))
    }
    static func sufficient(width: Int, height: Int) -> Bool {
        min(width, height) >= 1200 && max(width, height) >= 1800
    }
}
