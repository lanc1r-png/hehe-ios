import SwiftUI

struct DownloadCenterView: View {
    @ObservedObject private var manager = DownloadManager.shared
    @ObservedObject private var manga = OfflineStore.manga
    @ObservedObject private var ranobe = OfflineStore.shared
    @State private var cancelAll = false
    @State private var cacheBytes: Int?
    @AppStorage("off.wifi") private var wifiOnly = false
    @AppStorage("off.liveActivity") private var liveActivity = true
    @AppStorage("off.pageConcurrency") private var pageConcurrency = 6

    var body: some View {
        List {
            Section {
                HStack(alignment: .top) {
                    metric("Активно", manager.current == nil ? "0" : "1")
                    metric("В очереди", String(manager.queuedCount))
                    metric("Скачано", fmtBytes(manga.totalBytes + ranobe.totalBytes))
                }
                if manager.restoringQueue { ProgressView("Восстановление очереди…") }
                if let notice = manager.notice {
                    Label(notice, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.footnote)
                }
                if !manager.jobs.isEmpty {
                    if manager.paused {
                        Label("Очередь на паузе", systemImage: "pause.circle")
                    } else if !manager.canDownload {
                        Label(wifiOnly ? "Ожидаем Wi-Fi" : "Ожидаем сеть", systemImage: "wifi.slash")
                    }
                    Button {
                        if manager.paused { manager.resumeAll() } else { manager.pauseAll() }
                    } label: {
                        Label(manager.paused ? "Возобновить очередь" : "Пауза всей очереди",
                              systemImage: manager.paused ? "play.fill" : "pause.fill")
                    }
                    if manager.failedCount > 0 {
                        Button { manager.retryFailed() } label: {
                            Label("Повторить ошибки (\(manager.failedCount))", systemImage: "arrow.clockwise")
                        }
                    }
                }
            }
            Section("Хранилище") {
                LabeledContent("Постоянные загрузки", value: fmtBytes(manga.totalBytes + ranobe.totalBytes))
                LabeledContent("Временный кэш", value: cacheBytes.map { fmtBytes($0) } ?? "—")
                Text("Очистка временного кэша в настройках памяти не удаляет скачанные главы.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Скачанное") {
                NavigationLink {
                    SavedDownloadsView(scope: .all, showsQueue: false)
                } label: {
                    HStack {
                        Label("Офлайн-библиотека", systemImage: "internaldrive")
                        Spacer()
                        Text(String(manga.entries.count + ranobe.entries.count)).foregroundStyle(.secondary)
                    }
                }
            }
            if manager.jobs.isEmpty {
                Section {
                    Label("Нет активных загрузок", systemImage: "tray")
                        .foregroundStyle(.secondary)
                    Text("Добавьте главы через меню «Скачать» на странице произведения.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            ForEach([DownloadQueueState.running, .queued, .paused, .failed], id: \.self) { state in
                let jobs = manager.jobs.filter { $0.state == state }
                if !jobs.isEmpty {
                    Section(title(for: state)) {
                        ForEach(jobs) { job in
                            DownloadJobRow(job: job, manager: manager, progress: manager.progress)
                        }
                    }
                }
            }
            Section("Настройки") {
                Toggle("Только по Wi-Fi", isOn: $wifiOnly)
                    .onChange(of: wifiOnly) { _ in manager.refreshScheduling() }
                Picker("Параллельных файлов", selection: $pageConcurrency) {
                    ForEach([1, 2, 4, 6], id: \.self) { Text(String($0)).tag($0) }
                }
                if #available(iOS 16.2, *) {
                    Toggle("Прогресс на экране блокировки", isOn: $liveActivity)
                        .onChange(of: liveActivity) { _ in manager.syncActivity(force: true) }
                }
            }
            if !manager.jobs.isEmpty {
                Section {
                    Button("Отменить всю очередь", role: .destructive) { cancelAll = true }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        .navigationTitle("Загрузки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .confirmationDialog("Отменить всю очередь?", isPresented: $cancelAll, titleVisibility: .visible) {
            Button("Отменить загрузки", role: .destructive) { manager.cancelAll() }
        } message: { Text("Уже скачанные главы останутся на устройстве.") }
        .onAppear { manager.refreshScheduling() }
        .task { cacheBytes = await StorageIO.run { ImageLoader.cachesBytes } }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit()
                .minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }

    private func title(for state: DownloadQueueState) -> String {
        switch state {
        case .running: return "Скачивается"
        case .queued: return "В очереди"
        case .paused: return "На паузе"
        case .failed: return "Ошибки"
        }
    }
}

private struct DownloadJobRow: View {
    let job: DownloadManager.Job
    @ObservedObject var manager: DownloadManager
    @ObservedObject var progress: DownloadProgress
    @State private var confirmCancel = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                RemoteImage(url: job.store.coverURL(job.novel.id), maxPixel: 160)
                    .frame(width: 40, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 4) {
                    Text(job.novel.displayTitle).font(.subheadline.weight(.semibold))
                    Text("\(job.site.title) · \(job.chapter.title)")
                        .font(.caption).foregroundStyle(.secondary)
                    if let error = job.error {
                        Text(error).font(.caption).foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 4)
                Button {
                    if job.state == .running || job.state == .queued { manager.pause(job.id) }
                    else { manager.resume(job.id) }
                } label: {
                    Image(systemName: job.state == .running || job.state == .queued ? "pause.fill" : "play.fill")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(job.state == .running || job.state == .queued ? "Пауза" : "Возобновить")
                Menu {
                    if job.state == .queued {
                        Button { manager.prioritize(job.id) } label: {
                            Label("В начало очереди", systemImage: "arrow.up.to.line")
                        }
                    }
                    Button(role: .destructive) { confirmCancel = true } label: {
                        Label("Отменить загрузку", systemImage: "xmark")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel("Действия загрузки")
            }
            if job.state == .running {
                if progress.pageTotal > 0 {
                    ProgressView(value: Double(progress.pageDone), total: Double(progress.pageTotal))
                    Text("\(progress.pageDone) / \(progress.pageTotal) файлов · \(fmtBytes(progress.bytes)) · \(fmtBytes(progress.speed))/с обработки")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                } else {
                    ProgressView()
                    Text(progress.status).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .confirmationDialog("Отменить загрузку главы?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Отменить", role: .destructive) { manager.cancel(job.id) }
        }
    }
}
