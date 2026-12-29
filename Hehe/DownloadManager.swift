import SwiftUI
import Network
import ImageIO
import YumeCore

// MARK: - Ранобэ: очередь загрузок
final class BackgroundBox {
    var id = UIBackgroundTaskIdentifier.invalid
}

@MainActor
final class DownloadProgress: ObservableObject {
    @Published var status = ""
    @Published var pageDone = 0
    @Published var pageTotal = 0
    @Published var bytes = 0
    @Published var speed = 0
    private var started = Date()
    func reset(total: Int = 0) {
        pageDone = 0; pageTotal = total; bytes = 0; speed = 0; started = Date()
    }
    func completed(bytes n: Int) {
        if n > 0 { pageDone += 1; bytes += n }
        speed = Int(Double(bytes) / max(1, Date().timeIntervalSince(started)))
    }
}

@MainActor
final class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    struct Job: Codable, Identifiable {
        let novel: Anime
        let chapters: [NovelChapter]
        let chapter: NovelChapter
        let siteKey: String
        var state: DownloadQueueState = .queued
        var error: String? = nil
        var repair = false

        var site: LibSite {
            switch siteKey {
            case "manga": return .manga
            case "hentai": return .hentai
            default: return .ranobe
            }
        }
        @MainActor var store: OfflineStore { site.isManga ? .manga : .shared }
        var id: DownloadKey { DownloadKey(site: siteKey, title: novel.id, chapter: chapter.id) }
    }

    @Published private(set) var jobs: [Job] = []
    @Published private(set) var restoringQueue = true
    private var restoration: Task<Void, Never>?
    private var deferred: [() -> Void] = []
    private var queueBlocked = false
    private let queueWriter = SnapshotWriter<[Job]>()
    private var saveLease: StorageBackgroundTask?
    private let queueWarning = "Не удалось прочитать очередь. Исходный файл сохранён. Повторите после разблокировки устройства."

    @Published private(set) var current: DownloadKey?
    @Published private(set) var total = 0
    @Published private(set) var done = 0
    @Published private(set) var paused = false
    @Published private(set) var networkReady = false
    @Published private(set) var wifi = false
    @Published private(set) var titleRules: [String: Int] = [:]
    @Published private(set) var protectedChapters: Set<String> = []
    @Published private(set) var keptTitles: Set<String> = []
    @Published private(set) var deletingTitles: Set<OfflineTitleKey> = []
    let progress = DownloadProgress()
    var status: String {
        get { progress.status }
        set { progress.status = newValue }
    }
    @Published var notice: String?
    private var worker: Task<Void, Never>?
    private var waitingForForeground = false
    private let monitor = NWPathMonitor()
    private(set) var expensive = false
    private let defaults = UserDefaults.standard
    private let queueURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("download-queue-v2.json")

    init() {
        let d = UserDefaults.standard
        paused = d.bool(forKey: "off.queuePaused")
        titleRules = (d.dictionary(forKey: "off.titleRules") as? [String: Int]) ?? [:]
        protectedChapters = Set(d.stringArray(forKey: "off.protected") ?? [])
        keptTitles = Set(d.stringArray(forKey: "off.keepTitles") ?? [])
        restoreQueue()
        monitor.pathUpdateHandler = { [weak self] path in
            let ready = path.status == .satisfied
            let onWifi = path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet)
            let exp = path.isExpensive
            Task { @MainActor in
                guard let self else { return }
                self.expensive = exp
                self.wifi = onWifi
                self.networkReady = ready
                if !self.canDownload { self.interruptCurrent() }
                self.startIfNeeded()
                self.syncActivity(force: true)
            }
        }
        monitor.start(queue: DispatchQueue(label: "hehe.netmonitor"))
    }

    private func restoreQueue() {
        guard restoration == nil else { return }
        restoringQueue = true
        let url = queueURL
        restoration = Task {
            do {
                var restored = try await StorageIO.perform(on: StorageIO.downloads) {
                    var jobs = try QueueFile.read(Job.self, at: url)
                    for i in jobs.indices { jobs[i].state = jobs[i].state.restored }
                    return jobs
                }
                for manga in Set(restored.map({ $0.site.isManga })) {
                    await OfflineStore.prepare(manga: manga)
                }
                restored.removeAll { !$0.store.writeBlocked && $0.store.isDownloaded($0.novel.id, $0.chapter.id) && !$0.repair }
                jobs = restored
                total = restored.count
                queueBlocked = false
                if notice == queueWarning { notice = nil }
            } catch {
                queueBlocked = true
                notice = queueWarning
            }
            restoringQueue = false
            let commands = deferred
            deferred.removeAll()
            restoration = nil
            guard !queueBlocked else { return }
            for command in commands { command() }
            startIfNeeded()
            syncActivity(force: true)
        }
    }

    var canDownload: Bool {
        networkReady && (!Settings.bool("off.wifi", false) || wifi)
    }
    var queuedCount: Int { jobs.filter { $0.state == .queued }.count }
    var failedCount: Int { jobs.filter { $0.state == .failed }.count }
    func job(novel: Int, chapter: Int, site: LibSite = .current) -> Job? {
        jobs.first { $0.id == DownloadKey(site: site.key, title: novel, chapter: chapter) }
    }
    private func persistQueue() {
        guard !restoringQueue, !queueBlocked else { return }
        if saveLease == nil { saveLease = StorageBackgroundTask("yume.queue.save") }
        let url = queueURL
        queueWriter.submit(jobs, save: { snapshot in
            try await StorageIO.perform(on: StorageIO.downloads) {
                try QueueFile.save(snapshot, at: url)
            }
        }, completion: { [weak self] error in
            guard let self else { return }
            self.saveLease?.finish()
            self.saveLease = nil
            if let error { self.notice = "Не удалось сохранить очередь: \(error.localizedDescription)" }
        })
        syncActivity(force: true)
    }
    private func setState(_ key: DownloadKey, _ state: DownloadQueueState, error: String? = nil) {
        guard let i = jobs.firstIndex(where: { $0.id == key }) else { return }
        jobs[i].state = state
        jobs[i].error = error
        persistQueue()
    }
    private func interruptCurrent() {
        if let current, jobs.first(where: { $0.id == current })?.state == .running {
            setState(current, .queued)
        }
        worker?.cancel()
    }
    func pauseAll() {
        paused = true
        defaults.set(true, forKey: "off.queuePaused")
        interruptCurrent()
        syncActivity(force: true)
    }
    func resumeAll() {
        if notice == "Очередь на паузе. Нажмите «Возобновить очередь» в загрузках." { notice = nil }
        paused = false
        defaults.set(false, forKey: "off.queuePaused")
        startIfNeeded()
        syncActivity(force: true)
    }
    func pause(_ key: DownloadKey) {
        setState(key, .paused)
        if current == key { worker?.cancel() }
    }
    func resume(_ key: DownloadKey) {
        setState(key, .queued)
        startIfNeeded()
    }
    func prioritize(_ key: DownloadKey) {
        guard let i = jobs.firstIndex(where: { $0.id == key }), current != key else { return }
        let job = jobs.remove(at: i)
        jobs.insert(job, at: 0)
        persistQueue()
    }
    func cancel(_ key: DownloadKey) {
        if restoringQueue {
            deferred.append { [weak self] in self?.cancel(key) }
            return
        }
        guard !queueBlocked else { notice = queueWarning; return }
        guard let index = jobs.firstIndex(where: { $0.id == key }) else { return }
        jobs.remove(at: index)
        total = max(done, total - 1)
        persistQueue()
        if current == key { worker?.cancel() }
    }
    /// Stop only matching work and wait for its writer to finish before deleting
    /// directories. Other jobs, reading history, favorites and notes stay intact.
    func deleteSavedTitles(_ requested: Set<OfflineTitleKey>) async -> [String] {
        await restoration?.value
        guard !queueBlocked else { return [queueWarning] }
        guard deletingTitles.isEmpty else { return ["Дождитесь окончания удаления."] }
        let targets = requested.filter { key in
            let store = key.storage == .manga ? OfflineStore.manga : OfflineStore.shared
            return store.entries[key.title] != nil
        }
        guard !targets.isEmpty else { return [] }
        guard !targets.contains(where: {
            ($0.storage == .manga ? OfflineStore.manga : OfflineStore.shared).writeBlocked
        }) else { return ["Индекс загрузок недоступен. Файлы и задания не изменены."] }
        deletingTitles = targets
        defer { deletingTitles = []; startIfNeeded(); syncActivity(force: true) }
        let isSelected: (DownloadKey) -> Bool = { job in targets.contains { $0.matches(job) } }
        let running = current.map(isSelected) ?? false
        let active = running ? worker : nil
        let before = jobs.count
        jobs.removeAll { isSelected($0.id) }
        total = max(done, total - (before - jobs.count))
        if running { active?.cancel() }
        persistQueue()
        if let active { await active.value }
        do { try await queueWriter.drain() }
        catch { return ["Не удалось сохранить изменения очереди. Скачанные файлы сохранены."] }
        var errors: [String] = []
        for key in targets {
            let store = key.storage == .manga ? OfflineStore.manga : OfflineStore.shared
            let name = store.entries[key.title]?.novel.displayTitle ?? "№\(key.title)"
            do {
                try await store.deleteSavedTitle(key.title)
                for site in key.sites {
                    titleRules["\(site):\(key.title)"] = 0
                    defaults.removeObject(forKey: "off.new.\(site).\(key.title)")
                    defaults.removeObject(forKey: "off.newTitle.\(site).\(key.title)")
                    keptTitles.remove("\(site):\(key.title)")
                    let registry = "off.newRegistry.\(site)"
                    let titles = defaults.array(forKey: registry) as? [Int] ?? []
                    defaults.set(titles.filter { $0 != key.title }, forKey: registry)
                }
                protectedChapters = protectedChapters.filter { !$0.hasPrefix(key.protectionPrefix) }
            } catch { errors.append("\(name): \(error.localizedDescription)") }
        }
        defaults.set(titleRules, forKey: "off.titleRules")
        defaults.set(Array(keptTitles), forKey: "off.keepTitles")
        defaults.set(Array(protectedChapters), forKey: "off.protected")
        return errors
    }

    func completedCandidates(store: OfflineStore, novel: Int) -> [Int] {
        guard let site = store.source(for: novel), let entry = store.entries[novel],
              !store.writeBlocked else { return [] }
        let readKey = DownloadQueuePolicy.readKey(title: novel, site: site.key)
        let active = Set(jobs.filter { $0.site == site && $0.novel.id == novel }.map { $0.chapter.id })
        return entry.files.keys.filter { chapter in
            OfflineChapterPolicy.canPurge(
                confirmedEnd: OfflineReadCompletion.contains(title: novel, chapter: chapter, site: site),
                protected: isProtected(store: store, novel: novel, chapter: chapter),
                current: ReadStore.shared.lastChapter(readKey) == chapter,
                knownSource: true)
            && !active.contains(chapter)
        }.sorted()
    }

    func deleteCompleted(store: OfflineStore, novel: Int, requested: Set<Int>) async -> Int {
        await restoration?.value
        guard !queueBlocked, deletingTitles.isEmpty, let site = store.source(for: novel) else { return 0 }
        let key = OfflineTitleKey(storage: site.isManga ? .manga : .ranobe, title: novel)
        deletingTitles = [key]
        defer { deletingTitles = []; startIfNeeded() }
        var removed = 0
        for chapter in requested.sorted() {
            guard !Task.isCancelled, store.source(for: novel) == site,
                  completedCandidates(store: store, novel: novel).contains(chapter) else { continue }
            if await store.remove(novel: novel, chapter: chapter) { removed += 1 }
        }
        return removed
    }

    func retryFailed() {
        if restoringQueue {
            deferred.append { [weak self] in self?.retryFailed() }
            return
        }
        guard !queueBlocked else { notice = queueWarning; return }
        for i in jobs.indices where jobs[i].state == .failed {
            jobs[i].state = .queued
            jobs[i].error = nil
        }
        persistQueue()
        startIfNeeded()
    }
    func rule(novel: Int, site: LibSite) -> Int {
        titleRules["\(site.key):\(novel)"] ?? (Settings.bool("off.prefetch", false) ? 3 : 0)
    }
    func setRule(novel: Int, site: LibSite, count: Int) {
        titleRules["\(site.key):\(novel)"] = count
        defaults.set(titleRules, forKey: "off.titleRules")
    }
    func protectionKey(store: OfflineStore, novel: Int, chapter: Int) -> String {
        "\(store === OfflineStore.manga ? "manga" : "ranobe"):\(novel):\(chapter)"
    }
    func isProtected(store: OfflineStore, novel: Int, chapter: Int) -> Bool {
        let kept = store.source(for: novel).map { keepsTitle(novel: novel, site: $0) } ?? false
        return kept || protectedChapters.contains(protectionKey(store: store, novel: novel, chapter: chapter))
    }
    func keepsTitle(novel: Int, site: LibSite) -> Bool {
        keptTitles.contains("\(site.key):\(novel)")
    }
    func toggleKeepTitle(novel: Int, site: LibSite) {
        let key = "\(site.key):\(novel)"
        if !keptTitles.insert(key).inserted { keptTitles.remove(key) }
        defaults.set(Array(keptTitles), forKey: "off.keepTitles")
    }
    func toggleProtection(store: OfflineStore, novel: Int, chapter: Int) {
        guard store.source(for: novel).map({ !keepsTitle(novel: novel, site: $0) }) ?? true else { return }
        let key = protectionKey(store: store, novel: novel, chapter: chapter)
        if !protectedChapters.insert(key).inserted { protectedChapters.remove(key) }
        defaults.set(Array(protectedChapters), forKey: "off.protected")
    }
    func automaticKey(novel: Int, site: LibSite) -> String { "off.new.\(site.key).\(novel)" }
    func followsNew(novel: Int, site: LibSite) -> Bool {
        defaults.array(forKey: automaticKey(novel: novel, site: site)) != nil
    }
    func toggleNew(novel: Anime, chapters: [NovelChapter], site: LibSite) {
        let key = automaticKey(novel: novel.id, site: site)
        let metadata = "off.newTitle.\(site.key).\(novel.id)"
        let registry = "off.newRegistry.\(site.key)"
        var ids = Set(defaults.array(forKey: registry) as? [Int] ?? [])
        if followsNew(novel: novel.id, site: site) {
            ids.remove(novel.id)
            defaults.removeObject(forKey: key)
            defaults.removeObject(forKey: metadata)
        } else {
            guard !chapters.isEmpty, let data = try? JSONEncoder().encode(novel) else { return }
            defaults.set(chapters.map(\.id), forKey: key)
            defaults.set(data, forKey: metadata)
            ids.insert(novel.id)
        }
        defaults.set(Array(ids), forKey: registry)
        objectWillChange.send()
    }

    func subscribedTitles(site: LibSite) -> [Anime] {
        guard site.isBook else { return [] }
        let prefix = "off.newTitle.\(site.key)."
        let ids = defaults.array(forKey: "off.newRegistry.\(site.key)") as? [Int] ?? []
        let stored = ids.compactMap { id -> Anime? in
            guard let data = defaults.data(forKey: prefix + String(id)),
                  let novel = try? JSONDecoder().decode(Anime.self, from: data),
                  followsNew(novel: novel.id, site: site) else { return nil }
            return novel
        }
        let store = site.isManga ? OfflineStore.manga : OfflineStore.shared
        let legacy = store.entries.values.filter {
            store.source(for: $0.novel.id) == site && followsNew(novel: $0.novel.id, site: site)
        }.map(\.novel)
        return stored + legacy
    }

    func observedChapters(novel: Anime, chapters: [NovelChapter], site: LibSite,
                          session supplied: AccountSessionStamp? = nil) {
        let session = supplied ?? AuthStore.shared.sessionStamp
        guard AuthStore.shared.matches(session), !PrivacyStore.shared.rules.hidden(novel.id, site: site.key) else { return }
        if restoringQueue {
            deferred.append { [weak self] in self?.observedChapters(novel: novel, chapters: chapters, site: site, session: session) }
            return
        }
        guard !queueBlocked else { notice = queueWarning; return }
        let key = automaticKey(novel: novel.id, site: site)
        guard let old = defaults.array(forKey: key) as? [Int], !chapters.isEmpty else { return }
        let registry = "off.newRegistry.\(site.key)"
        var ids = Set(defaults.array(forKey: registry) as? [Int] ?? [])
        if ids.insert(novel.id).inserted, let data = try? JSONEncoder().encode(novel) {
            defaults.set(data, forKey: "off.newTitle.\(site.key).\(novel.id)")
            defaults.set(Array(ids), forKey: registry)
        }
        let known = Set(old)
        let fresh = chapters.filter { !known.contains($0.id) }
        guard !fresh.isEmpty, enqueue(novel: novel, all: chapters, targets: fresh, site: site) else { return }
        // Do not acknowledge new IDs until the queue snapshot is durable.
        Task { @MainActor in
            do { try await queueWriter.drain() } catch { return }
            guard AuthStore.shared.matches(session), let current = defaults.array(forKey: key) as? [Int],
                  Set(current).isSuperset(of: known) else { return }
            defaults.set(Array(Set(current).union(chapters.map(\.id))), forKey: key)
        }
    }

    func prefetch(novel: Anime, chapters: [NovelChapter], index: Int, site: LibSite = .current) {
        let count = rule(novel: novel.id, site: site)
        let indices = DownloadQueuePolicy.nextIndices(after: index, count: count, total: chapters.count)
        guard !indices.isEmpty else { return }
        enqueue(novel: novel, all: chapters, targets: indices.map { chapters[$0] }.filter { !ReadStore.shared.isRead(DownloadQueuePolicy.readKey(title: novel.id, site: site.key), $0.id) }, site: site)
    }

    /// Удаляет самые давние прочитанные главы, пока занято не больше target. Возвращает, получилось ли.
    private func purgeRead(target: Int) async -> Bool {
        var list: [(OfflineStore, Int, Int, Date)] = []
        for st in [OfflineStore.shared, OfflineStore.manga] {
            for e in st.entries.values {
                guard let site = st.source(for: e.novel.id),
                      !deletingTitles.contains(.init(storage: site.isManga ? .manga : .ranobe, title: e.novel.id)) else { continue }
                let key = DownloadQueuePolicy.readKey(title: e.novel.id, site: site.key)
                for cid in e.files.keys {
                    guard OfflineChapterPolicy.canPurge(
                        confirmedEnd: OfflineReadCompletion.contains(title: e.novel.id, chapter: cid, site: site),
                        protected: isProtected(store: st, novel: e.novel.id, chapter: cid),
                        current: ReadStore.shared.lastChapter(key) == cid,
                        knownSource: true),
                        !jobs.contains(where: { $0.id == DownloadKey(site: site.key, title: e.novel.id, chapter: cid) }) else { continue }
                    list.append((st, e.novel.id, cid, e.updated))
                }
            }
        }
        list.sort { $0.3 < $1.3 }
        for (st, nid, cid, _) in list {
            if OfflineStore.usedBytes <= target { break }
            guard !Task.isCancelled else { return false }
            guard let site = st.source(for: nid),
                  !deletingTitles.contains(.init(storage: site.isManga ? .manga : .ranobe, title: nid)),
                  OfflineReadCompletion.contains(title: nid, chapter: cid, site: site),
                  ReadStore.shared.lastChapter(DownloadQueuePolicy.readKey(title: nid, site: site.key)) != cid,
                  !isProtected(store: st, novel: nid, chapter: cid),
                  !jobs.contains(where: { $0.id == DownloadKey(site: site.key, title: nid, chapter: cid) }) else { continue }
            if !(await st.remove(novel: nid, chapter: cid)) { return false }
        }
        return OfflineStore.usedBytes <= target
    }

    @discardableResult
    func enqueue(novel: Anime, all: [NovelChapter], targets: [NovelChapter], site: LibSite = .current, repair: Bool = false) -> Bool {
        if restoringQueue {
            deferred.append { [weak self] in _ = self?.enqueue(novel: novel, all: all, targets: targets, site: site, repair: repair) }
            return false
        }
        guard !queueBlocked else { notice = queueWarning; return false }
        guard site.isBook, !deletingTitles.contains(where: { $0.matches(DownloadKey(site: site.key, title: novel.id, chapter: 0)) }) else { return false }
        notice = nil
        let store = site.isManga ? OfflineStore.manga : OfflineStore.shared
        guard !store.writeBlocked else { notice = store.storageIssue; return false }
        guard store.accepts(novel, site: site),
              !jobs.contains(where: { $0.novel.id == novel.id && $0.site.isManga == site.isManga && $0.site != site }) else {
            notice = "На устройстве уже есть тайтл с этим ID другого источника. Файлы не изменены."
            return false
        }
        var lookup = Dictionary(jobs.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        var requeued = false
        var additions: [Job] = []
        for c in targets {
            let key = DownloadKey(site: site.key, title: novel.id, chapter: c.id)
            if let i = lookup[key] {
                if i < jobs.count {
                    if repair && !jobs[i].repair { jobs[i].repair = true; requeued = true }
                    if jobs[i].state == .failed {
                        jobs[i].state = .queued
                        requeued = true
                        jobs[i].error = nil
                    }
                }
                continue
            }
            guard repair || !store.isDownloaded(novel.id, c.id) else { continue }
            lookup[key] = jobs.count + additions.count
            additions.append(Job(novel: novel, chapters: all, chapter: c, siteKey: site.key, repair: repair))
        }
        if !additions.isEmpty {
            jobs += additions
            total += additions.count
        }
        if paused { notice = "Очередь на паузе. Нажмите «Возобновить очередь» в загрузках." }
        if requeued || !additions.isEmpty { persistQueue() }
        startIfNeeded()
        return true
    }

    func cancelAll() {
        if restoringQueue {
            deferred.append { [weak self] in self?.cancelAll() }
            return
        }
        guard !queueBlocked else { notice = queueWarning; return }
        jobs.removeAll()
        total = 0
        done = 0
        persistQueue()
        worker?.cancel()
    }

    func syncActivity(force: Bool = false) {
        guard !restoringQueue, !queueBlocked else { return }
        let running = !paused && canDownload && jobs.contains { $0.id == current && $0.state == .running }
        let status: String
        if paused { status = "На паузе" }
        else if !canDownload { status = Settings.bool("off.wifi", false) ? "Ожидаем Wi-Fi" : "Ожидаем сеть" }
        else if running { status = "Скачивается" }
        else if queuedCount > 0 { status = "В очереди" }
        else if jobs.contains(where: { $0.state == .paused }) { status = "На паузе" }
        else { status = "Есть ошибки" }
        DownloadLiveActivity.shared.sync(active: !jobs.isEmpty,
            done: done, total: total, pages: running ? progress.pageDone : 0,
            pageTotal: running ? progress.pageTotal : 0, status: status, force: force)
    }

    func refreshScheduling() {
        if UIApplication.shared.applicationState == .active { waitingForForeground = false }
        if queueBlocked { restoreQueue(); return }
        if queueWriter.failure != nil { persistQueue() }
        guard !jobs.isEmpty || worker != nil else { return }
        if !canDownload { interruptCurrent() }
        startIfNeeded()
        syncActivity(force: true)
    }

    private func startIfNeeded() {
        guard !waitingForForeground, !restoringQueue, !queueBlocked, worker == nil, !paused, canDownload, jobs.contains(where: { $0.state == .queued }) else { return }
        worker = Task { [weak self] in await self?.run() }
    }

    private func run() async {
        let box = BackgroundBox()
        box.id = UIApplication.shared.beginBackgroundTask(withName: "hehe.download") { [weak self] in
            let id = box.id
            box.id = .invalid
            if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
            // The system budget expired. This is not a user pause and must not persist.
            guard let self else { return }
            self.waitingForForeground = UIApplication.shared.applicationState != .active
            self.interruptCurrent()
        }
        while !Task.isCancelled, !paused, canDownload,
              let job = jobs.first(where: { $0.state == .queued }) {
            let limit = OfflineStore.limitBytes
            let available = OfflineWorkPolicy.availableBytes(at: job.store.root)
            var hasRoom = OfflineWorkPolicy.hasRoom(used: OfflineStore.usedBytes, limit: limit, available: available)
            if limit > 0 && OfflineStore.usedBytes >= limit && OfflineStore.purgeMode && !job.repair {
                _ = await purgeRead(target: Int(Double(limit) * 0.9))
                hasRoom = OfflineWorkPolicy.hasRoom(used: OfflineStore.usedBytes, limit: limit,
                                                     available: OfflineWorkPolicy.availableBytes(at: job.store.root))
                guard !Task.isCancelled, !paused, canDownload else { break }
                guard jobs.first(where: { $0.state == .queued })?.id == job.id else { continue }
            }
            if !hasRoom {
                notice = "Недостаточно места или достигнут лимит. Очередь сохранена."
                paused = true
                defaults.set(true, forKey: "off.queuePaused")
                break
            }
            current = job.id
            progress.reset()
            setState(job.id, .running)
            status = job.chapter.title
            syncActivity(force: true)
            do {
                try await RequestGate.inBackground { try await download(job) }
                try Task.checkCancellation()
                jobs.removeAll { $0.id == job.id }
                done += 1
                persistQueue()
            } catch {
                if jobs.first(where: { $0.id == job.id })?.state == .running {
                    setState(job.id, Task.isCancelled ? .queued : .failed,
                             error: Task.isCancelled ? nil : error.localizedDescription)
                }
            }
            current = nil
            status = ""
        }
        if box.id != .invalid { UIApplication.shared.endBackgroundTask(box.id); box.id = .invalid }
        current = nil
        worker = nil
        syncActivity(force: true)
        if jobs.isEmpty { total = 0; done = 0 }
        startIfNeeded()
    }

    /// Качает элементы с «скользящим окном»: как только одна загрузка закончилась, стартует следующая.
    nonisolated static func pool<T>(_ items: [T], width: Int, _ work: @escaping (T) async -> Int) async -> [Int] {
        await withTaskGroup(of: Int.self) { group -> [Int] in
            var out: [Int] = []
            var it = items.makeIterator()
            for _ in 0..<min(width, items.count) {
                if let x = it.next() { group.addTask { await work(x) } }
            }
            while let n = await group.next() {
                out.append(n)
                if Task.isCancelled { group.cancelAll(); continue }
                if let x = it.next() { group.addTask { await work(x) } }
            }
            return out
        }
    }

    nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpMaximumConnectionsPerHost = 12
        c.timeoutIntervalForRequest = 30
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    private var pageConcurrency: Int { max(1, min(6, defaults.object(forKey: "off.pageConcurrency") as? Int ?? 6)) }

    private func download(_ job: Job) async throws {
        try job.store.ensureWritable()
        guard job.store.accepts(job.novel, site: job.site) else {
            throw NSError(domain: "offline", code: 6, userInfo: [NSLocalizedDescriptionKey: "Конфликт источника сохранённого тайтла. Файлы не изменены."])
        }
        guard let slug = job.novel.slugUrl else { throw APIError.badURL }
        let c = job.chapter
        var raw: Data?
        var lastError: Error = APIError.badURL
        for attempt in 0..<3 {
            do {
                raw = try await AnimelibAPI.shared.rawData(NovelService.chapterPath(slug: slug),
                                                           query: NovelService.chapterQuery(c), site: job.site, wifiOnly: Settings.bool("off.wifi", false))
                break
            } catch APIError.http(let code, let body) where OfflineWorkPolicy.retryHTTP(code) {
                lastError = APIError.http(code, body)
                if attempt < 2 { try await Task.sleep(nanoseconds: OfflineWorkPolicy.delay(attempt: attempt)) }
            } catch let error as URLError where OfflineWorkPolicy.retryNetwork(error) {
                lastError = error
                if attempt < 2 { try await Task.sleep(nanoseconds: OfflineWorkPolicy.delay(attempt: attempt)) }
            }
        }
        guard let raw, let root = J.obj(raw) as? [String: Any],
              let d = root["data"] as? [String: Any] else { throw lastError }
        if job.store === OfflineStore.manga {
            try await downloadManga(job, raw: raw, data: d)
            return
        }
        let att = (d["attachments"] as? [[String: Any]]) ?? []
        let blocks = ReaderParser.parse(d["content"], attachments: att)
        if blocks.isEmpty {
            throw NSError(domain: "offline", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Текст главы пуст или недоступен"])
        }
        var urls: [URL] = []
        for b in blocks {
            if case .image(_, let u) = b, !urls.contains(u) { urls.append(u) }
        }
        let store = job.store
        let nid = job.novel.id
        try await StorageIO.perform { try FileManager.default.createDirectory(at: store.folder(nid), withIntermediateDirectories: true) }
        let targets: [(URL, URL)] = urls.map { ($0, store.imageFile(novel: nid, chapter: c.id, url: $0)) }
        progress.reset(total: targets.count)
        let sizes = await DownloadManager.pool(targets, width: pageConcurrency) { t in
            let n = await DownloadManager.fetchImage(t.0, to: t.1)
            await MainActor.run { DownloadManager.shared.progress.completed(bytes: n); DownloadManager.shared.syncActivity() }
            return n
        }
        guard sizes.count == targets.count, !sizes.contains(0) else {
            throw NSError(domain: "offline", code: 4, userInfo: [NSLocalizedDescriptionKey: "Не все иллюстрации скачались"])
        }
        let imageBytes = sizes.reduce(0, +)
        if Task.isCancelled { throw CancellationError() }
        if let cover = job.novel.posterURL, store.coverURL(nid) == nil {
            _ = await DownloadManager.fetchImage(cover, to: store.coverFile(nid), referer: job.site.referer)
        }
        try Task.checkCancellation()
        try await store.record(novel: job.novel, chapters: job.chapters, chapter: c, raw: raw, extraBytes: imageBytes, site: job.site, repair: job.repair)
    }

    /// Манга: все страницы главы кладём в файлы 〈глава〉_〈номер〉.img. Глава сохраняется, только если скачались все.
    private func downloadManga(_ job: Job, raw: Data, data d: [String: Any]) async throws {
        let c = job.chapter
        let pages = try await MangaService.resolvedPages(d, site: job.site)
        let expected = (d["pages"] as? [[String: Any]])?.count ?? 0
        if expected == 0 || pages.count != expected {
            throw NSError(domain: "offline", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Источник вернул неполный список страниц. Сохранённые файлы не изменены."])
        }
        let store = job.store
        let nid = job.novel.id
        let chapterFile = store.chapterFile(nid, c.id)
        let expectedPaths = MangaService.pagePaths(d)
        let conflict = await StorageIO.run(on: StorageIO.downloads) {
            guard let existing = try? Data(contentsOf: chapterFile),
                  let root = J.obj(existing) as? [String: Any],
                  let old = root["data"] as? [String: Any] else { return false }
            let paths = MangaService.pagePaths(old)
            return !paths.isEmpty && paths != expectedPaths
        }
        if conflict {
            throw NSError(domain: "offline", code: 7, userInfo: [NSLocalizedDescriptionKey: "Список страниц на сайте изменился. Старые файлы сохранены; полная замена требует отдельного действия."])
        }
        try await StorageIO.perform { try FileManager.default.createDirectory(at: store.folder(nid), withIntermediateDirectories: true) }
        var bytes = 0
        var failedPages = 0
        let targets: [([URL], URL)] = pages.map { ($0.urls, store.mangaPageFile(nid, c.id, $0.id)) }
        let titleText = c.title
        let totalPages = targets.count
        let referer = job.site.isManga ? job.site.referer : LibSite.manga.referer
        progress.reset(total: totalPages)
        status = "\(titleText) · 0/\(totalPages)"
        let sizes = await DownloadManager.pool(targets, width: min(pageConcurrency, expensive ? 4 : 6)) { t in
            let n = await DownloadManager.fetchMangaPage(t.0, to: t.1, referer: referer)
            await MainActor.run {
                let progress = DownloadManager.shared.progress
                progress.completed(bytes: n)
                progress.status = "\(titleText) · \(progress.pageDone)/\(totalPages)"
                DownloadManager.shared.syncActivity()
            }
            return n
        }
        if Task.isCancelled { throw CancellationError() }
        for n in sizes { if n == 0 { failedPages += 1 } else { bytes += n } }
        if failedPages > 0 {
            throw NSError(domain: "offline", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "Не скачалось страниц: \(failedPages). Попробуй ещё раз"])
        }
        if let cover = job.novel.posterURL, store.coverURL(nid) == nil {
            _ = await DownloadManager.fetchImage(cover, to: store.coverFile(nid), referer: job.site.referer)
        }
        try Task.checkCancellation()
        try await store.record(novel: job.novel, chapters: job.chapters, chapter: c, raw: raw, extraBytes: bytes, site: job.site, repair: job.repair)
    }

    nonisolated static func validImageData(_ data: Data) -> Bool {
        guard !data.isEmpty, let image = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(image) > 0 && CGImageSourceGetStatus(image) == .statusComplete
    }

    nonisolated static func validImageBytes(_ file: URL) -> Int? {
        guard let data = try? Data(contentsOf: file), validImageData(data) else { return nil }
        return data.count
    }

    nonisolated static func fetchMangaPage(_ urls: [URL], to file: URL, referer: String) async -> Int {
        if let size = validImageBytes(file) { return size }
        guard !Task.isCancelled else { return 0 }
        let agent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
        for round in 0..<2 {
            for u in urls {
                guard !Task.isCancelled else { return 0 }
                var req = URLRequest(url: u)
                req.allowsCellularAccess = !Settings.bool("off.wifi", false)
                req.timeoutInterval = 20
                req.setValue(referer, forHTTPHeaderField: "Referer")
                req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
                req.setValue(agent, forHTTPHeaderField: "User-Agent")
                if let (data, resp) = try? await RequestGate.engine.data(for: req, session: DownloadManager.session, background: true, download: true) {
                    if (resp as? HTTPURLResponse)?.statusCode == 429 { return 0 }
                    if let code = (resp as? HTTPURLResponse)?.statusCode, (200..<300).contains(code),
                   validImageData(data) {
                    guard !Task.isCancelled else { return 0 }
                    do {
                        try data.write(to: file, options: .atomic)
                        return data.count
                    } catch { return 0 }
                    }
                }
            }
            if round == 0 { try? await Task.sleep(nanoseconds: 700_000_000) }
        }
        return 0
    }

    nonisolated static func fetchImage(_ url: URL, to file: URL, referer: String = "https://ranobelib.me/") async -> Int {
        if let size = validImageBytes(file) { return size }
        guard !Task.isCancelled else { return 0 }
        for attempt in 0..<3 {
            guard !Task.isCancelled else { return 0 }
            var req = URLRequest(url: url)
            req.allowsCellularAccess = !Settings.bool("off.wifi", false)
            req.timeoutInterval = 30
            req.setValue(referer, forHTTPHeaderField: "Referer")
            if let (data, resp) = try? await RequestGate.engine.data(for: req, session: DownloadManager.session, background: true, download: true) {
                if (resp as? HTTPURLResponse)?.statusCode == 429 { return 0 }
                if (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
               validImageData(data) {
                guard !Task.isCancelled else { return 0 }
                do {
                    try data.write(to: file, options: .atomic)
                    return data.count
                } catch { return 0 }
                }
            }
            if attempt < 2 { try? await Task.sleep(nanoseconds: UInt64(600_000_000 * (attempt + 1))) }
        }
        return 0
    }
}
