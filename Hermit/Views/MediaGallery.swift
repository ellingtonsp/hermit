import SwiftUI
import UIKit

/// One picture a bot sent: a plain fill until it arrives, then the picture, and a line with its name if
/// it can't be had. Used by the finished message's grid and, wrapped, by the streaming one.
final class MediaTileView: UIView {
    private(set) var ref: MediaRef
    private let picture = UIImageView()
    private let note = UILabel()
    private let badge = UILabel()
    private var loading: Task<Void, Never>?
    /// How many more pictures the message has than there are tiles, written over the last one.
    private let more: Int
    /// One of several, so its tile is a fixed shape that the picture may not share.
    private let inGrid: Bool

    init(ref: MediaRef, more: Int = 0, inGrid: Bool = false) {
        self.ref = ref
        self.more = more
        self.inGrid = inGrid
        super.init(frame: .zero)
        backgroundColor = UIColor(Theme.codeFill)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        layer.borderWidth = 1 / UIScreen.main.scale
        layer.borderColor = UIColor(Theme.hairline).cgColor
        clipsToBounds = true
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        addSubview(picture)
        note.font = .systemFont(ofSize: 14)
        note.textColor = .secondaryLabel
        note.lineBreakMode = .byTruncatingMiddle
        note.isHidden = true
        addSubview(note)
        badge.font = .systemFont(ofSize: more > 0 ? 20 : 11, weight: .semibold)
        badge.textColor = .white
        badge.textAlignment = .center
        badge.backgroundColor = UIColor.black.withAlphaComponent(more > 0 ? 0.45 : 0.55)
        badge.isHidden = more == 0
        badge.text = more > 0 ? "+\(more)" : "GIF"
        badge.layer.cornerCurve = .continuous
        badge.clipsToBounds = true
        addSubview(badge)
        isAccessibilityElement = true
        accessibilityTraits = [.image, .button]
        accessibilityLabel = ref.item.alt.isEmpty ? ref.item.name : ref.item.alt
        accessibilityHint = "Opens the picture"
        NotificationCenter.default.addObserver(self, selector: #selector(siteAllowed(_:)), name: PictureGate.allowed, object: nil)
        load()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit { loading?.cancel() }

    /// The tile showing a picture, somewhere under a view and on screen, for the viewer to open out of and
    /// close back into. Found by looking, so no screen that draws pictures has to hand its tiles over.
    static func showing(_ ref: MediaRef, under root: UIView?) -> MediaTileView? {
        guard let root, !root.isHidden else { return nil }
        if let tile = root as? MediaTileView {
            guard tile.ref == ref, tile.picture.image != nil, let window = tile.window else { return nil }
            return window.bounds.intersects(tile.convert(tile.bounds, to: nil)) ? tile : nil
        }
        for view in root.subviews {
            if let found = showing(ref, under: view) { return found }
        }
        return nil
    }

    /// Where the viewer's picture starts from and ends at.
    var origin: MediaViewerController.Origin {
        MediaViewerController.Origin(frame: convert(bounds, to: nil), image: picture.image, radius: layer.cornerRadius,
                                     fills: picture.contentMode == .scaleAspectFill) { [weak self] hidden in
            self?.alpha = hidden ? 0 : 1
        }
    }

    func show(_ ref: MediaRef) {
        guard ref != self.ref else { return }
        self.ref = ref
        loading?.cancel()
        picture.image = nil
        note.isHidden = true
        load()
    }

    private func load() {
        if let known = MediaStore.shared.cached(ref) { return fill(known, fades: false) }
        let state = MediaSizes.shared.state(ref.id)
        if state == .held { return showHeld() }
        if state == .unavailable { showUnavailable() }
        let ref = ref
        loading = Task { [weak self] in
            let found = await MediaStore.shared.picture(for: ref)
            guard !Task.isCancelled, let self, self.ref == ref else { return }
            if let found {
                self.fill(found, fades: true)
            } else if MediaSizes.shared.state(ref.id) == .unavailable {
                self.showUnavailable()
            }
        }
    }

    /// The note stays until the picture is here, so a tap never leaves an empty box.
    @objc private func siteAllowed(_ note: Notification) {
        guard picture.image == nil, case .remote(let url) = ref.item.source, note.object as? String == PictureGate.site(url) else { return }
        load()
    }

    private func showHeld() {
        guard case .remote(let url) = ref.item.source else { return }
        note.numberOfLines = 3
        note.lineBreakMode = .byTruncatingTail
        note.text = "Tap to load picture from \(PictureGate.site(url))"
        note.isHidden = false
        accessibilityLabel = "Picture from \(PictureGate.site(url)), not loaded"
        accessibilityHint = "Loads the picture"
    }

    private func fill(_ found: MediaStore.Picture, fades: Bool) {
        note.isHidden = true
        accessibilityLabel = ref.item.alt.isEmpty ? ref.item.name : ref.item.alt
        accessibilityHint = "Opens the picture"
        picture.image = found.image
        setNeedsLayout()
        if more == 0 { badge.isHidden = !found.isStillOfGIF }
        guard fades else { return }
        picture.alpha = 0
        UIView.animate(withDuration: 0.2) { self.picture.alpha = 1 }
    }

    /// Outside the bot's folder, gone, or not a picture. The name stays, and a tap says why.
    private func showUnavailable() {
        let symbol = NSTextAttachment(image: UIImage(systemName: "photo", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13))?
            .withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal) ?? UIImage())
        let text = NSMutableAttributedString(attachment: symbol)
        text.append(NSAttributedString(string: "  \(ref.item.name) can't be shown"))
        note.attributedText = text
        note.isHidden = false
        accessibilityLabel = "\(ref.item.name) can't be shown"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = bounds
        // A logo or a long page in a square tile would be cropped to a sliver of itself, so it's shown whole.
        if inGrid, let size = picture.image?.size, size.height > 0, bounds.height > 0 {
            let off = (size.width / size.height) / (bounds.width / bounds.height)
            picture.contentMode = max(off, 1 / off) > 2 ? .scaleAspectFit : .scaleAspectFill
        }
        note.frame = bounds.insetBy(dx: 12, dy: 0)
        if more > 0 {
            badge.frame = bounds
            badge.layer.cornerRadius = 0
        } else {
            badge.frame = CGRect(x: 8, y: bounds.height - 28, width: 34, height: 20)
            badge.layer.cornerRadius = 6
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        layer.borderColor = UIColor(Theme.hairline).cgColor
    }
}

/// A finished message's pictures, placed where `MediaLayout` said when the row was measured.
final class MediaGalleryView: UIView {
    /// Every picture in this part of the message, including the ones behind the last tile's "+3".
    let refs: [MediaRef]
    private let frames: MediaLayout.Frames
    private let tiles: [MediaTileView]

    init(refs: [MediaRef], frames: MediaLayout.Frames) {
        self.refs = refs
        self.frames = frames
        let shown = Array(refs.prefix(frames.tiles.count))
        tiles = shown.enumerated().map { index, ref in
            MediaTileView(ref: ref, more: index == shown.count - 1 ? frames.hidden : 0, inGrid: refs.count > 1)
        }
        super.init(frame: .zero)
        tiles.forEach(addSubview)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Which picture is under a touch, if one is.
    func index(at point: CGPoint) -> Int? {
        tiles.firstIndex { $0.frame.contains(point) }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (tile, frame) in zip(tiles, frames.tiles) { tile.frame = frame }
    }
}

/// A message's pictures wherever bot text is drawn by SwiftUI: the streaming reply, a folded one, and
/// other screens. The same tiles and the same layout as a finished message, so nothing moves when a
/// streamed reply becomes a finished one.
struct MediaGallery: View {
    let items: [MessageMedia.Item]
    @Environment(\.fileBot) private var bot
    /// Bumped when one of these pictures' shapes is learned, which is what the layout goes by.
    @State private var arrived = 0
    /// The picture this has stopped waiting for, and shows a guessed shape for.
    @State private var waitedFor: String?

    /// How long one picture never seen before is given to arrive before it gets a guessed shape.
    private static var patience: Duration { .seconds(1.5) }

    var body: some View {
        // Read here so a picture's arrival redraws this whichever branch is showing.
        let _ = arrived
        let refs = items.map { MediaRef(item: $0, owner: bot?.profile ?? "") }
        let states = refs.map { MediaSizes.shared.state($0.id) }
        let shown = Array(refs.prefix(states.count == 1 ? 1 : MediaLayout.most))
        Group {
            if refs.count == 1, states[0] == .unknown, waitedFor != refs[0].id {
                // A reply that is still arriving grows once, by the picture's real shape. Holding a guessed
                // shape first made the bubble jump taller and then settle back as the picture landed.
                Color.clear.frame(height: 0)
                    .task(id: refs[0].id) {
                        let ref = refs[0]
                        MediaStore.shared.prepare([ref])
                        try? await Task.sleep(for: Self.patience)
                        if !Task.isCancelled { waitedFor = ref.id }
                    }
            } else {
                MediaGrid(states: states, arrived: arrived) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { index, ref in
                        let more = index == shown.count - 1 ? refs.count - shown.count : 0
                        MediaTile(ref: ref, more: more, inGrid: refs.count > 1)
                            .id("\(ref.id)|\(more)|\(refs.count > 1)")
                            .onTapGesture { FilePresenter.show(refs, at: index, bot: bot) }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: MediaSizes.changed)) { note in
            if let id = note.object as? String, refs.contains(where: { $0.id == id }) { arrived += 1 }
        }
    }
}

private struct MediaGrid: Layout {
    let states: [MediaLayout.State]
    let arrived: Int

    private func frames(_ proposal: ProposedViewSize) -> MediaLayout.Frames {
        MediaLayout.frames(states, width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 300)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        frames(proposal).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = MediaLayout.frames(states, width: bounds.width)
        for (view, tile) in zip(subviews, frames.tiles) {
            view.place(at: CGPoint(x: bounds.minX + tile.minX, y: bounds.minY + tile.minY), proposal: ProposedViewSize(tile.size))
        }
    }
}

private struct MediaTile: UIViewRepresentable {
    let ref: MediaRef
    let more: Int
    let inGrid: Bool

    func makeUIView(context: Context) -> MediaTileView { MediaTileView(ref: ref, more: more, inGrid: inGrid) }

    func updateUIView(_ view: MediaTileView, context: Context) { view.show(ref) }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MediaTileView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
