import Foundation
import XCTest
@testable import YumeCore

final class HubTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testStatusPrecedenceAndAge() {
        func status(configured: Bool = true, enabled: Bool = true, permitted: Bool = true,
                    busy: Bool = false, media: Bool = false, failed: Bool = false, last: Date? = nil) -> HubChannelStatus {
            .resolve(configured: configured, enabled: enabled, permitted: permitted,
                     busy: busy, mediaActive: media, failed: failed, lastSuccess: last, now: now)
        }
        XCTAssertEqual(status(configured: false, last: now), .disconnected)
        XCTAssertEqual(status(enabled: false, busy: true), .working)
        XCTAssertEqual(status(enabled: false, failed: true), .cleanupRequired)
        XCTAssertEqual(status(permitted: false, failed: true, last: now), .paused)
        XCTAssertEqual(status(media: true, failed: true, last: now), .failed)
        XCTAssertEqual(status(media: true), .mediaDeferred)
        XCTAssertEqual(status(), .awaitingCheck)
        XCTAssertEqual(status(last: now), .ready)
        XCTAssertEqual(status(last: now.addingTimeInterval(-901)), .stale)
        XCTAssertEqual(status(last: now.addingTimeInterval(301)), .stale)
    }

    func testDeviceProjectionIsUniqueAndNotOwn() {
        let own = UUID(), a = UUID(), b = UUID()
        let older = HubDeviceFile(id: a, publishedAt: now.addingTimeInterval(-100), progressCount: 3, includesLibrary: false)
        let newer = HubDeviceFile(id: a, publishedAt: now, progressCount: 2, includesLibrary: true)
        let other = HubDeviceFile(id: b, publishedAt: now.addingTimeInterval(-200), progressCount: 1, includesLibrary: false)
        let local = HubDeviceFile(id: own, publishedAt: now, progressCount: 4, includesLibrary: true)
        let projected = HubDeviceFile.project([older, other, newer, local], excluding: own)
        XCTAssertEqual(projected, [newer, other])
        XCTAssertEqual(projected[0].shortID, String(a.uuidString.prefix(8)))
    }

    #if os(macOS)
    func testLocalFallbackSeparateFoldersAndNoOverwriteForeignFile() throws {
        let docs = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: docs) }
        let backup = docs.appendingPathComponent("Yume-backup.plist")
        let marker = Data("backup".utf8)
        try marker.write(to: backup)
        try HubLocalFiles.probe(documents: docs)
        let dir = try HubLocalFiles.folder(documents: docs, kind: .exchange)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: dir.path).isEmpty)
        let connect = try HubLocalFiles.folder(documents: docs, kind: .connect, create: true)
        XCTAssertNotEqual(dir, connect)
        let id = UUID()
        let record = ContinuityEnvelope(deviceID: id, records: [])
        let outgoing = try HubLocalFiles.writeProgress(record, documents: docs)
        XCTAssertEqual(outgoing.lastPathComponent, HubLocalFiles.outboundName)
        XCTAssertEqual(try ContinuityFiles.readFile(outgoing), record)
        let replacement = ContinuityEnvelope(deviceID: id, records: [])
        XCTAssertEqual(try HubLocalFiles.writeProgress(replacement, documents: docs), outgoing)
        let foreign = ContinuityEnvelope(deviceID: UUID(), accountScope: String(repeating: "a", count: 64), records: [])
        XCTAssertThrowsError(try HubLocalFiles.writeProgress(foreign, documents: docs))
        XCTAssertEqual(try ContinuityFiles.readFile(outgoing), replacement)
        let incoming = dir.appendingPathComponent(HubLocalFiles.inboundName)
        try FileManager.default.copyItem(at: outgoing, to: incoming)
        XCTAssertEqual(try HubLocalFiles.incoming(documents: docs), incoming)
        XCTAssertEqual(try Data(contentsOf: backup), marker)
    }

    func testLocalFallbackRejectsSymlinkAndOversize() throws {
        let docs = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: docs, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: docs) }
        let target = docs.appendingPathComponent("target")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        let link = docs.appendingPathComponent(HubLocalFiles.Kind.exchange.rawValue)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        XCTAssertThrowsError(try HubLocalFiles.folder(documents: docs, kind: .exchange))
        try FileManager.default.removeItem(at: link)
        let dir = try HubLocalFiles.folder(documents: docs, kind: .exchange, create: true)
        let incoming = dir.appendingPathComponent(HubLocalFiles.inboundName)
        try Data(repeating: 0, count: ContinuityEnvelope.maxBytes + 1).write(to: incoming)
        XCTAssertThrowsError(try HubLocalFiles.incoming(documents: docs))
        let outgoing = dir.appendingPathComponent(HubLocalFiles.outboundName)
        let targetFile = target.appendingPathComponent("untouched")
        try Data("keep".utf8).write(to: targetFile)
        try FileManager.default.createSymbolicLink(at: outgoing, withDestinationURL: targetFile)
        XCTAssertThrowsError(try HubLocalFiles.writeProgress(.init(deviceID: UUID(), records: []), documents: docs))
        XCTAssertEqual(try Data(contentsOf: targetFile), Data("keep".utf8))
    }
    #endif
}
