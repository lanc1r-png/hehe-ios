@main
struct LibraryPositionTests {
    static func main() {
        let saved = ReadPos(c: 7, p: 2, b: 0, pct: 4, t: 0, n: 51)
        let result = LibraryPosition.reading(saved, chapter: 7, title: "Глава 9")
        precondition(result.label == "Глава 9 · стр. 3/51" && result.fraction == 0.04)
        precondition(LibraryPosition.reading(saved, chapter: 8, title: nil).fraction == nil)
        precondition(LibraryPosition.reading(nil, chapter: 7, title: nil).label == nil)
        precondition(LibraryPosition.watching(title: nil, position: 15, duration: 60).fraction == 0.25)
        precondition(LibraryPosition.watching(title: nil, position: .nan, duration: 60).fraction == nil)
        precondition(LibraryPosition.watching(title: nil, position: 5, duration: 0).fraction == nil)
        let ids = [8, 2, 19, 3, 3]
        precondition(LibraryPosition.unopened(ids: ids, opened: [19], previous: 2, total: nil, delta: 0) == [3])
        precondition(LibraryPosition.unopened(ids: ids, opened: [], previous: nil, total: 5, delta: 3) == [2,3])
        precondition(LibraryPosition.unopened(ids: ids, opened: [], previous: nil, total: 6, delta: 3) == nil)
        precondition(LibraryPosition.unopened(ids: ids, opened: [3], previous: 19, total: 5, delta: 1) == [])
        print("Library position and unopened chapters passed")
    }
}
