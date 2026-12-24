import SwiftUI
import WidgetKit

@main
struct YumeWidgetBundle: WidgetBundle {
    var body: some Widget {
        YumeContentWidget(kind: .reading)
        YumeContentWidget(kind: .watching)
        YumeContentWidget(kind: .releases)
        DownloadActivityWidget()
    }
}

private struct YumeEntry: TimelineEntry {
    let date: Date
    let snapshot: YumeWidgetSnapshot?
    var unavailable = false
}

private struct YumeProvider: TimelineProvider {
    let kind: YumeWidgetKind
    func placeholder(in context: Context) -> YumeEntry { YumeEntry(date: Date(), snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (YumeEntry) -> Void) {
        completion(YumeEntry(date: Date(), snapshot: YumeWidgetStorage.read(), unavailable: YumeWidgetStorage.fileURL == nil))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<YumeEntry>) -> Void) {
        let now = Date()
        let snapshot = YumeWidgetStorage.read()
        // Explicit entries invalidate known dates even if the app has not opened again.
        let dates = Set((snapshot?.releases ?? []).map { $0.expiry() }.filter { $0 > now })
        let entries = [now] + Array(dates.sorted().prefix(16))
        completion(Timeline(entries: entries.map { YumeEntry(date: $0, snapshot: snapshot, unavailable: YumeWidgetStorage.fileURL == nil) },
                            policy: .after(now.addingTimeInterval(3600))))
    }
}

struct YumeContentWidget: Widget {
    let kind: YumeWidgetKind
    init() { kind = .reading }
    init(kind: YumeWidgetKind) { self.kind = kind }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "yume." + kind.rawValue, provider: YumeProvider(kind: kind)) { entry in
            YumeWidgetEntryView(kind: kind, entry: entry)
        }
        .configurationDisplayName(kind.name)
        .description(kind == .releases ? "Известное расписание и недавно вышедшие главы." : "Вернитесь к последнему тайтлу.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

private struct YumeWidgetEntryView: View {
    let kind: YumeWidgetKind
    let entry: YumeEntry
    @Environment(\.widgetFamily) private var family

    private var titles: [YumeWidgetTitle] { entry.snapshot?.titles(kind) ?? [] }
    private var upcoming: [YumeWidgetRelease] { entry.snapshot?.upcoming(at: entry.date) ?? [] }
    private var chapters: [YumeWidgetRelease] { entry.snapshot?.recentChapters(at: entry.date) ?? [] }
    private var releases: [YumeWidgetRelease] {
        // Medium shows an upcoming airing and a recent chapter if both are known.
        if let next = upcoming.first, let chapter = chapters.first {
            return [next, chapter]
        }
        return Array((upcoming + chapters).prefix(2))
    }
    private var route: YumeWidgetRoute {
        if kind == .releases { return releases.first?.route ?? .settings }
        return titles.first?.route ?? .settings
    }
    private var accent: Color { kind == .reading ? .blue : kind == .watching ? .pink : .orange }

    var body: some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(.background, for: .widget)
                .widgetURL(route.url)
        } else {
            content.padding(8).widgetURL(route.url)
        }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline:
            Label(entry.snapshot?.showLockTitles == true ? (kind == .releases ? releases.first?.title : titles.first?.title) ?? kind.name : kind.name,
                  systemImage: kind.symbol).privacySensitive()
        case .accessoryCircular:
            if kind != .releases, entry.snapshot?.showLockTitles == true, let value = titles.first?.safeProgress {
                Gauge(value: value) { Image(systemName: kind.symbol) }
                    currentValueLabel: { Text(value, format: .percent.precision(.fractionLength(0))).font(.caption2) }
                    .gaugeStyle(.accessoryCircular).privacySensitive()
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: kind.symbol).font(.title2)
                }.accessibilityLabel(kind.name)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label(kind.name, systemImage: kind.symbol).font(.caption.bold()).lineLimit(1)
                if entry.snapshot?.showLockTitles == true {
                    if kind == .releases, let row = releases.first {
                        Text(row.title).font(.headline).lineLimit(1).privacySensitive()
                        Text(row.label).font(.caption2).lineLimit(1).privacySensitive()
                    } else if let title = titles.first {
                        Text(title.title).font(.headline).lineLimit(1).privacySensitive()
                        Text(title.subtitle).font(.caption2).lineLimit(1).privacySensitive()
                    } else { Text("Открыть Yume").font(.caption) }
                } else { Text("Открыть Yume").font(.caption) }
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                Label(kind.name, systemImage: kind.symbol)
                    .font(.caption.weight(.semibold)).foregroundStyle(accent).lineLimit(1)
                    .minimumScaleFactor(0.7)
                if kind == .releases, let next = releases.first {
                    releaseRow(next, large: family == .systemSmall)
                    if family == .systemMedium, let second = releases.dropFirst().first {
                        Divider()
                        Link(destination: second.route.url) { releaseRow(second, large: false) }
                    }
                } else if let title = titles.first, kind != .releases {
                    titleRow(title, large: family == .systemSmall)
                    if family == .systemMedium, let second = titles.dropFirst().first {
                        Divider()
                        Link(destination: second.route.url) { titleRow(second, large: false) }
                    }
                } else {
                    Spacer(minLength: 0)
                    Image(systemName: kind.symbol).font(.title2).foregroundStyle(.secondary)
                    Text(entry.unavailable ? "Нет доступа к App Groups. Проверьте подпись Yume." : entry.snapshot == nil ? "Откройте настройки виджетов Yume" :
                         kind == .releases ? "Нет актуальных дат" : "Нет истории")
                        .font(.footnote.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func titleRow(_ title: YumeWidgetTitle, large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.title).font(large ? .headline : .subheadline.weight(.semibold)).lineLimit(large ? 3 : 1)
            Text(title.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(large ? 2 : 1)
            if let progress = title.safeProgress {
                ProgressView(value: progress).tint(accent)
                    .accessibilityLabel("Прогресс серии или главы")
            }
        }.privacySensitive()
    }

    private func releaseRow(_ row: YumeWidgetRelease, large: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(row.title).font(large ? .headline : .subheadline.weight(.semibold)).lineLimit(large ? 3 : 1)
            Text(row.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            HStack(spacing: 4) {
                if row.chapter { Text("Вышла").font(.caption2).foregroundStyle(.secondary) }
                Text(row.date, format: .dateTime.day().month(.abbreviated))
                    .font(.caption.weight(.semibold)).foregroundStyle(accent)
                if row.exactTime && !row.chapter { Text(row.date, style: .time).font(.caption2) }
            }
        }.privacySensitive()
    }
}
