import Foundation
import CoreGraphics

@main
struct ReaderGesturePolicyTests {
    static func main() {
        let v = CGSize(width: 400, height: 800)
        let tall = CGSize(width: 400, height: 1600)
        let wide = CGSize(width: 900, height: 800)
        precondition(!ReaderGesturePolicy.blocksPaging(zoom: 1, minimum: 1, zooming: false, content: v, viewport: v))
        precondition(ReaderGesturePolicy.blocksPaging(zoom: 1.1, minimum: 1, zooming: false, content: v, viewport: v))
        precondition(ReaderGesturePolicy.blocksPaging(zoom: 1, minimum: 1, zooming: true, content: v, viewport: v))
        precondition(ReaderGesturePolicy.blocksPaging(zoom: 1, minimum: 1, zooming: false, content: wide, viewport: v))
        precondition(!ReaderGesturePolicy.blocksPaging(zoom: 1, minimum: 1, zooming: false, content: tall, viewport: v))
        for x in [CGFloat(0.01), 0.5, 0.99] {
            precondition(ReaderGesturePolicy.tapX(x, blocksPaging: true) == 0.5)
            precondition(ReaderGesturePolicy.tapX(x, blocksPaging: false) == x)
        }
        precondition(ReaderGesturePolicy.tapX(.nan, blocksPaging: false) == 0.5)
        precondition(ReaderGesturePolicy.tapX(-1, blocksPaging: false) == 0)
        precondition(ReaderGesturePolicy.tapX(2, blocksPaging: false) == 1)
        let horizontal = CGPoint(x: -200, y: 30)
        let vertical = CGPoint(x: 35, y: 200)
        let diagonal = CGPoint(x: 100, y: 95)
        precondition(ReaderGesturePolicy.horizontalSwipe(horizontal))
        precondition(!ReaderGesturePolicy.horizontalSwipe(vertical))
        precondition(!ReaderGesturePolicy.horizontalSwipe(diagonal))
        for velocity in [horizontal, vertical, diagonal] {
            precondition(!ReaderGesturePolicy.imageOwnsPan(velocity: velocity, zoom: 1, minimum: 1, zooming: false, content: v, viewport: v))
            precondition(ReaderGesturePolicy.imageOwnsPan(velocity: velocity, zoom: 1, minimum: 1, zooming: true, content: v, viewport: v))
            precondition(ReaderGesturePolicy.imageOwnsPan(velocity: velocity, zoom: 2, minimum: 1, zooming: false, content: v, viewport: v))
            precondition(ReaderGesturePolicy.imageOwnsPan(velocity: velocity, zoom: 1, minimum: 1, zooming: false, content: wide, viewport: v))
        }
        precondition(!ReaderGesturePolicy.imageOwnsPan(velocity: horizontal, zoom: 1, minimum: 1, zooming: false, content: tall, viewport: v))
        precondition(ReaderGesturePolicy.imageOwnsPan(velocity: vertical, zoom: 1, minimum: 1, zooming: false, content: tall, viewport: v))
        precondition(ReaderGesturePolicy.imageOwnsPan(velocity: diagonal, zoom: 1, minimum: 1, zooming: false, content: tall, viewport: v))

        var clock = ReaderAutoScrollClock()
        for _ in 0..<100 {
            precondition(clock.step(delta: 0.1, gate: .suspended, atEnd: true).motion == .hold)
            precondition(clock.step(delta: 0.1, gate: .manual, atEnd: true).motion == .hold)
        }
        for _ in 0..<29 { precondition(clock.step(delta: 0.1, gate: .waitingForImage, atEnd: false).motion == .hold) }
        precondition(clock.step(delta: 0.1, gate: .waitingForImage, atEnd: false).motion == .advance)
        precondition(clock.step(delta: 0.1, gate: .suspended, atEnd: true).motion == .hold)
        precondition(clock.step(delta: 0.1, gate: .waitingForImage, atEnd: false).motion == .hold)
        precondition(clock.step(delta: 0.1, gate: .ready, atEnd: false).motion == .advance)
        // End dwell interrupts immediately on manual motion or UI pause.
        for _ in 0..<11 { precondition(clock.step(delta: 0.1, gate: .ready, atEnd: true).motion == .hold) }
        precondition(clock.step(delta: 1, gate: .manual, atEnd: true).motion == .hold)
        for _ in 0..<11 { precondition(clock.step(delta: 0.1, gate: .ready, atEnd: true).motion == .hold) }
        precondition(clock.step(delta: 0.1, gate: .ready, atEnd: true).motion == .finish)
        for _ in 0..<40 { precondition(clock.step(delta: 0.1, gate: .ready, atEnd: true).motion == .hold) }
        clock.reset()
        precondition(clock.step(delta: 100, gate: .ready, atEnd: true).motion == .hold)
        for _ in 0..<24 { precondition(clock.step(delta: 0.1, gate: .detached, atEnd: false).note == .none) }
        precondition(clock.step(delta: 0.1, gate: .detached, atEnd: false).note == .view)
        precondition(clock.step(delta: 0.1, gate: .ready, atEnd: false).note == .none)
        print("Reader gesture policy and automatic scrolling clock tests passed")
    }
}
