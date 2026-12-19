import Foundation

@main
struct TitleMetadataTests {
    static func main() throws {
        func parse(_ json: String) throws -> AnimeTitleMetadata {
            try JSONDecoder().decode(AnimeTitleMetadata.self, from: Data(json.utf8))
        }
        let info = try parse("""
        {
          "releaseDate":"2026-10-04", "time":{"formated":"24 мин."},
          "country":{"label":"Япония"}, "publisher":[{"name":"Studio X"}],
          "items_count":{"uploaded":10,"total":12},
          "episodesSchedule":[
            {"episode":12,"date":"2026-12-26"},
            {"episode_number":"11","date":"2026-12-19"},
            {"episode":11,"date":"2026-12-19"},
            {"number":13,"created_at":"2026-12-31"},
            {"number":14,"date":"2026-02-31"}
          ]
        }
        """)
        precondition(info.premiere == "4 октября 2026")
        precondition(info.duration == "24 мин." && info.country == "Япония")
        precondition(info.publisher == "Studio X")
        precondition(info.episodeText(loadedCount: 9) == "10 из 12 серий")
        precondition(info.schedule.map(\.episode) == [11, 12])
        precondition(info.upcoming(now: Date(timeIntervalSince1970: 0)).count == 2)
        precondition(info.upcoming(now: Date(timeIntervalSince1970: 4102444800)).isEmpty)
        let map = try parse("""
        {"releaseDate":2024,"episodes_count":"12","episodesSchedule":{"items":{"2":"2026-12-19","3":{"releaseDate":"2026-12-26"}}}}
        """)
        precondition(map.premiere == "2024")
        precondition(map.episodeText(loadedCount: 3) == "3 из 12 серий")
        precondition(map.schedule.map(\.episode) == [2,3])
        precondition(map.episodeText(loadedCount: 13) == "13 серий на сайте")
        let empty = try parse("""
        {"created_at":"2026-12-19","time":null,"country":123,"episodesSchedule":{"unrelated":"2026-12-19"}}
        """)
        precondition(empty.premiere == nil && empty.country == nil && empty.duration == nil)
        precondition(empty.schedule.isEmpty && empty.episodeText(loadedCount: nil) == nil)
        precondition(TitleCoverQuality.upscaleFactor(longSide: 0) == 1)
        precondition(TitleCoverQuality.upscaleFactor(longSide: 350) == 2)
        precondition(TitleCoverQuality.upscaleFactor(longSide: 1799) * 1799 <= 2400.01)
        precondition(TitleCoverQuality.upscaleFactor(longSide: 4096) == 1)
        precondition(!TitleCoverQuality.sufficient(width: 350, height: 500))
        precondition(TitleCoverQuality.sufficient(width: 1200, height: 1800))
        print("Title metadata and cover quality tests passed")
    }
}
