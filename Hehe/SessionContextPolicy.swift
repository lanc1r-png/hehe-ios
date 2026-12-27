import Foundation

/// A login may change even when it receives the same bearer token again.
struct AccountSessionStamp: Equatable, Sendable {
    let generation: UUID
    let token: String?

    func matches(_ current: AccountSessionStamp) -> Bool {
        generation == current.generation && token == current.token
    }
}

/// Capturing a guest request differs from using the account active at execution time.
enum LibraryAuthSnapshot: Sendable {
    case current
    case captured(String?)

    func resolve(_ fallback: @autoclosure () -> String?) -> String? {
        switch self {
        case .current: return fallback()
        case .captured(let token): return token
        }
    }
}

/// Remote chapter views are deduplicated only for the current login.
/// A late error for another account cannot clear its successor's receipt.
struct ChapterViewRegistry {
    struct Receipt: Hashable {
        let generation: UUID
        let site: String
        let title: Int
        let chapter: Int
    }

    private var sent = Set<Receipt>()
    private var generation: UUID?

    mutating func begin(session: AccountSessionStamp, site: String, title: Int, chapter: Int) -> Receipt? {
        guard let token = session.token, !token.isEmpty else { return nil }
        if generation != session.generation {
            generation = session.generation
            sent.removeAll()
        }
        let receipt = Receipt(generation: session.generation, site: site, title: title, chapter: chapter)
        return sent.insert(receipt).inserted ? receipt : nil
    }

    mutating func retry(_ receipt: Receipt) { sent.remove(receipt) }
}
