import Foundation

@main
struct ProfileScopeTests {
    static func main() {
        precondition(FriendCachePolicy.base([1, 2], incomingCount: 0, complete: true) == [1, 2])
        precondition(FriendCachePolicy.base([1, 2], incomingCount: 1, complete: false) == [1, 2])
        precondition(FriendCachePolicy.base([1, 2], incomingCount: 1, complete: true).isEmpty)
        let session = AccountSessionStamp(generation: UUID(), token: "fixture-private")
        func scope(_ site: String, _ id: Int, _ login: AccountSessionStamp) -> ProfileScope {
            ProfileScope(site: site, owner: id, session: login)!
        }
        let a = scope("anime", 1, session)
        let b = scope("anime", 2, session)
        let manga = scope("manga", 1, session)
        let again = scope("anime", 1, .init(generation: UUID(), token: session.token))
        precondition(ProfileScope(site: "anime", owner: nil, session: session) == nil)
        precondition(ProfileScope(site: "anime", owner: 1, session: .init(generation: UUID(), token: nil)) == nil)
        let keys = [a,b,manga].flatMap { [$0.folders(for: $0.owner)!, $0.genres, $0.friends, $0.endpoint] }
        precondition(Set(keys).count == 12)
        precondition(keys.allSatisfy { !$0.contains("fixture-private") && !$0.contains(session.generation.uuidString) })
        precondition(a.folders(for: 2) == nil && b.folders(for: 1) == nil)
        precondition(a.folders(for: 1) == again.folders(for: 1))
        let first = ProfileRequest(scope: a, target: 1)
        let friend = ProfileRequest(scope: a, target: 2)
        let latest = ProfileRequest(scope: a, target: 1)
        precondition(first.accepts(first, current: a, cancelled: false))
        for other in [b, manga, again] {
            precondition(!first.accepts(first, current: other, cancelled: false))
        }
        precondition(!first.accepts(first, current: nil, cancelled: false))
        precondition(!first.accepts(first, current: a, cancelled: true))
        precondition(!first.accepts(friend, current: a, cancelled: false))
        precondition(!first.accepts(latest, current: a, cancelled: false))
        precondition(!friend.accepts(latest, current: a, cancelled: false))
        print("ProfileScope tests passed")
    }
}
