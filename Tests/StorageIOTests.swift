import Foundation

@main
struct StorageIOTests {
    struct Failure: Error {}

    @MainActor static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = root.appendingPathComponent("queue.json")
        defer { try? FileManager.default.removeItem(at: root) }
        let empty = try QueueFile.read(Int.self, at: file)
        precondition(empty.isEmpty)
        let input = [3, 5, 7]
        try await StorageIO.perform(on: StorageIO.downloads) {
            dispatchPrecondition(condition: .onQueue(StorageIO.downloads))
            try QueueFile.save(input, at: file)
        }
        let restored = try QueueFile.read(Int.self, at: file)
        precondition(restored == input)
        let damaged = Data("invalid queue".utf8)
        try damaged.write(to: file)
        do {
            _ = try QueueFile.read(Int.self, at: file)
            preconditionFailure("corruption must not restore as an empty queue")
        } catch is DecodingError {}
        let preserved = try Data(contentsOf: file)
        precondition(preserved == damaged)

        let gate = StorageGate()
        var values: [Int] = []
        var tasks: [Task<Void, Never>] = []
        for i in 1...25 {
            tasks.append(Task { @MainActor in
                await gate.enter()
                defer { gate.leave() }
                let prior = values
                let result = await StorageIO.run { prior + [i] }
                values = result
            })
        }
        for task in tasks { await task.value }
        precondition(values.sorted() == Array(1...25))

        let writer = SnapshotWriter<Int>()
        var written: [Int] = []
        var completions = 0
        func submit(_ value: Int) {
            writer.submit(value, save: { revision in
                written.append(revision)
                if revision == 1 { submit(2); submit(3) }
                if revision == 4 { throw Failure() }
            }, completion: { _ in completions += 1 })
        }
        submit(1)
        try await writer.drain()
        precondition(written == [1,3] && completions == 1)
        submit(4)
        do { try await writer.drain(); preconditionFailure("write failure not propagated") }
        catch is Failure {}
        submit(5)
        try await writer.drain()
        precondition(writer.failure == nil && written == [1,3,4,5] && completions == 3)
        print("StorageIO tests passed")
    }
}
