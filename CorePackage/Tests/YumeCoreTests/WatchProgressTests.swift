import Foundation
import XCTest
@testable import YumeCore

final class WatchProgressTests: XCTestCase {
    func testLegacyProgressAndRewatch() throws {
        let legacy = Data(#"{"position":95,"duration":100,"updated":0}"#.utf8)
        let old = try JSONDecoder().decode(WatchProgress.self, from: legacy)
        XCTAssertTrue(old.finished)
        XCTAssertNil(old.everFinished)
        let next = try XCTUnwrap(WatchProgress.updating(old, position: 10, duration: 100))
        XCTAssertEqual(next.position, 10)
        XCTAssertTrue(next.finished)
        XCTAssertEqual(try JSONDecoder().decode(WatchProgress.self, from: JSONEncoder().encode(next)), next)
    }

    func testInvalidAndUnknownDuration() throws {
        let old = WatchProgress(position: 20, duration: 100, updated: Date())
        XCTAssertNil(WatchProgress.updating(old, position: .nan, duration: 100))
        XCTAssertNil(WatchProgress.updating(old, position: -1, duration: 100))
        XCTAssertEqual(WatchProgress.updating(old, position: 120, duration: .nan)?.position, 100)
        XCTAssertEqual(WatchProgress.updating(old, position: 35, duration: 0)?.duration, 100)
        XCTAssertEqual(WatchProgress.updating(nil, position: 4, duration: .infinity)?.duration, 0)
        XCTAssertEqual(WatchProgress.timeLabel(.infinity), "0:00")
        XCTAssertEqual(WatchProgress.timeLabel(3661), "1:01:01")
    }
}
