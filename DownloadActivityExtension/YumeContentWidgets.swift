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
    let state: YumeWidgetReadState
    var snapshot: YumeWidgetSnapshot? { state.snapshot }
}

private struct YumeProvider: TimelineProvider {
    let kind: YumeWidgetKind
    func placeholder(in context: Context) -> YumeEntry { YumeEntry(date: Date(), state: .missing) }
    func getSnapshot(in context: Context, completion: @escaping (YumeEntry) -> Void) {
        // Widget gallery previews do not read personal history.
        completion(context.isPreview ? placeholder(in: context) :
                    YumeEntry(date: Date(), state: YumeWidgetStorage.readState()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<YumeEntry>) -> Void) {
        let now = Date()
        let state = context.isPreview ? YumeWidgetReadState.missing : YumeWidgetStorage.readState()
        // Only release widgets need expiry entries. An unavailable or corrupt
        // snapshot remains distinct from an intentionally absent one.
        let dates: [Date]
        if kind == .releases, let snapshot = state.snapshot {
            let relevant = snapshot.upcoming(at: now) + snapshot.recentChapters(at: now)
            dates = Array(Set(relevant.map { $0.expiry() }.filter { $0 > now }).sorted().prefix(16))
        } else { dates = [] }
        let entries = [now] + dates
        completion(Timeline(entries: entries.map { YumeEntry(date: $0, state: state) },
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
    private var accessory: Bool {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: return true
        default: return false
        }
    }
    private var route: YumeWidgetRoute {
        let primary = kind == .releases ? releases.first?.route : titles.first?.route
        return YumeWidgetRoute.contentRoute(primary: primary, accessory: accessory,
                                            showLockTitles: entry.snapshot?.showLockTitles == true)
    }
    private var emptyText: String {
        switch entry.state {
        case .unavailable: return "Нет доступа к App Groups. Проверьте подпись Yume."
        case .missing: return "Откройте настройки виджетов Yume"
        case .unreadable: return "Данные недоступны. Откройте Yume для обновления."
        case .ready: return kind == .releases ? "Нет актуальных дат" : "Нет истории"
        }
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
            if entry.snapshot?.showLockTitles == true,
               let title = kind == .releases ? releases.first?.title : titles.first?.title {
                Label(title, systemImage: kind.symbol).privacySensitive()
            } else {
                Label(kind.name, systemImage: kind.symbol)
            }
        case .accessoryCircular:
            if kind != .releases, entry.snapshot?.showLockTitles == true, let value = titles.first?.safeProgress {
                Gauge(value: value) { Image(systemName: kind.symbol) }
                    currentValueLabel: { Text(value, format: .percent.precision(.fractionLength(0))).font(.caption2) }
                    .gaugeStyle(.accessoryCircular)
                    .accessibilityLabel(kind.name)
                    .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
                    .privacySensitive()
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
                    Image(systemName: kind.symbol).font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
                    Text(emptyText)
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
                    .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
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
