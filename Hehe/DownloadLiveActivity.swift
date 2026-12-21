import Foundation
import ActivityKit

@MainActor
final class DownloadLiveActivity {
    static let shared = DownloadLiveActivity()
    private var lastUpdate = Date.distantPast
    private var pending: Task<Void, Never>?

    func sync(active: Bool, done: Int, total: Int, pages: Int, pageTotal: Int, status: String, force: Bool = false) {
        guard #available(iOS 16.2, *) else { return }
        let enabled = Settings.bool("off.liveActivity", true)
        guard enabled, active, total > 0 else {
            let previous = pending
            previous?.cancel()
            pending = Task {
                await previous?.value
                guard !Task.isCancelled else { return }
                for activity in Activity<DownloadActivityAttributes>.activities {
                    guard !Task.isCancelled else { return }
                    if enabled && total > 0 && done == total {
                        let finished = DownloadActivityAttributes.ContentState(completed: done, total: total, pageDone: 0, pageTotal: 0, status: "Загрузка завершена")
                        await activity.end(ActivityContent(state: finished, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(60)))
                    } else {
                        await activity.end(nil, dismissalPolicy: .immediate)
                    }
                }
            }
            return
        }
        guard force || Date().timeIntervalSince(lastUpdate) >= 1.5 else { return }
        lastUpdate = Date()
        let state = DownloadActivityAttributes.ContentState(completed: done, total: total, pageDone: pages,
                                                              pageTotal: pageTotal, status: status)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(status == "Скачивается" ? 30 : 300))
        let previous = pending
        previous?.cancel()
        pending = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            if let activity = Activity<DownloadActivityAttributes>.activities.first {
                await activity.update(content)
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                _ = try? Activity.request(attributes: DownloadActivityAttributes(), content: content, pushType: nil)
            }
        }
    }
}
