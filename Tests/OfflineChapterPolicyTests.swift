import Foundation

@main
struct OfflineChapterPolicyTests {
    struct Chapter: Equatable { let id: Int; let name: String }
    static func main() throws {
        let ids = OfflineChapterPolicy.orderedIDs(metadata: [4, 2, 4, 7], downloaded: [2, 4, 9, 8])
        precondition(ids == [4, 2, 8, 9])
        precondition(OfflineChapterPolicy.orderedIDs(metadata: [], downloaded: [10, 3]) == [3, 10])
        precondition(OfflineChapterPolicy.resumeIndex(ids: ids, position: 2, last: 9) == 1)
        precondition(OfflineChapterPolicy.resumeIndex(ids: ids, position: 100, last: 9) == 3)
        precondition(OfflineChapterPolicy.resumeIndex(ids: ids, position: nil, last: 100) == 0)
        precondition(OfflineChapterPolicy.resumeIndex(ids: [], position: 1, last: 1) == nil)
        let old = [Chapter(id: 1, name: "old"), Chapter(id: 2, name: "downloaded"), Chapter(id: 3, name: "not downloaded")]
        let fresh = [Chapter(id: 1, name: "new"), Chapter(id: 1, name: "duplicate")]
        let merged = OfflineChapterPolicy.mergeMetadata(incoming: fresh, previous: old, downloaded: [2], id: { $0.id })
        precondition(merged == [fresh[0], old[1]])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("7_0.img")
        precondition(!OfflineChapterPolicy.hasLocalFile(file))
        try Data().write(to: file)
        precondition(!OfflineChapterPolicy.hasLocalFile(file))
        try Data([1, 2, 3]).write(to: file)
        precondition(OfflineChapterPolicy.hasLocalFile(file))
        precondition(!OfflineChapterPolicy.hasLocalFile(root))
        precondition(OfflineChapterPolicy.sourceKey(storage: "manga", saved: nil) == nil)
        precondition(OfflineChapterPolicy.sourceKey(storage: "manga", saved: "hentai") == "hentai")
        precondition(OfflineChapterPolicy.sourceKey(storage: "manga", saved: "ranobe") == nil)
        precondition(OfflineChapterPolicy.sourceKey(storage: "ranobe", saved: nil) == "ranobe")
        precondition(OfflineChapterPolicy.continueIndex(ids: [1, 2, 4], metadata: [1, 2, 3, 4], position: 1, percent: 100, last: 1) == 1)
        precondition(OfflineChapterPolicy.continueIndex(ids: [1, 2, 4], metadata: [1, 2, 3, 4], position: 2, percent: 100, last: 2) == 1)
        precondition(OfflineChapterPolicy.continueIndex(ids: [1, 2, 4], metadata: [1, 2, 3, 4], position: 1, percent: 90, last: 1) == 0)
        precondition(OfflineChapterPolicy.adjacent(from: 2, to: 1, order: [1,2,3]))
        precondition(!OfflineChapterPolicy.adjacent(from: 1, to: 3, order: [1,2,3]))
        precondition(!OfflineChapterPolicy.adjacent(from: 1, to: 2, order: []))
        precondition(!OfflineChapterPolicy.adjacent(from: 1, to: 2, order: [1,2,1]))
        let repair = OfflineChapterPolicy.mergeRepair(incoming: [Chapter(id: 2, name: "fixed")], previous: [Chapter(id: 1, name: "one"), Chapter(id: 2, name: "two"), Chapter(id: 3, name: "three")], id: { $0.id })
        precondition(repair.map(\.id) == [1,2,3] && repair[1].name == "fixed")
        precondition(OfflineChapterPolicy.Integrity.checked(total: 0, missing: 0, damaged: 0) == .ready(total: 0))
        precondition(OfflineChapterPolicy.Integrity.checked(total: 12, missing: 1, damaged: 2) == .incomplete(total: 12, missing: 1, damaged: 2))
        precondition(OfflineChapterPolicy.Integrity.checked(total: 1, missing: 2, damaged: 0) == .unreadable)
        precondition(!OfflineChapterPolicy.Integrity.ready(total: 12).needsRepair)
        precondition(OfflineChapterPolicy.Integrity.unreadable.needsRepair)
        precondition(OfflineChapterPolicy.canPurge(confirmedEnd: true, protected: false, current: false, knownSource: true))
        precondition(!OfflineChapterPolicy.canPurge(confirmedEnd: false, protected: false, current: false, knownSource: true))
        precondition(!OfflineChapterPolicy.canPurge(confirmedEnd: true, protected: true, current: false, knownSource: true))
        precondition(!OfflineChapterPolicy.canPurge(confirmedEnd: true, protected: false, current: true, knownSource: true))
        precondition(!OfflineChapterPolicy.canPurge(confirmedEnd: true, protected: false, current: false, knownSource: false))
        print("Offline chapter policy tests passed")
    }
}
