import Foundation

@main struct LocalVolumeTests {
    static func main() throws {
        for path in ["../cover.jpg", "/tmp/page", "a/../b", "C:\\page", "a\\..\\page", "."] {
            precondition((try? LocalFiles.safePath(path)) == nil)
        }
        let normalized = try LocalFiles.safePath("./Vol 1//2.jpg")
        precondition(normalized == "Vol 1/2.jpg")
        precondition(["10.jpg","2.jpg","1.jpg"].sorted(by: LocalFiles.ordered) == ["1.jpg","2.jpg","10.jpg"])
        precondition(LocalBookText.link("../Images/a%20b.jpg#p", from: "OPS/Text/ch.xhtml") == "OPS/Images/a b.jpg")
        precondition(LocalBookText.link("%2e%2e/evil", from: "package.opf") == nil)
        precondition(LocalBookText.link("https://example.com", from: "index.xhtml") == nil)
        var pages = [String]()
        LocalBookText.pages(String(repeating: "夢", count: 2201)) { pages.append($0) }
        precondition(pages.map { $0.count } == [1100,1100,1])
        let book = LocalVolume(title: "Том", format: "cbz", kind: .pictures, pages: 3)
        let copy = try JSONDecoder().decode(LocalVolume.self, from: JSONEncoder().encode(book))
        precondition(copy == book)
        var state = LocalReading()
        state.bookmarks.insert(1)
        state.notes[1] = "Заметка"
        let decoded = try JSONDecoder().decode(LocalReading.self, from: JSONEncoder().encode(state))
        precondition(decoded == state)
    }
}
