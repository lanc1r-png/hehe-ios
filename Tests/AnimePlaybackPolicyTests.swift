import Foundation

@main
struct AnimePlaybackPolicyTests {
    static func main() {
        precondition(AnimePlaybackPolicy.matches("2", number: "02", title: "Серия 02"))
        precondition(!AnimePlaybackPolicy.matches("2", number: "12", title: "Серия 12"))
        precondition(AnimePlaybackPolicy.matches("лес", number: nil, title: "Лес"))
        precondition(AnimePlaybackPolicy.matches("", number: nil, title: ""))
        let primary = URL(string: "https://example.com/a.mp4")!
        let alternate = URL(string: "https://example.org/a.mp4")!
        let a = ["Referer": "https://example.com/"]
        let b = ["Origin": "https://example.com"]
        let attempts = AnimePlaybackPolicy.attempts(urls: [primary, alternate, primary],
                                                    fallbackHeaders: [a, [:], b, a])
        precondition(attempts.map(\.url) == [primary, alternate, primary, primary, alternate, alternate])
        precondition(attempts.map(\.headers) == [[:], [:], a, b, a, b])
        precondition(AnimePlaybackPolicy.attempts(urls: [], fallbackHeaders: [a]).isEmpty)
        precondition(AnimePlaybackPolicy.attempts(urls: [primary], fallbackHeaders: []).count == 1)
        precondition(AnimePlaybackPolicy.uniqueURLs([primary, alternate, primary]) == [primary, alternate])
        var watch = AirPlayProgressWatch(position: 4)
        precondition(!watch.sample(position: 4, paused: false))
        precondition(!watch.sample(position: 4, paused: false))
        precondition(watch.sample(position: 4, paused: false))
        precondition(!watch.sample(position: 5, paused: false))
        for _ in 0..<4 { precondition(!watch.sample(position: 5, paused: true)) }
        var gate = PlaybackCallbackGate()
        let oldA = gate.ticket
        gate.invalidate()
        let bTicket = gate.ticket
        gate.invalidate()
        let newA = gate.ticket
        precondition(gate.matches(newA))
        precondition(!gate.matches(oldA) && !gate.matches(bTicket), "A-B-A must not resurrect stale callbacks")
        var separateFullscreen = PlaybackCallbackGate()
        let fs = separateFullscreen.ticket
        gate.invalidate()
        precondition(separateFullscreen.matches(fs), "source and fullscreen tickets are independent")
        separateFullscreen.invalidate()
        precondition(!separateFullscreen.matches(fs), "closed fullscreen cannot write new episode progress")
        precondition(!AnimePlaybackPolicy.validProgress(position: .nan, duration: 100))
        precondition(!AnimePlaybackPolicy.validProgress(position: 0, duration: 100))
        precondition(!AnimePlaybackPolicy.validProgress(position: 20, duration: -1))
        precondition(AnimePlaybackPolicy.validProgress(position: 42, duration: 100))
        precondition(AnimePlaybackPolicy.validProgress(position: 42, duration: .nan))
        precondition(!AnimePlaybackPolicy.realAdvancement(from: 4, to: 4))
        precondition(!AnimePlaybackPolicy.realAdvancement(from: 8, to: 4))
        precondition(!AnimePlaybackPolicy.realAdvancement(from: .nan, to: 4))
        precondition(AnimePlaybackPolicy.realAdvancement(from: 4, to: 8))
        precondition(AnimePlaybackPolicy.normalizedDuration(0, previous: 100) == 100)
        precondition(AnimePlaybackPolicy.normalizedDuration(.nan, previous: 100) == 100)
        precondition(AnimePlaybackPolicy.normalizedDuration(120, previous: 100) == 120)
        precondition(AnimePlaybackPolicy.normalizedDuration(.infinity, previous: nil) == 0)
        func reuse(_ id: Int = 7, stopped: Bool = false, matches: Bool = true,
                   selected: Bool = true, active: Bool = true) -> Bool {
            AnimePlaybackPolicy.canReuse(loaded: 7, requested: id, stopped: stopped,
                                         sessionMatches: matches, selected: selected, activeSource: active)
        }
        precondition(reuse() && !reuse(8) && !reuse(stopped: true))
        precondition(!reuse(matches: false) && !reuse(selected: false) && !reuse(active: false))
        print("Anime playback policy tests passed")
    }
}
