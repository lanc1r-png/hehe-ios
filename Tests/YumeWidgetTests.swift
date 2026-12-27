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
        // Invalid constructed routes never fall back to file URLs or private sites.
        precondition(YumeWidgetRoute.resume(site: "hentai", id: 1).url == YumeWidgetRoute.settings.url)
        precondition(YumeWidgetRoute.release(site: "anime", id: 0).url == YumeWidgetRoute.settings.url)
        precondition(YumeWidgetRoute.contentRoute(primary: read.route, accessory: true, showLockTitles: false) == .settings)
        precondition(YumeWidgetRoute.contentRoute(primary: read.route, accessory: true, showLockTitles: true) == read.route)
        precondition(YumeWidgetRoute.contentRoute(primary: read.route, accessory: false, showLockTitles: false) == read.route)

        // Separate reading vs watching and deduplicate only within a site.
        let novel = YumeWidgetTitle(site: "ranobe", titleID: 1, title: "Novel", subtitle: "Chapter", updated: now)
        let anime = YumeWidgetTitle(site: "anime", titleID: 1, title: "Anime", subtitle: "Episode", updated: now)
        let older = YumeWidgetTitle(site: "manga", titleID: 1, title: "Older", subtitle: "Chapter",
                                   updated: now.addingTimeInterval(-3600))
        let mixed = YumeWidgetSnapshot(reading: [read, novel, anime, unsafe, older], watching: [novel, anime, unsafe])
        precondition(mixed.titles(.reading).map(\.id) == ["manga:1", "ranobe:1"])
        precondition(mixed.titles(.reading).first?.title == "Test")
        precondition(mixed.titles(.watching) == [anime])
        let futureCheck = YumeWidgetRelease(site: "anime", titleID: 3, title: "Test", label: "Future",
                                            date: now.addingTimeInterval(3600), exactTime: true, chapter: false,
                                            checked: now.addingTimeInterval(86400))
        precondition(!futureCheck.relevant(at: now))

        // Unexpanded or malformed App Group must fail closed, not switch containers.
        precondition(YumeWidgetStorage.resolveGroup(nil) == YumeWidgetStorage.defaultGroup)
        precondition(YumeWidgetStorage.resolveGroup("group.example.shared") == "group.example.shared")
        for invalid in ["", "group.", "$(YUME_APP_GROUP)", "group.a b", "group.a/b", "other.group"] {
            precondition(YumeWidgetStorage.resolveGroup(invalid) == nil)
        }
        precondition(YumeWidgetStorage.decodeSnapshot(data) == snapshot)
        precondition(YumeWidgetStorage.decodeSnapshot(Data()) == nil)
        precondition(YumeWidgetStorage.decodeSnapshot(Data("invalid".utf8)) == nil)
        precondition(YumeWidgetStorage.decodeSnapshot(Data(repeating: 0, count: YumeWidgetStorage.maxSnapshotBytes + 1)) == nil)
        precondition(YumeWidgetReadState.missing.snapshot == nil)
        precondition(YumeWidgetReadState.unavailable.snapshot == nil)
        precondition(YumeWidgetReadState.unreadable.snapshot == nil)
        precondition(YumeWidgetReadState.ready(snapshot).snapshot == snapshot)

        let progress = YumeDownloadPresentation(completed: 1, total: 4, pageDone: 2, pageTotal: 4, status: "Скачивается")
        precondition(progress.completed == 1 && progress.total == 4 && progress.fraction == 0.375)
        precondition(progress.status == "Скачивается")
        let over = YumeDownloadPresentation(completed: 8, total: 4, pageDone: 100, pageTotal: 1, status: "Personal title")
        precondition(over.completed == 4 && over.fraction == 1 && over.status == "Загрузки")
        let zero = YumeDownloadPresentation(completed: -1, total: -5, pageDone: -2, pageTotal: 4, status: "На паузе")
        precondition(zero.completed == 0 && zero.total == 0 && zero.fraction == 0)
        let clamp = YumeDownloadPresentation(completed: 1, total: 4, pageDone: 100, pageTotal: 4, status: "В очереди")
        precondition(clamp.fraction == 0.5)

        print("Yume widget tests passed")
    }
}
