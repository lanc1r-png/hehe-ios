import SwiftUI
import UIKit

/// A reusable native cell; the image store remains the sole owner of caching
/// and decoding policy. No hosting controller or per-page scroll view is needed.
final class MangaStripCell: UICollectionViewCell, UIGestureRecognizerDelegate {
    private let picture = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let retryButton = UIButton(type: .system)
    private var singleTap: UITapGestureRecognizer!
    private var doubleTap: UITapGestureRecognizer!
    private var loadTask: Task<Void, Never>?
    private var colorTask: Task<Void, Never>?
    private var generation = 0
    private var colorGeneration = 0
    private(set) var page: MangaPage?
    private var autoBG = false
    private var zoomEnabled = false
    private var displaying = false
    private var visibleRegion: CGRect?
    private var failed = false
    private var allowsTap: (() -> Bool)?
    private var onTap: (() -> Void)?
    private var onZoom: ((CGPoint?) -> Void)?
    private var onSmartBubble: SmartBubbleHandler?
    private var onRatio: ((CGFloat) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        contentView.clipsToBounds = true
        picture.contentMode = .scaleAspectFit
        picture.isUserInteractionEnabled = false
        contentView.addSubview(picture)
        spinner.color = .white
        spinner.hidesWhenStopped = true
        contentView.addSubview(spinner)
        retryButton.tintColor = .white
        retryButton.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        retryButton.titleLabel?.adjustsFontForContentSizeCategory = true
        retryButton.titleLabel?.numberOfLines = 0
        retryButton.titleLabel?.textAlignment = .center
        retryButton.addTarget(self, action: #selector(retry), for: .touchUpInside)
        retryButton.isHidden = true
        contentView.addSubview(retryButton)
        singleTap = UITapGestureRecognizer(target: self, action: #selector(tap))
        doubleTap = UITapGestureRecognizer(target: self, action: #selector(zoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)
        singleTap.delegate = self
        doubleTap.delegate = self
        singleTap.cancelsTouchesInView = false
        doubleTap.cancelsTouchesInView = false
        contentView.addGestureRecognizer(singleTap)
        contentView.addGestureRecognizer(doubleTap)
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = contentView.bounds
        layoutStatus(visible: visibleRegion ?? contentView.bounds)
    }

    /// A loading indicator/retry control stays in the actually visible part
    /// of a tall page instead of being several screens below the reader.
    func layoutStatus(visible: CGRect) {
        visibleRegion = visible
        guard spinner.isAnimating || failed else { return }
        let region = contentView.bounds.intersection(visible)
        guard !region.isNull, !region.isEmpty else { return }
        spinner.center = CGPoint(x: region.midX, y: region.midY)
        let width = max(1, region.width - 24)
        let needed = retryButton.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let height = min(region.height, max(44, needed + 20))
        retryButton.frame = CGRect(x: region.midX - width / 2, y: region.midY - height / 2, width: width, height: height)
    }

    func configure(page: MangaPage, autoBG: Bool, zoom: Bool, allowsTap: @escaping () -> Bool, onTap: @escaping () -> Void,
                   onZoom: @escaping (CGPoint?) -> Void, onSmartBubble: SmartBubbleHandler? = nil, onRatio: @escaping (CGFloat) -> Void) {
        let restart = displaying && self.page != page
        if self.page != page {
            stop()
            self.page = page
            picture.image = ReaderPageCache.cachedImage(page)
            failed = false
        }
        self.allowsTap = allowsTap
        self.onTap = onTap
        self.onZoom = onZoom
        self.onSmartBubble = onSmartBubble
        self.onRatio = onRatio
        zoomEnabled = zoom
        doubleTap.isEnabled = zoom
        if self.autoBG != autoBG {
            self.autoBG = autoBG
            updateColor()
        }
        updateAccessibility()
        if restart { start() }
    }

    func start() {
        guard let page else { return }
        if displaying, picture.image != nil || loadTask != nil || failed { return }
        displaying = true
        if let image = picture.image ?? ReaderPageCache.cachedImage(page) {
            assign(image)
        } else {
            load()
        }
        ReaderDiagnostics.event("StripCellVisible")
    }

    func stop() {
        displaying = false
        visibleRegion = nil
        generation += 1
        colorGeneration += 1
        loadTask?.cancel(); loadTask = nil
        colorTask?.cancel(); colorTask = nil
        picture.image = nil
        contentView.backgroundColor = .black
        spinner.stopAnimating()
        retryButton.isHidden = true
        failed = false
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        stop()
        page = nil
        allowsTap = nil; onTap = nil; onZoom = nil; onRatio = nil; onSmartBubble = nil
        accessibilityCustomActions = nil
        accessibilityLabel = nil
    }

    private func load() {
        guard displaying, let page else { return }
        generation += 1
        let token = generation
        loadTask?.cancel()
        failed = false
        retryButton.isHidden = true
        spinner.startAnimating()
        layoutStatus(visible: visibleRegion ?? contentView.bounds)
        updateAccessibility()
        loadTask = Task { @MainActor [weak self] in
            let result = await MangaImageStore.shared.result(for: page)
            guard !Task.isCancelled, let self, self.displaying, self.generation == token, self.page == page else { return }
            self.loadTask = nil
            if let image = result.image { self.assign(image) }
            else {
                self.failed = true
                self.spinner.stopAnimating()
                let base = "Страница \(page.commentPage) не загрузилась. Нажми, чтобы повторить."
                self.retryButton.setTitle(result.note.isEmpty ? base : base + "\n" + result.note, for: .normal)
                self.retryButton.isHidden = false
                self.updateAccessibility()
                self.setNeedsLayout()
            }
        }
    }

    private func assign(_ image: UIImage) {
        picture.image = image
        spinner.stopAnimating()
        retryButton.isHidden = true
        failed = false
        if image.size.width > 0 { onRatio?(image.size.height / image.size.width) }
        updateColor()
        updateAccessibility()
        ReaderDiagnostics.event("StripImageAssigned")
    }

    private func updateColor() {
        colorGeneration += 1
        let token = colorGeneration
        colorTask?.cancel(); colorTask = nil
        contentView.backgroundColor = .black
        guard autoBG, let image = picture.image, displaying else { return }
        colorTask = Task { @MainActor [weak self] in
            let color = await Task.detached(priority: .utility) { MangaPageView.edgeColor(image) }.value
            guard !Task.isCancelled, let self, self.colorGeneration == token,
                  self.displaying, self.picture.image === image, self.autoBG else { return }
            self.contentView.backgroundColor = color.map { UIColor($0) } ?? .black
            self.colorTask = nil
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard displaying, allowsTap?() == true else { return false }
        if let view = touch.view, view === retryButton || view.isDescendant(of: retryButton) { return false }
        return gestureRecognizer !== doubleTap || picture.image != nil
    }
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        displaying && (allowsTap?() ?? false) && (gestureRecognizer !== doubleTap || picture.image != nil)
    }

    @objc private func retry() { if failed { load() } }
    @objc private func tap() { onTap?() }
    @objc private func zoom(_ gesture: UITapGestureRecognizer) {
        guard zoomEnabled, let image = picture.image else { return }
        let point = gesture.location(in: contentView)
        let fitted = SmartBubbleGeometry.aspectFit(image.size, in: picture.bounds)
        if let handler = onSmartBubble,
           let normalized = SmartBubbleGeometry.normalizedPoint(gesture.location(in: picture), in: fitted),
           handler(image, normalized, { [weak self, weak image] in
               guard let self, let image, self.displaying, self.picture.image === image else { return }
               self.onZoom?(point)
           }) { return }
        onZoom?(point)
    }

    private func updateAccessibility() {
        accessibilityLabel = page.map { "Страница \($0.commentPage)" }
        accessibilityValue = failed ? "Не загрузилась" : (picture.image == nil ? "Загрузка" : nil)
        accessibilityTraits = [.button, .image]
        accessibilityHint = failed ? "Повторить загрузку" : "Показать или скрыть меню"
        var actions: [UIAccessibilityCustomAction] = []
        if failed { actions.append(UIAccessibilityCustomAction(name: "Меню читалки", target: self, selector: #selector(accessibilityMenu))) }
        if zoomEnabled && picture.image != nil { actions.append(UIAccessibilityCustomAction(name: "Увеличить", target: self, selector: #selector(accessibilityZoom))) }
        accessibilityCustomActions = actions
    }
    override func accessibilityActivate() -> Bool {
        if failed { retry(); return true }
        tap(); return true
    }
    @objc private func accessibilityMenu() -> Bool { tap(); return true }
    @objc private func accessibilityZoom() -> Bool {
        guard zoomEnabled, picture.image != nil else { return false }
        onZoom?(nil); return true
    }
}
