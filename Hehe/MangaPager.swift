import SwiftUI
import UIKit

/// Native horizontal manga container. UIPageViewController handles the
/// interactive slide and curl; fade uses a UIKit pan-driven crossfade.
struct MangaPager: UIViewControllerRepresentable {
    let count: Int
    @Binding var current: Int
    let rtl: Bool
    let mode: ReaderPagerMode
    let reduceMotion: Bool
    let options: MangaReaderOptions
    let onTap: (CGFloat) -> Void
    let bookPageSizes: (Int) -> [CGSize]
    let bookBackImages: (Int) -> [UIImage?]
    let content: (Int, @escaping (Bool) -> Void, @escaping (CGFloat) -> Void, @escaping (Int, CGSize) -> Void) -> AnyView

    final class Host: UIHostingController<AnyView> {
        let index: Int
        var blocksPaging = false
        var bookSizes: [CGSize] = []
        var measuredBookSides = Set<Int>()
        init(index: Int) {
            self.index = index
            super.init(rootView: AnyView(EmptyView()))
        }
        @MainActor required dynamic init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not supported") }
    }

    /// A physical reverse face is not a logical reading page. It uses only
    /// already decoded images; no loader, zoom, Live Text or interaction.
    final class BookBack: UIViewController {
        let index: Int
        private let stack = UIStackView()
        init(index: Int) {
            self.index = index
            super.init(nibName: nil, bundle: nil)
        }
        @MainActor required dynamic init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func loadView() {
            view = UIView()
            view.backgroundColor = UIColor(white: 0.96, alpha: 1)
            view.isAccessibilityElement = false
            view.accessibilityElementsHidden = true
            view.isUserInteractionEnabled = false
            stack.axis = .horizontal
            stack.alignment = .fill
            stack.distribution = .fill
            stack.clipsToBounds = true
            stack.transform = CGAffineTransform(scaleX: -1, y: 1)
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                stack.topAnchor.constraint(equalTo: view.topAnchor),
                stack.bottomAnchor.constraint(equalTo: view.bottomAnchor)
            ])
        }

        func update(images: [UIImage?], sizes: [CGSize], fit: String) {
            loadViewIfNeeded()
            for subview in stack.arrangedSubviews { subview.removeFromSuperview() }
            guard !images.isEmpty else { return }
            let fractions = fit == "screen" && sizes.count == images.count
                ? ReaderBookGeometry.fractions(sizes)
                : images.map { _ in 1 / CGFloat(images.count) }
            for (image, fraction) in zip(images, fractions) {
                let imprint = UIImageView(image: image)
                imprint.contentMode = .scaleAspectFit
                imprint.alpha = 0.16
                imprint.clipsToBounds = true
                imprint.setContentHuggingPriority(.defaultLow, for: .horizontal)
                imprint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                stack.addArrangedSubview(imprint)
                imprint.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: fraction).isActive = true
            }
        }
    }

    final class PagerSurface: UIView {
        var onAccessibilityScroll: ((UIAccessibilityScrollDirection) -> Bool)?
        override func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
            if onAccessibilityScroll?(direction) == true { return true }
            return super.accessibilityScroll(direction)
        }
    }

    final class Container: UIViewController {
        var native: UIPageViewController?
        var onContainerLayout: (() -> Void)?

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            onContainerLayout?()
        }
        override func loadView() {
            view = PagerSurface()
            view.backgroundColor = .black
        }

        func attach(_ child: UIViewController, fillsBounds: Bool = true) {
            guard child.parent == nil else { return }
            addChild(child)
            child.view.frame = view.bounds
            child.view.autoresizingMask = fillsBounds ? [.flexibleWidth, .flexibleHeight] : []
            view.addSubview(child.view)
            child.didMove(toParent: self)
        }

        func detach(_ child: UIViewController) {
            guard child.parent === self else { return }
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
    }

    final class Coordinator: NSObject, UIPageViewControllerDataSource, UIPageViewControllerDelegate, UIGestureRecognizerDelegate {
        var parent: MangaPager
        private var state: ReaderPagerState
        private var hosts: [Int: Host] = [:]
        private var backs: [Int: BookBack] = [:]
        private weak var container: Container?
        private var mounted = true
        private var fadePan: UIPanGestureRecognizer?
        private var fadeTarget: Host?
        private var fadeForward = true
        private var fadeAnimator: UIViewPropertyAnimator?
        private var accessibilityTarget: Int?
        private var bookLayout = ReaderBookLayoutState()
        private var marginTap: UITapGestureRecognizer?

        init(_ parent: MangaPager) {
            self.parent = parent
            state = ReaderPagerState(shown: parent.current)
            super.init()
        }

        private func configure(_ host: Host) {
            host.rootView = parent.content(host.index, { [weak self, weak host] blocked in
                guard let self, let host else { return }
                host.blocksPaging = blocked
                if self.state.shown == host.index, self.state.flight == nil {
                    self.updateGestureAvailability()
                    if !blocked { self.scheduleBookLayout() }
                }
            }, { [weak self, weak host] x in
                guard let self, let host, self.mounted, self.state.flight == nil,
                      self.state.shown == host.index, self.parent.current == host.index else { return }
                self.parent.onTap(ReaderGesturePolicy.tapX(x, blocksPaging: host.blocksPaging))
            }, { [weak self, weak host] side, size in
                guard let self, let host, self.mounted, self.parent.mode == .book,
                      host.bookSizes.indices.contains(side), ReaderBookGeometry.valid(size) else { return }
                let first = host.measuredBookSides.insert(side).inserted
                guard first || host.bookSizes[side] != size else { return }
                host.bookSizes[side] = size
                if self.state.flight == nil, let back = self.backs[host.index] {
                    self.refreshBack(back)
                }
                if self.state.shown == host.index { self.scheduleBookLayout(force: first) }
            })
        }

        private func host(_ index: Int) -> Host? {
            guard (0..<parent.count).contains(index) else { return nil }
            if let cached = hosts[index] { return cached }
            let h = Host(index: index)
            if parent.mode == .book { h.bookSizes = parent.bookPageSizes(index) }
            configure(h)
            h.view.backgroundColor = .black
            hosts[index] = h
            return h
        }

        private func refreshBack(_ back: BookBack) {
            back.update(images: parent.bookBackImages(back.index),
                        sizes: hosts[back.index]?.bookSizes ?? parent.bookPageSizes(back.index),
                        fit: parent.options.fit)
        }

        private func back(_ index: Int) -> BookBack? {
            guard (0..<parent.count).contains(index) else { return nil }
            if let cached = backs[index] {
                if state.flight == nil { refreshBack(cached) }
                return cached
            }
            let rear = BookBack(index: index)
            refreshBack(rear)
            backs[index] = rear
            return rear
        }

        private func controller(for face: ReaderBookFace) -> UIViewController? {
            switch face {
            case .front(let index): return host(index)
            case .back(let index): return back(index)
            }
        }

        private func bookFace(of vc: UIViewController) -> ReaderBookFace? {
            if let h = vc as? Host { return .front(h.index) }
            if let rear = vc as? BookBack { return .back(rear.index) }
            return nil
        }

        private func visibleIndex(in pvc: UIPageViewController?) -> Int? {
            pvc?.viewControllers?.compactMap { ($0 as? Host)?.index }.first
        }

        /// Keep the current host and the two immediate neighbors in our cache;
        /// UIKit may independently retain its own in-flight controllers.
        private func prepareWindow() {
            let keep = Set(ReaderPagerState.window(around: state.shown, count: parent.count))
            hosts = hosts.filter { keep.contains($0.key) }
            backs = backs.filter { keep.contains($0.key) }
            if parent.options.prefetch != "off" { for i in keep { _ = host(i) } }
        }

        func install(in container: Container) {
            self.container = container
            guard let first = host(state.shown) else { return }
            if parent.mode == .fade {
                container.attach(first)
                let pan = UIPanGestureRecognizer(target: self, action: #selector(dragFade(_:)))
                pan.delegate = self
                pan.maximumNumberOfTouches = 1
                container.view.addGestureRecognizer(pan)
                fadePan = pan
                (container.view as? PagerSurface)?.onAccessibilityScroll = { [weak self] direction in
                    self?.handleAccessibilityScroll(direction) ?? false
                }
            } else {
                let book = parent.mode == .book
                let pvc = UIPageViewController(transitionStyle: book ? .pageCurl : .scroll,
                                               navigationOrientation: .horizontal,
                                               options: book ? [.spineLocation: UIPageViewController.SpineLocation.min.rawValue] : nil)
                pvc.isDoubleSided = book
                pvc.dataSource = self
                pvc.delegate = self
                pvc.view.backgroundColor = .black
                container.native = pvc
                container.attach(pvc, fillsBounds: !book)
                if book {
                    pvc.view.clipsToBounds = true
                    container.onContainerLayout = { [weak self] in self?.layoutBook() }
                    let tap = UITapGestureRecognizer(target: self, action: #selector(tapMargin))
                    tap.delegate = self
                    container.view.addGestureRecognizer(tap)
                    marginTap = tap
                    for recognizer in pvc.gestureRecognizers where recognizer is UIPanGestureRecognizer {
                        recognizer.addTarget(self, action: #selector(observeBookPan(_:)))
                    }
                    layoutBook(force: true)
                }
                // With a single-edge spine, double-sided pageCurl receives the
                // visible front plus a reverse face (not a second reading page).
                let initialRear = ReaderPagerState.neighbor(of: first.index, forward: false, rtl: parent.rtl, count: parent.count) ?? first.index
                var initial: [UIViewController] = [first]
                if book, let rear = back(initialRear) { initial.append(rear) }
                pvc.setViewControllers(initial, direction: .forward, animated: false)
                // Tap zones remain owned by the page/reader.
                for g in pvc.gestureRecognizers where g is UITapGestureRecognizer { g.isEnabled = false }
            }
            prepareWindow()
            updateGestureAvailability()
        }

        func update(_ value: MangaPager) {
            let optionsChanged = parent.options != value.options
            parent = value
            if optionsChanged {
                for h in hosts.values { configure(h) }
                if state.flight == nil {
                    for rear in backs.values { refreshBack(rear) }
                    prepareWindow()
                }
            }
            layoutBook()
            reconcile()
        }

        private func scheduleBookLayout(force: Bool = false) {
            guard parent.mode == .book else { return }
            DispatchQueue.main.async { [weak self] in self?.layoutBook(force: force) }
        }

        private func layoutBook(force: Bool = false) {
            guard mounted, parent.mode == .book, let container, let native = container.native,
                  let host = hosts[state.shown], ReaderBookGeometry.valid(container.view.bounds.size) else { return }
            let viewport = container.view.bounds.size
            let proposed = ReaderBookGeometry.surface(viewport: viewport, sizes: host.bookSizes,
                                                      fit: parent.options.fit,
                                                      scale: container.view.window?.screen.scale ?? UIScreen.main.scale)
            let dragging = native.gestureRecognizers.contains { $0 is UIPanGestureRecognizer && ($0.state == .began || $0.state == .changed) }
            let frame = bookLayout.update(proposed: proposed, viewport: viewport,
                                         transitioning: state.flight != nil || dragging, blocked: host.blocksPaging, force: force)
            guard !frame.isEmpty, native.view.frame != frame else { return }
            UIView.performWithoutAnimation {
                native.view.frame = frame
                native.view.setNeedsLayout()
            }
        }

        @objc private func observeBookPan(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
                scheduleBookLayout()
            }
        }

        @objc private func tapMargin() {
            guard mounted, state.flight == nil, parent.current == state.shown else { return }
            parent.onTap(0.5)
        }

        func dismantle() {
            mounted = false
            fadeAnimator?.stopAnimation(true)
            fadeAnimator = nil
            if let native = container?.native, parent.mode == .book {
                for recognizer in native.gestureRecognizers where recognizer is UIPanGestureRecognizer {
                    recognizer.removeTarget(self, action: #selector(observeBookPan(_:)))
                }
            }
            container?.native?.delegate = nil
            container?.native?.dataSource = nil
            fadePan?.delegate = nil
            marginTap?.delegate = nil
            container?.onContainerLayout = nil
            (container?.view as? PagerSurface)?.onAccessibilityScroll = nil
            hosts.removeAll()
            backs.removeAll()
            fadeTarget = nil
            container = nil
        }

        private func updateGestureAvailability() {
            let enabled = mounted && state.flight == nil && !(hosts[state.shown]?.blocksPaging ?? false)
            // Do not disable recognizers during the interactive gesture itself.
            // Call this only when idle or before/after programmatic changes.
            if let native = container?.native {
                let scrollPans = native.view.subviews.compactMap { ($0 as? UIScrollView)?.panGestureRecognizer }
                for g in native.gestureRecognizers + scrollPans {
                    if g is UITapGestureRecognizer, g.isEnabled { g.isEnabled = false }
                    else if let pan = g as? UIPanGestureRecognizer {
                        // Preserve UIKit's own delegate/interactive animation.
                        if pan.minimumNumberOfTouches == 1, pan.maximumNumberOfTouches != 1 { pan.maximumNumberOfTouches = 1 }
                        if pan.isEnabled != enabled { pan.isEnabled = enabled }
                    }
                }
            }
            if let fadePan, fadePan.isEnabled != enabled { fadePan.isEnabled = enabled }
        }

        private func reconcile() {
            guard mounted, state.flight == nil, let container,
                  parent.current != state.shown, let target = host(parent.current) else { return }
            let forward = ReaderPagerState.forward(from: state.shown, to: target.index, rtl: parent.rtl)
            guard state.beginProgrammatic(target: target.index) else { return }
            ReaderDiagnostics.event("PagerProgrammaticBegin")
            updateGestureAvailability()
            if let native = container.native {
                var controllers: [UIViewController] = [target]
                if parent.mode == .book, let rear = back(state.shown) {
                    // Apple's single-spine contract: front to display and
                    // reverse face of the previously displayed page.
                    controllers.append(rear)
                }
                native.setViewControllers(controllers, direction: forward ? .forward : .reverse,
                                          animated: !parent.reduceMotion) { [weak self, weak native] _ in
                    guard let self, self.mounted else { return }
                    let actual = self.visibleIndex(in: native) ?? target.index
                    self.completeProgrammatic(actual)
                }
            } else {
                guard let source = hosts[state.shown] else { completeProgrammatic(target.index); return }
                container.attach(target)
                target.view.alpha = 0
                target.view.isUserInteractionEnabled = false
                animateFade(source: source, target: target, commit: true, interactive: false)
            }
        }

        private func completeProgrammatic(_ actual: Int) {
            guard mounted else { return }
            state.finishProgrammatic(actual: actual)
            if let target = accessibilityTarget {
                accessibilityTarget = nil
                if actual == target, UIAccessibility.isVoiceOverRunning {
                    let message = actual == parent.count - 1 ? "Конец главы" : "Страница \(actual + 1)"
                    UIAccessibility.post(notification: .pageScrolled, argument: message)
                }
            }
            ReaderDiagnostics.event("PagerProgrammaticEnd")
            prepareWindow()
            layoutBook(force: true)
            updateGestureAvailability()
            // UIKit completion can be synchronous in updateUIViewController.
            // Coalesce the next external request outside that update.
            DispatchQueue.main.async { [weak self] in self?.reconcile() }
        }

        private func completeInteractive(actual: Int, completed: Bool) {
            guard mounted else { return }
            let selection = state.finishInteractive(actual: actual, completed: completed, requested: parent.current)
            if let selection { parent.current = selection }
            ReaderDiagnostics.event(completed ? "PagerSwipeCommit" : "PagerSwipeCancel")
            prepareWindow()
            layoutBook(force: true)
            updateGestureAvailability()
            DispatchQueue.main.async { [weak self] in self?.reconcile() }
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            if parent.mode == .book, let face = bookFace(of: vc) {
                return face.neighbor(forward: false, rtl: parent.rtl, count: parent.count).flatMap { controller(for: $0) }
            }
            guard let h = vc as? Host,
                  let i = ReaderPagerState.neighbor(of: h.index, forward: false, rtl: parent.rtl, count: parent.count) else { return nil }
            return host(i)
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            if parent.mode == .book, let face = bookFace(of: vc) {
                return face.neighbor(forward: true, rtl: parent.rtl, count: parent.count).flatMap { controller(for: $0) }
            }
            guard let h = vc as? Host,
                  let i = ReaderPagerState.neighbor(of: h.index, forward: true, rtl: parent.rtl, count: parent.count) else { return nil }
            return host(i)
        }

        func pageViewController(_ pvc: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
            if state.beginInteractive() { ReaderDiagnostics.event("PagerSwipeBegin") }
        }

        func pageViewController(_ pvc: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard case .interactive = state.flight else { return }
            let actual = visibleIndex(in: pvc) ?? state.shown
            completeInteractive(actual: actual, completed: completed)
        }

        private func handleAccessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool {
            guard mounted, state.flight == nil, parent.current == state.shown,
                  !(hosts[state.shown]?.blocksPaging ?? false) else { return false }
            let target: Int?
            switch direction {
            case .left: target = ReaderPagerState.neighbor(of: state.shown, forward: true, rtl: parent.rtl, count: parent.count)
            case .right: target = ReaderPagerState.neighbor(of: state.shown, forward: false, rtl: parent.rtl, count: parent.count)
            case .next: target = ReaderPagerState.neighbor(of: state.shown, forward: !parent.rtl, rtl: parent.rtl, count: parent.count)
            case .previous: target = ReaderPagerState.neighbor(of: state.shown, forward: parent.rtl, rtl: parent.rtl, count: parent.count)
            default: return false
            }
            guard let target else { return false }
            accessibilityTarget = target
            parent.current = target
            reconcile()
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === marginTap { return touch.view === container?.view }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === marginTap { return mounted && state.flight == nil }
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let container,
                  state.flight == nil, !(hosts[state.shown]?.blocksPaging ?? false) else { return false }
            let v = pan.velocity(in: container.view)
            guard ReaderGesturePolicy.horizontalSwipe(v) else { return false }
            return ReaderPagerState.neighbor(of: state.shown, forward: v.x < 0, rtl: parent.rtl, count: parent.count) != nil
        }

        @objc private func dragFade(_ pan: UIPanGestureRecognizer) {
            guard mounted, let container, let source = hosts[state.shown] else { return }
            let dx = pan.translation(in: container.view).x
            switch pan.state {
            case .began:
                fadeForward = pan.velocity(in: container.view).x < 0
                guard let i = ReaderPagerState.neighbor(of: state.shown, forward: fadeForward, rtl: parent.rtl, count: parent.count),
                      let target = host(i), state.beginInteractive() else { return }
                fadeTarget = target
                ReaderDiagnostics.event("PagerSwipeBegin")
                container.attach(target)
                target.view.alpha = 0
                target.view.isUserInteractionEnabled = false
            case .changed:
                guard let target = fadeTarget, !parent.reduceMotion else { return }
                let p = ReaderPagerState.fadeProgress(displacement: dx, forward: fadeForward, width: container.view.bounds.width)
                source.view.alpha = 1 - p
                target.view.alpha = p
                target.view.transform = CGAffineTransform(scaleX: 1.04 - 0.04 * p, y: 1.04 - 0.04 * p)
            case .ended, .cancelled, .failed:
                guard let target = fadeTarget else { return }
                let commit = pan.state == .ended && ReaderPagerState.commitFade(displacement: dx,
                    velocity: pan.velocity(in: container.view).x, forward: fadeForward)
                animateFade(source: source, target: target, commit: commit, interactive: true)
            default: break
            }
        }

        private func animateFade(source: Host, target: Host, commit: Bool, interactive: Bool) {
            guard let container else { return }
            let changes = {
                source.view.alpha = commit ? 0 : 1
                target.view.alpha = commit ? 1 : 0
                target.view.transform = .identity
            }
            let finish = { [weak self, weak container] in
                guard let self, let container, self.mounted else { return }
                container.detach(commit ? source : target)
                source.view.alpha = 1
                target.view.alpha = 1
                target.view.transform = .identity
                target.view.isUserInteractionEnabled = true
                self.fadeTarget = nil
                self.fadeAnimator = nil
                if interactive { self.completeInteractive(actual: commit ? target.index : source.index, completed: commit) }
                else { self.completeProgrammatic(target.index) }
            }
            if parent.reduceMotion {
                changes()
                finish()
            } else {
                let animator = UIViewPropertyAnimator(duration: 0.25, curve: .easeInOut, animations: changes)
                animator.addCompletion { _ in finish() }
                fadeAnimator = animator
                animator.startAnimation()
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> Container {
        let container = Container()
        context.coordinator.install(in: container)
        return container
    }
    func updateUIViewController(_ controller: Container, context: Context) { context.coordinator.update(self) }
    static func dismantleUIViewController(_ controller: Container, coordinator: Coordinator) { coordinator.dismantle() }
}
