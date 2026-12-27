import Foundation

@main
struct CoverRequestTests {
    static func main() async throws {
        let url = URL(string: "https://example.test/cover")!
        let a = CoverKey(url, 480, "a")
        precondition(a.cacheKey != CoverKey(url, 480, "b").cacheKey)
        precondition(a.cacheKey != CoverKey(url, 720, "a").cacheKey)
        let file = URL(fileURLWithPath: "/tmp/offline")
        precondition(CoverKey(file, 480, "a") == CoverKey(file, 480, "b"))
        let urls = (0..<20).map { url.appendingPathComponent(String($0)) }
        precondition(CoverRequestPolicy.candidates([file, urls[0]] + urls) == Array(urls.prefix(8)))

        for code in [200, 204, 400, 401, 403, 404, 410, 429, 501] {
            var count = 0
            let data = try await CoverRequestPolicy.bytes(background: false, wait: { _ in
                preconditionFailure("unexpected retry")
            }) {
                count += 1
                return (code == 204 ? Data() : Data([1]), code)
            }
            precondition(count == 1 && (data != nil) == (code == 200))
        }
        for background in [false, true] {
            var delays: [UInt64] = []
            var count = 0
            let data = try await CoverRequestPolicy.bytes(background: background, wait: { delays.append($0) }) {
                count += 1
                return (Data(), 503)
            }
            precondition(data == nil && count == (background ? 1 : 3))
            precondition(delays == (background ? [] : [500_000_000, 1_000_000_000]))
        }
        var count = 0
        let recovered = try await CoverRequestPolicy.bytes(background: false, wait: { _ in }) {
            count += 1
            if count == 1 { throw URLError(.timedOut) }
            return (Data([1]), 200)
        }
        precondition(recovered == Data([1]) && count == 2)
        do {
            _ = try await CoverRequestPolicy.bytes(background: false, wait: { _ in throw CancellationError() }) {
                count += 1
                return (Data(), 502)
            }
            preconditionFailure("cancelled backoff continued")
        } catch is CancellationError { precondition(count == 3) }
        print("CoverRequestPolicy tests passed")
    }
}
