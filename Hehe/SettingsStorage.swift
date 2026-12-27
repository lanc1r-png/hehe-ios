import SwiftUI

struct SettingsStorageView: View {
    @Environment(\.dynamicTypeSize) private var size
    @State private var summary: SettingsUsage?
    @State private var clearing = false
    @State private var confirm = false
    @State private var message = ""
    private let colors: [Color] = [.blue, .orange, .teal, .purple]
    private let names = ["Скачанные главы", "Обложки в кэше", "Страницы в кэше", "Файл резервной копии"]

    @MainActor private func measure() async {
        await OfflineStore.prepare(manga: false)
        await OfflineStore.prepare(manga: true)
        guard !Task.isCancelled else { return }
        let downloads = OfflineStore.usedBytes
        let result = await StorageIO.run {
            let backup = try? BackupManager.autoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize
            return SettingsUsage(downloads: downloads, covers: ImageLoader.diskCache.currentDiskUsage,
                                 pages: MangaImageStore.diskCache.currentDiskUsage, backup: backup ?? 0)
        }
        if !Task.isCancelled { summary = result }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let summary {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Учтено").font(.subheadline).foregroundStyle(.secondary)
                    Text(fmtBytes(summary.total)).font(.title.bold().monospacedDigit())
                    GeometryReader { geo in
                        HStack(spacing: 0) {
                            ForEach(names.indices, id: \.self) { i in
                                colors[i].frame(width: geo.size.width * CGFloat(summary.fraction(i)))
                            }
                        }
                    }
                    .frame(height: 12).background(Color.secondary.opacity(0.12)).clipShape(Capsule())
                    .accessibilityHidden(true)
                    ForEach(names.indices, id: \.self) { i in
                        HStack(spacing: 10) {
                            Circle().fill(colors[i]).frame(width: 9, height: 9)
                            if size.isAccessibilitySize {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(names[i])
                                    Text(fmtBytes(summary.bytes[i])).foregroundStyle(.secondary).monospacedDigit()
                                }
                                Spacer(minLength: 0)
                            } else {
                                Text(names[i])
                                Spacer(minLength: 0)
                                Text(fmtBytes(summary.bytes[i])).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }.font(.subheadline).accessibilityElement(children: .combine)
                    }
                }.padding(16).modifier(SettingsSurface())
                Text("Учтены главы по индексу загрузок, кэши изображений и Yume-backup.plist. Приложение и другие файлы в сумму не входят.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button { confirm = true } label: {
                    Label(clearing ? "Очистка…" : "Очистить кэш · " + fmtBytes(summary.cache), systemImage: "trash")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered).disabled(clearing || summary.cache == 0)
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } else {
                ProgressView("Подсчёт объёма…").frame(maxWidth: .infinity)
            }
        }
        .task { await measure() }
        .confirmationDialog("Очистить кэш изображений?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Очистить", role: .destructive) {
                clearing = true
                Task {
                    await StorageIO.run { ImageLoader.clearAllCaches() }
                    await measure()
                    message = "Кэш очищен. Скачанные главы сохранены."
                    clearing = false
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Обложки и просмотренные страницы загрузятся заново. Скачанные главы и резервная копия останутся на устройстве.") }
    }
}
