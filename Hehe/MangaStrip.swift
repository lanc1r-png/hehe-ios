import SwiftUI
import UIKit

/// Cached geometry; no flow-layout sizing or sorting on each scroll tick.
final class MangaStripLayout: UICollectionViewLayout {
    private var ratios: [CGFloat] = []
    private var factor: CGFloat = 1
    private var gap: CGFloat = 0
    private var zoom: CGFloat = 1
    private var dirty = true
    private(set) var viewport: CGSize = .zero
    private(set) var geometry = ReaderStripGeometry(ratios: [], viewport: .zero, widthFactor: 1, gap: 0)

    func configure(ratios: [CGFloat], factor: CGFloat, gap: CGFloat, zoom: CGFloat = 1) {
        self.ratios = ratios
        self.factor = factor
        self.gap = gap
        self.zoom = zoom
        dirty = true
        invalidateLayout()
    }

    override func prepare() {
        super.prepare()
        guard let size = collectionView?.bounds.size, dirty || size != viewport else { return }
        let span = ReaderDiagnostics.begin("StripLayoutPrepare")
        defer { ReaderDiagnostics.end("StripLayoutPrepare", span) }
        viewport = size
        geometry = ReaderStripGeometry(ratios: ratios, viewport: size, widthFactor: factor, gap: gap, zoom: zoom)
        dirty = false
    }

    override var collectionViewContentSize: CGSize { geometry.size }
    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        if newBounds.size != viewport { return true }
        guard zoom > 1, let old = collectionView?.bounds, old.minX != newBounds.minX,
              let card = geometry.frames.last else { return false }
        return newBounds.maxY > card.minY && newBounds.minY < card.maxY
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.section == 0, geometry.frames.indices.contains(indexPath.item) else { return nil }
        let attr = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        attr.frame = geometry.frames[indexPath.item]
        // Keep the chapter-end button reachable even at the horizontal edge
        // of a zoomed strip. Page geometry and source anchors remain unchanged.
        if indexPath.item == geometry.pageCount, zoom > 1, let bounds = collectionView?.bounds {
            var frame = attr.frame
            frame.origin.x = min(max(0, bounds.midX - frame.width / 2), max(0, geometry.size.width - frame.width))
            attr.frame = frame
        }
        return attr
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        geometry.visible(in: rect).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
    }
}

/// One native vertical scroll view; no horizontal pager or nested image scroll.
struct MangaStrip: UIViewRepresentable {
    let pages: [MangaPage]
    let keys: [ReaderStripKey]
    let position: MangaStripPosition
    let jump: Int
    let autoBG: Bool
    let options: MangaReaderOptions
    let onTap: (CGFloat) -> Void
    let onZoom: (MangaPage) -> Void
    let onZoomInteraction: () -> Void
    let onSmartBubble: SmartBubbleHandler?
    let onPosition: (ReaderStripKey, Double, Bool) -> Void
    let onScrollView: (UIScrollView?) -> Void
    let end: AnyView

    final class StripView: UICollectionView {
        var windowChanged: (() -> Void)?
        var beforeLayout: (() -> Void)?
        var afterLayout: (() -> Void)?
        var snapshot: (() -> MangaStripPosition?)?
        var snapshotKey: (() -> (ReaderStripKey, Double)?)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            windowChanged?()
        }
        override func layoutSubviews() {
            beforeLayout?()
            super.layoutSubviews()
            afterLayout?()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> StripView {
        let layout = MangaStripLayout()
        layout.configure(ratios: pages.map(\.ratio), factor: options.widthFactor, gap: options.gap)
        let view = StripView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .black
        view.contentInsetAdjustmentBehavior = .never
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.alwaysBounceVertical = true
        view.isDirectionalLockEnabled = true
        view.isPrefetchingEnabled = false // the existing reader pipeline owns prefetch priority
        view.register(MangaStripCell.self, forCellWithReuseIdentifier: "page")
        view.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "end")
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        pinch.delegate = context.coordinator
        pinch.isEnabled = options.inlineZoomEnabled
        view.addGestureRecognizer(pinch)
        context.coordinator.pinchRecognizer = pinch
        context.coordinator.view = view
        view.windowChanged = { [weak c = context.coordinator] in c?.windowChanged() }
        view.beforeLayout = { [weak c = context.coordinator] in c?.beforeLayout() }
        view.afterLayout = { [weak c = context.coordinator] in c?.layoutReady() }
        view.snapshot = { [weak c = context.coordinator] in c?.snapshot() }
        view.snapshotKey = { [weak c = context.coordinator] in c?.snapshotKey() }
        return view
    }

    func updateUIView(_ view: StripView, context: Context) { context.coordinator.update(self) }

    static func dismantleUIView(_ view: StripView, coordinator: Coordinator) {
        coordinator.stop()
        view.windowChanged = nil
        view.beforeLayout = nil
        view.afterLayout = nil
        view.snapshot = nil
        view.snapshotKey = nil
        view.delegate = nil
        view.dataSource = nil
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate {
        var parent: MangaStrip
        weak var view: StripView?
        private var pending: ReaderStripGeometry.Anchor?
        private var ratios: [CGFloat]
        private var learned: [Int: CGFloat] = [:]
        private var ratioScheduled = false
        private var mounted = true
        private var busy = false
        private var lastAnchor: ReaderStripGeometry.Anchor
        private var lastPosition: MangaStripPosition
        private var lastReport: CFTimeInterval = 0
        private var reportGeneration = 0
        private var lastEnd = false
        private var queuedReport: (MangaStripPosition, Bool, Int)?
        private var deliveryScheduled = false
        private var announcedView = false
        private var lastViewport: CGSize = .zero
        var pinchRecognizer: UIPinchGestureRecognizer?
        private var zoomScale: CGFloat = 1
        private var pinchStartZoom: CGFloat = 1
        private var pinchPoint: (ReaderStripGeometry.Anchor, CGFloat)?
        private var pendingFocal: (CGFloat, CGPoint)?
        private var pinching = false
        private var layout: MangaStripLayout? { view?.collectionViewLayout as? MangaStripLayout }

        init(_ parent: MangaStrip) {
            self.parent = parent
            ratios = parent.pages.map(\.ratio)
            pending = .page(parent.position)
            lastAnchor = .page(parent.position)
            lastPosition = parent.position
        }

        func update(_ value: MangaStrip) {
            let old = parent
            let zoomChanged = old.options.inlineZoomEnabled != value.options.inlineZoomEnabled
            let geometryChanged = old.options.widthFactor != value.options.widthFactor || old.options.gap != value.options.gap || zoomChanged
            let pagesChanged = old.keys != value.keys || old.pages != value.pages
            if geometryChanged || pagesChanged {
                pending = currentAnchor()
                pendingFocal = nil
                invalidateReport()
            }
            parent = value
            if pagesChanged {
                let prior = Dictionary(zip(old.keys, ratios), uniquingKeysWith: { first, _ in first })
                ratios = zip(value.keys, value.pages).map { prior[$0.0] ?? $0.1.ratio }
                if let anchor = pending {
                    pending = ReaderChapterWindow.rebase(anchor, old: old.keys, new: value.keys, fallback: value.position)
                }
                learned.removeAll()
            }
            if zoomChanged {
                pinchRecognizer?.isEnabled = value.options.inlineZoomEnabled
                if !value.options.inlineZoomEnabled { zoomScale = 1 }
            }
            if pagesChanged || geometryChanged {
                if pinching { pinching = false; pinchPoint = nil; view?.panGestureRecognizer.isEnabled = true }
                // Preserve visible cells and requests when neighboring chapters change.
                if pagesChanged, let view, view.window != nil,
                   view.numberOfItems(inSection: 0) == old.pages.count + 1,
                   let edits = ReaderStripEdits.between(old: old.keys, new: value.keys),
                   !edits.removed.isEmpty || !edits.inserted.isEmpty,
                   zip(old.keys, old.pages).allSatisfy({ pair in
                       guard let next = value.keys.firstIndex(of: pair.0) else { return true }
                       return value.pages[next] == pair.1
                   }) {
                    UIView.performWithoutAnimation {
                        view.performBatchUpdates {
                            self.configureLayout()
                            view.deleteItems(at: edits.removed.map { IndexPath(item: $0, section: 0) })
                            view.insertItems(at: edits.inserted.map { IndexPath(item: $0, section: 0) })
                        } completion: { [weak self] _ in
                            self?.view?.setNeedsLayout()
                        }
                    }
                } else {
                    configureLayout()
                    if pagesChanged { view?.reloadData() }
                }
            }
            if old.jump != value.jump {
                pending = .page(value.position)
                pendingFocal = nil
                invalidateReport()
                view?.setNeedsLayout()
            }
            // The terminal card may describe a newly appended chapter.
            if pagesChanged, let view, let cell = view.cellForItem(at: IndexPath(item: value.pages.count, section: 0)) {
                if !(cell is MangaStripCell) { cell.contentConfiguration = UIHostingConfiguration { value.end }.margins(.all, 0) }
            }
            if old.autoBG != value.autoBG || old.options.doubleTap != value.options.doubleTap || old.options.smartBubbleEnabled != value.options.smartBubbleEnabled || zoomChanged {
                for cell in view?.visibleCells ?? [] {
                    if let cell = cell as? MangaStripCell, let path = view?.indexPath(for: cell) {
                        configure(cell, path: path)
                    }
                }
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            gestureRecognizer === pinchRecognizer && other === view?.panGestureRecognizer
        }

        private func focalPoint(in view: StripView, at point: CGPoint) -> (ReaderStripGeometry.Anchor, CGFloat) {
            guard let geometry = layout?.geometry else { return (currentAnchor(), 0.5) }
            let anchor = geometry.anchor(at: view.bounds.minY + point.y)
            let i: Int
            switch anchor {
            case .page(let pos): i = pos.page
            case .end: i = geometry.pageCount
            }
            let frame = geometry.frames[i]
            return (anchor, min(max((view.bounds.minX + point.x - frame.minX) / max(frame.width, 1), 0), 1))
        }

        private func setZoom(_ zoom: CGFloat, anchor: ReaderStripGeometry.Anchor, x: CGFloat, focal: CGPoint) {
            let value = min(max(zoom, 1), 4)
            guard abs(value - zoomScale) > 0.005 else { return }
            zoomScale = value
            pending = anchor
            pendingFocal = (x, focal)
            invalidateReport()
            configureLayout()
            view?.layoutIfNeeded()
        }

        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            guard mounted, parent.options.inlineZoomEnabled, let view else { return }
            let p = recognizer.location(in: view)
            let focal = CGPoint(x: p.x - view.bounds.minX, y: p.y - view.bounds.minY)
            switch recognizer.state {
            case .began:
                guard pending == nil else { return }
                parent.onZoomInteraction()
                pinching = true
                pinchStartZoom = zoomScale
                pinchPoint = focalPoint(in: view, at: focal)
                view.panGestureRecognizer.isEnabled = false
            case .changed:
                if let (anchor, x) = pinchPoint { setZoom(pinchStartZoom * recognizer.scale, anchor: anchor, x: x, focal: focal) }
            case .ended, .cancelled, .failed:
                pinchPoint = nil
                pinching = false
                view.panGestureRecognizer.isEnabled = true
                if !learned.isEmpty { applyRatios() }
                report(force: true)
            default: break
            }
        }

        private func toggleZoom(at point: CGPoint?, cell: MangaStripCell?) {
            guard let view, pending == nil, !pinching else { return }
            parent.onZoomInteraction()
            let focal: CGPoint
            if let point, let cell {
                let p = cell.contentView.convert(point, to: view)
                focal = CGPoint(x: p.x - view.bounds.minX, y: p.y - view.bounds.minY)
            } else { focal = CGPoint(x: view.bounds.width / 2, y: view.bounds.height / 2) }
            let (anchor, x) = focalPoint(in: view, at: focal)
            setZoom(zoomScale > 1.05 ? 1 : parent.options.zoom, anchor: anchor, x: x, focal: focal)
            report(force: true)
        }

        private func invalidateReport() {
            reportGeneration += 1
            queuedReport = nil
        }

        func stop() {
            mounted = false
            pinchRecognizer?.delegate = nil
            invalidateReport()
            for cell in view?.visibleCells ?? [] { (cell as? MangaStripCell)?.stop() }
            learned.removeAll()
            view = nil
        }

        private func configureLayout() {
            layout?.configure(ratios: ratios, factor: parent.options.widthFactor, gap: parent.options.gap, zoom: zoomScale)
            view?.isDirectionalLockEnabled = zoomScale <= 1.05
            view?.setNeedsLayout()
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            parent.pages.count + 1
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
            guard parent.pages.indices.contains(path.item) else {
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "end", for: path)
                cell.backgroundColor = .black
                cell.contentConfiguration = UIHostingConfiguration { self.parent.end }.margins(.all, 0)
                return cell
            }
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "page", for: path) as! MangaStripCell
            configure(cell, path: path)
            return cell
        }

        private func configure(_ cell: MangaStripCell, path: IndexPath) {
            guard parent.pages.indices.contains(path.item) else { return }
            let page = parent.pages[path.item]
            let key = parent.keys[path.item]
            cell.configure(page: page, autoBG: parent.autoBG, zoom: parent.options.doubleTap,
                           allowsTap: { [weak self] in
                               guard let self, let view = self.view else { return false }
                               return !view.isDragging && !view.isDecelerating && self.pending == nil && !self.pinching
                           }, onTap: { [weak self] in self?.parent.onTap(0.5) },
                           onZoom: { [weak self, weak cell] point in
                               guard let self else { return }
                               if self.parent.options.inlineZoomEnabled { self.toggleZoom(at: point, cell: cell) }
                               else { self.parent.onZoom(page) }
                           }, onSmartBubble: parent.options.smartBubbleEnabled ? { [weak self] image, point, fallback in
                               self?.parent.onSmartBubble?(image, point, fallback) ?? false
                           } : nil,
                           onRatio: { [weak self] ratio in self?.learnRatio(key, page: page, ratio: ratio) })
        }

        func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
            (cell as? MangaStripCell)?.start()
            updateStatus(cell)
        }

        func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
            guard let cell = cell as? MangaStripCell else { return }
            // A reconfigured/reused cell must not be stopped by an older callback.
            if let current = collectionView.indexPath(for: cell), current != indexPath { return }
            cell.stop()
            collectionView.setNeedsLayout()
            ReaderDiagnostics.event("StripCellHidden")
        }

        private func updateStatus(_ cell: UICollectionViewCell) {
            guard let view, let page = cell as? MangaStripCell else { return }
            page.layoutStatus(visible: page.contentView.convert(view.bounds, from: view))
        }

        private func updateStatuses() {
            for cell in view?.visibleCells ?? [] { updateStatus(cell) }
        }

        private func currentAnchor() -> ReaderStripGeometry.Anchor {
            guard let view, let layout, layout.viewport.width > 1, !parent.pages.isEmpty else { return pending ?? lastAnchor }
            if lastViewport != view.bounds.size { return pending ?? lastAnchor }
            return pending ?? layout.geometry.anchor(at: view.contentOffset.y)
        }

        func snapshot() -> MangaStripPosition? {
            guard !parent.pages.isEmpty else { return nil }
            switch currentAnchor() {
            case .page(let pos): return pos
            case .end: return .init(page: parent.pages.count - 1, fraction: 1)
            }
        }

        func snapshotKey() -> (ReaderStripKey, Double)? {
            guard let pos = snapshot(), parent.keys.indices.contains(pos.page) else { return nil }
            return (parent.keys[pos.page], pos.fraction)
        }

        private func learnRatio(_ key: ReaderStripKey, page: MangaPage, ratio: CGFloat) {
            guard mounted, let index = parent.keys.firstIndex(of: key), parent.pages.indices.contains(index), parent.pages[index] == page,
                  ReaderStripGeometry.shouldLearn(old: learned[index] ?? ratios[index], new: ratio) else { return }
            learned[index] = ratio
            guard !ratioScheduled else { return }
            ratioScheduled = true
            DispatchQueue.main.async { [weak self] in self?.applyRatios() }
        }

        private func applyRatios() {
            ratioScheduled = false
            guard mounted, !learned.isEmpty else { return }
            if pinching { return }
            pending = currentAnchor()
            invalidateReport()
            for (index, ratio) in learned where ratios.indices.contains(index) { ratios[index] = ratio }
            learned.removeAll()
            configureLayout()
            ReaderDiagnostics.event("StripRatiosApplied")
        }

        func windowChanged() {
            if view?.window == nil { announcedView = false }
            else { view?.setNeedsLayout() }
        }

        func beforeLayout() {
            guard mounted, !busy, let view, lastViewport.width > 1,
                  lastViewport != view.bounds.size, pending == nil else { return }
            // The previous completed geometry still defines the source anchor.
            pending = lastAnchor
            invalidateReport()
        }

        func layoutReady() {
            guard mounted, !busy, let view, let layout, layout.viewport == view.bounds.size,
                  view.bounds.width > 1, view.bounds.height > 1 else { return }
            busy = true
            defer { busy = false }
            let restoring = pending != nil
            if let anchor = pending, !parent.pages.isEmpty {
                let offset: CGPoint
                if let (fraction, focal) = pendingFocal {
                    offset = layout.geometry.zoomOffset(for: anchor, horizontalFraction: fraction, focal: focal, viewport: view.bounds.size)
                } else {
                    let y = layout.geometry.offset(for: anchor, viewportHeight: view.bounds.height)
                    let x = min(max(0, view.contentOffset.x), max(0, layout.geometry.size.width - view.bounds.width))
                    offset = CGPoint(x: x, y: y)
                }
                if abs(view.contentOffset.y - offset.y) > 0.25 || abs(view.contentOffset.x - offset.x) > 0.25 {
                    view.setContentOffset(offset, animated: false)
                }
                pending = nil
                pendingFocal = nil
            }
            lastViewport = view.bounds.size
            // Recover visible cells after reuse; start is idempotent and preserves errors.
            for cell in view.visibleCells { (cell as? MangaStripCell)?.start() }
            updateStatuses()
            report(force: restoring || !announcedView)
            if !announcedView, view.window != nil {
                announcedView = true
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.mounted, let view = self.view, view.window != nil else { return }
                    self.parent.onScrollView(view)
                }
            }
        }

        private func report(force: Bool) {
            guard mounted, pending == nil, !pinching, !parent.pages.isEmpty, let view, let layout,
                  layout.viewport == view.bounds.size, lastViewport == view.bounds.size else { return }
            let anchor = layout.geometry.anchor(at: view.contentOffset.y)
            lastAnchor = anchor
            let pos = layout.geometry.position(anchor)
            let end = view.contentOffset.y >= max(0, view.contentSize.height - view.bounds.height) - 2
            let now = CACurrentMediaTime()
            guard force || pos.page != lastPosition.page || end != lastEnd ||
                    (now - lastReport >= 0.15 && pos != lastPosition) else { return }
            lastPosition = pos; lastEnd = end; lastReport = now
            queuedReport = (pos, end, reportGeneration)
            guard !deliveryScheduled else { return }
            deliveryScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.deliveryScheduled = false
                guard let (position, end, generation) = self.queuedReport else { return }
                self.queuedReport = nil
                guard self.mounted, generation == self.reportGeneration, self.view?.window != nil else { return }
                guard self.parent.keys.indices.contains(position.page) else { return }
                self.parent.onPosition(self.parent.keys[position.page], position.fraction, end)
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if !busy { updateStatuses(); report(force: false) }
        }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
            if !willDecelerate { report(force: true) }
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { report(force: true) }
        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { report(force: true) }
    }
}

/// One neutral chrome material. The system owns Liquid Glass optics and
/// foreground adaptation; artwork never provides an explicit glass tint.
private struct MangaReaderGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    private var policy: ReaderChromePolicy {
        let nativeGlass: Bool
        if #available(iOS 26.0, *) { nativeGlass = true } else { nativeGlass = false }
        return ReaderChromePolicy(nativeGlass: nativeGlass, reduceTransparency: opaque,
                                  increasedContrast: contrast == .increased)
    }

    private var edge: Color {
        (scheme == .dark ? Color.white : Color.black).opacity(policy.edgeOpacity)
    }

    @ViewBuilder func body(content: Content) -> some View {
        if policy.surface == .opaque {
            content
                .background(shape.fill(Color(uiColor: .tertiarySystemBackground)))
                .overlay(shape.stroke(edge, lineWidth: policy.edgeWidth).allowsHitTesting(false))
        } else if #available(iOS 26.0, *) {
            // Regular (not clear), untinted, no imitation highlights or dark overlay.
            content.glassEffect(.regular, in: shape)
        } else {
            content
                .background {
                    shape.fill(.regularMaterial)
                        .overlay(shape.fill(Color(uiColor: .secondarySystemBackground)
                            .opacity(policy.legacyNeutralOpacity)))
                }
                .overlay(shape.stroke(edge, lineWidth: policy.edgeWidth).allowsHitTesting(false))
        }
    }
}

extension View {
    func mangaReaderGlass<S: Shape>(_ shape: S) -> some View {
        modifier(MangaReaderGlass(shape: shape))
    }
}
