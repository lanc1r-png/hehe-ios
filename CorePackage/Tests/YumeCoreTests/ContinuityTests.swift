import XCTest
import Foundation
@testable import YumeCore

final class ContinuityTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func row(_ position: Int, at: Int, site: ContinuitySite = .manga, id: Int = 1) -> ContinuityRecord {
        .init(key: .init(site: site, titleID: id), partID: 5, slug: "title-1", title: "Test", partLabel: "Chapter 5",
              updated: now.addingTimeInterval(Double(at)),
              reading: .init(position: position, block: 0, percent: 5))
    }
    func envelope(_ rows: [ContinuityRecord]) -> ContinuityEnvelope {
        .init(deviceID: UUID(), created: now, records: rows)
    }
    func testOlderCannotReplaceAndLaterRereadCanMoveBack() throws {
        let local = row(20, at: -20)
        let old = row(50, at: -30)
        let next = row(2, at: -1)
        XCTAssertTrue(ContinuityPlan.merge(local: [local], remote: [envelope([old])]).accepted.isEmpty)
        XCTAssertEqual(ContinuityPlan.merge(local: [local], remote: [envelope([old]), envelope([next])]).accepted, [next])
    }
    func testEqualTimeConflictAndSourceIdentity() {
        let local = row(20, at: -20)
        let other = row(2, at: -20)
        let ranobe = row(4, at: -20, site: .ranobe)
        let plan = ContinuityPlan.merge(local: [local], remote: [envelope([other, ranobe])])
        XCTAssertEqual(plan.conflicts, 1)
        XCTAssertEqual(plan.accepted, [ranobe])
        let first = envelope([local]), second = envelope([other])
        XCTAssertEqual(ContinuityPlan.merge(local: [], remote: [first, second]),
                       ContinuityPlan.merge(local: [], remote: [second, first]))
    }
    func testRoundTripAndValidation() throws {
        let file = envelope([row(3, at: -1)])
        XCTAssertEqual(try ContinuityEnvelope.decode(file.encoded(now: now), now: now), file)
        XCTAssertThrowsError(try envelope([row(3, at: -1), row(4, at: -1)]).encoded(now: now))
        XCTAssertThrowsError(try ContinuityEnvelope.decode(Data(repeating: 0, count: ContinuityEnvelope.maxBytes + 1), now: now))
        XCTAssertFalse(ContinuityRecord.safeSlug("../private"))
        XCTAssertFalse(ContinuityRecord.safeSlug("https://example.test/a"))
        XCTAssertFalse(ContinuityRecord.safeSlug("x%2Fy"))
        XCTAssertTrue(ContinuityRecord.safeSlug("title-42"))
    }
    func testAccountScopeAndHistoricalCompletion() throws {
        let wrong = ContinuityEnvelope(deviceID: UUID(), accountScope: "other", created: now, records: [])
        XCTAssertThrowsError(try wrong.encoded(now: now))
        let account = ContinuityEnvelope(deviceID: UUID(), accountScope: String(repeating: "a", count: 64), created: now, records: [])
        XCTAssertEqual(try ContinuityEnvelope.decode(account.encoded(now: now), now: now), account)
        let finished = WatchProgress(position: 99, duration: 100, updated: now)
        let reread = try XCTUnwrap(WatchProgress.updating(finished, position: 10, duration: 100, now: now))
        XCTAssertTrue(reread.finished)
        XCTAssertFalse(reread.currentlyFinished)
    }
    #if os(macOS)
    func testFolderPublishesOnlyOwnDevice() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let one = ContinuityEnvelope(deviceID: UUID(), records: [])
        let two = ContinuityEnvelope(deviceID: UUID(), records: [])
        try ContinuityFiles.publish(one, to: folder)
        try ContinuityFiles.publish(two, to: folder)
        XCTAssertEqual(try ContinuityFiles.readFolder(folder, excluding: one.deviceID), [two])
        let incompatible = ContinuityEnvelope(deviceID: one.deviceID, accountScope: String(repeating: "a", count: 64), records: [])
        XCTAssertThrowsError(try ContinuityFiles.publish(incompatible, to: folder))
        XCTAssertEqual(try ContinuityFiles.readFolder(folder, excluding: two.deviceID), [one])
    }
    #endif
}
