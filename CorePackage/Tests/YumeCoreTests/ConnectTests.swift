import XCTest
@testable import YumeCore

final class ConnectTests: XCTestCase {
    let now = 1_800_000_000
    let a = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let b = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    let key = ConnectKey(site: .manga, titleID: 17)
    func snapshot(_ count: Int, id: UUID? = nil, scope: String = "guest", generated: Int? = nil,
                  checked: Int? = nil, unread: Int = 1) -> ConnectSnapshot {
        .init(deviceID: id ?? a, scope: scope, generatedAt: generated ?? now,
              favorites: [.init(key: key, title: "Тайтл", status: .active, unread: unread, total: count, checkedAt: checked ?? now)],
              resume: [.init(key: key, title: "Тайтл", partID: 99, partLabel: "Глава 3", percent: 40, updatedAt: generated ?? now)],
              libraryTruncated: false)
    }
    func testRoundtripAndPrivacyContract() throws {
        let value = snapshot(10)
        let bytes = try value.encoded(now: now)
        XCTAssertEqual(try ConnectSnapshot.decode(bytes, now: now), value)
        let json = String(decoding: bytes, as: UTF8.self)
        for forbidden in ["token", "slug", "note", "bookmark", "url", "sourcePage"] { XCTAssertFalse(json.contains(forbidden)) }
        XCTAssertEqual(value.suggestions.map(\.key), [key])
        XCTAssertThrowsError(try ConnectSnapshot.decode(Data(repeating: 0, count: ConnectSnapshot.maxBytes + 1), now: now))
    }
    func testMixedScopeStaleAndBounds() throws {
        XCTAssertThrowsError(try ConnectSnapshot.latest([snapshot(1), snapshot(2, id: b, scope: String(repeating: "a", count: 64))], now: now))
        let staleAt = now - ConnectSnapshot.displaySeconds - 1
        let stale = snapshot(1, generated: staleAt, checked: staleAt)
        XCTAssertFalse(stale.isLive(now: now))
        XCTAssertNil(try ConnectSnapshot.latest([stale], now: now))
        XCTAssertThrowsError(try snapshot(1, generated: now + 301).encoded(now: now))
        XCTAssertThrowsError(try snapshot(1, unread: -1).encoded(now: now))
        XCTAssertTrue(ConnectSnapshot.label(String(repeating: "あ", count: 500)).utf8.count <= 384)
        XCTAssertFalse(ConnectSnapshot.label("a\nb").contains("\n"))
    }
    func testReleaseBaselineDedupAndDeviceChange() {
        var tracker = ConnectReleaseTracker()
        XCTAssertFalse(tracker.observe(snapshot(10), now: now))
        XCTAssertTrue(tracker.observe(snapshot(11), now: now))
        XCTAssertFalse(tracker.observe(snapshot(11), now: now))
        XCTAssertFalse(tracker.observe(snapshot(8), now: now))
        XCTAssertFalse(tracker.observe(snapshot(15, id: b), now: now))
        XCTAssertFalse(tracker.observe(snapshot(12), now: now))
        XCTAssertTrue(tracker.observe(snapshot(16, id: b), now: now))
        XCTAssertFalse(tracker.observe(snapshot(17, id: b, checked: now - 1000), now: now))
        XCTAssertFalse(tracker.observe(snapshot(18, scope: String(repeating: "a", count: 64)), now: now))
    }
    func testStrictResumeRoute() {
        let route = ConnectResumeRoute(key: key, partID: 99)
        XCTAssertEqual(route.url.flatMap(ConnectResumeRoute.init), route)
        for raw in ["https://resume/manga/17/99", "yume-connect://resume/hentai/17/99",
                    "yume-connect://resume/manga/17/99?token=x", "yume-connect://resume/manga/017/99",
                    "yume-connect://resume/manga/17/99/","yume-connect://resume/manga/0/99",
                    "yume-connect://resume/manga/%31%37/99", "yume-connect://user@resume/manga/17/99"] {
            XCTAssertNil(URL(string: raw).flatMap(ConnectResumeRoute.init))
        }
    }
    #if os(macOS)
    func testQuietPublisherAndDeviceLimit() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = ConnectSnapshot.timestamp() - 240
        func sample(_ offset: Int, _ changed: Bool = false, device: UUID? = nil) -> ConnectSnapshot {
            .init(deviceID: device ?? a, scope: "guest", generatedAt: start + offset,
                  favorites: [], resume: [], libraryTruncated: changed)
        }
        try ConnectFiles.publish(sample(0), to: folder)
        try ConnectFiles.publish(sample(60), to: folder)
        XCTAssertEqual(try ConnectFiles.readFolder(folder), [sample(0)])
        try ConnectFiles.publish(sample(180), to: folder)
        XCTAssertEqual(try ConnectFiles.readFolder(folder), [sample(180)])
        try ConnectFiles.publish(sample(181, true), to: folder)
        XCTAssertEqual(try ConnectFiles.readFolder(folder), [sample(181, true)])
        for _ in 1...11 { try ConnectFiles.publish(sample(182, device: UUID()), to: folder) }
        XCTAssertThrowsError(try ConnectFiles.publish(sample(183, device: UUID()), to: folder))
        try ConnectFiles.publish(sample(184), to: folder)
        XCTAssertEqual(try ConnectFiles.readFolder(folder).count, 12)
    }

    func testFileTransportAndRevocation() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let current = ConnectSnapshot.timestamp()
        let x = snapshot(10, generated: current, checked: current)
        let y = snapshot(11, id: b, generated: current, checked: current)
        try ConnectFiles.publish(x, to: folder)
        try ConnectFiles.publish(y, to: folder)
        XCTAssertEqual(try ConnectFiles.readFolder(folder).count, 2)
        XCTAssertThrowsError(try ConnectFiles.publish(snapshot(12, id: b, scope: String(repeating: "b", count: 64), generated: current, checked: current), to: folder))
        try ConnectFiles.revoke(deviceID: a, scope: "guest", from: folder)
        XCTAssertEqual(try ConnectFiles.readFolder(folder), [y])
    }
    #endif
}
