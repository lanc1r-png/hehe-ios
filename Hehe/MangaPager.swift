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
    let content: (Int, @escaping (Bool) -> Void, @escaping (CGFloat) -> Void) -> AnyView

    final class Host: UIHostingController<AnyView> {
        let index: Int
        var blocksPaging = false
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
        override func loadView() {
            view = PagerSurface()
            view.backgroundColor = .black
        }

        func attach(_ child: UIViewController) {
            guard child.parent == nil else { return }
            addChild(child)
            child.view.frame = view.bounds
            child.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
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
        private weak var container: Container?
        private var mounted = true
        private var fadePan: UIPanGestureRecognizer?
        private var fadeTarget: Host?
        private var fadeForward = true
        private var fadeAnimator: UIViewPropertyAnimator?
        private var accessibilityTarget: Int?

        init(_ parent: MangaPager) {
            self.parent = parent
            state = ReaderPagerState(shown: parent.current)
            super.init()
        }

        private func configure(_ host: Host) {
            host.rootView = parent.content(host.index, { [weak self, weak host] blocked in
                guard let self, let host else { return }
                host.blocksPaging = blocked
                if self.state.shown == host.index, self.state.flight == nil { self.updateGestureAvailability() }
            }, { [weak self, weak host] x in
                guard let self, let host, self.mounted, self.state.flight == nil,
                      self.state.shown == host.index, self.parent.current == host.index else { return }
                self.parent.onTap(ReaderGesturePolicy.tapX(x, blocksPaging: host.blocksPaging))
            })
        }

        private func host(_ index: Int) -> Host? {
            guard (0..<parent.count).contains(index) else { return nil }
            if let cached = hosts[index] { return cached }
            let h = Host(index: index)
            configure(h)
            h.view.backgroundColor = .black
            hosts[index] = h
            return h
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
                let pvc = UIPageViewController(transitionStyle: parent.mode == .book ? .pageCurl : .scroll,
                                               navigationOrientation: .horizontal)
                pvc.isDoubleSided = false
                pvc.dataSource = self
                pvc.delegate = self
                pvc.view.backgroundColor = .black
                container.native = pvc
                container.attach(pvc)
                pvc.setViewControllers([first], direction: .forward, animated: false)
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
                if state.flight == nil { prepareWindow() }
            }
            reconcile()
        }

        func dismantle() {
            mounted = false
            fadeAnimator?.stopAnimation(true)
            fadeAnimator = nil
            container?.native?.delegate = nil
            container?.native?.dataSource = nil
            fadePan?.delegate = nil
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
                native.setViewControllers([target], direction: forward ? .forward : .reverse,
                                          animated: !parent.reduceMotion) { [weak self, weak native] _ in
                    guard let self, self.mounted else { return }
                    let actual = (native?.viewControllers?.first as? Host)?.index ?? target.index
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
            updateGestureAvailability()
            DispatchQueue.main.async { [weak self] in self?.reconcile() }
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerBefore vc: UIViewController) -> UIViewController? {
            guard let h = vc as? Host,
                  let i = ReaderPagerState.neighbor(of: h.index, forward: false, rtl: parent.rtl, count: parent.count) else { return nil }
            return host(i)
        }

        func pageViewController(_ pvc: UIPageViewController, viewControllerAfter vc: UIViewController) -> UIViewController? {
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
            let actual = (pvc.viewControllers?.first as? Host)?.index ?? state.shown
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

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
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
