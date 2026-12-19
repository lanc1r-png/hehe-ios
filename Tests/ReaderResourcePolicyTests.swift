import Foundation

@main
struct ReaderResourcePolicyTests {
    static func main() {
        let normal = ReaderResourcePolicy.normal
        let low = ReaderResourcePolicy(lowPower: true, thermal: .nominal, memoryWarning: false)
        let fair = ReaderResourcePolicy(lowPower: false, thermal: .fair, memoryWarning: false)
        let hot = ReaderResourcePolicy(lowPower: false, thermal: .serious, memoryWarning: false)
        let critical = ReaderResourcePolicy(lowPower: false, thermal: .critical, memoryWarning: false)
        let pressure = ReaderResourcePolicy(lowPower: false, thermal: .nominal, memoryWarning: true)
        precondition(low == fair && hot == critical)
        precondition(ReaderResourcePolicy(lowPower: true, thermal: .critical, memoryWarning: true) == pressure)
        precondition([normal,low,hot,pressure].map(\.cacheMiB) == [160,96,64,48])
        precondition([normal,low,hot,pressure].map(\.cacheCount) == [48,24,16,12])
        precondition([normal,low,hot,pressure].map { $0.decodedAhead(requested: 3) } == [3,1,0,0])
        precondition([normal,low,hot,pressure].map { $0.diskAhead(requested: 100) } == [100,4,0,0])
        for budget in [normal,low,hot,pressure] {
            precondition(budget.diskAhead(requested: 0) == 0)
            precondition(budget.decodedAhead(requested: 0) == 0)
            precondition(budget.diskAhead(requested: -1) == 0)
            for hz in [24,30,60,90,120,240] {
                for reduce in [true,false] {
                    let rate = budget.frames(displayMaximum: hz, reduceMotion: reduce)
                    precondition(rate.minimum <= rate.preferred && rate.preferred <= rate.maximum)
                    precondition(rate.maximum <= hz)
                    if budget != normal { precondition(rate.maximum <= 30) }
                    if reduce { precondition(rate.maximum <= 60) }
                }
            }
        }
        precondition(normal.frames(displayMaximum: 120, reduceMotion: false) == .init(minimum: 30, maximum: 120, preferred: 60))
        precondition(normal.frames(displayMaximum: 60, reduceMotion: false) == .init(minimum: 30, maximum: 60, preferred: 60))
        precondition(normal.allowsBackwardWarm && !low.allowsBackwardWarm && !hot.allowsBackwardWarm)
        precondition(normal.prefetchWindow(current: 3, count: 10, requestedDecoded: 3, requestedDisk: 9, backwardWarm: true)
                     == .init(near: [4,5,6,2], disk: [7,8,9,1,0], batchSize: 3))
        precondition(low.prefetchWindow(current: 3, count: 10, requestedDecoded: 3, requestedDisk: 9, backwardWarm: true)
                     == .init(near: [4,2], disk: [5,6,7], batchSize: 1))
        precondition(hot.prefetchWindow(current: 3, count: 10, requestedDecoded: 3, requestedDisk: 9, backwardWarm: true)
                     == .init(near: [], disk: [], batchSize: 1))
        precondition(normal.prefetchWindow(current: 9, count: 10, requestedDecoded: 3, requestedDisk: 9, backwardWarm: false)
                     == .init(near: [8], disk: [], batchSize: 3))
        precondition(normal.prefetchWindow(current: 0, count: 1, requestedDecoded: 0, requestedDisk: 0, backwardWarm: false)
                     == .init(near: [], disk: [], batchSize: 3))
        precondition(normal.prefetchWindow(current: 0, count: 0, requestedDecoded: 3, requestedDisk: 9, backwardWarm: true)
                     == .init(near: [], disk: [], batchSize: 3))
        var sample = ReaderReadinessSampler()
        var probes = 0
        precondition(sample.value(at: 1) { probes += 1; return false } == false)
        precondition(sample.value(at: 1.05) { probes += 1; return true } == false)
        precondition(probes == 1)
        precondition(sample.value(at: 1.11) { probes += 1; return true })
        precondition(probes == 2)
        sample.reset()
        precondition(!sample.value(at: 1.12) { probes += 1; return false })
        precondition(probes == 3)
        precondition(sample.value(at: 0.1) { probes += 1; return true })
        precondition(probes == 4)
        print("ReaderResourcePolicyTests passed")
    }
}
