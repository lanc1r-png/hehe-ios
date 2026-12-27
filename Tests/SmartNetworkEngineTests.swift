import Foundation

private final class StubHTTP: URLProtocol {
    static let lock = NSLock()
    static var hits: [String: Int] = [:]
    static func count(_ path: String) -> Int {
        lock.lock(); defer { lock.unlock() }; return hits[path, default: 0]
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let path = request.url!.path
        Self.lock.lock()
        Self.hits[path, default: 0] += 1
        let hit = Self.hits[path, default: 0]
        Self.lock.unlock()
        let status = (path == "/limited" || path == "/write" || path == "/prefetch-limit") && hit == 1 ? 429 : 200
        let metadata = path == "/api/constants" || path == "/api/manga"
        let cacheControl = metadata && request.url?.query != "no-store" ? "private, max-age=60" : "no-store"
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, let client = self.client, let url = self.request.url else { return }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Retry-After": "1", "Cache-Control": cacheControl, "Content-Type": "application/json"])!
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: Data("ok".utf8))
            client.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

/// Explicit response gates let a newer request finish before an older one
/// without sleeps that assume the network or actor will run in a given order.
private final class ControlledHTTP: URLProtocol {
    static let lock = NSLock()
    static var hits: [String: Int] = [:]
    static var pending: [String: [Int: () -> Void]] = [:]

    static func count(_ key: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        return hits[key, default: 0]
    }

    static func release(_ key: String, _ index: Int) {
        lock.lock()
        let action = pending[key]?.removeValue(forKey: index)
        lock.unlock()
        guard let action else { preconditionFailure("missing controlled response: \(key) #\(index)") }
        action()
    }

    static func waitFor(_ key: String, _ index: Int) async throws {
        for _ in 0..<300 {
            if count(key) >= index { return }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        preconditionFailure("request did not start: \(key) #\(index)")
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let url = request.url!
        let key = url.query ?? ""
        Self.lock.lock()
        let index = Self.hits[key, default: 0] + 1
        Self.hits[key] = index
        let control = (key == "race-refresh-erase" && index == 1) ? "no-store" : "private, max-age=60"
        Self.pending[key, default: [:]][index] = { [self] in
            guard let client = self.client else { return }
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                           headerFields: ["Cache-Control": control, "Content-Type": "application/json"])!
            client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client.urlProtocol(self, didLoad: Data(String(index).utf8))
            client.urlProtocolDidFinishLoading(self)
        }
        Self.lock.unlock()
    }
    override func stopLoading() {}
}

@main
struct SmartNetworkEngineTests {
    static func isolatedRace(_ query: String, invalidation: Bool, mutation: Bool = false) async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [ControlledHTTP.self]
        let session = URLSession(configuration: cfg)
        let engine = SmartNetworkEngine()
        let req = URLRequest(url: URL(string: "https://api.cdnlibs.org/api/anime?\(query)")!)
        let old = Task { try await engine.data(for: req, session: session, coalesce: true, cacheMetadata: true) }
        try await ControlledHTTP.waitFor(query, 1)
        if mutation {
            var write = URLRequest(url: URL(string: "https://api.cdnlibs.org/api/changes?race-mutation-write")!)
            write.httpMethod = "POST"
            let writeRequest = write
            let writeTask = Task { try await engine.data(for: writeRequest, session: session, coalesce: true) }
            try await ControlledHTTP.waitFor("race-mutation-write", 1)
            ControlledHTTP.release("race-mutation-write", 1)
            _ = try await writeTask.value
        } else if invalidation {
            await engine.clearMetadataCache()
        }
        let fresh = Task {
            try await engine.data(for: req, session: session, coalesce: true,
                                  cacheMetadata: true, refresh: !invalidation && !mutation)
        }
        try await ControlledHTTP.waitFor(query, 2)
        // It must be possible for ordinary callers to coalesce with the new
        // read, but never with the held pre-invalidation/refresh one.
        let follower = Task { try await engine.data(for: req, session: session, coalesce: true, cacheMetadata: true) }
        for _ in 0..<300 {
            if (await engine.snapshot()).joined == 1 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let waiting = await engine.snapshot()
        precondition(waiting.joined == 1)
        precondition(ControlledHTTP.count(query) == 2)

        // Complete the authoritative read first, then the obsolete one.
        ControlledHTTP.release(query, 2)
        let newResponse = try await fresh.value
        let followerResponse = try await follower.value
        precondition(newResponse.0 == Data("2".utf8))
        precondition(followerResponse.0 == Data("2".utf8))
        ControlledHTTP.release(query, 1)
        let oldResponse = try await old.value
        precondition(oldResponse.0 == Data("1".utf8))

        // The obsolete completion must neither overwrite nor evict the cache.
        let snapshot = await engine.snapshot()
        precondition(snapshot.cacheEntries == 1)
        let cached = try await engine.data(for: req, session: session, coalesce: true, cacheMetadata: true)
        precondition(cached.0 == Data("2".utf8))
        precondition(ControlledHTTP.count(query) == 2)
    }

    static func explicitCookieDoesNotJoin() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [ControlledHTTP.self]
        let session = URLSession(configuration: cfg)
        let engine = SmartNetworkEngine()
        let query = "race-cookie"
        var req = URLRequest(url: URL(string: "https://api.cdnlibs.org/api/anime?\(query)")!)
        req.setValue("test=value", forHTTPHeaderField: "Cookie")
        let request = req
        let first = Task { try await engine.data(for: request, session: session, coalesce: true, cacheMetadata: true) }
        try await ControlledHTTP.waitFor(query, 1)
        let second = Task { try await engine.data(for: request, session: session, coalesce: true, cacheMetadata: true) }
        try await ControlledHTTP.waitFor(query, 2)
        ControlledHTTP.release(query, 1)
        ControlledHTTP.release(query, 2)
        _ = try await first.value
        _ = try await second.value
        let snapshot = await engine.snapshot()
        precondition(snapshot.joined == 0 && snapshot.cacheEntries == 0)
    }

    static func coverPromotion() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [ControlledHTTP.self]
        let session = URLSession(configuration: cfg)
        let engine = SmartNetworkEngine()
        let hold = URLRequest(url: URL(string: "https://images.example/file?holding")!)
        let cover = URLRequest(url: URL(string: "https://images.example/file?promoted")!)
        let first = Task { try await engine.data(for: hold, session: session, background: true) }
        try await ControlledHTTP.waitFor("holding", 1)
        let prefetch = Task {
            try await engine.data(for: cover, session: session, background: true, coalesce: true, speculative: true)
        }
        for _ in 0..<300 {
            if await engine.snapshot().hosts.first?.queued == 1 { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let visible = Task { try await engine.data(for: cover, session: session, coalesce: true) }
        // Only a foreground subscriber may start before the background slot opens.
        try await ControlledHTTP.waitFor("promoted", 1)
        let snapshot = await engine.snapshot()
        precondition(snapshot.joined == 1 && snapshot.sent == 2)
        prefetch.cancel()
        do { _ = try await prefetch.value; preconditionFailure("prefetch survived cancellation") }
        catch is CancellationError {}
        ControlledHTTP.release("promoted", 1)
        _ = try await visible.value
        ControlledHTTP.release("holding", 1)
        _ = try await first.value
        precondition(ControlledHTTP.count("promoted") == 1)
    }

    static func main() async throws {
        let now = Date(timeIntervalSince1970: 0)
        precondition(SmartNetworkPolicy.retryAfter("120", now: now, strikes: 1) == 120)
        precondition(SmartNetworkPolicy.retryAfter("Thu, 01 Jan 1970 00:01:00 GMT", now: now, strikes: 1) == 60)
        precondition(SmartNetworkPolicy.retryAfter(nil, now: now, strikes: 2) == 30)
        precondition(SmartNetworkPolicy.retryAfter("nan", now: now, strikes: 1) == 15)
        precondition(SmartNetworkPolicy.backgroundSlots(api: true, strikes: 0, download: true) == 1)
        precondition(SmartNetworkPolicy.backgroundSlots(api: false, strikes: 0, download: true) == 2)
        precondition(SmartNetworkPolicy.backgroundSlots(api: false, strikes: 1, download: true) == 1)
        precondition(SmartNetworkPolicy.backgroundSlots(api: false, strikes: 0, download: false) == 1)
        precondition(SmartNetworkPolicy.spacing(strikes: 2, background: false, api: true) >
                     SmartNetworkPolicy.spacing(strikes: 0, background: false, api: true))
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubHTTP.self]
        let session = URLSession(configuration: cfg)
        let engine = SmartNetworkEngine()
        func request(_ host: String, _ path: String) -> URLRequest {
            URLRequest(url: URL(string: "https://\(host)\(path)")!)
        }
        let same = request("api.cdnlibs.org", "/same")
        async let a = engine.data(for: same, session: session, coalesce: true)
        async let b = engine.data(for: same, session: session, coalesce: true)
        _ = try await (a, b)
        precondition(StubHTTP.count("/same") == 1)
        var one = request("api.cdnlibs.org", "/account")
        one.setValue("Bearer A", forHTTPHeaderField: "Authorization")
        var two = one
        two.setValue("Bearer B", forHTTPHeaderField: "Authorization")
        let first = one, second = two
        async let x = engine.data(for: first, session: session, coalesce: true)
        async let y = engine.data(for: second, session: session, coalesce: true)
        _ = try await (x, y)
        precondition(StubHTTP.count("/account") == 2)
        var manga = request("api.cdnlibs.org", "/api/manga")
        manga.setValue("1", forHTTPHeaderField: "Site-Id")
        var ranobe = manga
        ranobe.setValue("3", forHTTPHeaderField: "Site-Id")
        _ = try await engine.data(for: manga, session: session, coalesce: true, cacheMetadata: true)
        _ = try await engine.data(for: manga, session: session, coalesce: true, cacheMetadata: true)
        precondition(StubHTTP.count("/api/manga") == 1)
        _ = try await engine.data(for: ranobe, session: session, coalesce: true, cacheMetadata: true)
        precondition(StubHTTP.count("/api/manga") == 2)
        _ = try await engine.data(for: manga, session: session, coalesce: true, cacheMetadata: true, refresh: true)
        precondition(StubHTTP.count("/api/manga") == 3)
        var signedIn = manga
        signedIn.setValue("Bearer another-account", forHTTPHeaderField: "Authorization")
        _ = try await engine.data(for: signedIn, session: session, coalesce: true, cacheMetadata: true)
        precondition(StubHTTP.count("/api/manga") == 4)
        let noStore = URLRequest(url: URL(string: "https://api.cdnlibs.org/api/constants?no-store")!)
        _ = try await engine.data(for: noStore, session: session, coalesce: true, cacheMetadata: true)
        _ = try await engine.data(for: noStore, session: session, coalesce: true, cacheMetadata: true)
        precondition(StubHTTP.count("/api/constants") == 2)
        let stats = await engine.snapshot()
        precondition(stats.cacheHits == 1 && stats.cacheEntries == 3)
        await engine.clearMetadataCache()
        let emptied = await engine.snapshot()
        precondition(emptied.cacheEntries == 0)
        let limited = request("api.cdnlibs.org", "/limited")
        let pending = Task { try await engine.data(for: limited, session: session) }
        while StubHTTP.count("/limited") == 0 { try await Task.sleep(nanoseconds: 20_000_000) }
        try await Task.sleep(nanoseconds: 200_000_000)
        let other = try await engine.data(for: request("other.example", "/independent"), session: session)
        precondition((other.1 as? HTTPURLResponse)?.statusCode == 200)
        precondition(StubHTTP.count("/limited") == 1)
        let cancelled = Task { try await engine.data(for: request("api.cdnlibs.org", "/cancel"), session: session) }
        cancelled.cancel()
        do { _ = try await cancelled.value; preconditionFailure("cancelled request completed") }
        catch is CancellationError {}
        let resumed = try await pending.value
        precondition((resumed.1 as? HTTPURLResponse)?.statusCode == 200)
        precondition(StubHTTP.count("/limited") == 2 && StubHTTP.count("/cancel") == 0)
        var write = request("other.example", "/write")
        write.httpMethod = "POST"
        let result = try await engine.data(for: write, session: session, coalesce: true)
        precondition((result.1 as? HTTPURLResponse)?.statusCode == 429)
        precondition(StubHTTP.count("/write") == 1)
        try await isolatedRace("race-invalidate", invalidation: true)
        try await isolatedRace("race-mutation", invalidation: false, mutation: true)
        try await isolatedRace("race-refresh", invalidation: false)
        try await isolatedRace("race-refresh-erase", invalidation: false)
        try await explicitCookieDoesNotJoin()
        try await coverPromotion()
        let warm = request("cdn.example", "/prefetch-limit")
        let limitedCover = try await engine.data(for: warm, session: session, background: true,
                                                 coalesce: true, speculative: true)
        precondition((limitedCover.1 as? HTTPURLResponse)?.statusCode == 429)
        precondition(StubHTTP.count("/prefetch-limit") == 1)
        do {
            _ = try await engine.data(for: request("cdn.example", "/skip"), session: session,
                                      background: true, coalesce: true, speculative: true)
            preconditionFailure("speculative read was queued during cooldown")
        } catch is CancellationError {}
        precondition(StubHTTP.count("/skip") == 0)
        print("Smart network tests passed")
    }
}
