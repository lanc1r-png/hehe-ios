import SwiftUI
import Foundation
import UniformTypeIdentifiers

@MainActor
struct ExternalBackupSettingsView: View {
    @AppStorage("backup.cloud.folderName") private var folderName = ""
    @AppStorage("backup.cloud.status") private var cloudStatus = ""
    @AppStorage("backup.cloud.last") private var lastSave = 0.0
    @State private var choosing = false
    @State private var folderMode = true
    @State private var busy = false
    @State private var confirmDisconnect = false
    @State private var confirmRestore = false
    @State private var restart = false
    @State private var incoming: Data?
    @State private var incomingSummary = ""
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SwiftUI.Label("Резервная копия во внешнюю папку", systemImage: "icloud.and.arrow.up")
                .font(.headline).accessibilityAddTraits(.isHeader)
            if folderName.isEmpty {
                Text("Выберите отдельную личную папку, например iCloud Drive / Yume / Backups.")
                    .foregroundStyle(.secondary)
            } else {
                SwiftUI.Label(folderName, systemImage: "folder.fill").font(.subheadline.weight(.medium))
                if lastSave > 0 {
                    Text("Последняя запись в папку: " + Date(timeIntervalSince1970: lastSave).formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !cloudStatus.isEmpty { Text(cloudStatus).font(.subheadline) }
            }
            SwiftUI.Label("Локальная страховочная копия сохраняется всегда", systemImage: "shield.checkered")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { folderMode = true; choosing = true } label: {
                SwiftUI.Label(folderName.isEmpty ? "Выбрать папку резервных копий" : "Изменить папку", systemImage: "folder.badge.plus")
            }.buttonStyle(.borderedProminent).disabled(busy)
            if !folderName.isEmpty {
                Button { saveNow() } label: { SwiftUI.Label("Создать копию сейчас", systemImage: "arrow.clockwise") }
                    .buttonStyle(.bordered).disabled(busy)
                Button("Отключить внешнюю копию") { confirmDisconnect = true }
                    .buttonStyle(.bordered).disabled(busy)
            }
            Button { folderMode = false; choosing = true } label: {
                SwiftUI.Label("Восстановить из файла", systemImage: "doc.badge.arrow.up")
            }.buttonStyle(.bordered).disabled(busy)
            if busy { ProgressView() }
            if !message.isEmpty { Text(message).font(.subheadline) }
            Text("При обычном автосохранении Yume обновляет локальную копию и отдельный файл этой установки в выбранной папке. Провайдер отвечает за загрузку в облако. Храните эту папку приватно: резервная копия не шифруется Yume. Yume Sync и Yume Connect работают независимо.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .fileImporter(isPresented: $choosing, allowedContentTypes: folderMode ? [.folder] : [.propertyList], allowsMultipleSelection: false) { result in
            do {
                guard let url = try result.get().first else { return }
                if folderMode { connect(url) } else { readFile(url) }
            } catch { message = error.localizedDescription }
        }
        .confirmationDialog("Отключить внешнюю копию?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
            Button("Отключить") {
                busy = true
                Task {
                    await StorageIO.run(on: StorageIO.backups) { ExternalBackupFolder.disconnect() }
                    message = "Внешний файл и локальные копии сохранены."
                    busy = false
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Автосохранение в папку приложения продолжится.") }
        .confirmationDialog("Применить резервную копию?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Подготовить восстановление", role: .destructive) { stageRestore() }
            Button("Отмена", role: .cancel) { incoming = nil }
        } message: {
            Text("Соответствующие записи будут заменены при следующем запуске. Перед изменениями текущие данные сохранятся отдельно. " + incomingSummary)
        }
        .alert("Копия подготовлена", isPresented: $restart) {
            Button("Закрыть приложение") { UserDefaults.standard.synchronize(); exit(0) }
        } message: { Text("Откройте Yume снова для завершения восстановления.") }
    }

    private func connect(_ url: URL) {
        busy = true; message = ""
        BackupManager.flushProgress()
        let access = url.startAccessingSecurityScopedResource()
        Task {
            defer { busy = false; if access { url.stopAccessingSecurityScopedResource() } }
            do {
                try await StorageIO.perform(on: StorageIO.backups) {
                    try ExternalBackupFolder.connect(url)
                }
                let saved = await StorageIO.run(on: StorageIO.backups) { BackupManager.writeAuto() != nil }
                message = saved ? "" : "Папка подключена, но локальное автосохранение приостановлено. Проверьте резервную копию выше."
            } catch {
                message = "Не удалось подключить папку. " + error.localizedDescription
            }
        }
    }

    private func saveNow() {
        busy = true; message = ""
        BackupManager.flushProgress()
        Task {
            defer { busy = false }
            let saved = await StorageIO.run(on: StorageIO.backups) { BackupManager.writeAuto() != nil }
            if !saved { message = "Локальная копия защищена или не записана. Внешний файл не изменён." }
        }
    }

    private func readFile(_ url: URL) {
        busy = true; message = ""; incoming = nil
        let access = url.startAccessingSecurityScopedResource()
        Task {
            defer { busy = false; if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let bytes = try await StorageIO.perform(on: StorageIO.backups) { try ExternalBackupFolder.importBytes(url) }
                incomingSummary = await StorageIO.run(on: StorageIO.backups) { BackupManager.summary(bytes) }
                incoming = bytes
                confirmRestore = true
            } catch { message = "Не удалось прочитать копию. " + error.localizedDescription }
        }
    }

    private func stageRestore() {
        guard let bytes = incoming else { return }
        busy = true
        incoming = nil
        Task {
            defer { busy = false }
            let count = await StorageIO.run(on: StorageIO.backups) { BackupManager.restore(bytes) }
            if let count {
                message = "Подготовлено к восстановлению: \(count) записей."
                restart = true
            } else {
                message = "Не удалось подготовить копию. Текущие данные сохранены."
            }
        }
    }
}
