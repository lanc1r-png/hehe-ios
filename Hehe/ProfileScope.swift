import Foundation

/// A login generation is transient. Only stable, non-secret IDs enter disk keys.
struct ProfileScope: Hashable, Sendable {
    let site: String
    let owner: Int
    let generation: UUID

    init?(site: String, owner: Int?, session: AccountSessionStamp) {
        guard let owner, session.token != nil else { return nil }
        self.site = site
        self.owner = owner
        self.generation = session.generation
    }

    private var prefix: String { "remoteProfile.v2.\(site).\(owner)" }
    var genres: String { prefix + ".genres" }
    var friends: String { prefix + ".friends" }
    var endpoint: String { prefix + ".endpoint" }

    // Only the account holder's folders may survive closing a friend's profile.
    func folders(for target: Int) -> String? {
        target == owner ? prefix + ".folders" : nil
    }
}

/// A second request for the same target must also supersede the first (A → B → A).
struct ProfileRequest: Equatable {
    let scope: ProfileScope
    let target: Int
    let revision = UUID()

    func accepts(_ active: Self?, current: ProfileScope?, cancelled: Bool) -> Bool {
        !cancelled && active == self && current == scope
    }
}

enum FriendCachePolicy {
    static func base<T>(_ cached: [T], incomingCount: Int, complete: Bool) -> [T] {
        complete && incomingCount > 0 ? [] : cached
    }
}
