import UIKit

/// One picture the viewer shows: one a bot sent, fetched as it's needed, or a photo already in hand.
enum ViewedPicture {
    case media(MediaRef)
    case photo(UIImage, name: String)

    var name: String {
        switch self {
        case .media(let ref): ref.item.alt.isEmpty ? ref.item.name : ref.item.alt
        case .photo(_, let name): name
        }
    }
}

/// Pictures full screen on black: swipe between them, pinch or double-tap to zoom, pull down to close.
/// Put over whatever is showing, so no screen carries a cover of its own for it. A picture opens out of
/// the tile it was tapped in and closes back into it.
final class MediaViewerController: UIViewController, UIPageViewControllerDataSource, UIPageViewControllerDelegate,
    UIGestureRecognizerDelegate {
    /// Where a picture is drawn on the screen underneath, in the window's own measure.
    struct Origin {
        let frame: CGRect
        let image: UIImage?
        let radius: CGFloat
        /// Cropped to fill its tile, as most are, or shown whole inside it.
        let fills: Bool
        /// Taken off the screen underneath while the picture is out of it.
        let setHidden: (Bool) -> Void
    }

    private let pictures: [ViewedPicture]
    private let origin: (Int) -> Origin?
    private var index: Int
    private let pager = UIPageViewController(transitionStyle: .scroll, navigationOrientation: .horizontal,
                                             options: [.interPageSpacing: 24])
    private let backdrop = UIView()
    private let closeButton = MediaViewerController.button("xmark", label: "Close")
    private let shareButton = MediaViewerController.button("square.and.arrow.up", label: "Share")
    private let counter = PaddedLabel()
    private var barsHidden = false
    private let pull = UIPanGestureRecognizer()
    private var arrived = false
    private var leaving = false
    /// The tile left empty while its picture is pulled about.
    private var lifted: Origin?
    /// What Share was handed, which goes when the viewer does.
    private var sharedFolders: [URL] = []

    init(pictures: [ViewedPicture], start: Int, origin: @escaping (Int) -> Origin? = { _ in nil }) {
        self.pictures = pictures
        self.origin = origin
        index = min(max(start, 0), max(pictures.count - 1, 0))
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
        modalPresentationCapturesStatusBarAppearance = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit { for folder in sharedFolders { try? FileManager.default.removeItem(at: folder) } }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersStatusBarHidden: Bool { barsHidden }
    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation { .fade }
    override var canBecomeFirstResponder: Bool { true }

    private static func button(_ symbol: String, label: String) -> UIButton {
        var look = UIButton.Configuration.plain()
        look.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold))
        look.baseForegroundColor = .white
        // Dark behind white, so it reads over a light screenshot as well as over black.
        look.background.backgroundColor = UIColor(white: 0.18, alpha: 0.72)
        look.background.cornerRadius = 22
        let button = UIButton(configuration: look)
        button.accessibilityLabel = label
        return button
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        backdrop.backgroundColor = .black
        view.addSubview(backdrop)

        pager.dataSource = pictures.count > 1 ? self : nil
        pager.delegate = self
        addChild(pager)
        view.addSubview(pager.view)
        pager.didMove(toParent: self)
        if let first = page(index) { pager.setViewControllers([first], direction: .forward, animated: false) }

        counter.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        counter.textColor = .white
        counter.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        counter.clipsToBounds = true
        counter.isHidden = pictures.count < 2
        for bar in [closeButton, shareButton, counter] as [UIView] { view.addSubview(bar) }
        closeButton.addAction(UIAction { [weak self] _ in self?.close() }, for: .primaryActionTriggered)
        shareButton.addAction(UIAction { [weak self] _ in self?.share() }, for: .primaryActionTriggered)
        showPlace()

        pull.addTarget(self, action: #selector(pulled(_:)))
        pull.delegate = self
        view.addGestureRecognizer(pull)

        // Nothing of the viewer shows until it has brought itself in.
        backdrop.alpha = 0
        pager.view.alpha = 0
        setBars(0)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        guard !arrived else { return }
        arrived = true
        open()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        backdrop.frame = view.bounds
        // The pull moves the pager with a transform, and a frame set under one lands in the wrong place.
        if pager.view.transform.isIdentity { pager.view.frame = view.bounds }
        let top = view.safeAreaInsets.top + 8
        closeButton.frame = CGRect(x: view.safeAreaInsets.left + 16, y: top, width: 44, height: 44)
        shareButton.frame = CGRect(x: view.bounds.width - view.safeAreaInsets.right - 60, y: top, width: 44, height: 44)
        let size = counter.intrinsicContentSize
        counter.frame = CGRect(x: (view.bounds.width - size.width) / 2, y: top + (44 - size.height) / 2, width: size.width, height: size.height)
        counter.layer.cornerRadius = size.height / 2
    }

    // MARK: Pages

    private func page(_ index: Int) -> MediaPageController? {
        guard pictures.indices.contains(index) else { return nil }
        let page = MediaPageController(picture: pictures[index], index: index)
        page.onTap = { [weak self] in self?.toggleBars() }
        return page
    }

    private var current: MediaPageController? { pager.viewControllers?.first as? MediaPageController }

    func pageViewController(_ pager: UIPageViewController, viewControllerBefore shown: UIViewController) -> UIViewController? {
        (shown as? MediaPageController).flatMap { page($0.index - 1) }
    }

    func pageViewController(_ pager: UIPageViewController, viewControllerAfter shown: UIViewController) -> UIViewController? {
        (shown as? MediaPageController).flatMap { page($0.index + 1) }
    }

    func pageViewController(_ pager: UIPageViewController, didFinishAnimating finished: Bool,
                            previousViewControllers: [UIViewController], transitionCompleted completed: Bool) {
        guard completed, let current else { return }
        index = current.index
        showPlace()
    }

    private func showPlace() {
        counter.text = "\(index + 1) of \(pictures.count)"
        counter.accessibilityLabel = "Picture \(index + 1) of \(pictures.count)"
        view.setNeedsLayout()
    }

    private func go(by step: Int) {
        guard let next = page(index + step) else { return }
        index = next.index
        pager.setViewControllers([next], direction: step > 0 ? .forward : .reverse, animated: true)
        showPlace()
    }

    // MARK: Keys

    override var keyCommands: [UIKeyCommand]? {
        let keys = [UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(previousPicture)),
                    UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(nextPicture)),
                    UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(closeFromKey))]
        keys.forEach { $0.wantsPriorityOverSystemBehavior = true }
        return keys
    }

    @objc private func previousPicture() { go(by: -1) }
    @objc private func nextPicture() { go(by: 1) }
    @objc private func closeFromKey() { close() }

    override func accessibilityPerformEscape() -> Bool {
        close()
        return true
    }

    // MARK: Bars

    private func toggleBars() {
        barsHidden.toggle()
        UIView.animate(withDuration: 0.2) {
            self.setBars(self.barsHidden ? 0 : 1)
            self.setNeedsStatusBarAppearanceUpdate()
        }
    }

    private func setBars(_ alpha: CGFloat) {
        for bar in [closeButton, shareButton, counter] as [UIView] { bar.alpha = alpha }
    }

    private func share() {
        guard let current, let item = current.shareItem() else { return }
        if let url = item as? URL { sharedFolders.append(url.deletingLastPathComponent()) }
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = shareButton
        present(sheet, animated: true)
    }

    // MARK: Coming and going

    private var moves: Bool { !UIAccessibility.isReduceMotionEnabled }

    /// A copy of the picture that travels between its tile and its place here, drawn the way the tile draws it.
    private func flyer(_ image: UIImage, at frame: CGRect, radius: CGFloat, fills: Bool) -> UIImageView {
        let flyer = UIImageView(image: image)
        flyer.contentMode = fills ? .scaleAspectFill : .scaleAspectFit
        flyer.clipsToBounds = true
        flyer.layer.cornerCurve = .continuous
        flyer.layer.cornerRadius = radius
        flyer.frame = frame
        view.insertSubview(flyer, aboveSubview: pager.view)
        return flyer
    }

    /// The picture grows out of its tile to where its page will draw it. Without a tile on screen, or with
    /// Reduce Motion on, the viewer fades in.
    private func open() {
        view.layoutIfNeeded()
        guard moves, let from = origin(index), let image = from.image ?? current?.image, image.size.width > 0 else {
            UIView.animate(withDuration: 0.2) {
                self.backdrop.alpha = 1
                self.pager.view.alpha = 1
                self.setBars(1)
            }
            return
        }
        let pixels = current?.pixels ?? CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let fit = MediaViewing.fit(pixels: pixels, in: view.bounds.size, screenScale: view.window?.screen.scale ?? traitCollection.displayScale)
        let rest = MediaViewing.rest(fit, in: view.bounds.size, top: view.safeAreaInsets.top)
        let flyer = flyer(image, at: view.convert(from.frame, from: nil), radius: from.radius, fills: from.fills)
        from.setHidden(true)
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0, options: .allowUserInteraction) {
            flyer.frame = rest
            flyer.layer.cornerRadius = 0
            self.backdrop.alpha = 1
        } completion: { _ in
            self.pager.view.alpha = 1
            flyer.removeFromSuperview()
            from.setHidden(false)
            UIView.animate(withDuration: 0.15) { if !self.barsHidden { self.setBars(1) } }
        }
    }

    /// The picture shrinks back into its tile, if that tile is still on screen. One swiped to from another
    /// may have no tile, and then it drops away or fades.
    private func close(pulledDown: Bool = false) {
        guard !leaving else { return }
        leaving = true
        guard moves, let page = current, let image = page.image, let to = lifted ?? origin(index) else {
            lifted?.setHidden(false)
            UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseIn) {
                if pulledDown {
                    self.pager.view.transform = self.pager.view.transform.translatedBy(x: 0, y: self.view.bounds.height * 0.6)
                }
                self.pager.view.alpha = 0
                self.backdrop.alpha = 0
                self.setBars(0)
            } completion: { _ in
                self.dismiss(animated: false)
            }
            return
        }
        let flyer = flyer(image, at: page.pictureFrame(in: view), radius: 0, fills: to.fills)
        pager.view.alpha = 0
        to.setHidden(true)
        UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0) {
            flyer.frame = self.view.convert(to.frame, from: nil)
            flyer.layer.cornerRadius = to.radius
            self.backdrop.alpha = 0
            self.setBars(0)
        } completion: { _ in
            to.setHidden(false)
            self.dismiss(animated: false)
        }
    }

    /// Only a pull that starts downward, on a picture that isn't zoomed in and is at its top. Anything else
    /// is the picture's own scrolling, or a swipe to the next one.
    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === pull else { return true }
        let speed = pull.velocity(in: view)
        return !leaving && speed.y > 0 && speed.y > abs(speed.x) * 1.2 && current?.canBePulled == true
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    /// The scroll views under the pull would move too, the page sideways and a long picture up and down.
    private func holdScrolling(_ held: Bool) {
        current?.holdScrolling(held)
        for case let scroll as UIScrollView in pager.view.subviews { scroll.isScrollEnabled = !held }
    }

    @objc private func pulled(_ pull: UIPanGestureRecognizer) {
        let moved = pull.translation(in: view)
        let down = max(moved.y, 0)
        let progress = min(down / 420, 1)
        switch pull.state {
        case .began:
            holdScrolling(true)
            // Its tile is empty while it's out, so the chat underneath shows where it will go back to.
            lifted = moves ? origin(index) : nil
            lifted?.setHidden(true)
        case .changed:
            let shrink = 1 - progress * 0.28
            pager.view.transform = CGAffineTransform(translationX: moved.x * 0.6, y: down).scaledBy(x: shrink, y: shrink)
            backdrop.alpha = 1 - progress * 0.75
            if !barsHidden { setBars(1 - min(progress * 4, 1)) }
        case .ended, .cancelled:
            holdScrolling(false)
            if pull.state == .ended, down > 110 || pull.velocity(in: view).y > 900 {
                close(pulledDown: true)
            } else {
                let put = lifted
                lifted = nil
                UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0) {
                    self.pager.view.transform = .identity
                    self.backdrop.alpha = 1
                    if !self.barsHidden { self.setBars(1) }
                } completion: { _ in
                    put?.setHidden(false)
                }
            }
        default:
            break
        }
    }
}

/// One picture in the viewer. A bot's picture shows the chat's own small copy at once, and the picture
/// as it came takes its place when it arrives.
final class MediaPageController: UIViewController, UIScrollViewDelegate {
    let shown: ViewedPicture
    let index: Int
    var onTap: (() -> Void)?

    private let scroll = UIScrollView()
    private let picture = UIImageView()
    private let note = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private(set) var pixels: CGSize?
    private var fit: MediaViewing.Fit?
    private var laidOutFor: CGSize = .zero
    private var original: MediaStore.Original?
    private var loading: Task<Void, Never>?

    init(picture: ViewedPicture, index: Int) {
        shown = picture
        self.index = index
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit { loading?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.decelerationRate = .fast
        view.addSubview(scroll)
        picture.isAccessibilityElement = true
        picture.accessibilityTraits = .image
        picture.accessibilityLabel = shown.name
        scroll.addSubview(picture)

        note.font = .systemFont(ofSize: 15)
        note.textColor = UIColor.white.withAlphaComponent(0.7)
        note.textAlignment = .center
        note.numberOfLines = 0
        note.isHidden = true
        view.addSubview(note)
        spinner.color = .white
        spinner.hidesWhenStopped = true
        view.addSubview(spinner)

        let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapped(_:)))
        double.numberOfTapsRequired = 2
        view.addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: self, action: #selector(tapped))
        single.require(toFail: double)
        view.addGestureRecognizer(single)
        load()
    }

    private func load() {
        switch shown {
        case .photo(let image, _):
            show(image, pixels: CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale))
        case .media(let ref):
            if let small = MediaStore.shared.cached(ref) { show(small.image, pixels: small.pixels) } else { spinner.startAnimating() }
            loading = Task { [weak self] in
                if self?.picture.image == nil, let small = await MediaStore.shared.picture(for: ref), !Task.isCancelled {
                    self?.show(small.image, pixels: small.pixels)
                }
                let original = await MediaStore.shared.original(for: ref)
                guard !Task.isCancelled, let self else { return }
                self.spinner.stopAnimating()
                if let original {
                    self.original = original
                    self.show(original.picture.image, pixels: original.picture.pixels)
                } else if self.picture.image == nil {
                    self.note.text = "\(ref.item.name) couldn't be loaded."
                    self.note.isHidden = false
                }
            }
        }
    }

    /// The small copy and the picture as it came are the same shape, so swapping one for the other moves
    /// nothing, and a zoom already made is kept.
    private func show(_ image: UIImage, pixels: CGSize) {
        spinner.stopAnimating()
        picture.image = image
        guard self.pixels != pixels else { return }
        self.pixels = pixels
        laidOutFor = .zero
        view.setNeedsLayout()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scroll.frame = view.bounds
        note.frame = view.bounds.insetBy(dx: 32, dy: 0)
        spinner.center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        guard let pixels, laidOutFor != view.bounds.size, view.bounds.width > 0 else { return }
        laidOutFor = view.bounds.size
        let fit = MediaViewing.fit(pixels: pixels, in: view.bounds.size, screenScale: view.window?.screen.scale ?? traitCollection.displayScale)
        self.fit = fit
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = fit.most
        scroll.zoomScale = 1
        picture.frame = CGRect(origin: .zero, size: fit.whole)
        scroll.contentSize = fit.whole
        scroll.zoomScale = fit.start
        settle()
        scroll.contentOffset = CGPoint(x: -scroll.contentInset.left, y: -scroll.contentInset.top)
    }

    /// Centred while it's smaller than the screen. Once it's taller, it scrolls clear of the status bar
    /// and the home bar, so a long page's first and last lines can be read. `MediaViewing.rest` says the same.
    private func settle() {
        let room = scroll.bounds.size, size = scroll.contentSize
        let across = max(0, (room.width - size.width) / 2)
        if size.height < room.height {
            let down = (room.height - size.height) / 2
            scroll.contentInset = UIEdgeInsets(top: down, left: across, bottom: down, right: across)
        } else {
            scroll.contentInset = UIEdgeInsets(top: view.safeAreaInsets.top, left: across, bottom: view.safeAreaInsets.bottom, right: across)
        }
    }

    func viewForZooming(in scroll: UIScrollView) -> UIView? { picture }

    func scrollViewDidZoom(_ scroll: UIScrollView) { settle() }

    // MARK: For the viewer

    var image: UIImage? { picture.image }

    /// Where the picture is drawn right now, zoomed, scrolled and pulled as it is.
    func pictureFrame(in other: UIView) -> CGRect { picture.convert(picture.bounds, to: other) }

    /// Not zoomed in past how it opened, and at its top, so a pull down means close.
    var canBePulled: Bool {
        guard let fit else { return true }
        return scroll.zoomScale <= fit.start + 0.01 && scroll.contentOffset.y <= -scroll.contentInset.top + 1
    }

    func holdScrolling(_ held: Bool) { scroll.isScrollEnabled = !held }

    /// The file as it came, under its own name, or the picture on screen if that's all there is.
    func shareItem() -> Any? {
        guard case .media(let ref) = shown, let original else { return picture.image }
        let folder = FileManager.default.temporaryDirectory.appending(path: "bot-files/\(UUID().uuidString)")
        let url = folder.appending(path: LinkedFileView.pictureName(ref.item.name, for: original.data))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try original.data.write(to: url, options: .completeFileProtection)
            return url
        } catch {
            return picture.image
        }
    }

    // MARK: Taps

    @objc private func tapped() { onTap?() }

    @objc private func doubleTapped(_ tap: UITapGestureRecognizer) {
        guard let fit, picture.image != nil else { return }
        if scroll.zoomScale > fit.start + 0.01 {
            scroll.setZoomScale(fit.start, animated: true)
            return
        }
        let target = min(fit.most, max(fit.start * 2.5, 2.5))
        let point = tap.location(in: picture)
        let size = CGSize(width: scroll.bounds.width / target, height: scroll.bounds.height / target)
        scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}

/// A label with room around its words, for the "2 of 5" over a picture.
private final class PaddedLabel: UILabel {
    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 20, height: size.height + 8)
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.insetBy(dx: 10, dy: 4))
    }
}
