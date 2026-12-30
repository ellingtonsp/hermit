import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// One picture of a page, ready to show: decoded off the main thread, and as a video frame when the system's
/// picture in picture may want it.
struct BrowserPicture: @unchecked Sendable {
    let image: UIImage
    let frame: CMSampleBuffer?

    nonisolated static func make(_ jpeg: Data, video: Bool) async -> BrowserPicture? {
        guard let read = UIImage(data: jpeg) else { return nil }
        let image = read.preparingForDisplay() ?? read
        return BrowserPicture(image: image, frame: video ? image.cgImage.flatMap(sample) : nil)
    }

    /// The picture as one video frame, to be shown the moment it's handed over.
    nonisolated private static func sample(_ image: CGImage) -> CMSampleBuffer? {
        // Video sizes are even.
        let width = image.width & ~1, height = image.height & ~1
        guard width > 0, height > 0 else { return nil }
        let options = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
                       kCVPixelBufferCGBitmapContextCompatibilityKey as String: true] as [String: Any] as CFDictionary
        var made: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, options, &made)
        guard let pixels = made else { return nil }
        CVPixelBufferLockBaseAddress(pixels, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(pixels, [])
        guard context != nil else { return nil }
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixels, formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var buffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixels, formatDescription: format,
                                                 sampleTiming: &timing, sampleBufferOut: &buffer)
        if let buffer, let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return buffer
    }
}

/// A window that takes only the touches on what it shows, and lets the rest through to the app beneath.
final class BrowserTileWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if rootViewController?.presentedViewController != nil { return hit }
        return hit === rootViewController?.view || hit === self ? nil : hit
    }
}

/// The video layer the system's picture in picture is made from.
final class BrowserVideoView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var display: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

/// The page as the system's picture in picture, which stays up over other apps. It has no way to take touches,
/// so it's for watching; its button to come back opens Hermit with the small picture where it was.
@MainActor
final class BrowserVideo: NSObject {
    let view = BrowserVideoView()
    private var controller: AVPictureInPictureController?
    private var last: CMSampleBuffer?
    private var restoring = false
    private var changedAudio = false
    private(set) var isActive = false
    var changed: (() -> Void)?

    /// Not in the Mac app: there the system says it can, then never lets a picture made of frames start, and
    /// the small picture already sits in a window that can stay beside other work.
    static var supported: Bool { !Device.isMac && AVPictureInPictureController.isPictureInPictureSupported() }

    /// Whether frames are worth making: the phone can do it and Settings allows it.
    var wanted: Bool { Self.supported && BrowserPiP.isOn(BrowserPiP.outsideKey) }

    override init() {
        super.init()
        view.display.videoGravity = .resizeAspectFill
        // A clock for the layer, running at the wall's pace: frames are stamped with the time they arrive.
        var clock: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &clock)
        if let clock {
            CMTimebaseSetTime(clock, time: CMClockGetTime(CMClockGetHostTimeClock()))
            CMTimebaseSetRate(clock, rate: 1)
            view.display.controlTimebase = clock
        }
    }

    /// Ready to go on outside the app, while the small picture is up.
    func prepare() {
        guard wanted else { return retire() }
        if controller == nil {
            let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: view.display, playbackDelegate: self)
            let made = AVPictureInPictureController(contentSource: source)
            made.delegate = self
            // A page has nothing to skip through.
            made.requiresLinearPlayback = true
            controller = made
        }
        // Leaving Hermit carries the picture out with it, except with the app lock on: a locked app shows
        // nothing of a page until it's opened, so there it takes the picture's own button.
        controller?.canStartPictureInPictureAutomaticallyFromInline = !UserDefaults.standard.bool(forKey: "appLock")
        // The system only floats a picture for an app set to play. Mixed in, so music elsewhere carries on, and
        // left alone when a call or a recap has the sound.
        let audio = AVAudioSession.sharedInstance()
        if audio.category != .playback, audio.category != .playAndRecord {
            try? audio.setCategory(.playback, mode: .moviePlayback, options: .mixWithOthers)
            changedAudio = true
        }
    }

    /// The small picture has gone: nothing is left set up for it.
    func retire() {
        if isActive { controller?.stopPictureInPicture() }
        controller = nil
        last = nil
        view.display.sampleBufferRenderer.flush(removingDisplayedImage: true)
        let audio = AVAudioSession.sharedInstance()
        if changedAudio, audio.category == .playback, audio.categoryOptions.contains(.mixWithOthers) {
            try? audio.setCategory(.soloAmbient)
        }
        changedAudio = false
    }

    func show(_ frame: CMSampleBuffer) {
        last = frame
        let renderer = view.display.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(frame)
    }

    func start() {
        prepare()
        if let last { show(last) }
        controller?.startPictureInPicture()
    }
}

extension BrowserVideo: @preconcurrency AVPictureInPictureControllerDelegate {
    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        isActive = true
        restoring = false
        changed?()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        restoring = true
        completionHandler(true)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        isActive = false
        // Closed with its own ✕, away from Hermit: the small picture goes too, rather than waiting in the app.
        if !restoring { BrowserPiP.shared.close(byHand: true) }
        restoring = false
        changed?()
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        isActive = false
        changed?()
    }
}

extension BrowserVideo: @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {}

    /// Live, with no start or end, so the system shows no scrubber.
    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { false }

    func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        // A still page sends nothing new, and the floating picture starts empty without its last frame again.
        if let last { show(last) }
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

/// The small picture itself: the page, the site under it, and two quiet buttons.
final class BrowserTileView: UIView {
    let picture = UIImageView()
    private let clip = UIView()
    /// The site, on a dark pill like the buttons. (A black gradient under it drew as white on iOS 26.)
    private let plate = UIView()
    private let label = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var face: UIHostingController<BotFace>?
    private var faced: String?
    let closeButton = BrowserTileView.button("xmark", "Close the browser picture")
    let outButton = BrowserTileView.button("pip.enter", "Keep it up outside Hermit")

    var caption = "" {
        didSet {
            guard caption != oldValue else { return }
            label.text = caption
            plate.isHidden = caption.isEmpty && face == nil
            setNeedsLayout()
            picture.accessibilityLabel = switch BrowserPiP.shared.tab {
            case BrowserTile.macScreen: "The \(caption)'s screen"
            case BrowserTile.androidPhone: "The Android phone's screen"
            default: "Bot browser, \(caption)"
            }
        }
    }

    init(video: UIView) {
        super.init(frame: .zero)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 8)
        clip.layer.cornerRadius = 16
        clip.layer.cornerCurve = .continuous
        clip.layer.masksToBounds = true
        clip.layer.borderWidth = 0.5
        clip.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        clip.backgroundColor = .black
        addSubview(clip)
        clip.addSubview(video)
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.isAccessibilityElement = true
        picture.accessibilityTraits = .button
        picture.accessibilityLabel = "Bot browser"
        picture.accessibilityHint = "Opens the page"
        clip.addSubview(picture)
        plate.backgroundColor = UIColor(red: 0, green: 0, blue: 0, alpha: 0.55)
        plate.layer.cornerRadius = 9
        plate.layer.cornerCurve = .continuous
        plate.isHidden = true
        clip.addSubview(plate)
        label.font = .systemFont(ofSize: 10, weight: .semibold)
        label.textColor = .white
        label.lineBreakMode = .byTruncatingMiddle
        label.isAccessibilityElement = false
        clip.addSubview(label)
        spinner.color = .white
        spinner.startAnimating()
        clip.addSubview(spinner)
        clip.addSubview(closeButton)
        clip.addSubview(outButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The face of the bot on this page, beside the site.
    func show(bot: Bot?) {
        guard bot?.profile != faced else { return }
        faced = bot?.profile
        face?.view.removeFromSuperview()
        face = nil
        if let bot {
            let host = UIHostingController(rootView: BotFace(bot: bot, size: 14))
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            clip.addSubview(host.view)
            face = host
            picture.accessibilityValue = "\(bot.name) is on this page"
        } else {
            picture.accessibilityValue = nil
        }
        plate.isHidden = caption.isEmpty && face == nil
        setNeedsLayout()
    }

    func show(_ image: UIImage) {
        picture.image = image
        spinner.stopAnimating()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        clip.frame = bounds
        clip.subviews.first?.frame = bounds
        picture.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: 16).cgPath
        let lead: CGFloat = face == nil ? 8 : 24
        let width = min(bounds.width - 24 - lead, ceil(label.intrinsicContentSize.width))
        plate.frame = CGRect(x: 8, y: bounds.height - 26, width: lead + width + 8, height: 18)
        label.frame = CGRect(x: plate.frame.minX + lead, y: plate.frame.minY, width: width, height: 18)
        face?.view.frame = CGRect(x: plate.frame.minX + 5, y: plate.frame.minY + 2, width: 14, height: 14)
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        closeButton.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
        outButton.frame = CGRect(x: bounds.width - 40, y: 0, width: 40, height: 40)
    }

    /// A small dark disc with a glyph, in a 40-point square so it's easy to hit.
    private static func button(_ symbol: String, _ label: String) -> UIButton {
        var look = UIButton.Configuration.plain()
        look.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .heavy))
        look.baseForegroundColor = .white
        look.background.backgroundColor = UIColor(red: 0, green: 0, blue: 0, alpha: 0.55)
        look.background.cornerRadius = 11
        look.background.backgroundInsets = NSDirectionalEdgeInsets(top: 9, leading: 9, bottom: 9, trailing: 9)
        let button = UIButton(configuration: look)
        button.accessibilityLabel = label
        return button
    }
}

/// Holds the small picture in its window: where it sits, how it's dragged between corners, and the live view
/// it opens.
@MainActor
final class BrowserTileController: UIViewController {
    let video = BrowserVideo()
    private(set) lazy var tile = BrowserTileView(video: video.view)
    private var corner = BrowserTile.Corner(rawValue: UserDefaults.standard.string(forKey: "botBrowser.tileCorner") ?? "") ?? .topTrailing
    private var pictureSize: CGSize = .zero
    private var keyboard: CGFloat = 0
    private var dragging = false
    private var up = false
    #if DEBUG
    private var startedOut = false
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        tile.isHidden = true
        view.addSubview(tile)
        tile.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged)))
        tile.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        tile.closeButton.addAction(UIAction { _ in Haptics.tap(); BrowserPiP.shared.close(byHand: true) }, for: .touchUpInside)
        tile.outButton.addAction(UIAction { [weak self] _ in Haptics.tap(); self?.video.start() }, for: .touchUpInside)
        video.changed = { [weak self] in self?.videoChanged() }
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardMoved),
                                               name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
    }

    // MARK: Coming and going

    func appear() {
        loadViewIfNeeded()
        tile.outButton.isHidden = !video.wanted
        video.prepare()
        guard !up else { return }
        tile.caption = ""
        tile.show(bot: nil)
        up = true
        pictureSize = .zero
        tile.picture.image = nil
        tile.isHidden = false
        settle(animated: false)
        tile.alpha = 0
        tile.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0) {
            self.tile.alpha = 1
            self.tile.transform = .identity
        }
    }

    func disappear(then done: @escaping () -> Void) {
        guard up else { return done() }
        up = false
        video.retire()
        UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            self.tile.alpha = 0
            self.tile.transform = CGAffineTransform(scaleX: 0.8, y: 0.8)
        } completion: { _ in
            // Shown again before this finished: leave it up.
            if !self.up {
                self.tile.isHidden = true
                self.tile.transform = .identity
            }
            done()
        }
    }

    func show(_ picture: BrowserPicture) {
        tile.show(picture.image)
        if let frame = picture.frame { video.show(frame) }
        #if DEBUG
        // HERMES_BROWSER_PIP=out floats the picture as soon as there is one, to check it where nothing can press
        // its button (the Mac app under test).
        if ProcessInfo.processInfo.environment["HERMES_BROWSER_PIP"] == "out", !startedOut, picture.frame != nil {
            startedOut = true
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.video.start()
            }
        }
        #endif
        if picture.image.size != pictureSize {
            let first = pictureSize == .zero
            pictureSize = picture.image.size
            if !dragging { settle(animated: !first) }
        }
    }

    /// While the picture floats outside the app, the one in it steps back; it's still what the system returns to.
    private func videoChanged() {
        UIView.animate(withDuration: 0.2) { self.tile.alpha = self.video.isActive ? 0 : 1 }
    }

    // MARK: Where it sits

    /// The corner it sits in now. With the keyboard up, a bottom corner would put it on the composer, whose
    /// height changes as you type, so it waits in the top corner of the same side.
    private var seat: BrowserTile.Corner {
        guard keyboard > 0, !corner.isTop else { return corner }
        return corner.isLeading ? .topLeading : .topTrailing
    }

    /// The room the picture has: inside the safe area, under the top bar, above the composer or the keyboard.
    private var area: CGRect {
        let safe = view.safeAreaInsets
        let bottom = max(safe.bottom + 76, keyboard + 12)
        return view.bounds.inset(by: UIEdgeInsets(top: safe.top + 56, left: safe.left + 12, bottom: bottom, right: safe.right + 12))
    }

    private func settle(animated: Bool, velocity: CGFloat = 0) {
        let size = BrowserTile.size(picture: pictureSize, in: view.bounds.size)
        let frame = CGRect(origin: BrowserTile.origin(seat, size: size, in: area), size: size)
        guard animated else {
            tile.bounds.size = size
            tile.center = CGPoint(x: frame.midX, y: frame.midY)
            return
        }
        UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: velocity,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.tile.bounds.size = size
            self.tile.center = CGPoint(x: frame.midX, y: frame.midY)
            self.tile.layoutIfNeeded()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if up, !dragging { settle(animated: false) }
    }

    @objc private func keyboardMoved(_ note: Notification) {
        guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let inWindow = view.convert(end, from: nil)
        keyboard = max(0, view.bounds.maxY - inWindow.minY)
        if up, !dragging { settle(animated: true) }
    }

    @objc private func dragged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            dragging = true
        case .changed:
            let moved = pan.translation(in: view)
            tile.center = CGPoint(x: tile.center.x + moved.x, y: tile.center.y + moved.y)
            pan.setTranslation(.zero, in: view)
        case .ended, .cancelled, .failed:
            dragging = false
            let speed = pan.velocity(in: view)
            let landed = BrowserTile.corner(from: tile.center, velocity: speed, in: area)
            if landed != corner {
                corner = landed
                UserDefaults.standard.set(landed.rawValue, forKey: "botBrowser.tileCorner")
            }
            let size = BrowserTile.size(picture: pictureSize, in: view.bounds.size)
            let target = BrowserTile.origin(seat, size: size, in: area)
            let distance = max(1, hypot(target.x + size.width / 2 - tile.center.x, target.y + size.height / 2 - tile.center.y))
            settle(animated: true, velocity: min(12, hypot(speed.x, speed.y) / distance))
        default:
            break
        }
    }

    @objc private func tapped() {
        Haptics.tap()
        BrowserPiP.shared.expand()
    }

    // MARK: The live view

    func open(tab: String) {
        guard presentedViewController == nil else { return }
        let view = switch tab {
        case BrowserTile.macScreen: AnyView(MacScreenView())
        case BrowserTile.androidPhone: AnyView(AndroidPhoneView())
        default: AnyView(BotBrowserView(preferredTab: tab))
        }
        let page = BrowserLiveHost(rootView: AnyView(NavigationStack { view }
            .environment(AppStore.shared).environment(\.openURL, AppLinks.action).tint(Theme.primary)))
        page.modalPresentationStyle = .fullScreen
        page.modalTransitionStyle = .crossDissolve
        present(page, animated: true)
    }
}

/// The live view opened from the small picture, which tells it when it has gone.
private final class BrowserLiveHost: UIHostingController<AnyView> {
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { BrowserPiP.shared.liveViewGone() }
    }
}
