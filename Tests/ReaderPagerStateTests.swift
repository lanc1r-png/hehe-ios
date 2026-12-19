import Foundation

@main
struct ReaderPagerStateTests {
    static func main() {
        for rtl in [false, true] {
            for index in 0..<8 {
                let next = ReaderPagerState.neighbor(of: index, forward: !rtl, rtl: rtl, count: 8)
                let previous = ReaderPagerState.neighbor(of: index, forward: rtl, rtl: rtl, count: 8)
                precondition(next == (index < 7 ? index + 1 : nil))
                precondition(previous == (index > 0 ? index - 1 : nil))
                for target in 0..<8 where target != index {
                    precondition(ReaderPagerState.forward(from: index, to: target, rtl: rtl) == ((target > index) != rtl))
                }
            }
        }
        precondition(ReaderPagerState.window(around: 0, count: 8) == [0, 1])
        precondition(ReaderPagerState.window(around: 7, count: 8) == [6, 7])
        precondition(ReaderPagerState.window(around: 1, count: 8) == [0, 1, 2])
        precondition(ReaderPagerState.window(around: 0, count: 1) == [0])
        precondition(ReaderPagerState.window(around: 0, count: 0).isEmpty)
        precondition(ReaderPagerState.neighbor(of: -1, forward: true, rtl: false, count: 8) == nil)
        for setting in ["slide", "fade", "book"] {
            precondition(ReaderPagerMode(setting: setting, reduceMotion: false).rawValue == setting)
        }
        precondition(ReaderPagerMode(setting: "unknown", reduceMotion: false) == .slide)
        precondition(ReaderPagerMode(setting: "book", reduceMotion: true) == .fade)

        // Every logical pair must be separated by one physical reverse face,
        // with no phantom page past either boundary (including the end card).
        for rtl in [false, true] {
            for count in 1...8 {
                for index in 0..<count {
                    let front = ReaderBookFace.front(index)
                    for forward in [false, true] {
                        let next = ReaderPagerState.neighbor(of: index, forward: forward, rtl: rtl, count: count)
                        let rear = front.neighbor(forward: forward, rtl: rtl, count: count)
                        if let next {
                            precondition(rear == .back(forward ? index : next))
                            precondition(rear?.neighbor(forward: forward, rtl: rtl, count: count) == .front(next))
                            precondition(rear?.neighbor(forward: !forward, rtl: rtl, count: count) == front)
                        } else {
                            precondition(rear == nil)
                        }
                    }
                }
            }
        }

        var s = ReaderPagerState(shown: 3)
        precondition(s.beginInteractive())
        precondition(!s.beginProgrammatic(target: 4))
        precondition(s.finishInteractive(actual: 4, completed: false, requested: 3) == nil)
        precondition(s.shown == 3 && s.flight == nil)
        precondition(s.beginInteractive())
        precondition(s.finishInteractive(actual: 4, completed: true, requested: 3) == 4)
        precondition(s.shown == 4 && s.flight == nil)
        precondition(s.finishInteractive(actual: 5, completed: true, requested: 4) == nil)
        precondition(s.beginInteractive())
        precondition(s.finishInteractive(actual: 3, completed: true, requested: 7) == nil)
        precondition(s.shown == 3)
        precondition(s.beginProgrammatic(target: 7))
        precondition(!s.beginInteractive())
        precondition(!s.beginProgrammatic(target: 1))
        s.finishProgrammatic(actual: 7)
        precondition(s.shown == 7 && s.flight == nil)
        precondition(s.beginProgrammatic(target: 1))
        s.finishProgrammatic(actual: 1)
        precondition(s.shown == 1 && s.flight == nil)
        precondition(!s.beginProgrammatic(target: 1))

        precondition(ReaderPagerState.fadeProgress(displacement: -100, forward: true, width: 400) == 0.25)
        precondition(ReaderPagerState.fadeProgress(displacement: 100, forward: true, width: 400) == 0)
        precondition(ReaderPagerState.fadeProgress(displacement: 500, forward: false, width: 400) == 1)
        precondition(!ReaderPagerState.commitFade(displacement: -10, velocity: -500, forward: true))
        precondition(ReaderPagerState.commitFade(displacement: -20, velocity: -500, forward: true))
        precondition(ReaderPagerState.commitFade(displacement: 65, velocity: 0, forward: false))
        precondition(!ReaderPagerState.commitFade(displacement: -100, velocity: -500, forward: false))
        print("Reader pager state tests passed")
    }
}
