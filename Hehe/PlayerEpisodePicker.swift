import SwiftUI

struct PlayerEpisodePicker: View {
    @ObservedObject private var progressStore = ProgressStore.shared
    let episodes: [EpisodeShort]
    let currentID: Int
    let choose: (EpisodeShort) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var unfinished = false

    private var results: [EpisodeShort] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return episodes.filter { episode in
            if unfinished && progressStore.get(episode.id)?.finished == true { return false }
            return AnimePlaybackPolicy.matches(term, number: episode.number, title: episode.title)
        }
    }

    private func row(_ episode: EpisodeShort) -> some View {
        let selected = episode.id == currentID
        let progress = progressStore.get(episode.id)
        return Button {
            if !selected { choose(episode) }
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(episode.title).font(.body).foregroundStyle(.primary)
                    if selected { Text("Сейчас в плеере").font(.caption.bold()).foregroundStyle(.secondary) }
                    if let progress, progress.finished {
                        Label("Просмотрена", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
                    } else if let progress, progress.position > 0, progress.duration > 0 {
                        ProgressView(value: min(1, progress.position / progress.duration))
                            .accessibilityLabel("Просмотрено")
                    }
                }
                Spacer()
                if selected { Image(systemName: "play.fill").accessibilityHidden(true) }
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                let visible = results
                List {
                    Toggle("Только непросмотренные", isOn: $unfinished)
                    if visible.isEmpty { Text("Нет подходящих серий").foregroundStyle(.secondary) }
                    ForEach(visible) { episode in row(episode).id(episode.id) }
                }
                .onAppear { proxy.scrollTo(currentID, anchor: .center) }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) {
                        Button("К текущей") {
                            query = ""
                            unfinished = false
                            DispatchQueue.main.async { proxy.scrollTo(currentID, anchor: .center) }
                        }
                    }
                }
            }
            .navigationTitle("Серии")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Номер или название")
        }
    }
}
