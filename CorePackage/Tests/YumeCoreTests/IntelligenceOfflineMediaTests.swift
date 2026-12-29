import Foundation
import XCTest
@testable import YumeCore

final class IntelligenceOfflineMediaTests: XCTestCase {
    func testRecommendationModesAndDiversity() {
        let f = DiscoveryTraits(genres: ["Fantasy"])
        let s = DiscoveryTraits(genres: ["Sci-fi"])
        let candidates = [DiscoveryCandidate(id: 1, traits: f), DiscoveryCandidate(id: 2, traits: f),
                          DiscoveryCandidate(id: 3, traits: s), DiscoveryCandidate(id: 4, traits: .init()),
                          DiscoveryCandidate(id: 5, traits: .init(genres: ["Horror"]))]
        let ranked = DiscoveryPolicy.rank(candidates, seeds: [.init(traits: f, rating: 9),
            .init(traits: s, rating: 9), .init(traits: .init(genres: ["Horror"]), status: "dropped")], excluded: [])
        XCTAssertEqual(DiscoveryPolicy.arrange(ranked, mode: .balanced, limit: 4).map(\.id), [1, 3, 2, 4])
        XCTAssertEqual(DiscoveryPolicy.arrange(ranked, mode: .explore, limit: 2).map(\.id), [4, 1])
        XCTAssertEqual(DiscoveryPolicy.arrange(ranked, reserved: [1], mode: .familiar, limit: 9).map(\.id), [2, 3, 4])
    }
    func testOfflineIdentityAndReserve() {
        let a = OfflineWorkKey(site: "manga", title: 1, chapter: 4)
        XCTAssertTrue(a.valid)
        XCTAssertNotEqual(a, .init(site: "hentai", title: 1, chapter: 4))
        XCTAssertNotEqual(a, .init(site: "manga", title: 2, chapter: 4))
        XCTAssertFalse(OfflineWorkKey(site: "anime", title: 1, chapter: 4).valid)
        XCTAssertEqual(OfflineWorkState.running.restored, .queued)
        XCTAssertFalse(OfflineWorkPolicy.hasRoom(used: 0, limit: 0, available: 1))
        XCTAssertTrue(OfflineWorkPolicy.hasRoom(used: 1, limit: 2, available: nil))
        XCTAssertFalse(OfflineWorkPolicy.retryHTTP(429))
        XCTAssertTrue(OfflineWorkPolicy.retryHTTP(503))
        XCTAssertFalse(OfflineWorkPolicy.retryNetwork(URLError(.cancelled)))
        XCTAssertEqual(OfflineWorkPolicy.trip(ids: [1,2,2,3,4], start: 0, count: 3, completed: [1], saved: [2], queued: [3]).targets, [4])
    }
    func testPortablePositionAndResume() {
        XCTAssertEqual(MediaContinuityPolicy.ordinalIndex(4, sourcePages: [1, nil, 4]), 2)
        XCTAssertNil(MediaContinuityPolicy.ordinalIndex(0, sourcePages: [0]))
        XCTAssertEqual(MediaContinuityPolicy.page(index: 99, count: 3), 2)
        XCTAssertEqual(MediaContinuityPolicy.fraction(.nan), 0)
        XCTAssertEqual(MediaContinuityPolicy.resume(95, duration: 100), 0)
        XCTAssertEqual(MediaContinuityPolicy.resume(92, duration: 100), 92)
        XCTAssertEqual(MediaContinuityPolicy.resume(35, duration: 100), 35)
        XCTAssertFalse(MediaContinuityPolicy.validProgress(position: 0, duration: 120))
    }
}
