import ActivityKit
import Foundation

@available(iOS 16.2, *)
struct DownloadActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var completed: Int
        var total: Int
        var pageDone: Int
        var pageTotal: Int
        var status: String

        var fraction: Double {
            let partial = pageTotal > 0 ? Double(pageDone) / Double(pageTotal) : 0
            return min(1, max(0, (Double(completed) + partial) / Double(max(1, total))))
        }
    }
}
