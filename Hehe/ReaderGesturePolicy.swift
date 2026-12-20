import Foundation
import CoreGraphics

/// Presentation-independent arbitration; UIKit keeps ownership of actual
/// recognizers. A zoomed/horizontally oversized image reserves page gestures.
enum ReaderGesturePolicy {
    static func blocksPaging(zoom: CGFloat, minimum: CGFloat, zooming: Bool,
                             content: CGSize, viewport: CGSize) -> Bool {
        zooming || zoom > minimum + 0.05 || content.width > viewport.width + 1
    }

    static func tapX(_ x: CGFloat, blocksPaging: Bool) -> CGFloat {
        guard !blocksPaging, x.isFinite else { return 0.5 }
        return min(max(x, 0), 1)
    }

    static func horizontalSwipe(_ velocity: CGPoint) -> Bool {
        abs(velocity.x) > abs(velocity.y) * 1.5
    }

    static func imageOwnsPan(velocity: CGPoint, zoom: CGFloat, minimum: CGFloat,
                              zooming: Bool, content: CGSize, viewport: CGSize) -> Bool {
        if zooming || zoom > minimum + 0.05 { return true }
        if content.width > viewport.width + 1 { return true }
        if content.height > viewport.height + 1 {
            // A width-fitted tall page can scroll vertically while still
            // yielding a clearly horizontal motion to the page container.
            return !horizontalSwipe(velocity)
        }
        return false
    }
}

/// A hard UI pause never becomes a soft image timeout. End-of-chapter dwell
/// is driven by the same clock, so no outstanding Task can change chapters
/// after stop/restart, user movement, or a new chapter.
struct ReaderAutoScrollClock {
    enum Gate: Equatable { case suspended, detached, manual, waitingForImage, ready }
    enum Note: Equatable { case none, image, view }
    enum Motion: Equatable { case hold, advance, finish }
    struct Decision: Equatable {
        let motion: Motion
        let note: Note
    }

    private var imageWait: Double = 0
    private var detachedWait: Double = 0
    private var endWait: Double = 0
    private var endDelivered = false

    mutating func reset() { self = Self() }
    mutating func retryEnd() { endDelivered = false }

    mutating func step(delta: Double, gate: Gate, atEnd: Bool) -> Decision {
        let dt = delta.isFinite ? min(max(delta, 0), 0.1) : 0
        switch gate {
        case .suspended, .manual:
            reset()
            return .init(motion: .hold, note: .none)
        case .detached:
            imageWait = 0; endWait = 0; endDelivered = false
            detachedWait += dt
            return .init(motion: .hold, note: detachedWait >= 2.5 ? .view : .none)
        case .waitingForImage:
            detachedWait = 0
            imageWait += dt
            if imageWait < 3 {
                endWait = 0; endDelivered = false
                return .init(motion: .hold, note: .image)
            }
        case .ready:
            imageWait = 0; detachedWait = 0
        }
        let note: Note = gate == .waitingForImage ? .image : .none
        if atEnd {
            endWait += dt
            guard endWait >= 1.2, !endDelivered else { return .init(motion: .hold, note: note) }
            endDelivered = true
            return .init(motion: .finish, note: note)
        }
        endWait = 0; endDelivered = false
        return .init(motion: .advance, note: note)
    }
}
