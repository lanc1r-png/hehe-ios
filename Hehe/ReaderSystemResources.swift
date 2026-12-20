import Foundation

extension ReaderResourcePolicy {
    static func system(memoryWarning: Bool) -> Self {
        let process = ProcessInfo.processInfo
        let thermal: Thermal
        switch process.thermalState {
        case .nominal: thermal = .nominal
        case .fair: thermal = .fair
        case .serious: thermal = .serious
        case .critical: thermal = .critical
        @unknown default: thermal = .serious
        }
        return .init(lowPower: process.isLowPowerModeEnabled, thermal: thermal, memoryWarning: memoryWarning)
    }
}
