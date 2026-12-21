import Foundation

@main
struct YumeWidgetTests {
    static func main() throws {
        let routes: [YumeWidgetRoute] = [.settings, .downloads, .resume(site: "manga", id: 17),
                                        .resume(site: "ranobe", id: 17), .release(site: "anime", id: 8)]
        for route in routes {
            precondition(YumeWidgetRoute(url: route.url) == route)
        }
        for bad in ["https://resume/manga/7", "yume-widget://resume/hentai/7", "yume-widget://resume/manga/-1",
                    "yume-widget://resume/manga/0", "yume-widget://resume/manga/7?url=https://a.com",
                    "yume-widget://resume/manga/7/extra", "yume-widget://x/manga/7", "yume-widget://downloads/extra"] {
            precondition(YumeWidgetRoute(url: URL(string: bad)!) == nil)
        }
        let now = Date()
        let read = YumeWidgetTitle(site: "manga", titleID: 1, title: "Test", subtitle: "Chapter", updated: now, percent: 40)
        let unsafe = YumeWidgetTitle(site: "hentai", titleID: 1, title: "Test", subtitle: "Chapter", updated: now, percent: 200)
        let fresh = YumeWidgetRelease(site: "anime", titleID: 2, title: "Test", label: "Episode 2",
                                     date: now.addingTimeInterval(3600), exactTime: true, chapter: false, checked: now)
        let chapter = YumeWidgetRelease(site: "manga", titleID: 1, title: "Test", label: "Chapter",
                                       date: now.addingTimeInterval(-3600), exactTime: false, chapter: true, checked: now)
        let snapshot = YumeWidgetSnapshot(reading: [read, unsafe], releases: [fresh, chapter])
        precondition(snapshot.titles(.reading).map(\.titleID) == [1])
        precondition(read.safeProgress == 0.4 && unsafe.safeProgress == nil)
        precondition(snapshot.upcoming(at: now) == [fresh])
        precondition(snapshot.recentChapters(at: now) == [chapter])
        precondition(snapshot.upcoming(at: now.addingTimeInterval(3601)).isEmpty)
        precondition(snapshot.recentChapters(at: now.addingTimeInterval(86400)).isEmpty)
        precondition(!snapshot.showLockTitles)
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(YumeWidgetSnapshot.self, from: data)
        precondition(decoded == snapshot)
        print("Yume widget tests passed")
    }
}
