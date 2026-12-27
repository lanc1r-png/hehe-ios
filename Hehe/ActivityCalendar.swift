import SwiftUI

struct ActivityCalendar: View {
    @ObservedObject private var store = ActivityStore.shared
    @Environment(\.dynamicTypeSize) private var type
    @State private var selected = Date()
    private let calendar = Calendar(identifier: .gregorian)

    private func move(_ step: Int) {
        guard let start = calendar.dateInterval(of: .month, for: selected)?.start,
              let date = calendar.date(byAdding: .month, value: step, to: start) else { return }
        selected = calendar.isDate(date, equalTo: Date(), toGranularity: .month) ? Date() : date
    }

    private func day(_ date: Date) -> some View {
        let value = store.days[ActivityStore.dayKey(date)] ?? DayActivity()
        let active = value.watch > 0 || value.opened > 0 || value.read > 0 || value.episodes + value.manga + value.novels > 0
        let chosen = calendar.isDate(selected, inSameDayAs: date)
        return Button { selected = date } label: {
            VStack(spacing: 3) {
                Text(String(calendar.component(.day, from: date))).font(.callout.monospacedDigit())
                Circle().fill(active ? (chosen ? Theme.onAccent : Theme.accent) : Color.clear).frame(width: 5, height: 5)
            }
            .foregroundStyle(chosen ? Theme.onAccent : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(chosen ? Theme.accent : Color.clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(date > Date() && !calendar.isDateInToday(date))
        .accessibilityLabel(date.formatted(date: .long, time: .omitted))
        .accessibilityValue(active ? "Есть активность" : "Нет записей")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    var body: some View {
        let value = store.days[ActivityStore.dayKey(selected)] ?? DayActivity()
        let cells = MonthDays.cells(selected, calendar: calendar)
        VStack(spacing: 8) {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .accessibilityLabel("Предыдущий месяц")
                Spacer()
                Button { selected = Date() } label: {
                    Text(selected, format: .dateTime.month(.wide).year()).font(.headline)
                }.accessibilityHint("Вернуться к сегодняшнему дню")
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .disabled(calendar.isDate(selected, equalTo: Date(), toGranularity: .month))
                    .accessibilityLabel("Следующий месяц")
            }
            if type.isAccessibilitySize {
                ScrollView(.horizontal) {
                    HStack { ForEach(cells.compactMap { $0 }, id: \.self) { date in day(date).frame(minWidth: 60) } }
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                    ForEach(["Пн","Вт","Ср","Чт","Пт","Сб","Вс"], id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                    ForEach(cells.indices, id: \.self) { i in
                        if let date = cells[i] { day(date) } else { Color.clear.frame(height: 44).accessibilityHidden(true) }
                    }
                }
            }
            Divider()
            Text(selected, format: .dateTime.day().month(.wide)).font(.subheadline.bold())
            Text("Манга · \(value.manga) гл.   Ранобэ · \(value.novels) гл.\nАниме · \(value.episodes) сер. · \(Int(max(0, min(86400, value.watch))) / 60) мин")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(10).yumePanel()
    }
}
