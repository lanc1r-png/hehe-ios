import UIKit

@MainActor
final class StorageBackgroundTask {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            Task { @MainActor in self?.finish() }
        }
    }

    func finish() {
        let active = id
        id = .invalid
        if active != .invalid { UIApplication.shared.endBackgroundTask(active) }
    }
}
