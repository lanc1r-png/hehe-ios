import SwiftUI
import UIKit
import ImageIO
import Vision

enum ReaderVisionMode: String, Identifiable {
    case panels, bubbles, navigator, magnifier
    var id: String { rawValue }
    var title: String {
        switch self {
        case .panels: return "Панельное чтение"
        case .bubbles: return "Smart Bubble 2.0"
        case .navigator: return "Навигатор страниц"
        case .magnifier: return "Умная лупа"
        }
    }
}

struct ReaderVisionSession: Identifiable {
    let id = UUID()
    let mode: ReaderVisionMode
    let chapterID: Int
    let pages: [MangaPage]
    let start: Int
    let rtl: Bool
    let referer: String
}

private struct VisionPageResult {
    let image: UIImage
    let regions: [CGRect]
    let fallback: Bool
    var raster: ([UInt8], Int, Int)? = nil
}

private enum ReaderVisionImages {
    /// Original-byte requests reuse the existing bounded/coalesced reader pipeline.
    @MainActor static func page(_ page: MangaPage, referer: String, mode: ReaderVisionMode, rtl: Bool) async -> VisionPageResult? {
        var image = ReaderPageCache.cachedImage(page)
        if let source = try? await MangaImageStore.shared.originalImage(for: page, referer: referer), !Task.isCancelled {
            let bytes = source.data
            let task = Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard !Task.isCancelled else { return nil }
                return MangaMagnifierView.decode(bytes)
            }
            let detailed = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            if let detailed, (image?.size.width ?? 0) <= detailed.size.width { image = detailed }
        }
        guard !Task.isCancelled else { return nil }
        if image == nil { image = await MangaImageStore.shared.image(for: page) }
        guard let image, !Task.isCancelled else { return nil }
        let task = Task.detached(priority: .userInitiated) { () -> VisionPageResult? in
            guard !Task.isCancelled else { return nil }
            if mode == .bubbles {
                let boxes = textBoxes(image)
                return VisionPageResult(image: image, regions: ReaderVisionPolicy.ordered(boxes, rtl: rtl), fallback: boxes.isEmpty, raster: raster(image, highResolution: true))
            }
            let ratio = image.size.height / max(1, image.size.width)
            let result = raster(image).map {
                ReaderVisionPolicy.panels(pixels: $0.0, width: $0.1, height: $0.2, rtl: rtl, aspect: ratio)
            } ?? ReaderVisionPolicy.fallback(aspect: ratio)
            return VisionPageResult(image: image, regions: result.rects, fallback: result.usedFallback)
        }
        return await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
    }

    private nonisolated static func raster(_ image: UIImage, highResolution: Bool = false) -> ([UInt8], Int, Int)? {
        guard let cg = image.cgImage, cg.width > 0, cg.height > 0 else { return nil }
        let scale = min(1, (highResolution ? 640 : 384) / CGFloat(cg.width), (highResolution ? 1024 : 768) / CGFloat(cg.height))
        let w = max(1, Int(CGFloat(cg.width)*scale)), h = max(1,Int(CGFloat(cg.height)*scale))
        var bytes = [UInt8](repeating:255,count:w*h)
        let success = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.setFillColor(gray: 1, alpha: 1)
            c.fill(CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)))
            c.interpolationQuality = .medium
            c.draw(cg,in:CGRect(x:0,y:0,width:CGFloat(w),height:CGFloat(h)))
            return true
        }
        return success ? (bytes,w,h) : nil
    }

    /// Local text-region detection only. No OCR string, translation or server upload.
    private nonisolated static func textBoxes(_ image: UIImage) -> [CGRect] {
        guard let cg = image.cgImage, !Task.isCancelled else { return [] }
        let request = VNDetectTextRectanglesRequest()
        request.reportCharacterBoxes = false
        do {
            try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
            let lines = (request.results ?? []).map { observation -> CGRect in
                let r = observation.boundingBox
                return CGRect(x:r.minX,y:1-r.maxY,width:r.width,height:r.height)
            }
            return ReaderVisionPolicy.bubbles(lines)
        } catch { return [] }
    }

    static func thumbnail(_ page: MangaPage, referer: String) async -> UIImage? {
        await MangaImageStore.shared.thumbnail(for: page, referer: referer)
    }
}

/// One chapter snapshot. A selection returns the real source page index only
/// after dismissal; no changes to the underlying pager or chapter loader.
struct ReaderVisionNavigator: View {
    let session: ReaderVisionSession
    let choose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var thumbnailsEnabled = true
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 145 : 86),spacing:10)] }
    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(session.pages.indices, id: \.self) { i in
                            Button {
                                choose(i); dismiss()
                            } label: {
                                VStack(spacing: 5) {
                                    ReaderVisionThumbnail(page: session.pages[i], referer: session.referer, enabled: thumbnailsEnabled)
                                        .frame(height:126)
                                        .clipShape(RoundedRectangle(cornerRadius:10))
                                        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(i == session.start ? Theme.accent : .clear,lineWidth:3))
                                    Text("Стр. \(session.pages[i].commentPage)").font(.caption.monospacedDigit())
                                        .foregroundStyle(i == session.start ? Theme.accent : Color.primary)
                                }
                            }.buttonStyle(.plain)
                            .accessibilityLabel("Страница \(session.pages[i].commentPage)")
                            .accessibilityAddTraits(i == session.start ? .isSelected : [])
                            .id(i)
                        }
                    }.padding(14)
                }
                .onAppear { proxy.scrollTo(session.start,anchor:.center) }
            }
            .navigationTitle("Страницы · \(session.pages.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Готово") { dismiss() } } }
            .background(AppBackground())
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                // Keep numbered navigation usable while releasing visible
                // image references and cancelling speculative work.
                thumbnailsEnabled = false
            }
        }
    }
}

private struct ReaderVisionThumbnail: View {
    let page: MangaPage
    let referer: String
    let enabled: Bool
    @State private var image: UIImage?
    @State private var failed = false
    @State private var visible = false

    private struct RequestIdentity: Equatable {
        let page: MangaPage
        let referer: String
        let active: Bool
    }

    var body: some View {
        Color.secondary.opacity(0.12).overlay {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else if failed || !enabled { Image(systemName: "photo").foregroundStyle(.secondary) }
            else { ProgressView() }
        }
        .onAppear { visible = true }
        .onDisappear {
            visible = false
            // Lazy grids may retain view state outside the viewport. Keep
            // thumbnails in the bounded cache, not in every visited cell.
            image = nil
            failed = false
        }
        .task(id: RequestIdentity(page: page, referer: referer, active: enabled && visible)) {
            guard enabled, visible else { image = nil; failed = false; return }
            image = nil
            failed = false
            let result = await ReaderVisionImages.thumbnail(page, referer: referer)
            guard !Task.isCancelled, enabled, visible else { return }
            image = result
            failed = result == nil
        }
    }
}

/// Page controls always follow sequence, independent of physical swipe direction.
struct ReaderVisionPageControls: View {
    let cursor: ReaderVisionPageCursor
    let pageNumber: Int
    let disabled: Bool
    let onMove: (Int) -> Void

    var body: some View {
        HStack(spacing:12) {
            Button { onMove(-1) } label: {
                Image(systemName:"chevron.left").frame(width:44,height:44)
            }.disabled(disabled || !cursor.canMove(-1)).accessibilityLabel("Предыдущая страница")
            Spacer(minLength:0)
            VStack(spacing:2) {
                Text("Стр. \(pageNumber)").font(.subheadline.weight(.semibold))
                Text("\(cursor.index+1) / \(cursor.count)").font(.caption).foregroundStyle(.secondary)
            }.monospacedDigit().accessibilityElement(children:.combine)
            Spacer(minLength:0)
            Button { onMove(1) } label: {
                Image(systemName:"chevron.right").frame(width:44,height:44)
            }.disabled(disabled || !cursor.canMove(1)).accessibilityLabel("Следующая страница")
        }.buttonStyle(.plain)
            .padding(.horizontal,10)
            .background(.regularMaterial,in:Capsule())
            .padding(.horizontal,12)
    }
}

/// Tap-to-enlarge the original balloon; no guided sequence or OCR text.
struct ReaderBubbleView: View {
    let session: ReaderVisionSession
    let onPage: (Int) -> Void
    @State private var cursor: ReaderVisionPageCursor
    @Environment(\.dismiss) private var dismiss
    @State private var result: VisionPageResult?
    @State private var selection: CGRect?
    @State private var tap: CGPoint?
    @State private var request = UUID()
    @State private var scroll = 0.0
    @State private var loading = true
    @State private var memoryConstrained = false
    init(session: ReaderVisionSession, onPage: @escaping (Int) -> Void) {
        self.session=session; self.onPage=onPage
        _cursor=State(initialValue:ReaderVisionPageCursor(start:session.start,count:session.pages.count))
    }
    private var page: MangaPage { session.pages[cursor.index] }

    private func clearSelection() {
        selection=nil; tap=nil; request=UUID()
    }
    private func go(_ delta: Int) {
        guard !memoryConstrained,cursor.move(delta) else { return }
        result=nil; loading=true; scroll=0; clearSelection()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing:8) {
                GeometryReader { geo in
                    if let result { canvas(result,viewport:geo.size) }
                    else if loading { ProgressView("Подготавливаю страницу…").frame(maxWidth:.infinity,maxHeight:.infinity) }
                    else {
                        VStack(spacing:12) {
                            Text(memoryConstrained ? "Недостаточно памяти" : "Страница недоступна")
                            if !memoryConstrained { Button("Повторить") { cursor.retry(); loading=true; clearSelection() } }
                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                }
                if let result, result.image.size.height/max(1,result.image.size.width)>2.2 {
                    Slider(value:$scroll,in:0...1).accessibilityLabel("Положение страницы").padding(.horizontal)
                }
                ReaderVisionPageControls(cursor:cursor,pageNumber:page.commentPage,disabled:memoryConstrained,onMove:go)
                    .padding(.bottom,8)
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Smart Bubble 2.0").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Готово") { dismiss() } } }
            .task(id:cursor.revision) {
                let revision=cursor.revision, index=cursor.index
                guard !Task.isCancelled,!memoryConstrained else { return }
                loading=true
                let loaded=await ReaderVisionImages.page(session.pages[index],referer:session.referer,mode:.bubbles,rtl:session.rtl)
                guard !Task.isCancelled,!memoryConstrained,cursor.accepts(revision) else { return }
                result=loaded; loading=false
                if loaded != nil { onPage(index) }
            }
            .onChange(of:scroll) { _ in clearSelection() }
            .task(id:request) {
                let revision=cursor.revision, generation=request
                guard let tap,let result,let raster=result.raster else { return }
                let task=Task.detached(priority:.userInitiated) {
                    ReaderVisionPolicy.bubbleAt(tap,pixels:raster.0,width:raster.1,height:raster.2,hints:result.regions)
                }
                let refined=await withTaskCancellationHandler(operation:{ await task.value },onCancel:{ task.cancel() })
                guard !Task.isCancelled, cursor.accepts(revision), request==generation, self.tap == tap, !memoryConstrained else { return }
                if let refined { selection=refined }
            }
            .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
                memoryConstrained=true; result=nil; selection=nil; tap=nil; request=UUID(); loading=false
            }
        }.preferredColorScheme(.dark)
    }

    private func canvas(_ result: VisionPageResult, viewport: CGSize) -> some View {
        let geometry=ReaderMagnifierGeometry(viewport:viewport,image:result.image.size,scroll:CGFloat(scroll))
        let r=geometry.imageRect
        return ZStack(alignment:.topLeading) {
            Color.black
            Image(uiImage:result.image).resizable().frame(width:r.width,height:r.height).position(x:r.midX,y:r.midY)
                .accessibilityLabel("Страница манги")
                .accessibilityHint("Коснитесь облачка для увеличения. Смахните для перехода на другую страницу.")
            if let selection {
                let box=CGRect(x:r.minX+selection.minX*r.width,y:r.minY+selection.minY*r.height,
                               width:selection.width*r.width,height:selection.height*r.height)
                RoundedRectangle(cornerRadius:4).strokeBorder(Theme.accent,lineWidth:2)
                    .frame(width:box.width,height:box.height).position(x:box.midX,y:box.midY).allowsHitTesting(false)
            }
        }.frame(width:viewport.width,height:viewport.height).clipped().contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onEnded { v in
                if let delta=ReaderVisionPageCursor.swipeDelta(width:v.translation.width,height:v.translation.height,rtl:session.rtl) {
                    go(delta); return
                }
                guard r.contains(v.location),abs(v.translation.width)<18,abs(v.translation.height)<18 else { return }
                let p=geometry.point(at:v.location)
                tap=p
                selection=ReaderVisionPolicy.bubbleFallback(at:p)
                request=UUID()
            })
            .overlay(alignment:.topLeading) {
                if let selection,let cg=result.image.cgImage,
                   let crop=cg.cropping(to:CGRect(x:selection.minX*CGFloat(cg.width),y:selection.minY*CGFloat(cg.height),
                                                  width:selection.width*CGFloat(cg.width),height:selection.height*CGFloat(cg.height)).integral.intersection(CGRect(x:0,y:0,width:CGFloat(cg.width),height:CGFloat(cg.height)))),
                   let box=ReaderVisionPolicy.bubblePresentation(
                    source:CGRect(x:r.minX+selection.minX*r.width,y:r.minY+selection.minY*r.height,
                                  width:selection.width*r.width,height:selection.height*r.height),
                    viewport:viewport,aspect:CGFloat(crop.width)/CGFloat(crop.height)) {
                    ZStack(alignment:.topLeading) {
                        Image(uiImage:UIImage(cgImage:crop)).resizable()
                            .frame(width:box.width,height:box.height)
                            .overlay { Rectangle().strokeBorder(Theme.accent.opacity(0.8),lineWidth:1) }
                            .shadow(color:.black.opacity(0.45),radius:4)
                            .position(x:box.midX,y:box.midY)
                            .accessibilityLabel("Увеличенное облачко")
                            .allowsHitTesting(false)
                        Button { clearSelection() } label: {
                            Image(systemName:"xmark").font(.system(size:12,weight:.semibold))
                                .foregroundStyle(.white).frame(width:24,height:24)
                                .background(.black.opacity(0.85),in:Circle())
                                .frame(width:44,height:44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .position(x:box.maxX,y:box.minY-12)
                            .accessibilityLabel("Закрыть увеличенное облачко")
                    }.frame(width:viewport.width,height:viewport.height)
                }
            }
    }
}

struct ReaderVisionGuidedView: View {
    let session: ReaderVisionSession
    let onExit: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("reader.panelReadingRTL") private var panelRTL = true
    @State private var pageIndex: Int
    @State private var lastViewed: Int
    @State private var image: UIImage?
    @State private var regions: [CGRect] = []
    @State private var detected: [CGRect] = []
    @State private var corrections: [Int:[CGRect]] = [:]
    @State private var fallback = false
    @State private var selected: Int?
    @State private var loading = true
    @State private var retry = 0
    @State private var autoFocus: Int = 0
    @State private var manual = false
    @State private var draft: CGRect?
    @State private var scroll = 0.0
    @State private var memoryConstrained = false

    init(session: ReaderVisionSession, onExit: @escaping (Int) -> Void) {
        self.session = session; self.onExit = onExit
        _pageIndex = State(initialValue:session.start)
        _lastViewed = State(initialValue:session.start)
    }
    private var mode: ReaderVisionMode { session.mode }
    private var page: MangaPage { session.pages[pageIndex] }
    private var regionName: String { mode == .panels ? "Кадр" : "Область" }
    private var currentRegion: CGRect? { selected.flatMap { regions.indices.contains($0) ? regions[$0] : nil } }
    private func navigationTarget(_ delta: Int) -> ReaderVisionPolicy.PanelNavigationTarget? {
        guard !loading,!memoryConstrained else { return nil }
        return ReaderVisionPolicy.panelNavigation(page:pageIndex,pageCount:session.pages.count,
                                                  selected:selected,regionCount:regions.count,delta:delta)
    }
    private var nextAvailable: Bool { navigationTarget(1) != nil }
    private var previousAvailable: Bool { navigationTarget(-1) != nil }
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                GeometryReader { geo in
                    if let image, let region = currentRegion, let cropped = crop(image,region) {
                        Image(uiImage:cropped).resizable().scaledToFit()
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                            .contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance:36).onEnded { v in
                                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                                move(((v.translation.width < 0) != panelRTL) ? 1 : -1)
                            })
                            .accessibilityLabel("\(regionName) \((selected ?? 0)+1)")
                    } else if let image {
                        overview(image,viewport:geo.size)
                    } else if loading {
                        ProgressView("Подготавливаю страницу…").frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else {
                        VStack(spacing:10) {
                            Image(systemName:"exclamationmark.triangle")
                            Text(memoryConstrained ? "Недостаточно памяти. Закройте инструмент и попробуйте снова." : "Страница недоступна")
                                .multilineTextAlignment(.center)
                            if !memoryConstrained { Button("Повторить") { retry += 1 } }
                        }.padding().frame(maxWidth:.infinity,maxHeight:.infinity)
                    }
                }
                if selected == nil, let image, image.size.height/max(1,image.size.width)>2.2 {
                    HStack {
                        Image(systemName:"arrow.up.and.down")
                        Slider(value:$scroll,in:0...1).accessibilityLabel("Положение страницы")
                    }.padding(.horizontal,16)
                }
                controls
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle(mode.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Готово") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Menu {
                        Picker("Порядок кадров",selection:$panelRTL) {
                            Text("Справа налево (манга)").tag(true)
                            Text("Слева направо (комиксы)").tag(false)
                        }
                        Button { selected=nil; manual=true } label: { Label("Выделить вручную",systemImage:"selection.pin.in.out") }
                        if let selected {
                            if canMerge(selected, selected-1) {
                                Button { merge(selected, selected-1) } label: { Label("Объединить с предыдущим",systemImage:"rectangle.on.rectangle") }
                            }
                            if canMerge(selected, selected+1) {
                                Button { merge(selected, selected+1) } label: { Label("Объединить со следующим",systemImage:"rectangle.on.rectangle") }
                            }
                            Button(role:.destructive) { remove(selected) } label: { Label("Удалить область",systemImage:"trash") }
                        }
                        Button { resetRegions() } label: { Label("Восстановить распознавание",systemImage:"arrow.counterclockwise") }
                    } label: { Image(systemName:"ellipsis.circle").frame(minWidth:44,minHeight:44) }
                    .disabled(image == nil || loading)
                    .accessibilityLabel("Настройка областей")
                }
            }
            .task(id:"\(pageIndex):\(retry)") { await load() }
            .onChange(of:panelRTL) { direction in
                let current=currentRegion
                detected=ReaderVisionPolicy.ordered(detected,rtl:direction)
                regions=ReaderVisionPolicy.ordered(regions,rtl:direction)
                corrections=corrections.mapValues { ReaderVisionPolicy.ordered($0,rtl:direction) }
                selected=current.flatMap { region in regions.firstIndex(of:region) }
            }
            .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
                memoryConstrained = true; image=nil; selected=nil; regions=[]; loading=false
            }
        }.preferredColorScheme(.dark)
    }

    private var controls: some View {
        VStack(spacing:8) {
            HStack {
                Button { move(-1) } label: {
                    Image(systemName:"chevron.left").frame(minWidth:48,minHeight:44)
                }.disabled(!previousAvailable)
                    .accessibilityLabel("Предыдущая область")
                Spacer()
                VStack(spacing:3) {
                    Text("Стр. \(page.commentPage) · \(pageIndex+1)/\(session.pages.count)").font(.subheadline.monospacedDigit())
                    if let selected { Text("\(regionName) \(selected+1)/\(regions.count)").font(.caption).foregroundStyle(.secondary) }
                    else { Text("\(regions.count) областей").font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Button { move(1) } label: {
                    Image(systemName:"chevron.right").frame(minWidth:48,minHeight:44)
                }.disabled(!nextAvailable)
                    .accessibilityLabel("Следующая область")
            }.buttonStyle(.bordered)
            HStack {
                Button { selected=nil; manual=false; draft=nil } label: { Label("Обзор",systemImage:"square.grid.2x2") }
                    .disabled(selected == nil && !manual)
                Spacer()
                Button {
                    selected=nil; manual.toggle(); draft=nil
                } label: { Label(manual ? "Отмена" : "Выделить",systemImage:manual ? "xmark" : "plus.viewfinder") }
                    .disabled(image == nil || loading)
            }.font(.subheadline)
            if let _ = image, selected == nil {
                if manual { Text("Проведите по странице от одного угла области до другого.") }
                else if mode == .bubbles { Text("Нажмите на облачко. Если область не найдена, увеличится участок вокруг касания.") }
                else if fallback { Text("Границы кадров не подтверждены. Предложенные области можно изменить вручную.") }
                else { Text("Выберите кадр или листайте кнопками.") }
            }
        }.font(.caption).padding(12)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:18))
            .padding(.horizontal,12).padding(.bottom,8)
    }

    private func overview(_ image: UIImage, viewport: CGSize) -> some View {
        let geometry = ReaderMagnifierGeometry(viewport:viewport,image:image.size,scroll:CGFloat(scroll))
        let r = geometry.imageRect
        return ZStack(alignment:.topLeading) {
            Color.black
            Image(uiImage:image).resizable().frame(width:r.width,height:r.height)
                .position(x:r.midX,y:r.midY).accessibilityHidden(true)
            ForEach(regions.indices,id:\.self) { i in
                let box = screenRect(regions[i],image:r)
                RoundedRectangle(cornerRadius:3).strokeBorder(Theme.accent,lineWidth:2)
                    .background(Theme.accent.opacity(0.10))
                    .overlay(alignment:.topLeading) {
                        Text("\(i+1)").font(.caption.bold()).padding(4).background(Theme.accent,in:Capsule())
                    }
                    .frame(width:box.width,height:box.height).position(x:box.midX,y:box.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if let draft {
                let box = screenRect(draft,image:r)
                Rectangle().strokeBorder(.yellow,style:StrokeStyle(lineWidth:2,dash:[5,4]))
                    .frame(width:box.width,height:box.height).position(x:box.midX,y:box.midY)
                    .allowsHitTesting(false)
            }
        }.frame(width:viewport.width,height:viewport.height).clipped()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { v in
                guard manual else { return }
                draft = ReaderVisionPolicy.manual(from:geometry.point(at:v.startLocation),to:geometry.point(at:v.location))
            }.onEnded { v in
                defer { draft=nil }
                guard r.contains(v.startLocation) else { return }
                if manual {
                    if let box = ReaderVisionPolicy.manual(from:geometry.point(at:v.startLocation),to:geometry.point(at:v.location)) {
                        add(box); manual=false
                    }
                } else {
                    let p = geometry.point(at:v.location)
                    if let hit = ReaderVisionPolicy.hit(regions,at:p) { selected=hit }
                    else if mode == .bubbles, let box = ReaderVisionPolicy.bubbleFallback(at:p) { add(box) }
                }
            })
            .accessibilityLabel("Обзор страницы, \(regions.count) областей")
            .accessibilityHint("Используйте кнопки Следующая область и Предыдущая область")
    }

    private func screenRect(_ n: CGRect,image r: CGRect) -> CGRect {
        CGRect(x:r.minX+n.minX*r.width,y:r.minY+n.minY*r.height,width:n.width*r.width,height:n.height*r.height)
    }
    private func crop(_ image: UIImage,_ r: CGRect) -> UIImage? {
        guard let cg = image.cgImage, let n = ReaderVisionPolicy.clipped(r) else { return nil }
        let w=CGFloat(cg.width), h=CGFloat(cg.height)
        let pixel=CGRect(x:n.minX*w,y:n.minY*h,width:n.width*w,height:n.height*h).integral
            .intersection(CGRect(x:0,y:0,width:w,height:h))
        guard !pixel.isEmpty,let result=cg.cropping(to:pixel) else { return nil }
        return UIImage(cgImage:result)
    }
    private func add(_ r: CGRect) {
        if mode == .panels && fallback && corrections[pageIndex] == nil { regions=[] }
        regions=ReaderVisionPolicy.ordered(Array((regions+[r]).prefix(64)),rtl:panelRTL)
        corrections[pageIndex]=regions
        selected=regions.firstIndex(of:r) ?? regions.indices.last
    }
    private func canMerge(_ i: Int, _ j: Int) -> Bool {
        regions.indices.contains(i) && regions.indices.contains(j) && ReaderVisionPolicy.merged(regions[i],regions[j]) != nil
    }
    private func merge(_ i: Int, _ j: Int) {
        guard canMerge(i,j),let box=ReaderVisionPolicy.merged(regions[i],regions[j]) else { return }
        let first=min(i,j), last=max(i,j)
        regions.remove(at:last)
        regions[first]=box
        regions=ReaderVisionPolicy.ordered(regions,rtl:panelRTL)
        corrections[pageIndex]=regions
        selected=regions.firstIndex(of:box)
    }
    private func remove(_ i: Int) {
        guard regions.indices.contains(i) else { return }
        regions.remove(at:i); corrections[pageIndex]=regions; selected=nil
    }
    private func resetRegions() {
        corrections[pageIndex]=nil; regions=detected; selected=nil; manual=false
    }
    private func move(_ delta: Int) {
        guard let target=navigationTarget(delta) else { return }
        manual=false; draft=nil
        switch target {
        case .region(let index):
            selected=index
        case .page(let next):
            autoFocus=delta; selected=nil; image=nil; regions=[]; detected=[]; scroll=0; loading=true
            pageIndex=next
        }
    }
    @MainActor private func load() async {
        let index=pageIndex
        loading=true; image=nil; regions=[]; selected=nil
        guard !memoryConstrained else { loading=false; return }
        let result=await ReaderVisionImages.page(session.pages[index],referer:session.referer,mode:mode,rtl:panelRTL)
        guard !Task.isCancelled,index==pageIndex,!memoryConstrained else { return }
        defer { loading=false }
        guard let result else { return }
        image=result.image; detected=ReaderVisionPolicy.ordered(result.regions,rtl:panelRTL); fallback=result.fallback
        regions=corrections[index] ?? detected
        lastViewed=index
        onExit(lastViewed)
        if autoFocus != 0 && !regions.isEmpty { selected=autoFocus>0 ? 0 : regions.count-1 }
        autoFocus=0
    }
}
