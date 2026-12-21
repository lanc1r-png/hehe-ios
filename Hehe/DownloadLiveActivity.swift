import Foundation
import ActivityKit

@MainActor
final class DownloadLiveActivity {
    static let shared = DownloadLiveActivity()
    private var lastUpdate = Date.distantPast
    private var pending: Task<Void, Never>?

    func sync(active: Bool, done: Int, total: Int, pages: Int, pageTotal: Int, force: Bool = false) {
        guard #available(iOS 16.2, *) else { return }
        guard Settings.bool("off.liveActivity", true), active, total > 0 else {
            pending?.cancel()
            pending = Task {
                for activity in Activity<DownloadActivityAttributes>.activities {
                    guard !Task.isCancelled else { return }
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
            return
        }
        guard force || Date().timeIntervalSince(lastUpdate) >= 1.5 else { return }
        lastUpdate = Date()
        let state = DownloadActivityAttributes.ContentState(completed: done, total: total, pageDone: pages,
                                                              pageTotal: pageTotal, status: "Загрузка глав")
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))
        pending?.cancel()
        pending = Task {
            guard !Task.isCancelled else { return }
            if let activity = Activity<DownloadActivityAttributes>.activities.first {
                await activity.update(content)
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                _ = try? Activity.request(attributes: DownloadActivityAttributes(), content: content, pushType: nil)
            }
        }
    }
}
