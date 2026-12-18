import SwiftUI
import UIKit

/// A single, vertically scrolling collection. Only the visible image cells are hosted;
/// the existing image store handles bounded decoded-image caching and disk prefetch.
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
        var afterLayout: (() -> Void)?
        var snapshot: (() -> MangaStripPosition?)?
        override func layoutSubviews() {
            super.layoutSubviews()
            afterLayout?()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> StripView {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = options.gap
        layout.minimumInteritemSpacing = 0
        layout.estimatedItemSize = .zero
        let view = StripView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .black
        view.contentInsetAdjustmentBehavior = .never
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.alwaysBounceVertical = true
        view.isDirectionalLockEnabled = true
        view.isPrefetchingEnabled = false
        view.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "page")
        view.dataSource = context.coordinator
        view.delegate = context.coordinator
        context.coordinator.view = view
        view.afterLayout = { [weak coordinator = context.coordinator] in coordinator?.layoutReady() }
        view.snapshot = { [weak coordinator = context.coordinator] in coordinator?.snapshot() }
        DispatchQueue.main.async { [weak view] in
            if let view, view.window != nil { context.coordinator.parent.onScrollView(view) }
        }
        return view
    }

    func updateUIView(_ view: StripView, context: Context) {
        let c = context.coordinator
        let old = c.parent
        let geometryChanged = old.options.widthFactor != options.widthFactor || old.options.gap != options.gap
        let before = geometryChanged ? c.snapshot() : nil
        c.parent = self
        if geometryChanged {
            c.pending = before ?? position
            c.invalidateReport()
            (view.collectionViewLayout as? UICollectionViewFlowLayout)?.minimumLineSpacing = options.gap
            view.collectionViewLayout.invalidateLayout()
            view.setNeedsLayout()
        }
        if old.jump != jump { c.pending = position; c.invalidateReport(); view.setNeedsLayout() }
        if old.autoBG != autoBG || old.options.doubleTap != options.doubleTap {
            for path in view.indexPathsForVisibleItems {
                if let cell = view.cellForItem(at: path) { c.configure(cell, path: path) }
            }
        }
    }

    static func dismantleUIView(_ view: StripView, coordinator: Coordinator) {
        view.afterLayout = nil
        view.snapshot = nil
        view.delegate = nil
        view.dataSource = nil
    }

    final class Coordinator: NSObject, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
        var parent: MangaStrip
        weak var view: StripView?
        var pending: MangaStripPosition?
        private var ratios: [Int: CGFloat] = [:]
        private var width: CGFloat = 0
        private var height: CGFloat = 0
        private var busy = false
        private var lastPosition: MangaStripPosition
        private var lastReport: CFTimeInterval = 0
        private var reportGeneration = 0
        private var lastEnd = false

        init(_ parent: MangaStrip) {
            self.parent = parent
            pending = parent.position
            lastPosition = parent.position
        }

        func invalidateReport() { reportGeneration += 1 }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            parent.pages.count + 1
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "page", for: path)
            configure(cell, path: path)
            return cell
        }

        func configure(_ cell: UICollectionViewCell, path: IndexPath) {
            cell.backgroundColor = .black
            cell.clipsToBounds = true
            cell.contentConfiguration = UIHostingConfiguration {
                if self.parent.pages.indices.contains(path.item) {
                    let page = self.parent.pages[path.item]
                    MangaPageView(page: page, vertical: true, autoBG: self.parent.autoBG, onTap: { [weak self] x in
                        self?.parent.onTap(x)
                    }, onRatio: { [weak self] ratio in self?.learnRatio(page.id, ratio) },
                                  options: self.parent.options, onZoom: { [weak self] in self?.parent.onZoom(page) })
                        .id(page.id)
                        .accessibilityLabel("Страница \(page.commentPage)")
                } else {
                    self.parent.end
                }
            }.margins(.all, 0)
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            sizeForItemAt path: IndexPath) -> CGSize {
            let full = max(collectionView.bounds.width, 1)
            let w = max(1, floor(full * parent.options.widthFactor))
            guard parent.pages.indices.contains(path.item) else { return CGSize(width: w, height: max(360, collectionView.bounds.height)) }
            let page = parent.pages[path.item]
            let ratio = ratios[page.id] ?? (page.ratio > 0 ? page.ratio : 1.5)
            return CGSize(width: w, height: max(1, w * ratio))
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            insetForSectionAt section: Int) -> UIEdgeInsets {
            let full = max(collectionView.bounds.width, 1)
            let w = max(1, floor(full * parent.options.widthFactor))
            let side = (full - w) / 2
            return UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        }

        func snapshot() -> MangaStripPosition? {
            pending ?? measure() ?? lastPosition
        }

        /// Preserve the image-relative anchor even if a page initially had no dimensions.
        private func learnRatio(_ id: Int, _ ratio: CGFloat) {
            guard ratio.isFinite, ratio > 0, parent.pages.indices.contains(id),
                  parent.pages[id].ratio <= 0, ratios[id] == nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let view = self.view, self.ratios[id] == nil else { return }
                let anchor = self.pending ?? self.measure() ?? self.lastPosition
                self.ratios[id] = ratio
                self.pending = anchor
                self.invalidateReport()
                view.collectionViewLayout.invalidateLayout()
                view.setNeedsLayout()
            }
        }

        func layoutReady() {
            guard let view, view.bounds.width > 1, view.bounds.height > 1, !busy else { return }
            busy = true
            defer { busy = false }
            if width != view.bounds.width || height != view.bounds.height {
                if width > 0, pending == nil { pending = lastPosition }
                width = view.bounds.width
                height = view.bounds.height
                view.collectionViewLayout.invalidateLayout()
                view.layoutIfNeeded()
            }
            let restoring = pending != nil
            if let target = pending, !parent.pages.isEmpty {
                let page = min(max(target.page, 0), parent.pages.count - 1)
                guard let frame = view.layoutAttributesForItem(at: IndexPath(item: page, section: 0))?.frame else { return }
                let y = target.offset(start: frame.minY, height: frame.height)
                let maxY = max(0, view.contentSize.height - view.bounds.height)
                view.setContentOffset(CGPoint(x: 0, y: min(max(y, 0), maxY)), animated: false)
                pending = nil
            }
            report(force: restoring)
            if restoring {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let view = self.view, view.window != nil else { return }
                    self.parent.onScrollView(view)
                }
            }
        }

        private func measure() -> MangaStripPosition? {
            guard let view, !parent.pages.isEmpty else { return nil }
            let y = max(0, view.contentOffset.y)
            let rect = CGRect(x: 0, y: y, width: view.bounds.width, height: view.bounds.height)
            let paths = (view.collectionViewLayout.layoutAttributesForElements(in: rect) ?? []).map(\.indexPath).sorted { $0.item < $1.item }
            for path in paths where parent.pages.indices.contains(path.item) {
                guard let frame = view.layoutAttributesForItem(at: path)?.frame, frame.maxY > y else { continue }
                return MangaStripPosition.measure(page: path.item, offset: y, start: frame.minY, height: frame.height)
            }
            if paths.contains(where: { $0.item == parent.pages.count }) {
                return MangaStripPosition(page: parent.pages.count - 1, fraction: 1)
            }
            return nil
        }

        private func report(force: Bool) {
            guard pending == nil, let view, width == view.bounds.width, let pos = measure() else { return }
            let end = view.contentOffset.y >= max(0, view.contentSize.height - view.bounds.height) - 2
            let now = CACurrentMediaTime()
            // Coalesce updates while gliding, but always report source-page changes and final stops.
            guard force || pos.page != lastPosition.page || end != lastEnd ||
                    (now - lastReport >= 0.15 && pos != lastPosition) else { return }
            lastPosition = pos
            lastEnd = end
            lastReport = now
            let generation = reportGeneration
            DispatchQueue.main.async { [weak self] in
                guard let self, generation == self.reportGeneration, self.view?.window != nil else { return }
                self.parent.onPosition(pos, end)
                if let view = self.view { self.parent.onScrollView(view) }
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            if !busy { report(force: false) }
        }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
            if !willDecelerate { report(force: true) }
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { report(force: true) }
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
