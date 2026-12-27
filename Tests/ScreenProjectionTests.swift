import Foundation
import Combine

@main
struct ScreenProjectionTests {
    final class Metadata {
        @Published var values = ["manga-7": "reading", "anime-7": "planned"]
    }

    @MainActor static func main() {
        let slots = CardValues<Int>()
        let manga = slots.slot("manga-7")
        let anime = slots.slot("anime-7")
        var changes = 0
        let observation = manga.$value.dropFirst().sink { _ in changes += 1 }
        anime.value = 2
        precondition(changes == 0 && manga.value == nil)
        slots.slot("manga-7").value = 4
        precondition(changes == 1 && manga.value == 4 && anime.value == 2)

        let data = Metadata()
        let ids = CurrentValueSubject<Set<Int>, Never>([7])
        var events: [String?] = []
        let token = ScreenProjections.status(id: 7, key: "manga-7", membership: ids,
                                             metadata: data.$values, extract: { Optional($0) })
            .sink { events.append($0) }
        data.values["anime-7"] = "finished"
        ids.send([7, 8])
        precondition(events == ["reading"])
        ids.send([8])
        data.values["manga-7"] = "paused"
        ids.send([7])
        data.values.removeValue(forKey: "manga-7")
        precondition(events == ["reading", nil, "paused", nil])
        withExtendedLifetime((token, observation)) {}

        let rows = [(1, 5), (2, 8), (3, 5), (1, 0)]
        let index = ScreenProjections.firstByID(rows) { $0.0 }
        precondition(index[1]?.1 == 5 && index[9] == nil)
        let counts = ScreenProjections.counts(rows) { $0.1 == 0 ? nil : $0.1 }
        precondition(counts == [5: 2, 8: 1])
        var calls = 0
        let sorted = ScreenProjections.descending(rows) { row in
            calls += 1
            return row.1
        }
        precondition(calls == rows.count && sorted.map { $0.0 } == [2, 1, 3, 1])
        print("Screen projections passed")
    }
}
