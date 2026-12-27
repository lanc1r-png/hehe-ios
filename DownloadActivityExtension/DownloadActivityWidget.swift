import ActivityKit
import SwiftUI
import WidgetKit

struct DownloadActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
            let progress = presentation(context.state)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Yume · Загрузки", systemImage: "arrow.down.circle.fill")
                        .font(.headline)
                    Spacer()
                    Text(progress.fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().accessibilityHidden(true)
                }
                ProgressView(value: progress.fraction).tint(.pink)
                    .accessibilityLabel("Прогресс загрузки")
                    .accessibilityValue(Text(progress.fraction, format: .percent.precision(.fractionLength(0))))
                Text(progress.status + " · \(progress.completed) из \(progress.total) глав")
                    .font(.caption).foregroundStyle(.white.opacity(0.85))
                if context.isStale { Text("Ожидаем обновления").font(.caption) }
            }
            .padding()
            .foregroundStyle(.white)
            .widgetURL(YumeWidgetRoute.downloads.url)
            .activityBackgroundTint(.black.opacity(0.8))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let progress = presentation(context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Yume", systemImage: "arrow.down.circle.fill").foregroundStyle(.pink)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(progress.fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit().accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(value: progress.fraction).tint(.pink)
                        .accessibilityLabel("Прогресс загрузки")
                        .accessibilityValue(Text(progress.fraction, format: .percent.precision(.fractionLength(0))))
                    Text(progress.status + " · \(progress.completed) / \(progress.total) глав").font(.caption)
                    if context.isStale { Text("Данные не обновлены").font(.caption2) }
                }
            } compactLeading: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
                    .accessibilityLabel("Загрузки Yume")
            } compactTrailing: {
                Text(progress.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    .accessibilityLabel("Прогресс загрузки")
                    .accessibilityValue(Text(progress.fraction, format: .percent.precision(.fractionLength(0))))
            } minimal: {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.pink)
                    .accessibilityLabel("Загрузки Yume")
            }
            .widgetURL(YumeWidgetRoute.downloads.url)
        }
    }

    private func presentation(_ state: DownloadActivityAttributes.ContentState) -> YumeDownloadPresentation {
        YumeDownloadPresentation(completed: state.completed, total: state.total,
                                 pageDone: state.pageDone, pageTotal: state.pageTotal, status: state.status)
    }
}
