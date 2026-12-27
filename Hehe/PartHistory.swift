import SwiftUI

struct PartHistory: View {
    let title: Int
    let parts: [(Int, String)]
    let open: (Int) -> Void
    @ObservedObject private var history = HistoryStore.current
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let names = Dictionary(parts, uniquingKeysWith: { first, _ in first })
        let rows = history.visits.entries.filter { $0.title == title }
        NavigationStack {
            List {
                if rows.isEmpty { Text("История пока пуста").foregroundStyle(.secondary) }
                ForEach(rows) { entry in
                    Button {
                        dismiss()
                        open(entry.part)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(names[entry.part] ?? "Сейчас недоступно").foregroundStyle(.primary)
                            Text(entry.date, format: .dateTime.day().month().year().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                        }.frame(minHeight: 44)
                    }.disabled(names[entry.part] == nil)
                }
            }
            .navigationTitle("История").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        }
    }
}
