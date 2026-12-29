import Foundation

/// Shared, backward-compatible representation of progress.v1.
public struct WatchProgress: Codable, Equatable, Sendable {
    public var position: Double
    public var duration: Double
    public var updated: Date
    public var everFinished: Bool?

    public init(position: Double, duration: Double, updated: Date, everFinished: Bool? = nil) {
        self.position = position
        self.duration = duration
        self.updated = updated
        self.everFinished = everFinished
    }

    public var currentlyFinished: Bool {
        duration.isFinite && duration > 0 && position.isFinite && position / duration > 0.92
    }

    public var finished: Bool { everFinished == true || currentlyFinished }

    /// Keep historical completion independently of the current seek position.
    public static func updating(_ previous: Self?, position: Double, duration: Double, now: Date = Date()) -> Self? {
        guard position.isFinite, position >= 0 else { return nil }
        let knownDuration: Double
        if duration.isFinite && duration > 0 {
            knownDuration = duration
        } else if let old = previous?.duration, old.isFinite && old > 0 {
            knownDuration = old
        } else {
            knownDuration = 0
        }
        let value = knownDuration > 0 ? min(position, knownDuration) : position
        var next = Self(position: value, duration: knownDuration, updated: now)
        next.everFinished = previous?.finished == true || next.finished
        return next
    }

    public static func timeLabel(_ time: Double) -> String {
        let s = Int(time.isFinite ? min(max(time, 0), 31_536_000) : 0)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
