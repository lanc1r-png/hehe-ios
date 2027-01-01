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
        // UIKit can retain a neighboring controller beyond our strong cache window.
        private let retainedHosts = NSMapTable<NSNumber, Host>(keyOptions: .strongMemory, valueOptions: .weakMemory)
        private var nativeHealthCheck: DispatchWorkItem?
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
                guard let self, let host, self.mounted,
                      self.retainedHosts.object(forKey: NSNumber(value: host.index)) === host else { return }
                host.blocksPaging = blocked
                if self.state.shown == host.index, self.state.flight == nil {
                    self.updateGestureAvailability()
                    if !blocked { self.scheduleBookLayout() }
                }
            }, { [weak self, weak host] x in
                guard let self, let host, self.mounted, self.state.flight == nil,
                      self.retainedHosts.object(forKey: NSNumber(value: host.index)) === host,
                      self.state.shown == host.index, self.parent.current == host.index else { return }
                self.parent.onTap(ReaderGesturePolicy.tapX(x, blocksPaging: host.blocksPaging))
            }, { [weak self, weak host] side, size in
                guard let self, let host, self.mounted, self.parent.mode == .book,
                      self.retainedHosts.object(forKey: NSNumber(value: host.index)) === host,
                      host.bookSizes.indices.contains(side), ReaderBookGeometry.valid(size) else { return }
                let first = host.measuredBookSides.insert(side).inserted
                guard first || host.bookSizes[side] != size else { return }
                host.bookSizes[side] = size
                if self.state.shown == host.index { self.scheduleBookLayout(force: first) }
            })
        }

        private func host(_ index: Int) -> Host? {
            guard (0..<parent.count).contains(index) else { return nil }
            if let cached = hosts[index] { return cached }
            let key = NSNumber(value: index)
            if let retained = retainedHosts.object(forKey: key) {
                hosts[index] = retained
                return retained
            }
            let h = Host(index: index)
            retainedHosts.setObject(h, forKey: key)
            if parent.mode == .book { h.bookSizes = parent.bookPageSizes(index) }
            configure(h)
            h.view.backgroundColor = .black
            hosts[index] = h
            return h
        }

        private func visibleIndex(in pvc: UIPageViewController?) -> Int? {
            pvc?.viewControllers?.compactMap { ($0 as? Host)?.index }.first
        }

        /// Keep the current host and the two immediate neighbors in our cache;
        /// UIKit may independently retain its own in-flight controllers.
        private func prepareWindow() {
            let keep = Set(ReaderPagerState.window(around: state.shown, count: parent.count))
            hosts = hosts.filter { keep.contains($0.key) }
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
                installNative(first, in: container)
                scheduleNativeHealthCheck()
            }
            prepareWindow()
            updateGestureAvailability()
        }

        private func installNative(_ first: Host, in container: Container) {
            let book = parent.mode == .book
            let pvc = UIPageViewController(transitionStyle: book ? .pageCurl : .scroll,
                                           navigationOrientation: .horizontal,
                                           options: book ? [.spineLocation: UIPageViewController.SpineLocation.min.rawValue] : nil)
            // Single spine + one front. UIKit draws the curled reverse itself.
            // Avoid custom reverse controllers participating in UIKit's transition queue.
            pvc.isDoubleSided = ReaderNativeBookContract.isDoubleSided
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
            pvc.setViewControllers(ReaderNativeBookContract.controllers(front: first), direction: .forward, animated: false)
            // Tap zones remain owned by the page/reader.
            for g in pvc.gestureRecognizers where g is UITapGestureRecognizer { g.isEnabled = false }
        }

        // Do not wait forever for a delegate/completion callback from UIKit. A
        // stuck native transition is rebuilt only after the gesture has ended.
        private func scheduleNativeHealthCheck() {
            nativeHealthCheck?.cancel()
            guard mounted, parent.mode != .fade else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.mounted else { return }
                self.nativeHealthCheck = nil
                self.checkNativeHealth()
                self.scheduleNativeHealthCheck()
            }
            nativeHealthCheck = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        }

        private func nativePanActive(_ native: UIPageViewController) -> Bool {
            let pans = native.view.subviews.compactMap { ($0 as? UIScrollView)?.panGestureRecognizer }
            return (native.gestureRecognizers + pans).contains {
                $0 is UIPanGestureRecognizer && ($0.state == .began || $0.state == .changed)
            }
        }

        private func checkNativeHealth() {
            guard mounted, let container, let native = container.native,
                  container.viewIfLoaded?.window != nil,
                  UIApplication.shared.applicationState == .active,
                  !nativePanActive(native) else { return }
            let visible = native.viewControllers?.first as? Host
            let hostedView = visible?.viewIfLoaded
            let missingSurface = hostedView?.window == nil || hostedView?.isHidden == true || (hostedView?.alpha ?? 0) < 0.01
            if state.flight != nil || visible?.index != state.shown || missingSurface {
                recoverNative(in: container, old: native)
            } else {
                reconcile()
            }
        }

        private func recoverNative(in container: Container, old: UIPageViewController) {
            guard mounted, container.native === old, parent.count > 0 else { return }
            ReaderDiagnostics.event("PagerNativeRecovery")
            // Binding is the last committed selection or the latest explicit seek.
            // Never infer that an interrupted swipe actually completed.
            state.recover(requested: parent.current, count: parent.count)
            accessibilityTarget = nil
            old.delegate = nil
            old.dataSource = nil
            for recognizer in old.gestureRecognizers where recognizer is UIPanGestureRecognizer {
                recognizer.removeTarget(self, action: #selector(observeBookPan(_:)))
            }
            if let marginTap { container.view.removeGestureRecognizer(marginTap) }
            marginTap = nil
            container.onContainerLayout = nil
            container.native = nil
            container.detach(old)
            hosts.removeAll()
            retainedHosts.removeAllObjects()
            bookLayout = ReaderBookLayoutState()
            guard let first = host(state.shown) else { return }
            installNative(first, in: container)
            prepareWindow()
            updateGestureAvailability()
        }

        func update(_ value: MangaPager) {
            let optionsChanged = parent.options != value.options
            parent = value
            if optionsChanged {
                for case let h as Host in retainedHosts.objectEnumerator()?.allObjects ?? [] { configure(h) }
                if state.flight == nil {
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
                DispatchQueue.main.async { [weak self] in self?.reconcile() }
            }
        }

        @objc private func tapMargin() {
            guard mounted, state.flight == nil, parent.current == state.shown else { return }
            parent.onTap(0.5)
        }

        func dismantle() {
            mounted = false
            nativeHealthCheck?.cancel(); nativeHealthCheck = nil
            retainedHosts.removeAllObjects()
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
                        if parent.mode != .book, pan.minimumNumberOfTouches == 1, pan.maximumNumberOfTouches != 1 { pan.maximumNumberOfTouches = 1 }
                        if pan.isEnabled != enabled { pan.isEnabled = enabled }
                    }
                }
            }
            if let fadePan, fadePan.isEnabled != enabled { fadePan.isEnabled = enabled }
        }

        private func reconcile() {
            guard mounted, state.flight == nil, let container,
                  parent.current != state.shown, let target = host(parent.current) else { return }
            // UIKit may begin a pan before willTransitionTo is delivered.
            // Retry queued selection outside the gesture (delegate or health check).
            if let native = container.native, nativePanActive(native) { return }
            let forward = ReaderPagerState.forward(from: state.shown, to: target.index, rtl: parent.rtl)
            guard state.beginProgrammatic(target: target.index) else { return }
            ReaderDiagnostics.event("PagerProgrammaticBegin")
            updateGestureAvailability()
            if let native = container.native {
                scheduleNativeHealthCheck()
                native.setViewControllers(ReaderNativeBookContract.controllers(front: target), direction: forward ? .forward : .reverse,
                                          animated: !parent.reduceMotion) { [weak self, weak native] _ in
                    guard let self, let native, self.mounted, self.container?.native === native,
                          case let .programmatic(expected) = self.state.flight, expected == target.index else { return }
                    // A missing/wrong hosted controller is not a successful seek.
                    // The watchdog replaces the stuck native controller outside UIKit's callback.
                    guard let actual = self.visibleIndex(in: native), actual == target.index else { return }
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
            guard mounted, container?.native === pvc, let h = vc as? Host,
                  let i = ReaderPagerState.neighbor(of: h.index, forward: false, rtl: parent.rtl, count: parent.count) else { return nil }
            return host(i)
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
            guard mounted, container?.native === pvc, let h = vc as? Host,
                  let i = ReaderPagerState.neighbor(of: h.index, forward: true, rtl: parent.rtl, count: parent.count) else { return nil }
            return host(i)
        }

        func pageViewController(_ pvc: UIPageViewController, willTransitionTo pendingViewControllers: [UIViewController]) {
            guard mounted, container?.native === pvc else { return }
            if state.beginInteractive() {
                ReaderDiagnostics.event("PagerSwipeBegin")
                scheduleNativeHealthCheck()
            }
        }

        func pageViewController(_ pvc: UIPageViewController, didFinishAnimating finished: Bool,
                                previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
            guard mounted, container?.native === pvc, case .interactive = state.flight else { return }
            guard let actual = visibleIndex(in: pvc) else { return }
            if !completed && actual != state.shown { return }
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
