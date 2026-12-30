import Foundation
import CoreGraphics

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
        var mobi = Data(repeating: 0, count: 120)
        mobi.replaceSubrange(60..<68, with: "BOOKMOBI".utf8)
        mobi[81] = 90
        mobi.replaceSubrange(106..<110, with: "MOBI".utf8)
        try LocalBookText.checkKindle(mobi)
        mobi[103] = 2
        do { try LocalBookText.checkKindle(mobi); fatalError() } catch LocalIssue.protected {}
        try LocalBookText.checkDjvu(Data("AT&TFORM0000DJVU".utf8))
        do { try LocalBookText.checkDjvu(Data("AT&TFORM0000DJVMDIRM00000".utf8)); fatalError() } catch LocalIssue.unsupported {}
        let book = LocalVolume(title: "Том", format: "cbz", kind: .pictures, pages: 3)
        let copy = try JSONDecoder().decode(LocalVolume.self, from: JSONEncoder().encode(book))
        precondition(copy == book)
        var state = LocalReading()
        state.bookmarks.insert(1)
        state.notes[1] = "Заметка"
        let decoded = try JSONDecoder().decode(LocalReading.self, from: JSONEncoder().encode(state))
        precondition(decoded == state)
        precondition(decoded.novelSection == nil && decoded.novelAnchorData == nil)
        let novel = LocalVolume(title: "Том", format: "epub", kind: .text, pages: 110,
                               chapters: [.init(title: "Вторая глава", page: 65)])
        let sections = LocalNovelSection.sections(for: novel)
        precondition(sections.map(\.start) == [0,48,65])
        precondition(sections.map(\.end) == [48,65,110])
        precondition(sections[2].label == "Вторая глава")
        precondition(LocalNovelSection.index(containing: 64, in: sections) == 1)
        precondition(LocalNovelSection.index(containing: 65, in: sections) == 2)
        state.novelSection = 65
        state.novelAnchorData = Data([1,2,3])
        let updated = try JSONDecoder().decode(LocalReading.self, from: JSONEncoder().encode(state))
        precondition(updated == state)
        let runs = LocalTextLayout.normalize([
            LocalInlineRun(text: "  Начало "),
            LocalInlineRun(text: "жирный", bold: true),
            LocalInlineRun(text: " текст  ")
        ])
        precondition(runs.map(\.text).joined() == "Начало жирный текст")
        precondition(runs.contains { $0.bold && $0.text.contains("жирный") })
        let chunks = LocalTextLayout.fragments([LocalInlineRun(text: "А👩‍🔬БВ", italic: true)], limit: 2)
        precondition(chunks.flatMap { $0 }.map(\.text).joined() == "А👩‍🔬БВ")
        precondition(chunks.allSatisfy { $0.map(\.text).joined().count <= 2 })
        let layout = LocalTextLayout(entries: [2: LocalTextEntry(kind: .quote, runs: runs)])
        let restored = try JSONDecoder().decode(LocalTextLayout.self, from: JSONEncoder().encode(layout))
        precondition(restored == layout)
        let crop = LocalPDFCropPolicy.fractions(width: 400, height: 600, left: 50, right: 350, top: 60, bottom: 540)
        precondition(crop.width > 0 && crop.height > 0 && crop.width <= 0.18 && crop.height <= 0.18)
        let edge = LocalPDFCropPolicy.fractions(width: 400, height: 600, left: 0, right: 350, top: 0, bottom: 540)
        precondition(edge.width == 0 && edge.height == 0)
        precondition(LocalPDFCropPolicy.fractions(width: 0, height: 0, left: 0, right: 0, top: 0, bottom: 0) == .zero)
        let lines = [
            LocalPDFLine(text: "Первый текст", rect: CGRect(x: 0.1, y: 0.8, width: 0.7, height: 0.03)),
            LocalPDFLine(text: "продолжается.", rect: CGRect(x: 0.1, y: 0.76, width: 0.7, height: 0.03)),
            LocalPDFLine(text: "Новый абзац.", rect: CGRect(x: 0.1, y: 0.65, width: 0.7, height: 0.03))
        ]
        let paragraphs = LocalPDFReflowPolicy.paragraphs(lines.reversed().map { $0 })
        precondition(paragraphs.map(\.text) == ["Первый текст продолжается.", "Новый абзац."])
        precondition(LocalPDFBlockID.page(LocalPDFBlockID.make(page: 109, ordinal: 24)) == 109)
        for ink in [[Int](repeating: 0, count: 100), [Int](repeating: 5, count: 100)] {
            let slices = LocalPDFReflowPolicy.slices(rowInk: ink, preferredHeight: 0.38)
            precondition(slices.count > 1 && slices.first?.lowerBound == 0 && slices.last?.upperBound == 1)
            precondition(zip(slices, slices.dropFirst()).allSatisfy { $0.0.upperBound >= $0.1.lowerBound })
        }
        let fixed = LocalVolume(title: "PDF", format: "pdf", kind: .pdf, pages: 15)
        precondition(LocalNovelSection.sections(for: fixed).map(\.start) == [0,6,12])
        let source = "А👩‍🔬Б. Тест; тест. Финал."
        let matches = LocalSearchRanges.find(query: "ТЕСТ", in: source, limit: 10)
        precondition(matches.count == 2)
        precondition((source as NSString).substring(with: matches[0]) == "Тест")
        precondition(LocalSearchRanges.context(matches[0], in: source).contains("👩‍🔬"))
        precondition(LocalSearchRanges.find(query: "тест", in: source, limit: 1).count == 1)
        state.migratedLegacyMarks = [1]
        let migrated = try JSONDecoder().decode(LocalReading.self, from: JSONEncoder().encode(state))
        precondition(migrated.migratedLegacyMarks == [1] && migrated.notes[1] == "Заметка")
    }
}
