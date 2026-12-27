import Foundation
import CoreGraphics

@main
struct NovelAnchorPolicyTests {
    static func main() throws {
        let blocks = [
            NovelSourceSpan(blockID: 10, start: 8, length: 92, illustration: false),
            NovelSourceSpan(blockID: 11, start: 100, length: 0, illustration: true),
            NovelSourceSpan(blockID: 12, start: 100, length: 100, illustration: false)
        ]
        let oldPages: [NovelPageSpan] = [
            .text(start: 0, end: 70), .text(start: 71, end: 100), .illustration(11),
            .text(start: 100, end: 200)
        ]
        let newPages: [NovelPageSpan] = [
            .text(start: 0, end: 30), .text(start: 30, end: 60), .text(start: 60, end: 100),
            .illustration(11), .text(start: 100, end: 150), .text(start: 150, end: 200)
        ]
        let savedOffset = NovelReadingAnchor.textOffset(71)
        precondition(NovelAnchorPolicy.page(for: savedOffset, pages: oldPages, blocks: blocks) == 1)
        precondition(NovelAnchorPolicy.page(for: savedOffset, pages: newPages, blocks: blocks) == 2)
        precondition(NovelAnchorPolicy.anchor(at: 2, pages: oldPages) == .illustration(11))
        precondition(NovelAnchorPolicy.page(for: .illustration(11), pages: newPages, blocks: blocks) == 3)
        precondition(NovelAnchorPolicy.anchor(at: oldPages.count, pages: oldPages) == .end)
        precondition(NovelAnchorPolicy.page(for: .end, pages: newPages, blocks: blocks) == newPages.count)

        precondition(NovelAnchorPolicy.scrollTarget(for: savedOffset, blocks: blocks) == .block(10))
        precondition(NovelAnchorPolicy.scrollTarget(for: .textOffset(3), blocks: blocks) == .top)
        precondition(NovelAnchorPolicy.page(for: .block(12), pages: newPages, blocks: blocks) == 4)
        precondition(NovelAnchorPolicy.anchor(for: .block(11), blocks: blocks) == .illustration(11))
        precondition(NovelAnchorPolicy.scrollTarget(for: .end, blocks: blocks) == .end)
        precondition(NovelAnchorPolicy.page(for: .textOffset(70), pages: oldPages, blocks: blocks) == 1)
        precondition(NovelAnchorPolicy.page(for: .textOffset(500), pages: oldPages, blocks: blocks) == 3)
        precondition(NovelAnchorPolicy.page(for: .end, pages: [], blocks: blocks) == 0)

        // Legacy positions and new optional field coexist; do not interpret a
        // legacy 100% as a confirmed terminal card.
        let legacy = Data(#"{"c":42,"p":71,"b":0,"pct":100,"t":1}"#.utf8)
        let old = try JSONDecoder().decode(ReadPos.self, from: legacy)
        precondition(old.novelAnchor == nil)
        precondition(NovelAnchorPolicy.legacy(old) == savedOffset)
        let scroll = ReadPos(c: 42, p: 0, b: 12, pct: 23, t: 1)
        precondition(NovelAnchorPolicy.legacy(scroll) == .block(12))
        let modern = ReadPos(c: 42, p: 0, b: 0, pct: 100, t: 1, novelAnchor: .end)
        let data = try JSONEncoder().encode(modern)
        let decoded = try JSONDecoder().decode(ReadPos.self, from: data)
        precondition(NovelAnchorPolicy.legacy(decoded) == .end)
        let img = ReadPos(c: 42, p: 100, b: 11, pct: 34, t: 1, novelAnchor: .illustration(11))
        let imgData = try JSONEncoder().encode(img)
        let imgDecoded = try JSONDecoder().decode(ReadPos.self, from: imgData)
        precondition(NovelAnchorPolicy.legacy(imgDecoded) == .illustration(11))
        let legacyFields = NovelAnchorPolicy.legacyFields(for: .illustration(11), blocks: blocks)
        precondition(legacyFields.block == 11 && legacyFields.offset == 100)

        // Off-screen lazy cells must never become the persisted scroll anchor.
        let frames: [NovelScrollTarget: CGRect] = [
            .block(10): CGRect(x: 0, y: -70, width: 100, height: 110),
            .block(11): CGRect(x: 0, y: 50, width: 100, height: 180),
            .block(12): CGRect(x: 0, y: 245, width: 100, height: 180),
            .end: CGRect(x: 0, y: 450, width: 100, height: 100)
        ]
        precondition(NovelAnchorPolicy.visibleTarget(frames: frames, viewportHeight: 200) == .block(10))
        precondition(NovelAnchorPolicy.visibleTarget(frames: [.end: CGRect(x: 0, y: 100, width: 100, height: 100)], viewportHeight: 200) == .end)
        precondition(NovelAnchorPolicy.visibleTarget(frames: [.top: CGRect(x: 0, y: 0, width: 100, height: 1), .end: CGRect(x: 0, y: 100, width: 100, height: 100)], viewportHeight: 200) == .top)

        let token = NovelChapterEpoch(generation: 8, chapterID: 42)
        precondition(token.matches(generation: 8, chapterID: 42))
        precondition(!token.matches(generation: 9, chapterID: 42))
        precondition(!token.matches(generation: 8, chapterID: 43))
        precondition(!token.matches(generation: 8, chapterID: nil))
        print("NovelAnchorPolicyTests passed")
    }
}
