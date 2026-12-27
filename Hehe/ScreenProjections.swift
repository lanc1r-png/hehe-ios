import Foundation
import Combine

/// A change for one platform/title invalidates only views observing that value.
@MainActor
final class CardValue<Value>: ObservableObject {
    @Published var value: Value?
}

@MainActor
final class CardValues<Value> {
    private var slots: [String: CardValue<Value>] = [:]

    func slot(_ key: String) -> CardValue<Value> {
        if let existing = slots[key] { return existing }
        let created = CardValue<Value>()
        slots[key] = created
        return created
    }
}

enum ScreenProjections {
    static func status<Status: Equatable, Metadata>(
        id: Int, key: String, membership: CurrentValueSubject<Set<Int>, Never>,
        metadata: Published<[String: Metadata]>.Publisher,
        extract: @escaping (Metadata) -> Status?
    ) -> AnyPublisher<Status?, Never> {
        membership.map { $0.contains(id) }.removeDuplicates()
            .combineLatest(metadata.map { $0[key].flatMap(extract) }.removeDuplicates())
            .map { present, status in present ? status : nil }
            .removeDuplicates()
            .eraseToAnyPublisher()
    }

    static func firstByID<Item>(_ items: [Item], id: (Item) -> Int) -> [Int: Item] {
        Dictionary(items.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func counts<Item, Status: Hashable>(_ items: [Item], status: (Item) -> Status?) -> [Status: Int] {
        var result: [Status: Int] = [:]
        for item in items {
            if let key = status(item) { result[key, default: 0] += 1 }
        }
        return result
    }

    static func descending<Item, Key: Comparable>(_ items: [Item], by key: (Item) -> Key) -> [Item] {
        items.map { ($0, key($0)) }.sorted { $0.1 > $1.1 }.map { $0.0 }
    }
}
