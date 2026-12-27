import SwiftUI

extension AuthStore {
    var profileScope: ProfileScope? {
        ProfileScope(site: LibSite.current.key, owner: user?.id, session: sessionStamp)
    }
}

struct BookmarkFolder: Identifiable, Hashable, Codable {
    let id: Int
    let name: String
    let count: Int?
}

@MainActor
final class ProfileViewModel: ObservableObject {
    @Published var folders: [BookmarkFolder] = []
    @Published var selected: Int?
    @Published var items: [Anime] = []
    @Published var isLoading = false
    @Published var error: String?
    var totalTitles: Int { folders.compactMap { $0.count }.reduce(0, +) }
    private var active: ProfileRequest?
    private var pagingID = UUID()
    private var page = 1
    private var finished = false

    private func accepts(_ request: ProfileRequest) -> Bool {
        request.accepts(active, current: AuthStore.shared.profileScope, cancelled: Task.isCancelled)
    }

    func loadFolders(for uid: Int, scope: ProfileScope, loadItems: Bool) async {
        let auth = AuthStore.shared
        let site = LibSite.current
        guard scope == auth.profileScope, let t = auth.token, !Task.isCancelled else { return }
        let request = ProfileRequest(scope: scope, target: uid)
        let changed = active?.scope != scope || active?.target != uid
        active = request
        pagingID = UUID()
        isLoading = false
        if changed {
            folders = []
            selected = nil
            items = []
            finished = false
            page = 1
            error = nil
        }
        let key = scope.folders(for: uid)
        if folders.isEmpty, let key, let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([BookmarkFolder].self, from: data) {
            folders = saved
        }
        do {
            let data = try await AnimelibAPI.shared.rawData("/bookmarks/folder/\(uid)", token: t, site: site)
            guard accepts(request) else { return }
            guard let root = J.obj(data) as? [String: Any],
                  let arr = root["data"] as? [[String: Any]] else {
                error = "Неожиданный ответ сервера для списков"
                return
            }
            folders = arr.compactMap { d -> BookmarkFolder? in
                guard let id = J.int(d["id"]) else { return nil }
                return BookmarkFolder(id: id,
                                      name: J.str(d["name"]) ?? J.str(d["title"]) ?? "Список",
                                      count: J.int(d["count"]) ?? J.int(d["items_count"]) ?? J.int(d["titles_count"]))
            }
            let nonEmpty = folders.filter { ($0.count ?? 1) > 0 }
            if !nonEmpty.isEmpty { folders = nonEmpty }
            if let key, let d = try? JSONEncoder().encode(folders) { UserDefaults.standard.set(d, forKey: key) }
            if selected == nil || !folders.contains(where: { $0.id == selected }) {
                selected = folders.first?.id
            }
            error = nil
            if loadItems { await reload() }
        } catch {
            guard accepts(request) else { return }
            if case APIError.http(let code, _) = error, code == 429 {
                self.error = folders.isEmpty ? "Сайт ограничил запросы. Повторите позже." : nil
            } else {
                self.error = folders.isEmpty ? error.localizedDescription : nil
            }
        }
    }

    func select(_ id: Int) async {
        guard let active, accepts(active), folders.contains(where: { $0.id == id }) else { return }
        selected = id
        await reload()
    }

    private func reload() async {
        pagingID = UUID()
        isLoading = false
        items = []
        page = 1
        finished = false
        await loadMore()
    }

    func loadMore() async {
        guard !isLoading, !finished, let request = active, accepts(request),
              let t = AuthStore.shared.token else { return }
        let uid = request.target
        let ticket = pagingID
        let site = LibSite.current
        isLoading = true
        defer { if pagingID == ticket { isLoading = false } }
        var query = [URLQueryItem(name: "user_id", value: String(uid)),
                     URLQueryItem(name: "page", value: String(page))]
        if let s = selected { query.append(URLQueryItem(name: "status", value: String(s))) }
        do {
            let data = try await AnimelibAPI.shared.rawData("/bookmarks", query: query, token: t, site: site)
            guard pagingID == ticket, accepts(request) else { return }
            guard let root = J.obj(data) as? [String: Any],
                  let arr = root["data"] as? [[String: Any]] else { finished = true; return }
            let list = arr.compactMap { Self.anime(from: $0) }
            let known = Set(items.map { $0.id })
            let fresh = list.filter { !known.contains($0.id) }
            items += fresh
            page += 1
            if fresh.isEmpty { finished = true }
            error = nil
        } catch {
            guard pagingID == ticket, accepts(request) else { return }
            finished = true
            self.error = error.localizedDescription
        }
    }

    static func anime(from d: [String: Any]) -> Anime? {
        var candidates: [[String: Any]] = []
        for v in d.values { if let sub = v as? [String: Any] { candidates.append(sub) } }
        candidates.append(d)
        var best: (Int, Anime)?
        for c in candidates {
            guard J.int(c["id"]) != nil else { continue }
            var score = 0
            if J.str(c["rus_name"]) != nil { score += 4 }
            if J.str(c["name"]) != nil { score += 2 }
            if c["cover"] != nil { score += 2 }
            if J.str(c["slug_url"]) != nil { score += 1 }
            guard score >= 3,
                  let data = try? JSONSerialization.data(withJSONObject: c),
                  let a = try? JSONDecoder().decode(Anime.self, from: data) else { continue }
            if score > (best?.0 ?? Int.min) { best = (score, a) }
        }
        return best?.1
    }
}
