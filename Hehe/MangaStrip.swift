import SwiftUI
import UIKit

/// Cached geometry; no flow-layout sizing or sorting on each scroll tick.
final class MangaStripLayout: UICollectionViewLayout {
    private var ratios: [CGFloat] = []
    private var factor: CGFloat = 1
    private var gap: CGFloat = 0
    private var dirty = true
    private(set) var viewport: CGSize = .zero
    private(set) var geometry = ReaderStripGeometry(ratios: [], viewport: .zero, widthFactor: 1, gap: 0)

    func configure(ratios: [CGFloat], factor: CGFloat, gap: CGFloat) {
        self.ratios = ratios
        self.factor = factor
        self.gap = gap
        dirty = true
        invalidateLayout()
    }

    override func prepare() {
        super.prepare()
        guard let size = collectionView?.bounds.size, dirty || size != viewport else { return }
        let span = ReaderDiagnostics.begin("StripLayoutPrepare")
        defer { ReaderDiagnostics.end("StripLayoutPrepare", span) }
        viewport = size
        geometry = ReaderStripGeometry(ratios: ratios, viewport: size, widthFactor: factor, gap: gap)
        dirty = false
    }

    override var collectionViewContentSize: CGSize { geometry.size }
    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool { newBounds.size != viewport }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        guard indexPath.section == 0, geometry.frames.indices.contains(indexPath.item) else { return nil }
        let attr = UICollectionViewLayoutAttributes(forCellWith: indexPath)
        attr.frame = geometry.frames[indexPath.item]
        return attr
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        geometry.visible(in: rect).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
    }
}

/// One native vertical scroll view; no horizontal pager or nested image scroll.
struct MangaStrip: UIViewRepresentable {
    let pages: [MangaPage]
    let position: MangaStripPosition
    let jump: Int
    let autoBG: Bool
    let options: MangaReaderOptions
    let onTap: (CGFloat) -> Void
    let onZoom: (MangaPage) -> Void
    let onPosition: (MangaStripPosition, Bool) -> Void
    let onScrollView: (UIScrollView?) -> Void
    let end: AnyView

    final class StripView: UICollectionView {
        var windowChanged: (() -> Void)?
        var beforeLayout: (() -> Void)?
        var afterLayout: (() -> Void)?
        var snapshot: (() -> MangaStripPosition?)?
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
        context.coordinator.view = view
        view.windowChanged = { [weak c = context.coordinator] in c?.windowChanged() }
        view.beforeLayout = { [weak c = context.coordinator] in c?.beforeLayout() }
        view.afterLayout = { [weak c = context.coordinator] in c?.layoutReady() }
        view.snapshot = { [weak c = context.coordinator] in c?.snapshot() }
        return view
    }

    func updateUIView(_ view: StripView, context: Context) { context.coordinator.update(self) }

    static func dismantleUIView(_ view: StripView, coordinator: Coordinator) {
        coordinator.stop()
        view.windowChanged = nil
        view.beforeLayout = nil
        view.afterLayout = nil
        view.snapshot = nil
        view.delegate = nil
        view.dataSource = nil
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegate {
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
            let geometryChanged = old.options.widthFactor != value.options.widthFactor || old.options.gap != value.options.gap
            let pagesChanged = old.pages != value.pages
            if geometryChanged || pagesChanged {
                pending = currentAnchor()
                invalidateReport()
            }
            parent = value
            if pagesChanged {
                // A new collection normally receives a new SwiftUI identity;
                // also handle in-place replacement safely.
                ratios = value.pages.map(\.ratio)
                learned.removeAll()
                view?.reloadData()
                pending = .page(value.position)
            }
            if geometryChanged || pagesChanged { configureLayout() }
            if old.jump != value.jump {
                pending = .page(value.position)
                invalidateReport()
                view?.setNeedsLayout()
            }
            if old.autoBG != value.autoBG || old.options.doubleTap != value.options.doubleTap {
                for cell in view?.visibleCells ?? [] {
                    if let cell = cell as? MangaStripCell, let path = view?.indexPath(for: cell) {
                        configure(cell, path: path)
                    }
                }
            }
        }

        private func invalidateReport() {
            reportGeneration += 1
            queuedReport = nil
        }

        func stop() {
            mounted = false
            invalidateReport()
            for cell in view?.visibleCells ?? [] { (cell as? MangaStripCell)?.stop() }
            learned.removeAll()
            view = nil
        }

        private func configureLayout() {
            layout?.configure(ratios: ratios, factor: parent.options.widthFactor, gap: parent.options.gap)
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
            cell.configure(page: page, autoBG: parent.autoBG, zoom: parent.options.doubleTap,
                           allowsTap: { [weak self] in
                               guard let self, let view = self.view else { return false }
                               return !view.isDragging && !view.isDecelerating && self.pending == nil
                           }, onTap: { [weak self] in self?.parent.onTap(0.5) },
                           onZoom: { [weak self] in self?.parent.onZoom(page) },
                           onRatio: { [weak self] ratio in self?.learnRatio(path.item, page: page, ratio: ratio) })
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

        private func learnRatio(_ index: Int, page: MangaPage, ratio: CGFloat) {
            guard mounted, parent.pages.indices.contains(index), parent.pages[index] == page,
                  ReaderStripGeometry.shouldLearn(old: learned[index] ?? ratios[index], new: ratio) else { return }
            learned[index] = ratio
            guard !ratioScheduled else { return }
            ratioScheduled = true
            DispatchQueue.main.async { [weak self] in self?.applyRatios() }
        }

        private func applyRatios() {
            ratioScheduled = false
            guard mounted, !learned.isEmpty else { return }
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
                let y = layout.geometry.offset(for: anchor, viewportHeight: view.bounds.height)
                if abs(view.contentOffset.y - y) > 0.25 || abs(view.contentOffset.x) > 0.25 {
                    view.setContentOffset(CGPoint(x: 0, y: y), animated: false)
                }
                pending = nil
            }
            lastViewport = view.bounds.size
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
            guard mounted, pending == nil, !parent.pages.isEmpty, let view, let layout,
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
                self.parent.onPosition(position, end)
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

/// All chrome uses the same neutral dark glass, not a tint sampled from the artwork.
private struct MangaReaderGlass<S: Shape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var opaque
    func body(content: Content) -> some View {
        if opaque {
            content.background(shape.fill(Color(white: 0.13)))
                .overlay(shape.strokeBorderCompat())
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(Color(white: 0.10).opacity(0.82)), in: shape)
        } else {
            content.background {
                shape.fill(.regularMaterial)
                    .overlay(shape.fill(Color(white: 0.10).opacity(0.84)))
            }
                .overlay(shape.strokeBorderCompat())
        }
    }
}

private extension Shape {
    func strokeBorderCompat() -> some View { stroke(Color.white.opacity(0.18), lineWidth: 0.5).allowsHitTesting(false) }
}

extension View {
    func mangaReaderGlass<S: Shape>(_ shape: S) -> some View {
        modifier(MangaReaderGlass(shape: shape))
    }
}
