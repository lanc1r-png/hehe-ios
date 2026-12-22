import SwiftUI
import UIKit
import ImageIO

/// Chapter-local magnifier; does not add gestures to the underlying pager or strip.
struct MangaMagnifierView: View {
    let session: ReaderVisionSession
    let onPage: (Int) -> Void
    @State private var cursor: ReaderVisionPageCursor
    private var page: MangaPage { session.pages[cursor.index] }
    private var referer: String { session.referer }
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var detailed = false
    @State private var loading = true
    @State private var error: String?
    @State private var zoom = 3.0
    @State private var lensSize: ReaderMagnifierGeometry.LensSize = .medium
    @State private var lensVisible = false
    @State private var scroll = 0.0
    @State private var location: CGPoint?
    @State private var memoryConstrained = false
    @State private var dragActive = false
    @State private var lensSide: ReaderMagnifierGeometry.Side?
    @State private var pendingDetail: UIImage?

    init(session: ReaderVisionSession, onPage: @escaping (Int) -> Void) {
        self.session=session; self.onPage=onPage
        _cursor=State(initialValue:ReaderVisionPageCursor(start:session.start,count:session.pages.count))
    }

    private func go(_ delta: Int) {
        guard !memoryConstrained,cursor.move(delta) else { return }
        image=nil; pendingDetail=nil; detailed=false; loading=true; error=nil
        scroll=0; location=nil; lensSide=nil; dragActive=false; lensVisible=false
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                GeometryReader { geo in
                    if let image {
                        canvas(image, viewport: geo.size)
                    } else if loading {
                        ProgressView("Загрузка страницы…").frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
                            Text(error ?? "Страница недоступна").multilineTextAlignment(.center)
                            if !memoryConstrained { Button("Повторить") { cursor.retry(); loading=true }.buttonStyle(.bordered) }
                        }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                if image != nil {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("Увеличение", systemImage: "magnifyingglass")
                            Spacer()
                            Text(String(format: "%.1f×", zoom)).monospacedDigit()
                        }.font(.subheadline)
                        Slider(value: $zoom, in: 2...5, step: 0.5)
                            .accessibilityLabel("Увеличение лупы")
                            .accessibilityValue(String(format: "%.1f×", zoom))
                        if let image, image.size.width > 0, image.size.height / image.size.width > 2.2 {
                            HStack {
                                Image(systemName: "arrow.up.and.down").foregroundStyle(.secondary)
                                Slider(value: $scroll, in: 0...1)
                                    .accessibilityLabel("Положение на длинной странице")
                                    .accessibilityValue("\(Int(scroll * 100)) процентов")
                            }
                        }
                        Text(loading ? "Уточняю качество изображения…" : detailed ? "Изображение высокого качества" : (error ?? "Изображение из читалки"))
                            .font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).frame(height: 20, alignment: .leading)
                        Text("Коснитесь страницы или проведите пальцем.")
                            .font(.caption).foregroundStyle(.secondary)
                    }.padding(12).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal, 12).padding(.bottom, 8)
                }
                ReaderVisionPageControls(cursor:cursor,pageNumber:page.commentPage,disabled:memoryConstrained,onMove:go)
                    .padding(.bottom,8)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Лупа · стр. \(page.commentPage)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Готово") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Menu {
                        Picker("Размер лупы",selection:$lensSize) {
                            ForEach(ReaderMagnifierGeometry.LensSize.allCases,id:\.self) { size in
                                Text(size.title).tag(size)
                            }
                        }
                        Button {
                            lensVisible.toggle()
                            if lensVisible { lensSide=nil }
                        } label: {
                            Label(lensVisible ? "Скрыть лупу" : "Показать лупу",systemImage:lensVisible ? "eye.slash" : "eye")
                        }
                    } label: { Image(systemName:"ellipsis.circle").frame(minWidth:44,minHeight:44) }
                    .disabled(image==nil).accessibilityLabel("Настройки лупы")
                }
            }
            .task(id:cursor.revision) { await load() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                memoryConstrained = true
                pendingDetail = nil
                dragActive=false; lensSide=nil; lensVisible=false
                image = ReaderPageCache.cachedImage(page)
                detailed = false
                loading = false
                error = "Качество ограничено из-за нехватки памяти."
            }
        }
        .preferredColorScheme(.dark)
    }

    private func canvas(_ image: UIImage, viewport: CGSize) -> some View {
        let geometry = ReaderMagnifierGeometry(viewport: viewport, image: image.size, scroll: CGFloat(scroll), lensSize:lensSize)
        let rect = geometry.imageRect
        let focus = geometry.focus(location ?? CGPoint(x: viewport.width / 2, y: viewport.height / 2))
        let sample = geometry.point(at: focus)
        let center = geometry.lensCenter(around: focus, side: lensSide)
        let diameter = geometry.diameter
        let scale = CGFloat(zoom)
        let lensImageCenter = geometry.magnifiedCenter(at: sample, zoom: scale)
        return ZStack(alignment: .topLeading) {
            Color.black
            Image(uiImage: image).resizable()
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
                .accessibilityHidden(true)
            if lensVisible && diameter > 20 {
                Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5)
                    .frame(width: 14, height: 14).position(focus)
                    .allowsHitTesting(false)
                ZStack(alignment: .topLeading) {
                    Color.black
                    Image(uiImage: image).resizable()
                        .frame(width: rect.width * scale, height: rect.height * scale)
                        .position(lensImageCenter)
                }
                .frame(width: diameter, height: diameter)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.95), lineWidth: 2))
                .shadow(color: .black.opacity(0.65), radius: 7, y: 3)
                .position(center)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .frame(width: viewport.width, height: viewport.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { value in
            let point = geometry.focus(value.location)
            if !dragActive { lensSide = geometry.preferredSide(at: point); dragActive = true; lensVisible=true }
            location = point
        }.onEnded { _ in
            dragActive = false
            if let pendingDetail { self.image = pendingDetail; detailed = true; self.pendingDetail = nil }
        })
        .transaction { $0.animation = nil }
        .accessibilityLabel("Область страницы под лупой")
        .accessibilityHint("Переместите фокус действиями вверх, вниз, влево, вправо")
        .accessibilityAction(named: Text("Вверх")) { move(dx: 0, dy: -36, geometry: geometry, focus: focus) }
        .accessibilityAction(named: Text("Вниз")) { move(dx: 0, dy: 36, geometry: geometry, focus: focus) }
        .accessibilityAction(named: Text("Влево")) { move(dx: -36, dy: 0, geometry: geometry, focus: focus) }
        .accessibilityAction(named: Text("Вправо")) { move(dx: 36, dy: 0, geometry: geometry, focus: focus) }

    }

    private func move(dx: CGFloat, dy: CGFloat, geometry: ReaderMagnifierGeometry, focus: CGPoint) {
        lensVisible=true
        location = geometry.focus(CGPoint(x: focus.x + dx, y: focus.y + dy))
    }

    @MainActor private func load() async {
        let revision=cursor.revision,index=cursor.index
        let target=session.pages[index]
        guard !Task.isCancelled,!memoryConstrained else { return }
        loading = true
        error = nil
        detailed = false
        image = ReaderPageCache.cachedImage(target)
        if image != nil { onPage(index) }
        defer {
            if !Task.isCancelled,cursor.accepts(revision),!memoryConstrained { loading=false }
        }
        do {
            let original = try await MangaImageStore.shared.originalImage(for: target, referer: referer)
            try Task.checkCancellation()
            let data = original.data
            let work=Task.detached(priority:.userInitiated) { () -> UIImage? in
                guard !Task.isCancelled else { return nil }
                return Self.decode(data)
            }
            let decoded=await withTaskCancellationHandler(operation:{ await work.value },onCancel:{ work.cancel() })
            try Task.checkCancellation()
            guard cursor.accepts(revision),!memoryConstrained else { return }
            if let decoded {
                // Very tall pages can have a better existing preview; never trade
                // horizontal resolution for a larger nominal long-edge size.
                if let current=image,current.size.width>decoded.size.width {
                    error="Используется более чёткое изображение из читалки."
                } else if dragActive { pendingDetail=decoded }
                else { image=decoded; detailed=true }
            } else { error="Не удалось открыть оригинал." }
        } catch is CancellationError { return }
        catch {
            guard !Task.isCancelled,cursor.accepts(revision),!memoryConstrained else { return }
            self.error=image == nil ? error.localizedDescription : "Оригинал недоступен. Используется изображение из читалки."
        }
        if image==nil && !Task.isCancelled && cursor.accepts(revision) && !memoryConstrained {
            let fallback=await MangaImageStore.shared.image(for:target)
            guard !Task.isCancelled,cursor.accepts(revision),!memoryConstrained else { return }
            image=fallback
        }
        if image != nil,!Task.isCancelled,cursor.accepts(revision),!memoryConstrained { onPage(index) }
    }

    nonisolated static func decode(_ data: Data) -> UIImage? {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, opts),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, opts) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? NSNumber,
              let h = props[kCGImagePropertyPixelHeight] as? NSNumber else { return nil }
        let size = ReaderMagnifierGeometry.decodeMaxPixel(width: CGFloat(w.doubleValue), height: CGFloat(h.doubleValue))
        let settings = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, settings) else { return nil }
        return UIImage(cgImage: cg)
    }
}
