import Foundation

@main
struct DownloadQueuePolicyTests {
    static func main() throws {
        precondition(DownloadQueuePolicy.readKey(title: 42, site: "manga") == -42)
        precondition(DownloadQueuePolicy.readKey(title: 42, site: "hentai") == -500_000_042)
        precondition(DownloadQueuePolicy.readKey(title: 42, site: "ranobe") == 42)
        let a = DownloadKey(site: "manga", title: 1, chapter: 10)
        let b = DownloadKey(site: "ranobe", title: 1, chapter: 10)
        let c = DownloadKey(site: "manga", title: 2, chapter: 10)
        precondition(Set([a, b, c]).count == 3)
        let encoded = try JSONEncoder().encode(a)
        let decoded = try JSONDecoder().decode(DownloadKey.self, from: encoded)
        precondition(decoded == a)
        precondition(DownloadQueueState.running.restored == .queued)
        for state in [DownloadQueueState.queued, .paused, .failed] {
            let encoded = try JSONEncoder().encode(state)
            let restored = try JSONDecoder().decode(DownloadQueueState.self, from: encoded)
            precondition(restored.restored == state)
        }
        precondition(DownloadQueuePolicy.nextIndices(after: 0, count: 3, total: 10) == [1,2,3])
        precondition(DownloadQueuePolicy.nextIndices(after: 8, count: 5, total: 10) == [9])
        precondition(DownloadQueuePolicy.nextIndices(after: 9, count: 3, total: 10).isEmpty)
        precondition(DownloadQueuePolicy.nextIndices(after: -1, count: 3, total: 10).isEmpty)
        precondition(DownloadQueuePolicy.nextIndices(after: 0, count: 0, total: 10).isEmpty)
        precondition(DownloadQueuePolicy.nextIndices(after: 0, count: Int.max, total: 2) == [1])
        let manga = OfflineTitleKey(storage: .manga, title: 1)
        let ranobe = OfflineTitleKey(storage: .ranobe, title: 1)
        precondition(manga != ranobe)
        precondition(manga.matches(a) && !manga.matches(b) && !manga.matches(c))
        precondition(ranobe.matches(b) && !ranobe.matches(a))
        precondition(manga.matches(DownloadKey(site: "hentai", title: 1, chapter: 99)))
        precondition(!manga.matches(DownloadKey(site: "anime", title: 1, chapter: 99)))
        precondition(manga.protectionPrefix == "manga:1:")
        precondition(!"manga:10:2".hasPrefix(manga.protectionPrefix))
        precondition(OfflineTitleSelection.existing([manga, ranobe], available: [manga]) == [manga])
        precondition(OfflineTitleSelection.existing([manga], available: []).isEmpty)
        print("Download queue policy tests passed")
    }
}
