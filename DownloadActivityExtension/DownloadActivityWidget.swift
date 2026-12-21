import ActivityKit
import SwiftUI
import WidgetKit

struct DownloadActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Yume · Загрузки", systemImage: "arrow.down.circle.fill")
                        .font(.headline)
                    Spacer()
                    Text(context.state.fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                ProgressView(value: context.state.fraction).tint(.pink)
                Text(context.state.status + " · \(context.state.completed) из \(context.state.total) глав")
                    .font(.caption).foregroundStyle(.secondary)
                if context.isStale { Text("Ожидаем обновления").font(.caption) }
            }
            .padding()
            .widgetURL(YumeWidgetRoute.downloads.url)
            .activityBackgroundTint(.black.opacity(0.8))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Yume", systemImage: "arrow.down.circle.fill").foregroundStyle(.pink)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: context.state.fraction).tint(.pink)
                    Text(context.state.status + " · \(context.state.completed) / \(context.state.total) глав").font(.caption)
                    if context.isStale { Text("Данные не обновлены").font(.caption2) }
                }
            } compactLeading: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
            } compactTrailing: {
                Text(context.state.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            } minimal: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
            }
            .widgetURL(YumeWidgetRoute.downloads.url)
        }
    }
}
