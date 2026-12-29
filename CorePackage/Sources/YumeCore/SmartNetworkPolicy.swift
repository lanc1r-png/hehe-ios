import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Shared pure network policies; scheduling and transport remain platform-specific.
public enum SmartNetworkPolicy {
    public static func retryAfter(_ header: String?, now: Date, strikes: Int) -> TimeInterval {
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

    public static func safeRead(_ request: URLRequest) -> Bool {
        (request.httpMethod ?? "GET").uppercased() == "GET" && request.httpBody == nil && request.httpBodyStream == nil
    }

    public static func metadataTTL(_ request: URLRequest) -> TimeInterval? {
        guard safeRead(request), request.url?.host?.lowercased() == "api.cdnlibs.org",
              request.cachePolicy == .useProtocolCachePolicy,
              request.value(forHTTPHeaderField: "Cache-Control") == nil,
              request.value(forHTTPHeaderField: "Cookie") == nil,
              let path = request.url?.path else { return nil }
        switch path {
        case "/api/constants": return 300
        case "/api/anime", "/api/manga":
            let components = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            let sort = components?.queryItems?.first(where: { $0.name == "sort_by" })?.value
            return ["rate_avg", "rating", "rate"].contains(sort ?? "") ? 120 : 20
        case "/api/people": return 20
        default: return nil
        }
    }

    /// Private, in-memory memoization only. Never override server no-store,
    /// no-cache, revalidation requirements, cookie changes or unknown Vary.
    public static func freshness(_ response: HTTPURLResponse, limit: TimeInterval, now: Date) -> TimeInterval? {
        guard response.statusCode == 200,
              response.value(forHTTPHeaderField: "Set-Cookie") == nil,
              response.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("json") == true else { return nil }
        let control = (response.value(forHTTPHeaderField: "Cache-Control") ?? "").lowercased()
        let directives = control.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let names = directives.map { $0.split(separator: "=", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "" }
        guard !names.contains(where: { ["no-store", "no-cache", "must-revalidate", "proxy-revalidate"].contains($0) }),
              response.value(forHTTPHeaderField: "Pragma")?.lowercased().contains("no-cache") != true else { return nil }
        let supportedVary = Set(["accept", "authorization", "origin", "referer", "site-id", "accept-encoding"])
        let vary = (response.value(forHTTPHeaderField: "Vary") ?? "").lowercased().split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard vary.allSatisfy({ supportedVary.contains($0) }) else { return nil }
        let age = response.value(forHTTPHeaderField: "Age").flatMap(Double.init) ?? 0
        guard age.isFinite, age >= 0 else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let apparentAge = response.value(forHTTPHeaderField: "Date").flatMap { fmt.date(from: $0) }
            .map { max(0, now.timeIntervalSince($0)) } ?? 0
        if let directive = directives.first(where: { $0.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) == "max-age" }) {
            guard let seconds = directive.split(separator: "=", maxSplits: 1).last.flatMap { Double($0.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))) },
                  seconds.isFinite else { return nil }
            let remaining = min(limit, seconds - max(age, apparentAge))
            return remaining > 0 ? remaining : nil
        }
        if let expires = response.value(forHTTPHeaderField: "Expires") {
            guard let date = fmt.date(from: expires) else { return nil }
            let remaining = min(limit, date.timeIntervalSince(now) - age)
            return remaining > 0 ? remaining : nil
        }
        // Only a short local TTL when no explicit freshness prohibition exists.
        return age == 0 ? limit : nil
    }

    public static func backgroundSlots(api: Bool, strikes: Int, download: Bool) -> Int {
        download && !api && strikes == 0 ? 2 : 1
    }

    public static func spacing(strikes: Int, background: Bool, api: Bool) -> TimeInterval {
        let baseline = api ? (background ? 0.65 : 0.32) : (background ? 0.24 : 0.10)
        return baseline * pow(2, Double(min(3, max(0, strikes))))
    }
}
