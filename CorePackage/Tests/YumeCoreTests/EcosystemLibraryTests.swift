import XCTest
import Foundation
@testable import YumeCore

final class EcosystemLibraryTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func key(_ n: Int, site: ContinuitySite = .manga) -> LibrarySyncKey {
        .init(site: site, kind: .favorite, identifier: String(n))
    }
    private func value(_ name: String) -> LibrarySyncValue { .favorite(.init(name: name, slug: "title-1")) }

    func testLegacyAndExplicitDeletion() throws {
        let k = key(1)
        var a = LibrarySyncLedger()
        try a.observe([k: value("One")], now: now)
        XCTAssertEqual(a.records.first?.updated, Date(timeIntervalSince1970: 0))
        var b = LibrarySyncLedger()
        try b.observe([k: value("One")], now: now)
        try a.observe([:], now: now.addingTimeInterval(1))
        XCTAssertNil(a.records.first?.value)
        let plan = LibrarySyncPlan.merge(local: b.records, remote: [a.records])
        XCTAssertEqual(plan.accepted, a.records)
        try b.accept(plan.accepted, now: now.addingTimeInterval(1))
        try b.observe([:], now: now.addingTimeInterval(2))
        XCTAssertTrue(LibrarySyncPlan.merge(local: b.records, remote: [a.records]).accepted.isEmpty)
    }

    func testIndependentSitesAndConflict() throws {
        let one = key(1), other = key(1, site: .anime)
        let a = LibrarySyncRecord(key: one, updated: now, value: value("A"))
        let b = LibrarySyncRecord(key: one, updated: now, value: value("B"))
        let c = LibrarySyncRecord(key: other, updated: now, value: value("A"))
        let plan = LibrarySyncPlan.merge(local: [a], remote: [[b, c]])
        XCTAssertEqual(plan.conflicts, 1)
        XCTAssertEqual(plan.accepted, [c])
        XCTAssertEqual(plan, LibrarySyncPlan.merge(local: [a], remote: [[c], [b]]))
    }

    func testChapterHistoryConvergesWithoutDuplicateCounting() {
        let k = LibrarySyncKey(site: .manga, kind: .readHistory, identifier: "2")
        let a = LibrarySyncRecord(key: k, updated: now, value: .readHistory([1, 2]))
        let b = LibrarySyncRecord(key: k, updated: now, value: .readHistory([2, 3]))
        let plan = LibrarySyncPlan.merge(local: [a], remote: [[b]])
        XCTAssertEqual(plan.accepted.first?.value, .readHistory([1, 2, 3]))
        XCTAssertEqual(plan.conflicts, 0)
    }

    func testInvalidMixedTypeAndPrivateIDs() throws {
        let wrong = LibrarySyncRecord(key: key(1), updated: now, value: .status("active"))
        XCTAssertFalse(wrong.valid(at: now))
        XCTAssertFalse(LibrarySyncRecord(key: key(500_000_000), updated: now, value: value("A")).valid(at: now))
        var ledger = LibrarySyncLedger()
        XCTAssertThrowsError(try ledger.observe([key(1): .favorite(.init(name: "A", slug: "../private"))], now: now))
        XCTAssertTrue(ledger.records.isEmpty)
    }

    func testRoundTripAndOptionalLibrary() throws {
        let progress = ContinuityEnvelope(deviceID: UUID(), created: now, records: [])
        let row = LibrarySyncRecord(key: key(1), updated: now, value: value("A"))
        let envelope = EcosystemEnvelope(progress: progress, library: [row])
        XCTAssertEqual(try EcosystemEnvelope.decode(envelope.encoded(now: now), now: now), envelope)
        XCTAssertThrowsError(try EcosystemEnvelope(progress: progress, library: [row, row]).encoded(now: now))
        XCTAssertNil(try EcosystemEnvelope.decode(EcosystemEnvelope(progress: progress, library: nil).encoded(now: now), now: now).library)
    }

    #if os(macOS)
    func testSeparateFilesAndBookmarkRoundTrip() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bookmark = try EcosystemFiles.bookmark(for: folder)
        let picked = try EcosystemFiles.folder(for: bookmark)
        let a = EcosystemEnvelope(progress: .init(deviceID: UUID(), records: []), library: nil)
        let b = EcosystemEnvelope(progress: .init(deviceID: UUID(), records: []), library: [])
        try EcosystemFiles.publish(a, to: picked)
        try EcosystemFiles.publish(b, to: picked)
        XCTAssertEqual(try EcosystemFiles.readFolder(picked, excluding: a.progress.deviceID), [b])
        let incompatible = EcosystemEnvelope(progress: .init(deviceID: a.progress.deviceID, accountScope: String(repeating: "a", count: 64), records: []), library: nil)
        XCTAssertThrowsError(try EcosystemFiles.publish(incompatible, to: picked))
    }
    #endif
}
