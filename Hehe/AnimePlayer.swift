import SwiftUI
import AVKit
import AVFoundation
import Foundation
import WebKit
import Security
import Network
import Combine
import ImageIO
import CoreImage
import UniformTypeIdentifiers
import PhotosUI
import YumeCore

// MARK: - Kodik (прямое получение потока)
enum KodikError: LocalizedError {
    case page, params, noLinks, decode
    case server(String)
    var errorDescription: String? {
        switch self {
        case .page: return "не открылась страница плеера"
        case .params: return "не найдены параметры плеера"
        case .noLinks: return "плеер не вернул ссылки на видео"
        case .decode: return "не удалось расшифровать ссылку"
        case .server(let t): return "ответ Kodik: " + t
        }
    }
}

enum Kodik {
    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    static func match(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              m.numberOfRanges > 1, let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    static func fetch(_ url: URL, referer: String) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue(referer, forHTTPHeaderField: "Referer")
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let t = String(data: data, encoding: .utf8) else { throw KodikError.page }
        return t
    }

    static func resolve(_ pageURL: URL) async throws -> [(Int, URL)] {
        let html = try await fetch(pageURL, referer: "https://animelib.org/")
        // параметры подписи: ищем каждое поле отдельно, формат страницы может меняться
        var params: [String: Any] = [:]
        for k in ["d", "d_sign", "pd", "pd_sign", "ref", "ref_sign"] {
            if let v = match("\\\\?[\"']" + k + "\\\\?[\"']\\s*:\\s*\\\\?[\"']([^\"'\\\\]*)", in: html) { params[k] = v }
        }
        if params["d_sign"] == nil || params["pd_sign"] == nil {
            let hasKey = html.contains("urlParams")
            let head = String(html.prefix(70)).replacingOccurrences(of: "\n", with: " ")
            throw KodikError.server("нет параметров (страница \(html.count) симв., urlParams: \(hasKey ? "есть" : "нет"), начало: \(head))")
        }

        let parts = pageURL.pathComponents.filter { $0 != "/" }
        let type = match("videoInfo\\.type\\s*=\\s*'([^']+)'", in: html) ?? (parts.count > 0 ? parts[0] : "")
        let id = match("videoInfo\\.id\\s*=\\s*'?([0-9]+)'?", in: html) ?? (parts.count > 1 ? parts[1] : "")
        let hash = match("videoInfo\\.hash\\s*=\\s*'([^']+)'", in: html) ?? (parts.count > 2 ? parts[2] : "")
        guard !type.isEmpty, !id.isEmpty, !hash.isEmpty else { throw KodikError.params }

        // путь запроса прячется в скрипте плеера, по умолчанию /ftor
        var path = "/ftor"
        if let script = match("<script[^>]+src=\"(/assets/js/app\\.player[^\"]+)\"", in: html),
           let su = URL(string: "https://" + (pageURL.host ?? "kodikplayer.com") + script),
           let js = try? await fetch(su, referer: pageURL.absoluteString),
           let b64 = match("url:\\s*atob\\(\\s*[\"']([^\"']+)[\"']\\s*\\)", in: js),
           let d = Data(base64Encoded: b64), let p = String(data: d, encoding: .utf8), p.hasPrefix("/") {
            path = p
        }

        var fields: [(String, String)] = []
        for k in ["d", "d_sign", "pd", "pd_sign", "ref", "ref_sign"] {
            fields.append((k, (params[k] as? String) ?? ""))
        }
        fields += [("bad_user", "true"), ("cdn_is_working", "true"),
                   ("type", type), ("hash", hash), ("id", id), ("info", "{}")]
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let body = fields.map { k, v in
            k + "=" + (v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v)
        }.joined(separator: "&")

        guard let ftor = URL(string: "https://" + (pageURL.host ?? "kodikplayer.com") + path) else { throw KodikError.page }
        var req = URLRequest(url: ftor)
        req.httpMethod = "POST"
        req.httpBody = body.data(using: .utf8)
        req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.setValue("https://" + (pageURL.host ?? "kodikplayer.com"), forHTTPHeaderField: "Origin")
        req.setValue(pageURL.absoluteString, forHTTPHeaderField: "Referer")
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let links = obj["links"] as? [String: Any] else {
            let t = String(data: data.prefix(140), encoding: .utf8) ?? ""
            throw KodikError.server(t)
        }

        var result: [(Int, URL)] = []
        for (q, v) in links {
            guard let arr = v as? [[String: Any]], let src = arr.first?["src"] as? String,
                  let quality = Int(q) else { continue }
            guard var text = decode(src) else { throw KodikError.decode }
            if text.hasPrefix("//") { text = "https:" + text }
            if let u = URL(string: text) { result.append((quality, u)) }
        }
        if result.isEmpty { throw KodikError.noLinks }
        return result.sorted { $0.0 > $1.0 }
    }

    /// Ссылка зашифрована сдвигом букв (ROT-N) и base64; перебираем сдвиг.
    static func decode(_ s: String) -> String? {
        if s.hasPrefix("http") || s.hasPrefix("//") { return s }
        for shift in 0..<26 {
            var out = ""
            for c in s.unicodeScalars {
                let v = c.value
                if v >= 65 && v <= 90 {
                    if let u = UnicodeScalar((v - 65 + UInt32(shift)) % 26 + 65) { out.unicodeScalars.append(u) }
                } else if v >= 97 && v <= 122 {
                    if let u = UnicodeScalar((v - 97 + UInt32(shift)) % 26 + 97) { out.unicodeScalars.append(u) }
                } else {
                    out.unicodeScalars.append(c)
                }
            }
            var b = out.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
            while b.count % 4 != 0 { b += "=" }
            if let d = Data(base64Encoded: b), let t = String(data: d, encoding: .utf8),
               t.hasPrefix("http") || t.hasPrefix("//") {
                return t
            }
        }
        return nil
    }
}

// MARK: - Player
/// Страница плеера Kodik встраивается как iframe на «странице сайта» (baseURL),
/// так же, как это делает сам сайт.
struct WebPlayerView: UIViewRepresentable {
    let url: URL
    var onStream: ((URL) -> Void)? = nil
    var onFullscreen: ((Double, URL?) -> Void)? = nil
    var interceptFS = false

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var loaded: URL?
        var onStream: ((URL) -> Void)?
        var onFullscreen: ((Double, URL?) -> Void)?
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let t = m.body as? String else { return }
            if t.hasPrefix("FS|") {
                let parts = t.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false)
                let time = parts.count > 1 ? (Double(parts[1]) ?? 0) : 0
                var link: URL?
                if parts.count > 2, parts[2].hasPrefix("http") { link = URL(string: String(parts[2])) }
                DispatchQueue.main.async { self.onFullscreen?(time, link) }
                return
            }
            guard t.hasPrefix("http"), let u = URL(string: t) else { return }
            DispatchQueue.main.async { self.onStream?(u) }
        }
    }

    /// Кнопка «на весь экран» в веб-плеере вместо этого открывает родной плеер iOS.
    static let fsHook = """
    (function(){
      if (window.__heheFS) return; window.__heheFS = true;
      function fs(el){
        try {
          var v = (el && el.tagName === 'VIDEO') ? el : document.getElementsByTagName('video')[0];
          var u = v ? (v.currentSrc || v.src || '') : '';
          var t = v ? (v.currentTime || 0) : 0;
          if (v) { try { v.pause(); } catch (e) {} }
          window.webkit.messageHandlers.hehe.postMessage('FS|' + t + '|' + u);
        } catch (e) {}
      }
      try {
        HTMLVideoElement.prototype.webkitEnterFullscreen = function(){ fs(this); };
        HTMLVideoElement.prototype.webkitEnterFullScreen = function(){ fs(this); };
        var rf = function(){ fs(null); return Promise.resolve(); };
        Element.prototype.requestFullscreen = rf;
        Element.prototype.webkitRequestFullscreen = rf;
        Element.prototype.webkitRequestFullScreen = rf;
        Object.defineProperty(document, 'fullscreenEnabled', { get: function(){ return true; } });
        Object.defineProperty(document, 'webkitFullscreenEnabled', { get: function(){ return true; } });
      } catch (e) {}
    })();
    """

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleUIView(_ v: WKWebView, coordinator: Coordinator) {
        coordinator.onStream = nil
        coordinator.onFullscreen = nil
        v.configuration.userContentController.removeScriptMessageHandler(forName: "hehe")
        v.stopLoading()
        v.loadHTMLString("", baseURL: nil)
    }

    static let sniffer = """
    (function(){
      if (window.__heheSniff) return; window.__heheSniff = true;
      var sent = {};
      function post(u){
        try { if (!sent[u]) { sent[u] = 1; window.webkit.messageHandlers.hehe.postMessage(u); } } catch (e) {}
      }
      function report(u){
        try {
          if (!u) return;
          var a = new URL(String(u), location.href).href;
          if (/\\.m3u8|\\.mp4/.test(a)) post(a);
        } catch (e) {}
      }
      var oo = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(m, u){ report(u); return oo.apply(this, arguments); };
      var of = window.fetch;
      if (of) window.fetch = function(a){ report(typeof a === 'string' ? a : (a && a.url)); return of.apply(this, arguments); };
      setInterval(function(){
        var vs = document.getElementsByTagName('video');
        for (var i = 0; i < vs.length; i++) {
          var u = vs[i].currentSrc || vs[i].src;
          if (u && u.indexOf('http') === 0) report(u);
        }
      }, 700);
    })();
    """

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsAirPlayForMediaPlayback = true
        cfg.userContentController.add(context.coordinator, name: "hehe")
        cfg.userContentController.addUserScript(
            WKUserScript(source: Self.sniffer, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if interceptFS {
            cfg.userContentController.addUserScript(
                WKUserScript(source: Self.fsHook, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        let v = WKWebView(frame: .zero, configuration: cfg)
        v.customUserAgent = Kodik.ua
        v.isOpaque = false
        v.backgroundColor = .black
        v.scrollView.isScrollEnabled = false
        return v
    }

    func updateUIView(_ v: WKWebView, context: Context) {
        context.coordinator.onStream = onStream
        context.coordinator.onFullscreen = onFullscreen
        guard context.coordinator.loaded != url else { return }
        context.coordinator.loaded = url
        let html = """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
        <style>html,body{margin:0;height:100%;background:#000}
        iframe{position:absolute;top:0;left:0;width:100%;height:100%;border:0}</style>
        </head><body>
        <iframe src="\(url.absoluteString)" allow="autoplay; fullscreen; picture-in-picture" allowfullscreen></iframe>
        </body></html>
        """
        v.loadHTMLString(html, baseURL: URL(string: "https://animelib.org/"))
    }
}

struct FullscreenPlayer: UIViewControllerRepresentable {
    let player: AVPlayer?
    var onPiPStart: () -> Void = {}
    var onPiPStop: () -> Void = {}
    var onRestore: () -> Bool = { false }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        var parent: FullscreenPlayer
        init(_ p: FullscreenPlayer) { parent = p }

        func playerViewControllerShouldAutomaticallyDismissAtPictureInPictureStart(_ pvc: AVPlayerViewController) -> Bool {
            parent.onPiPStart()
            return true
        }

        func playerViewControllerWillStartPictureInPicture(_ pvc: AVPlayerViewController) {
            parent.onPiPStart()
        }

        func playerViewControllerDidStopPictureInPicture(_ pvc: AVPlayerViewController) {
            parent.onPiPStop()
        }

        func playerViewController(_ pvc: AVPlayerViewController, failedToStartPictureInPictureWithError error: Error) {
            parent.onPiPStop()
        }

        func playerViewController(_ pvc: AVPlayerViewController,
                                  restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
            completionHandler(parent.onRestore())
        }
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let c = AVPlayerViewController()
        c.player = player
        c.allowsPictureInPicturePlayback = true
        c.canStartPictureInPictureAutomaticallyFromInline = true
        c.delegate = context.coordinator
        return c
    }

    func updateUIViewController(_ c: AVPlayerViewController, context: Context) {
        context.coordinator.parent = self
        if c.player !== player { c.player = player }
    }
}

@MainActor
final class PlayerViewModel: ObservableObject {
    private let ecosystemReaderID = UUID()
    @Published var variants: [PlayableVariant] = []
    @Published var current: PlayableVariant?
    @Published var player: AVPlayer?
    @Published var qualities: [PlayableVariant] = []
    @Published var currentQuality: UUID?
    @Published var showWeb = false
    @Published var isResolving = false
    @Published var note: String?
    @Published var error: String?
    @Published var isLoading = true
    @Published var debug = ""
    @Published var sourceNote = ""
    @Published var playbackError: String?
    @Published var showNative = false
    @Published private(set) var externalPlayback = false
    @Published private(set) var usesLegacyPlaybackHeaders = false
    @Published private(set) var mirrorScreen = false
    @Published private(set) var airPlayWarning: String?
    private var airPlayWatch: Task<Void, Never>?
    var fsPlayer: AVPlayer?
    /// Наблюдатель прерываний звука (звонок, будильник): после них видео продолжается само, если iOS это разрешает.
    private var interruptObs: NSObjectProtocol?
    private var rateObs: NSObjectProtocol?
    /// Видео поставила на паузу сама система из-за прерывания (а не ты): только тогда продолжаем.
    private var pausedByInterruption = false
    private var lastWebStream: URL?
    private var attempts: [(URL, [String: String])] = []
    private var attemptIndex = 0
    private var attemptLog: [String] = []
    private var statusObs: NSKeyValueObservation?
    private var routeObs: NSKeyValueObservation?
    private var fsStatusObs: NSKeyValueObservation?
    private var failureObserver: NSObjectProtocol?
    private var lastQualityTitle: String?
    var autoNative = true
    var onEnd: (() -> Void)?
    var onWatched: (() -> Void)?
    private var watchedFired = false
    private var endObserver: NSObjectProtocol?
    var episodeID = 0
    var lastPosition: Double = 0
    private var timeObserver: PlaybackTimeObserver?
    private var fullscreenTimeObserver: PlaybackTimeObserver?
    private var videoCheck: Task<Void, Never>?
    private var backgroundCheck: AnyCancellable?
    private var stopped = false
    private var loadGeneration = UUID()
    private var playbackSession: AccountSessionStamp?
    private var selectionGate = PlaybackCallbackGate()
    private var fullscreenGate = PlaybackCallbackGate()
    private var resolveTask: Task<Void, Never>?
    private var resumeSeekPending = false
    private var fullscreenSeekPending = false
    var selectionTicket: UUID { selectionGate.ticket }
    var fullscreenTicket: UUID { fullscreenGate.ticket }

    private var sessionIsCurrent: Bool {
        guard let playbackSession else { return false }
        return AuthStore.shared.matches(playbackSession)
    }

    private func invalidateSelection() {
        selectionGate.invalidate()
        resolveTask?.cancel()
        resolveTask = nil
        isResolving = false
        lastWebStream = nil
    }

    private func clearFullscreen(save: Bool) {
        fullscreenTimeObserver = nil
        if let p = fsPlayer, p !== player {
            if save { saveFullscreenProgress(p) }
            releaseItem(p)
        }
        fullscreenGate.invalidate()
        fullscreenSeekPending = false
        fsStatusObs = nil
        fsPlayer = nil
        pipActive = false
        showNative = false
    }

    private func saveFullscreenProgress(_ p: AVPlayer) {
        guard !stopped, sessionIsCurrent, !fullscreenSeekPending,
              p.currentItem?.status == .readyToPlay, episodeID != 0 else { return }
        let t = p.currentTime().seconds
        let d = p.currentItem?.duration.seconds ?? 0
        guard d.isFinite, d > 0, AnimePlaybackPolicy.validProgress(position: t, duration: d) else { return }
        lastPosition = t
        ProgressStore.shared.update(episodeID, position: t, duration: d)
        markWatched(t)
    }

    var usesWeb: Bool {
        guard let v = current, v.isWeb else { return false }
        return !v.kodik || showWeb
    }

    func checkpoint() {
        guard !stopped, sessionIsCurrent else { return }
        if let fullscreen = fsPlayer, fullscreen !== player {
            saveFullscreenProgress(fullscreen)
        } else {
            savePosition()
        }
        ProgressStore.shared.flush()
    }

    func load(episodeID: Int) async {
        guard !Task.isCancelled else { return }
        EcosystemSync.shared.enterReader(ecosystemReaderID)
        if AnimePlaybackPolicy.canReuse(loaded: self.episodeID, requested: episodeID,
                                        stopped: stopped, sessionMatches: sessionIsCurrent,
                                        selected: current != nil,
                                        activeSource: player != nil || usesWeb || resolveTask != nil) { return }
        let retrying = !stopped && self.episodeID == episodeID && sessionIsCurrent && error != nil
        let generation = UUID()
        loadGeneration = generation
        let prevTitle = current?.title
        let session = AuthStore.shared.sessionStamp
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        playbackSession = session
        isLoading = true; error = nil
        defer { if loadGeneration == generation { isLoading = false } }
        releaseNative()
        variants = []; current = nil; qualities = []; currentQuality = nil
        showWeb = false; note = nil; debug = ""; sourceNote = ""
        playbackError = nil; lastWebStream = nil
        externalPlayback = false; usesLegacyPlaybackHeaders = false
        airPlayWarning = nil
        stopped = false
        watchedFired = false
        self.episodeID = episodeID
        backgroundCheck = NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                // UIKit posts this on main even when the presenting SwiftUI
                // screen is covered by AVPlayerViewController.
                MainActor.assumeIsolated { self?.checkpoint() }
            }
        if !retrying {
            ProgressStore.shared.opened(episodeID)
            ActivityStore.shared.episodeOpened()
        }
        let saved = ProgressStore.shared.get(episodeID)
        lastPosition = Settings.bool("set.resume", true)
            ? (retrying ? (MediaContinuityPolicy.position(saved?.position ?? 0, duration: saved?.duration ?? 0) ?? 0)
                : MediaContinuityPolicy.resume(saved?.position ?? 0, duration: saved?.duration ?? 0))
            : 0
        do {
            let result = try await AnimelibAPI.shared.variants(episodeID: episodeID, session: session)
            guard !Task.isCancelled, !stopped, loadGeneration == generation, sessionIsCurrent else { return }
            variants = result.variants
            sourceNote = result.note
            if let first = variants.first { select(variants.first(where: { $0.title == prevTitle }) ?? first) }
            else { error = "Нет доступных источников видео" }
        } catch {
            guard !Task.isCancelled, !stopped, loadGeneration == generation, sessionIsCurrent else { return }
            self.error = error.localizedDescription
            debug = APIError.diagnostic(error)
        }
    }

    func select(_ v: PlayableVariant) {
        guard !stopped, sessionIsCurrent, variants.contains(where: { $0.id == v.id }) else { return }
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        note = nil
        playbackError = nil
        statusObs = nil
        showWeb = false
        autoNative = Settings.bool("set.autoNative", true)
        qualities = []; currentQuality = nil
        current = v
        if v.kodik {
            releaseNative()
            // Сначала веб-плеер Kodik: качество выбирается в нём, а родной плеер открывается по кнопке «на весь экран».
            if Settings.bool("set.kodikDirect", false) {
                let ticket = selectionTicket
                resolveTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.playKodik(v, ticket: ticket)
                }
            } else { showWeb = true }
        } else if v.isWeb {
            releaseNative()
            showWeb = true
        } else if !v.options.isEmpty {
            qualities = v.options
            // Сначала не выше 1080p: 2160p часто в формате, который iPhone не показывает (звук есть, картинки нет).
            let q = v.options.first(where: { $0.title == lastQualityTitle })
                ?? v.options.first(where: { (Int($0.title.dropLast()) ?? 0) <= 1080 })
                ?? v.options[0]
            pickQuality(q)
        } else {
            playNative(v)
        }
    }

    private func playKodik(_ v: PlayableVariant, ticket: UUID) async {
        guard !stopped, sessionIsCurrent, !Task.isCancelled, selectionGate.matches(ticket), current?.id == v.id else { return }
        isResolving = true
        defer { if selectionGate.matches(ticket) { isResolving = false; resolveTask = nil } }
        do {
            let links = try await Kodik.resolve(v.url)
            guard !stopped, sessionIsCurrent, !Task.isCancelled, selectionGate.matches(ticket), current?.id == v.id else { return }
            qualities = links.map { PlayableVariant(title: "\($0.0)p", url: $0.1, subtitle: nil) }
            if let best = qualities.first(where: { $0.title == lastQualityTitle }) ?? qualities.first { pickQuality(best) }
        } catch {
            guard !stopped, sessionIsCurrent, !Task.isCancelled, selectionGate.matches(ticket), current?.id == v.id else { return }
            note = "Прямой поток не получен (\(error.localizedDescription)). Пробую получить его через веб-плеер."
            showWeb = true
        }
    }

    func pickQuality(_ q: PlayableVariant) {
        guard !stopped, sessionIsCurrent, qualities.contains(where: { $0.id == q.id }) else { return }
        currentQuality = q.id
        lastQualityTitle = q.title
        if current?.isWeb == true {
            playNative(q, fallbackHeaders: [["Referer": "https://kodikplayer.com/", "Origin": "https://kodikplayer.com", "User-Agent": Kodik.ua]])
        } else {
            playNative(q)
        }
    }

    /// Родной плеер Animelib: пробуем разные серверы и заголовки, пока видео не откроется.
    private func playNative(_ q: PlayableVariant, fallbackHeaders: [[String: String]]? = nil) {
        let sets = fallbackHeaders ?? [
            AnimelibAPI.shared.playbackHeaders,
            ["Referer": "https://animelib.org/", "Origin": "https://animelib.org"]
        ]
        // Prefer URLs that AVFoundation can hand off without private header
        // options. Preserve the existing source-specific local fallback.
        attempts = AnimePlaybackPolicy.attempts(urls: [q.url] + q.alts, fallbackHeaders: sets)
            .map { ($0.url, $0.headers) }
        attemptIndex = 0
        attemptLog = []
        playbackError = nil
        runAttempt()
    }

    func retryNative() {
        guard !stopped, sessionIsCurrent, !usesWeb, let current else { return }
        if let quality = qualities.first(where: { $0.id == currentQuality }) {
            pickQuality(quality)
        } else if !current.isWeb {
            playNative(current)
        }
    }

    /// The system's screen-mirroring route keeps the source connection on iPhone.
    /// This does not start mirroring automatically: Control Center remains the route selector.
    func setScreenMirroring(_ enabled: Bool) {
        guard !stopped, sessionIsCurrent, mirrorScreen != enabled else { return }
        mirrorScreen = enabled
        airPlayWarning = nil
        airPlayWatch?.cancel()
        airPlayWatch = nil
        let p = player
        p?.allowsExternalPlayback = !enabled
        p?.usesExternalPlaybackWhileExternalScreenIsActive = !enabled
        if fsPlayer !== p {
            fsPlayer?.allowsExternalPlayback = !enabled
            fsPlayer?.usesExternalPlaybackWhileExternalScreenIsActive = !enabled
        }
        if enabled {
            // Recreate a stalled remote item locally, preserving playback position/quality.
            retryNative()
        }
    }

    private func observeExternalRoute(_ p: AVPlayer) {
        externalPlayback = p.isExternalPlaybackActive
        airPlayWatch?.cancel()
        airPlayWatch = nil
        airPlayWarning = nil
        guard externalPlayback, !mirrorScreen else { return }
        airPlayWatch = Task { @MainActor [weak self, weak p] in
            var watch = AirPlayProgressWatch(position: p?.currentTime().seconds ?? 0)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard !Task.isCancelled, let self, let p, self.player === p,
                      p.isExternalPlaybackActive, !self.stopped, self.sessionIsCurrent else { return }
                let stalled = watch.sample(position: p.currentTime().seconds, paused: p.timeControlStatus == .paused)
                guard stalled != (self.airPlayWarning != nil) else { continue }
                self.airPlayWarning = stalled
                    ? "Внешний экран подключён, но воспроизведение не продвигается. Попробуй повтор экрана."
                    : nil
            }
        }
    }

    private func runAttempt() {
        guard !stopped, sessionIsCurrent, attemptIndex < attempts.count else { return }
        let (u, h) = attempts[attemptIndex]
        startAV(u, headers: h)
        guard let item = player?.currentItem else { return }
        statusObs = item.observe(\.status, options: [.initial, .new]) { [weak self] it, _ in
            Task { @MainActor in self?.itemStatus(it) }
        }
    }

    private func itemStatus(_ item: AVPlayerItem) {
        guard !stopped, sessionIsCurrent, item === player?.currentItem, attemptIndex < attempts.count else { return }
        if item.status == .readyToPlay {
            playbackError = nil
            checkVideo(item)
            return
        }
        guard item.status == .failed else { return }
        itemFailed(item, reason: item.error?.localizedDescription)
    }

    private func itemFailed(_ item: AVPlayerItem, reason: String?) {
        guard !stopped, sessionIsCurrent, item === player?.currentItem, attemptIndex < attempts.count else { return }
        let code = item.errorLog()?.events.last?.errorStatusCode ?? 0
        let msg = reason ?? "неизвестная ошибка"
        let host = attempts[attemptIndex].0.host ?? "?"
        attemptLog.append("\(host): \(code > 0 ? "HTTP \(code)" : msg)")
        attemptIndex += 1
        if attemptIndex < attempts.count {
            runAttempt()
        } else {
            var seen: [String] = []
            for l in attemptLog where !seen.contains(l) { seen.append(l) }
            playbackError = (externalPlayback
                ? "Не удалось воспроизвести на AirPlay. Попробуй другую озвучку или отключи AirPlay и включи повтор экрана."
                : "Видео не открылось.") + "\n" + seen.joined(separator: "\n")
        }
    }

    /// A size of zero during buffering or presentation changes is not proof of
    /// an unsupported format. Warn only after real local progress, never silently change quality.
    private func checkVideo(_ item: AVPlayerItem) {
        let position = player?.currentTime().seconds ?? 0
        videoCheck?.cancel()
        videoCheck = Task { @MainActor [weak self, weak item] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, let self, let item, !self.stopped, self.sessionIsCurrent,
                  item === self.player?.currentItem, item.status == .readyToPlay,
                  let p = self.player, !p.isExternalPlaybackActive, p.timeControlStatus == .playing,
                  item.presentationSize == .zero,
                  AnimePlaybackPolicy.realAdvancement(from: position, to: p.currentTime().seconds) else { return }
            self.playbackError = "Видео ещё не показывает картинку. Выбери другое качество или озвучку, если проблема сохраняется."
        }
    }

    /// Веб-плеер Kodik просит весь экран: открываем родной плеер с тем же потоком и временем.
    func webFullscreen(time: Double, url: URL?, ticket: UUID) {
        guard !stopped, sessionIsCurrent, selectionGate.matches(ticket), usesWeb, current?.kodik == true, !showNative, !pipActive else { return }
        guard let stream = url ?? lastWebStream else {
            note = "Видео ещё не запущено. Нажми ▶ в плеере, затем «на весь экран»."
            return
        }
        clearFullscreen(save: true)
        let coverTicket = fullscreenTicket
        let headers = ["Referer": "https://kodikplayer.com/", "Origin": "https://kodikplayer.com", "User-Agent": Kodik.ua]
        let direct = AVPlayerItem(url: stream)
        let p = AVPlayer(playerItem: direct)
        p.allowsExternalPlayback = !mirrorScreen
        p.usesExternalPlaybackWhileExternalScreenIsActive = !mirrorScreen
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        fsPlayer = p
        seekFullscreen(p, item: direct, position: time, ticket: coverTicket)
        // Same direct-first handoff for a web player's native fullscreen.
        // Fall back once to the existing custom-header source if required.
        fsStatusObs = direct.observe(\.status, options: [.initial, .new]) { [weak self, weak p, weak direct] _, _ in
            Task { @MainActor in
                guard let self, let p, let direct, !self.stopped, self.sessionIsCurrent,
                      self.fullscreenGate.matches(coverTicket), self.fsPlayer === p,
                      p.currentItem === direct, direct.status == .failed else { return }
                self.fsStatusObs = nil
                let asset = AVURLAsset(url: stream, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                let replacement = AVPlayerItem(asset: asset)
                let currentPosition = p.currentTime().seconds
                let resume = self.fullscreenSeekPending || !currentPosition.isFinite || currentPosition <= 1 ? time : currentPosition
                self.fullscreenTimeObserver = nil
                direct.cancelPendingSeeks()
                p.replaceCurrentItem(with: replacement)
                self.seekFullscreen(p, item: replacement, position: resume, ticket: coverTicket)
                p.play()
            }
        }
        showNative = true
        Haptics.tap()
        p.play()
    }

    private func seekFullscreen(_ p: AVPlayer, item: AVPlayerItem, position: Double, ticket: UUID) {
        fullscreenTimeObserver = PlaybackTimeObserver(player: p, item: item) { [weak self] owner, _ in
            guard let self, self.fullscreenGate.matches(ticket), self.fsPlayer === owner else { return }
            self.saveFullscreenProgress(owner)
        }
        fullscreenSeekPending = position.isFinite && position > 1
        guard fullscreenSeekPending else { return }
        p.seek(to: CMTime(seconds: position, preferredTimescale: 600)) { [weak self, weak p, weak item] _ in
            Task { @MainActor in
                guard let self, let p, let item, self.fullscreenGate.matches(ticket), self.fsPlayer === p,
                      p.currentItem === item else { return }
                self.fullscreenSeekPending = false
            }
        }
    }

    /// Родной полноэкранный режим для уже играющего видео.
    func openFullscreen() {
        guard !stopped, sessionIsCurrent, let p = player, !showNative, !pipActive else { return }
        clearFullscreen(save: true)
        fsPlayer = p
        showNative = true
        Haptics.tap()
    }

    var pipActive = false

    func pipStarted(ticket: UUID) {
        guard !stopped, fullscreenGate.matches(ticket), fsPlayer != nil else { return }
        pipActive = true
    }

    func pipRestored(ticket: UUID) -> Bool {
        guard !stopped, sessionIsCurrent, fullscreenGate.matches(ticket), fsPlayer != nil else { return false }
        pipActive = false
        showNative = true
        return true
    }

    /// Ignore delegate callbacks from a previous fullscreen/PiP session.
    func pipStopped(ticket: UUID) {
        guard !stopped, fullscreenGate.matches(ticket), fsPlayer != nil else { return }
        pipActive = false
        guard !showNative else { return }
        if fsPlayer === player { savePosition() }
        clearFullscreen(save: true)
    }

    func closeNative(ticket: UUID) {
        guard fullscreenGate.matches(ticket), !stopped else { return }
        if pipActive {
            showNative = false
            return
        }
        if fsPlayer === player { savePosition() }
        clearFullscreen(save: true)
    }

    func nativeDismissed() {
        // A delayed dismissal must not close a newly presented controller.
        guard !showNative else { return }
        closeNative(ticket: fullscreenTicket)
    }

    func forceWeb() {
        guard !stopped, sessionIsCurrent, current?.isWeb == true else { return }
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        releaseNative()
        playbackError = nil
        qualities = []; currentQuality = nil
        autoNative = false; showWeb = true; note = nil
    }

    /// Only the currently selected web source may provide a stream.
    func webStream(_ u: URL, ticket: UUID) {
        guard !stopped, sessionIsCurrent, selectionGate.matches(ticket), usesWeb, current?.kodik == true else { return }
        lastWebStream = u
    }

    private func startAV(_ url: URL, headers: [String: String]) {
        guard !stopped, sessionIsCurrent else { return }
        if interruptObs == nil {
            interruptObs = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
                guard let info = n.userInfo,
                      let t = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                      AVAudioSession.InterruptionType(rawValue: t) == .ended,
                      let o = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                      AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) else { return }
                Task { @MainActor [weak self] in
                    guard let self, !self.stopped, self.sessionIsCurrent, self.pausedByInterruption else { return }
                    self.pausedByInterruption = false
                    (self.fsPlayer ?? self.player)?.play()
                }
            }
            rateObs = NotificationCenter.default.addObserver(
                forName: AVPlayer.rateDidChangeNotification, object: nil, queue: .main) { [weak self] n in
                let reason = n.userInfo?[AVPlayer.rateDidChangeReasonKey] as? AVPlayer.RateDidChangeReason
                let rate = (n.object as? AVPlayer)?.rate ?? 0
                let obj = n.object as AnyObject?
                Task { @MainActor [weak self] in
                    guard let self, !self.stopped, self.sessionIsCurrent, obj === self.player || obj === self.fsPlayer else { return }
                    if reason == .audioSessionInterrupted, rate == 0 { self.pausedByInterruption = true }
                    else if rate > 0 { self.pausedByInterruption = false }
                }
            }
        }
        savePosition()
        pausedByInterruption = false
        let asset = headers.isEmpty ? AVURLAsset(url: url)
            : AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        // Keep the same AVPlayer while changing quality or retrying a server:
        // a new player would lose the selected external playback route.
        let p: AVPlayer
        if let existing = player, existing.status != .failed { p = existing }
        else { p = AVPlayer() }
        detachObserver()
        if let old = player, old !== p { releaseItem(old) }
        p.pause()
        p.currentItem?.cancelPendingSeeks()
        p.allowsExternalPlayback = !mirrorScreen
        p.usesExternalPlaybackWhileExternalScreenIsActive = !mirrorScreen
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        p.replaceCurrentItem(with: item)
        if let fullscreen = fsPlayer, fullscreen === player { fsPlayer = p }
        player = p
        let resume = lastPosition
        resumeSeekPending = resume.isFinite && resume > 1
        if resumeSeekPending {
            p.seek(to: CMTime(seconds: resume, preferredTimescale: 600)) { [weak self, weak p, weak item] _ in
                Task { @MainActor in
                    guard let self, let p, let item, self.player === p, p.currentItem === item else { return }
                    self.resumeSeekPending = false
                }
            }
        }
        usesLegacyPlaybackHeaders = !headers.isEmpty
        observeExternalRoute(p)
        routeObs = p.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self, weak p] _, _ in
            Task { @MainActor in
                guard let self, let p, self.player === p, !self.stopped, self.sessionIsCurrent else { return }
                self.observeExternalRoute(p)
            }
        }
        failureObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self, weak item] notification in
            let reason = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            Task { @MainActor in
                guard let self, let item else { return }
                self.itemFailed(item, reason: reason)
            }
        }
        let id = episodeID
        timeObserver = PlaybackTimeObserver(player: p, item: item) { [weak self] owner, _ in
            guard let self, self.player === owner, self.episodeID == id else { return }
            self.savePosition(watch: true)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self, weak p, weak item] _ in
            Task { @MainActor in
                guard let self, let p, let item, self.sessionIsCurrent, self.player === p,
                      p.currentItem === item, self.episodeID == id else { return }
                self.finishedPlaying()
            }
        }
        p.play()
    }

    private func finishedPlaying() {
        guard !stopped, sessionIsCurrent else { return }
        if let d = player?.currentItem?.duration.seconds, d.isFinite, d > 0 {
            ProgressStore.shared.update(episodeID, position: d, duration: d)
        }
        if Settings.bool("set.autoNext", true) { onEnd?() }
    }

    private func releaseItem(_ p: AVPlayer) {
        p.pause()
        p.currentItem?.cancelPendingSeeks()
        p.replaceCurrentItem(with: nil)
    }

    private func releaseNative() {
        detachObserver()
        if let player { releaseItem(player) }
        player = nil
        resumeSeekPending = false
        usesLegacyPlaybackHeaders = false
        pausedByInterruption = false
        if let o = interruptObs { NotificationCenter.default.removeObserver(o); interruptObs = nil }
        if let o = rateObs { NotificationCenter.default.removeObserver(o); rateObs = nil }
        attempts.removeAll()
        attemptLog.removeAll()
    }

    private func detachObserver() {
        videoCheck?.cancel()
        videoCheck = nil
        statusObs = nil
        timeObserver = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        if let o = failureObserver { NotificationCenter.default.removeObserver(o); failureObserver = nil }
        routeObs = nil
        airPlayWatch?.cancel()
        airPlayWatch = nil
        airPlayWarning = nil
        externalPlayback = false
    }

    private func savePosition(watch: Bool = false) {
        guard !stopped, sessionIsCurrent, !resumeSeekPending, let p = player, p.currentItem?.status == .readyToPlay else { return }
        let pos = p.currentTime().seconds
        let dur = p.currentItem?.duration.seconds ?? 0
        if episodeID != 0, AnimePlaybackPolicy.validProgress(position: pos, duration: dur) {
            lastPosition = pos
            ProgressStore.shared.update(episodeID, position: pos, duration: dur.isFinite ? dur : 0)
            if watch { markWatched(pos) }
        }
    }

    /// Серия считается начатой после 20 секунд просмотра, а не после простого открытия.
    func markWatched(_ pos: Double) {
        guard !stopped, sessionIsCurrent, !watchedFired, pos.isFinite, pos >= 20 else { return }
        watchedFired = true
        onWatched?()
    }

    func stop() {
        guard !stopped else { return }
        loadGeneration = UUID()
        savePosition()
        clearFullscreen(save: true)
        invalidateSelection()
        stopped = true
        releaseNative()
        playbackSession = nil
        backgroundCheck = nil

        // Замыкания держат экран серии, а экран держит этот объект: разрываем кольцо, иначе он не освобождается.
        onEnd = nil
        onWatched = nil
        ProgressStore.shared.flush()
        EcosystemSync.shared.leaveReader(ecosystemReaderID)
    }
}

struct PlayerScreen: View {
    let animeTitle: String
    var anime: Anime? = nil
    let episodes: [EpisodeShort]
    @State private var current: EpisodeShort
    @StateObject private var vm = PlayerViewModel()
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss

    init(episode: EpisodeShort, animeTitle: String, anime: Anime? = nil, episodes: [EpisodeShort] = []) {
        self.animeTitle = animeTitle
        self.anime = anime
        self.episodes = episodes
        _current = State(initialValue: episode)
    }

    private var index: Int? { episodes.firstIndex(where: { $0.id == current.id }) }
    private var prevEpisode: EpisodeShort? {
        guard let i = index, i > 0 else { return nil }
        return episodes[i - 1]
    }
    private var nextEpisode: EpisodeShort? {
        guard let i = index, i < episodes.count - 1 else { return nil }
        return episodes[i + 1]
    }

    private func go(_ ep: EpisodeShort?) {
        guard let ep = ep else { return }
        Haptics.tap()
        vm.stop()
        current = ep
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showEpisodes = false
    @State private var queuedEpisode: EpisodeShort?
    @State private var retryNumber = 0

    private func selectorLabel(_ title: String, value: String, icon: String, selectable: Bool = true) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 34, height: 34)
                .background(Theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if selectable {
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func episodeArrow(_ icon: String, _ ep: EpisodeShort?, label: String) -> some View {
        Button { go(ep) } label: {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(.primary)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.pressable)
        .disabled(ep == nil)
        .opacity(ep == nil ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityHint(ep?.title ?? "")
    }

    private var episodeNavigation: some View {
        HStack(spacing: 10) {
            episodeArrow("chevron.left", prevEpisode, label: "Предыдущая серия")
            if !episodes.isEmpty {
                Button { showEpisodes = true } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 5) {
                            Text(current.number.map { "Серия \($0)" } ?? current.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        if let index { Text("\(index + 1) из \(episodes.count)").font(.caption).foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Выбрать серию")
                .accessibilityValue(current.title)
            } else {
                Text(current.title).font(.headline).frame(maxWidth: .infinity)
            }
            episodeArrow("chevron.right", nextEpisode, label: "Следующая серия")
        }
    }

    private var voiceMenu: some View {
        Menu {
            ForEach(sourceNames, id: \.self) { n in
                Section(n) {
                    ForEach(vm.variants.filter { ($0.player.isEmpty ? "Другие" : $0.player) == n }) { v in
                        Button { Haptics.select(); vm.select(v) } label: {
                            if v.id == vm.current?.id { Label(v.title, systemImage: "checkmark") }
                            else { Text(v.title) }
                        }
                    }
                }
            }
            if let v = vm.current, v.isWeb {
                Divider()
                if v.kodik && !vm.showWeb {
                    Button { vm.forceWeb() } label: { Label("Веб-плеер вместо прямого", systemImage: "globe") }
                }
                Link(destination: v.url) { Label("Открыть в Safari", systemImage: "safari") }
            }
        } label: {
            selectorLabel("Озвучка", value: vm.current?.title ?? (vm.isLoading ? "Загрузка…" : "Нет вариантов"),
                          icon: "waveform", selectable: !vm.variants.isEmpty)
        }
        .disabled(vm.variants.isEmpty)
        .accessibilityLabel("Озвучка")
        .accessibilityValue(vm.current?.title ?? "Не выбрана")
    }

    @ViewBuilder private var qualityMenu: some View {
        let value = vm.qualities.first(where: { $0.id == vm.currentQuality })?.title
            ?? (vm.usesWeb ? "В плеере" : "Авто")
        if vm.qualities.count > 1 {
            Menu {
                ForEach(vm.qualities) { q in
                    Button { Haptics.select(); vm.pickQuality(q) } label: {
                        if q.id == vm.currentQuality { Label(q.title, systemImage: "checkmark") }
                        else { Text(q.title) }
                    }
                }
            } label: {
                selectorLabel("Качество", value: value, icon: "display")
            }
            .accessibilityLabel("Качество")
            .accessibilityValue(value)
        } else {
            selectorLabel("Качество", value: value, icon: "display", selectable: false)
        }
    }

    private var sourceNames: [String] {
        var out: [String] = []
        for v in vm.variants {
            let n = v.player.isEmpty ? "Другие" : v.player
            if !out.contains(n) { out.append(n) }
        }
        return out
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            episodeNavigation
            Divider()
            // Independent full-width rows: even long localization and Dynamic Type
            // cannot squeeze the quality value to a zero-width column.
            VStack(spacing: 8) {
                voiceMenu
                qualityMenu
            }
            .tint(.primary)
            if vm.player != nil && !vm.usesWeb {
                if let warning = vm.airPlayWarning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if vm.playbackError != nil || vm.airPlayWarning != nil {
                    Button { vm.retryNative() } label: {
                        Label("Повторить воспроизведение", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
                if vm.externalPlayback || vm.mirrorScreen || vm.airPlayWarning != nil || vm.playbackError != nil {
                    Button { vm.setScreenMirroring(!vm.mirrorScreen) } label: {
                        Label(vm.mirrorScreen ? "Вернуть AirPlay плеера" : "Использовать повтор экрана",
                              systemImage: "rectangle.on.rectangle")
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    if let anime, let url = titleURL(anime), vm.airPlayWarning != nil || vm.playbackError != nil {
                        Link(destination: url) {
                            Label("Открыть тайтл в Safari", systemImage: "safari")
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44, alignment: .leading)
                        }
                        .foregroundStyle(Theme.accent)
                    }
                    if vm.mirrorScreen {
                        Text("В Пункте управления iPhone выбери «Повтор экрана» и свой Mac. Видео остаётся на iPhone.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let note = vm.note {
                Text(note).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !vm.sourceNote.isEmpty {
                Text(vm.sourceNote).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    if vm.usesWeb, let v = vm.current {
                        let ticket = vm.selectionTicket
                        WebPlayerView(url: v.url,
                                      onStream: v.kodik ? { vm.webStream($0, ticket: ticket) } : nil,
                                      onFullscreen: v.kodik ? { t, u in vm.webFullscreen(time: t, url: u, ticket: ticket) } : nil,
                                      interceptFS: v.kodik && Settings.bool("set.autoNative", true))
                            .id(ticket)
                    } else if let p = vm.player {
                        VideoPlayer(player: p)
                            .overlay(alignment: .topTrailing) {
                                Button { vm.openFullscreen() } label: {
                                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                                        .font(.footnote.weight(.semibold))
                                        .yumeCircleControl()
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Полноэкранный режим")
                                .padding(8)
                            }
                    } else if vm.isLoading || vm.isResolving {
                        ProgressView().tint(.white)
                    } else if let e = vm.error {
                        VStack(spacing: 8) {
                            Text(e).foregroundStyle(.white).multilineTextAlignment(.center).lineLimit(3)
                            Button("Повторить загрузку") { retryNumber += 1 }
                                .buttonStyle(.borderedProminent).frame(minHeight: 44)
                        }.padding()
                    }
                }
                .overlay(alignment: .bottom) {
                    if let e = vm.playbackError {
                        Text(e)
                            .font(.caption2)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.black.opacity(0.75))
                            .textSelection(.enabled)
                    }
                }
                .aspectRatio(16/9, contentMode: .fit)

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        controls
                        if !vm.debug.isEmpty {
                            DisclosureGroup("Диагностика") {
                                Text(vm.debug).font(.caption.monospaced()).textSelection(.enabled)
                            }
                        }
                        CommentsSection(postID: current.id, postType: "episode")
                            .id(current.id)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 20)
                }
                .id(current.id)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(current.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { vm.stop(); dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Закрыть плеер")
                }
            }
        }
        .sheet(isPresented: $showEpisodes, onDismiss: {
            defer { queuedEpisode = nil }
            if let ep = queuedEpisode, ep.id != current.id { go(ep) }
        }) {
            PlayerEpisodePicker(episodes: episodes, currentID: current.id) { queuedEpisode = $0 }
        }
        .task(id: "\(current.id)/\(retryNumber)") {
            guard !Task.isCancelled else { return }
            let ep = current
            vm.onWatched = { if let a = anime { HistoryStore.shared.record(anime: a, episode: ep) } }
            vm.onEnd = { go(nextEpisode) }
            await vm.load(episodeID: ep.id)
        }
        .task(id: vm.usesWeb && phase == .active ? vm.selectionTicket : nil) {
            // Restart the existing web fallback for a newly selected voice.
            let ep = current
            if phase == .active, vm.usesWeb, vm.player == nil, vm.error == nil, vm.current != nil {
                let ticket = vm.selectionTicket
                try? await Task.sleep(nanoseconds: 45_000_000_000)
                if !Task.isCancelled, vm.episodeID == ep.id, vm.selectionTicket == ticket,
                   vm.usesWeb, vm.player == nil { vm.markWatched(45) }
            }
        }
        .fullScreenCover(isPresented: $vm.showNative, onDismiss: { vm.nativeDismissed() }) {
            let ticket = vm.fullscreenTicket
            ZStack(alignment: .topLeading) {
                Color.black.ignoresSafeArea()
                FullscreenPlayer(player: vm.fsPlayer,
                                 onPiPStart: { vm.pipStarted(ticket: ticket) },
                                 onPiPStop: { vm.pipStopped(ticket: ticket) },
                                 onRestore: { vm.pipRestored(ticket: ticket) })
                    .id(ticket)
                    .ignoresSafeArea()
                if #unavailable(iOS 26) {
                    Button { vm.closeNative(ticket: ticket) } label: {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Закрыть полноэкранный режим")
                    .padding(14)
                }
            }
        }
        .onDisappear {
            // UIKit may hide the presenting screen while fullscreen/PiP is active.
            // Explicit close/episode actions still stop the entire playback session.
            if !vm.showNative && !vm.pipActive && !showEpisodes { vm.stop() }
        }
    }
}

