import Foundation

@main
struct LibraryUpdatePolicyTests {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 2_000_000)
        func release(_ id: Int, age: Double? = nil) -> LibraryRelease {
            LibraryRelease(id: id, label: "Part \(id)", date: age.map { now.addingTimeInterval(-$0) })
        }
        let first = LibraryReleaseSnapshot.reconcile(previous: nil,
            releases: [release(1, age: 100_000), release(2, age: 100), release(3), release(4, age: -100)],
            opened: [], cutoff: now.addingTimeInterval(-1000), legacyCount: 0, now: now)
        precondition(first.order == [1,2,3])
        precondition(first.pending.map(\.id) == [2])
        precondition(first.recent?.map(\.id) == [1,2])
        let oldData = Data("{\"order\":[1],\"retired\":[],\"pending\":[],\"legacyCount\":0}".utf8)
        let oldIndex = try JSONDecoder().decode(LibraryReleaseSnapshot.self, from: oldData)
        precondition(oldIndex.recent == nil)
        let next = LibraryReleaseSnapshot.reconcile(previous: first,
            releases: [release(1), release(2), release(5), release(5)],
            opened: [], cutoff: nil, legacyCount: 0, now: now)
        precondition(next.recent?.map(\.id) == [1,2])
        precondition(next.order == [1,2,5] && next.newCount == 2 && next.retired.contains(3))
        var opened = next
        opened.opened(1)
        precondition(opened.newCount == 2)
        opened.opened(2)
        precondition(opened.newCount == 1 && opened.pending.first?.id == 5)
        let returned = LibraryReleaseSnapshot.reconcile(previous: opened,
            releases: [release(1), release(2), release(3), release(5)], opened: [2],
            cutoff: nil, legacyCount: 0, now: now)
        precondition(returned.newCount == 1 && returned.pending.first?.id == 5)
        precondition(LibraryReleaseSnapshot.reconcile(previous: returned, releases: [], opened: [],
            cutoff: nil, legacyCount: 0, now: now) == returned)
        var legacy = LibraryReleaseSnapshot.reconcile(previous: nil, releases: [release(1), release(2)],
            opened: [], cutoff: nil, legacyCount: 2, now: now)
        precondition(legacy.newCount == 2 && legacy.pending.isEmpty)
        legacy.acknowledge()
        precondition(legacy.newCount == 0)
        let data = try JSONEncoder().encode(returned)
        let decoded = try JSONDecoder().decode(LibraryReleaseSnapshot.self, from: data)
        precondition(decoded == returned)
        precondition(returned.position(part: 5, fraction: 0.5) == 0.875)
        precondition(returned.position(part: 100, fraction: 1) == nil)
        precondition(LibraryUpdatePolicy.follows(status: "planned"))
        precondition(LibraryUpdatePolicy.follows(status: "done"))
        precondition(!LibraryUpdatePolicy.follows(status: "dropped"))
        precondition(!LibraryUpdatePolicy.due(checked: now, attempted: nil, now: now, force: false))
        precondition(!LibraryUpdatePolicy.due(checked: nil, attempted: now, now: now, force: false))
        precondition(LibraryUpdatePolicy.due(checked: nil, attempted: now, now: now, force: true))
        precondition(LibraryUpdatePolicy.due(checked: now.addingTimeInterval(-1801), attempted: nil, now: now, force: false))
        let allDue = (0..<250).filter { _ in LibraryUpdatePolicy.due(checked: nil, attempted: nil, now: now, force: false) }
        precondition(allDue.count == 250)
        print("Library update policy tests passed")
    }
}
