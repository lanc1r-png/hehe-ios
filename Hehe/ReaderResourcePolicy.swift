import Foundation

/// Runtime-only budget. Never changes stored preferences, pixels, source IDs
/// or the user's explicit requests for pages / OCR.
struct ReaderResourcePolicy: Equatable {
    enum Thermal: Int { case nominal, fair, serious, critical }
    enum Level: Int { case normal, economical, constrained, pressure }
    let level: Level

    init(lowPower: Bool, thermal: Thermal, memoryWarning: Bool) {
        if memoryWarning { level = .pressure }
        else if thermal == .serious || thermal == .critical { level = .constrained }
        else if lowPower || thermal == .fair { level = .economical }
        else { level = .normal }
    }

    static var normal: Self { .init(lowPower: false, thermal: .nominal, memoryWarning: false) }

    var cacheMiB: Int {
        switch level {
        case .normal: return 160
        case .economical: return 96
        case .constrained: return 64
        case .pressure: return 48
        }
    }

    var cacheCount: Int {
        switch level {
        case .normal: return 48
        case .economical: return 24
        case .constrained: return 16
        case .pressure: return 12
        }
    }

    func decodedAhead(requested: Int) -> Int {
        switch level {
        case .normal: return max(0, requested)
        case .economical: return min(max(0, requested), 1)
        case .constrained, .pressure: return 0
        }
    }

    func diskAhead(requested: Int) -> Int {
        switch level {
        case .normal: return max(0, requested)
        case .economical: return min(max(0, requested), 4)
        case .constrained, .pressure: return 0
        }
    }

    var diskBatch: Int { level == .normal ? 3 : 1 }
    var allowsBackwardWarm: Bool { level == .normal }

    struct PrefetchWindow: Equatable {
        let near: [Int]
        let disk: [Int]
        let batchSize: Int
    }

    /// The caller loads the active page independently, even when both
    /// speculative windows are empty. Preserve order and exclude the active
    /// and near pages from disk-only warming.
    func prefetchWindow(current: Int, count: Int, requestedDecoded: Int,
                        requestedDisk: Int, backwardWarm: Bool) -> PrefetchWindow {
        guard count > 0 else { return .init(near: [], disk: [], batchSize: diskBatch) }
        let first = min(max(current, 0), count - 1)
        let ahead = decodedAhead(requested: requestedDecoded)
        let lastNear = first + min(ahead, count - 1 - first)
        var near = Array((first + 1)..<(lastNear + 1))
        if ahead > 0 && first > 0 { near.append(first - 1) }
        let lastDisk = first + min(diskAhead(requested: requestedDisk), count - 1 - first)
        let diskStart = lastNear + 1
        var disk = Array(diskStart..<max(diskStart, lastDisk + 1))
        if allowsBackwardWarm && backwardWarm {
            disk += Array((0..<max(first - 1, 0)).reversed())
        }
        return .init(near: near, disk: disk, batchSize: diskBatch)
    }

    struct Frames: Equatable {
        let minimum: Int
        let maximum: Int
        let preferred: Int
    }

    /// The OS owns actual cadence; only the explicit auto-scroll display
    /// link gets a hint. UIKit's manual paging/scrolling stays native.
    func frames(displayMaximum: Int, reduceMotion: Bool) -> Frames {
        let cap = max(1, displayMaximum)
        let limit: Int
        switch level {
        case .normal: limit = reduceMotion ? 60 : 120
        case .economical, .constrained, .pressure: limit = 30
        }
        let maxRate = min(cap, limit)
        return .init(minimum: min(30, maxRate), maximum: maxRate, preferred: min(60, maxRate))
    }
}

/// Avoid repeatedly building page cache keys on every display link tick.
/// Reset on chapter/page/view change and on interactive pauses.
struct ReaderReadinessSampler {
    private var last: Double?
    private var ready = false

    mutating func reset() { last = nil; ready = false }

    mutating func value(at now: Double, probe: () -> Bool) -> Bool {
        guard now.isFinite else { return probe() }
        if let last, now >= last, now - last < 0.1 { return ready }
        ready = probe()
        last = now
        return ready
    }
}
