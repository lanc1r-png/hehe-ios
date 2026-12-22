import Foundation

/// One scheduler for native HTTP requests. All platforms sharing an API host
/// also share its cooldown. Other hosts retain independent capacity.
enum SmartNetworkPolicy {
    static func retryAfter(_ header: String?, now: Date, strikes: Int) -> TimeInterval {
        let fallback = min(120, 15 * pow(2, Double(max(0, min(3, strikes - 1)))))
        guard let value = header?.trimmingCharacters(in: .whitespacesAndNewlines) else { return fallback }
        if let seconds = Double(value), seconds.isFinite, seconds >= 0 { return max(1, seconds) }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let date = format.date(from: value) { return max(1, date.timeIntervalSince(now)) }
        return fallback
    }

    static func safeRead(_ request: URLRequest) -> Bool {
        (request.httpMethod ?? "GET").uppercased() == "GET" && request.httpBody == nil && request.httpBodyStream == nil
    }

    static func spacing(strikes: Int, background: Bool, api: Bool) -> TimeInterval {
        let baseline = api ? (background ? 0.65 : 0.32) : (background ? 0.24 : 0.10)
        return baseline * pow(2, Double(min(3, max(0, strikes))))
    }
}

actor SmartNetworkEngine {
    typealias Response = (Data, URLResponse)
    private struct Key: Hashable {
        let session: ObjectIdentifier
        let request: URLRequest
        let headers: [String]
        let cellular: Bool
        let cachePolicy: UInt
        let timeout: TimeInterval
        let retries: Int
    }
    private struct Waiter {
        let background: Bool
        let continuation: CheckedContinuation<Response, Error>
    }
    private struct Job {
        let id: UUID
        let host: String
        let sequence: UInt64
        let key: Key?
        let request: URLRequest
        let session: URLSession
        let maxRetries: Int
        var attempts = 0
        var waiters: [UUID: Waiter]
        var background: Bool { waiters.values.allSatisfy(\.background) }
    }
    private struct Running {
        let host: String
        let background: Bool
        let task: Task<Void, Never>
    }
    private struct Host {
        var cooldown = Date.distantPast
        var nextStart = Date.distantPast
        var strikes = 0
        var successes = 0
    }

    private var jobs: [UUID: Job] = [:]
    private var keys: [Key: UUID] = [:]
    private var running: [UUID: Running] = [:]
    private var hosts: [String: Host] = [:]
    private var sequence: UInt64 = 0
    private var wake: Task<Void, Never>?
    private var wakeID = UUID()
    private let onLimit: @Sendable (String, Date) -> Void

    init(onLimit: @escaping @Sendable (String, Date) -> Void = { _, _ in }) {
        self.onLimit = onLimit
    }

    func data(for request: URLRequest, session: URLSession, background: Bool = false,
              retries: Int = 1, coalesce: Bool = false) async throws -> Response {
        try Task.checkCancellation()
        // Existing image sessions explicitly allow cached bytes even when offline.
        // Never extend this exception to API sessions or a reload policy.
        let configuration = session.configuration
        if SmartNetworkPolicy.safeRead(request),
           (request.cachePolicy == .returnCacheDataElseLoad ||
            (request.cachePolicy == .useProtocolCachePolicy && configuration.requestCachePolicy == .returnCacheDataElseLoad)),
           let cached = configuration.urlCache?.cachedResponse(for: request),
           let http = cached.response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
            return (cached.data, cached.response)
        }
        guard let host = request.url?.host?.lowercased() else { return try await session.data(for: request) }
        let maxRetries = SmartNetworkPolicy.safeRead(request) ? max(0, min(1, retries)) : 0
        // Never join writes, different accounts, headers, sessions or Wi-Fi-only requests.
        // Cookie-bearing requests are deliberately not coalesced (session state can change).
        let hasCookies = request.url.flatMap { session.configuration.httpCookieStorage?.cookies(for: $0) }?.isEmpty == false
        let key: Key? = coalesce && SmartNetworkPolicy.safeRead(request) && !hasCookies
            ? Key(session: ObjectIdentifier(session), request: request, headers: (request.allHTTPHeaderFields ?? [:]).sorted { $0.key < $1.key }.flatMap { [$0.key, $0.value] },
                  cellular: request.allowsCellularAccess, cachePolicy: request.cachePolicy.rawValue, timeout: request.timeoutInterval, retries: maxRetries) : nil
        let waiterID = UUID()
        let result = try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Response, Error>) in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                let waiter = Waiter(background: background, continuation: continuation)
                if let key, let id = keys[key], var job = jobs[id] {
                    job.waiters[waiterID] = waiter
                    jobs[id] = job
                } else {
                    sequence &+= 1
                    let id = UUID()
                    jobs[id] = Job(id: id, host: host, sequence: sequence, key: key, request: request,
                                   session: session, maxRetries: maxRetries, waiters: [waiterID: waiter])
                    if let key { keys[key] = id }
                }
                schedule()
            }
        }, onCancel: { Task { await self.cancel(waiterID) } })
        try Task.checkCancellation()
        return result
    }

    private func remove(_ job: Job) {
        jobs.removeValue(forKey: job.id)
        if let key = job.key, keys[key] == job.id { keys.removeValue(forKey: key) }
    }

    private func cancel(_ waiterID: UUID) {
        guard let id = jobs.first(where: { $0.value.waiters[waiterID] != nil })?.key,
              var job = jobs[id], let waiter = job.waiters.removeValue(forKey: waiterID) else { return }
        waiter.continuation.resume(throwing: CancellationError())
        if job.waiters.isEmpty {
            remove(job)
            running[id]?.task.cancel()
        } else { jobs[id] = job }
        schedule()
    }

    private func schedule() {
        wake?.cancel()
        wake = nil
        wakeID = UUID()
        let now = Date()
        var nextWake: Date?
        let queued = jobs.values.filter { running[$0.id] == nil }.sorted {
            if $0.background != $1.background { return !$0.background }
            return $0.sequence < $1.sequence
        }
        for job in queued {
            var state = hosts[job.host] ?? Host()
            let active = running.values.filter { $0.host == job.host }
            let api = job.host == "api.cdnlibs.org"
            let limit = state.strikes > 0 ? 1 : (api ? 2 : 4)
            guard active.count < limit, !job.background || !active.contains(where: \.background) else { continue }
            // Foreground work reserves the first available slot for this host.
            if job.background && queued.contains(where: { $0.host == job.host && !$0.background }) { continue }
            let ready = max(state.cooldown, state.nextStart)
            if ready > now {
                nextWake = min(nextWake ?? ready, ready)
                continue
            }
            state.nextStart = now.addingTimeInterval(SmartNetworkPolicy.spacing(strikes: state.strikes, background: job.background, api: api))
            hosts[job.host] = state
            let task = Task.detached(priority: job.background ? .utility : .userInitiated) {
                let result: Result<Response, Error>
                do {
                    try Task.checkCancellation()
                    result = .success(try await job.session.data(for: job.request))
                } catch { result = .failure(error) }
                await self.finish(job.id, host: job.host, result: result)
            }
            running[job.id] = Running(host: job.host, background: job.background, task: task)
        }
        if let nextWake {
            let id = wakeID
            let delay = max(0.01, min(60, nextWake.timeIntervalSinceNow))
            wake = Task {
                do { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) } catch { return }
                guard !Task.isCancelled else { return }
                self.timer(id)
            }
        }
    }

    private func timer(_ id: UUID) {
        guard id == wakeID else { return }
        schedule()
    }

    private func finish(_ id: UUID, host: String, result: Result<Response, Error>) {
        // Apply the cooldown *before* freeing the slot or rescheduling.
        var state = hosts[host] ?? Host()
        var limited = false
        if case .success(let response) = result, let http = response.1 as? HTTPURLResponse {
            if http.statusCode == 429 {
                limited = true
                let now = Date()
                if state.cooldown <= now { state.strikes = min(4, state.strikes + 1) }
                state.successes = 0
                let delay = SmartNetworkPolicy.retryAfter(http.value(forHTTPHeaderField: "Retry-After"), now: now, strikes: state.strikes)
                state.cooldown = max(state.cooldown, now.addingTimeInterval(delay))
                onLimit(host, state.cooldown)
            } else if (200..<300).contains(http.statusCode), state.cooldown <= Date() {
                state.successes += 1
                if state.successes >= 8 { state.strikes = max(0, state.strikes - 1); state.successes = 0 }
            }
        }
        hosts[host] = state
        running.removeValue(forKey: id)
        if var job = jobs[id] {
            if limited && job.attempts < job.maxRetries {
                job.attempts += 1
                jobs[id] = job
            } else {
                remove(job)
                for waiter in job.waiters.values { waiter.continuation.resume(with: result) }
            }
        }
        schedule()
    }
}
