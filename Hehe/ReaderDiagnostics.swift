import Foundation
import os

/// Opt-in local Instruments telemetry. No URLs, title IDs, content, or network
/// telemetry; no timers, frame callbacks, allocations of image buffers or writes.
enum ReaderDiagnostics {
    private static let requested = ProcessInfo.processInfo.arguments.contains("-YumeReaderDiagnostics")
    private static let signposter = OSSignposter(subsystem: "com.example.hehe", category: "Reader")

    static func begin(_ name: StaticString) -> OSSignpostIntervalState? {
        guard requested, signposter.isEnabled else { return nil }
        return signposter.beginInterval(name, id: signposter.makeSignpostID())
    }

    static func end(_ name: StaticString, _ state: OSSignpostIntervalState?) {
        guard let state else { return }
        signposter.endInterval(name, state)
    }

    static func event(_ name: StaticString) {
        guard requested, signposter.isEnabled else { return }
        signposter.emitEvent(name)
    }
}
