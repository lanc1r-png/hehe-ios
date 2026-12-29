import Foundation

public enum MediaContinuityPolicy {
    public static func fraction(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
    public static func ordinalIndex(_ ordinal: Int?, sourcePages: [Int?]) -> Int? {
        guard let ordinal, ordinal > 0 else { return nil }
        return sourcePages.firstIndex { $0 == ordinal }
    }
    public static func page(index: Int, count: Int) -> Int {
        min(max(index, 0), max(count - 1, 0))
    }
    public static func position(_ value: Double, duration: Double) -> Double? {
        guard value.isFinite, value >= 0 else { return nil }
        return duration.isFinite && duration > 0 ? min(value, duration) : value
    }
    public static func resume(_ saved: Double, duration: Double) -> Double {
        guard let value = position(saved, duration: duration), value > 1 else { return 0 }
        if duration.isFinite && duration > 0 && value / duration >= 0.92 { return 0 }
        return value
    }
    public static func validProgress(position: Double, duration: Double) -> Bool {
        position.isFinite && position > 1 && (!duration.isFinite || duration >= 0)
    }
}
