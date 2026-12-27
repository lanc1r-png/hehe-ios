import Foundation

@main
struct SessionContextPolicyTests {
    static func main() {
        let first = UUID()
        let second = UUID()
        let guest = AccountSessionStamp(generation: first, token: nil)
        let old = AccountSessionStamp(generation: first, token: "fixture-old")
        let current = AccountSessionStamp(generation: second, token: "fixture-new")
        let reLogin = AccountSessionStamp(generation: second, token: "fixture-old")
        precondition(old.matches(old))
        precondition(!guest.matches(old))
        precondition(!old.matches(current))
        precondition(!old.matches(reLogin), "same token in a new login must reject old responses")
        var fallbackCalls = 0
        func fallback() -> String? {
            fallbackCalls += 1
            return "fixture-new"
        }
        precondition(LibraryAuthSnapshot.captured(nil).resolve(fallback()) == nil)
        precondition(LibraryAuthSnapshot.captured("fixture-old").resolve(fallback()) == "fixture-old")
        precondition(fallbackCalls == 0, "captured auth must not re-read the current token")
        precondition(LibraryAuthSnapshot.current.resolve(fallback()) == "fixture-new")
        precondition(fallbackCalls == 1)
        print("SessionContextPolicy tests passed")
    }
}
