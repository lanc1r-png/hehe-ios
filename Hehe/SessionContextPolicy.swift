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
