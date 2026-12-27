import UIKit

/// A text message, drawn natively from sizes worked out in advance. Nothing here resizes itself.
final class MessageCell: UICollectionViewCell, UIContextMenuInteractionDelegate, UIGestureRecognizerDelegate {
    struct Palette {
        let fill: UIColor
        let text: UIColor
    }

    struct Actions {
        let reply: (String) -> Void
        let select: (String) -> Void
        let changePending: (String, BusySend) -> Void
        let removePending: (String) -> Void
        /// Whether a waiting message is one that failed to send, and how to send it again.
        let isNotSent: (String) -> Bool
        let sendAgain: () -> Void
        let canSteer: Bool
        let edit: (String) -> Void
        let read: (String) -> Void
        let open: (URL) -> Void
        /// One of the message's pictures was tapped: all of them, and which.
        let openMedia: ([MediaRef], Int) -> Void
    }

    private let bubble = UIView()
    private let replyIcon = UIImageView(image: UIImage(systemName: "arrowshape.turn.up.left.fill"))
    private var textViews: [MessageTextView] = []
    private var blocks: [UIView] = []
    private var rendered: MessageRendering.Rendered?
    private var isUser = false
    private var text = ""
    /// Worked out only when you reply. Hiding a message's agent-only lines runs a regex on every line,
    /// which is too much to do for every message that scrolls into view.
    private var replyText: String { isUser ? ChatModel.split(text).text : MessageMedia.plain(text) }
    private var actions: Actions?
    private var armed = false
    private var lineID = ""
    private var isPending = false

    private static let reach: CGFloat = 72
    private static let trigger: CGFloat = 52

    override init(frame: CGRect) {
        super.init(frame: .zero)
        bubble.layer.cornerCurve = .continuous
        replyIcon.tintColor = .secondaryLabel
        replyIcon.contentMode = .center
        replyIcon.alpha = 0
        contentView.addSubview(replyIcon)
        contentView.addSubview(bubble)
        bubble.addInteraction(UIContextMenuInteraction(delegate: self))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        bubble.addGestureRecognizer(tap)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self
        bubble.addGestureRecognizer(pan)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        attributes
    }

    func configure(_ rendered: MessageRendering.Rendered, isUser: Bool, line: ChatLine, isPending: Bool, palette: Palette, actions: Actions) {
        lineID = line.id
        self.isPending = isPending
        bubble.alpha = isPending ? 0.55 : 1
        self.rendered = rendered
        self.isUser = isUser
        self.actions = actions
        switch line.kind {
        case .user(let value), .assistant(let value):
            text = value
        default:
            text = ""
        }
        bubble.backgroundColor = palette.fill
        bubble.layer.cornerRadius = isUser ? 22 : 24
        bubble.transform = .identity
        replyIcon.alpha = 0
        armed = false
        blocks.forEach { $0.removeFromSuperview() }
        blocks = []
        var used = 0
        for (index, (segment, layout)) in zip(rendered.segments, rendered.layouts).enumerated() {
            switch segment {
            case .media(let refs):
                let view = MediaGalleryView(refs: refs, frames: rendered.media[index] ?? .none)
                bubble.addSubview(view)
                blocks.append(view)
            case .text:
                guard let layout else { continue }
                if used == textViews.count { textViews.append(MessageTextView()) }
                let view = textViews[used]
                used += 1
                Self.fillIcons(in: layout.storage)
                view.set(layout)
                bubble.addSubview(view)
                blocks.append(view)
            case .code(let code):
                let view = CodeBlockView(code: code)
                bubble.addSubview(view)
                blocks.append(view)
            case .table(let header, let rows, _):
                let view = TableBlockView(header: header, rows: rows)
                bubble.addSubview(view)
                blocks.append(view)
            }
        }
        textViews[used...].forEach { $0.removeFromSuperview() }
        setNeedsLayout()
    }

    private static func fillIcons(in text: NSAttributedString) {
        text.enumerateAttribute(MessageRendering.iconHost, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let host = value as? String,
                  let attachment = text.attribute(.attachment, at: range.location, effectiveRange: nil) as? NSTextAttachment else { return }
            AppIconCache.shared.load(host)
            // Until a site's icon arrives, its tile is a letter drawn afresh on every call, and a cell is
            // filled each time it scrolls into view. The letter already there is the same one.
            if attachment.image != nil, AppIconCache.shared.image(for: host) == nil { return }
            attachment.image = AppIconCache.shared.inlineTile(for: host)
        }
    }

    /// The icon is a fixed size, so this repaints and never moves anything.
    func refreshIcons() {
        for view in textViews where view.superview != nil {
            guard let layout = view.layout else { continue }
            Self.fillIcons(in: layout.storage)
            view.redraw()
        }
    }

    /// Paints the parts of long text that are near the screen. Called as the list scrolls.
    func showVisibleText() {
        let list = superview as? UIScrollView
        for view in textViews where view.superview != nil {
            view.show(list.map { view.convert($0.bounds, from: $0) })
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let rendered else { return }
        let x = isUser ? bounds.width - rendered.bubble.width : 0
        bubble.bounds = CGRect(origin: .zero, size: rendered.bubble)
        bubble.center = CGPoint(x: x + rendered.bubble.width / 2, y: rendered.bubble.height / 2)
        replyIcon.frame = CGRect(x: bounds.width - 36, y: (bounds.height - 32) / 2, width: 32, height: 32)
        var y = rendered.padding.top
        let width = rendered.bubble.width - rendered.padding.left - rendered.padding.right
        for (view, height) in zip(blocks, rendered.heights) {
            view.frame = CGRect(x: rendered.padding.left, y: y, width: width, height: height)
            y += height + MessageRendering.blockSpacing
        }
        showVisibleText()
    }

    // MARK: Links

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        // The viewer swipes through all of a message's pictures, wherever in it they sit.
        let galleries = blocks.compactMap { $0 as? MediaGalleryView }
        var before = 0
        for gallery in galleries {
            if let index = gallery.index(at: tap.location(in: gallery)) {
                return actions?.openMedia(galleries.flatMap(\.refs), before + index) ?? ()
            }
            before += gallery.refs.count
        }
        for view in textViews where view.superview === bubble {
            let point = tap.location(in: view)
            guard view.bounds.contains(point) else { continue }
            if let url = view.layout?.link(at: point) {
                actions?.open(url)
            } else if let code = view.layout?.code(at: point) {
                // As in Telegram: a tap on inline code copies it.
                UIPasteboard.general.string = code.text
                Haptics.tap()
                showCopied(over: view.convert(code.box, to: bubble))
            }
            return
        }
    }

    /// A small "Copied" just above what was copied, gone a moment later.
    private func showCopied(over box: CGRect) {
        let note = UILabel()
        note.text = "Copied"
        note.font = .systemFont(ofSize: 13, weight: .semibold)
        note.textColor = .systemBackground
        note.backgroundColor = .label
        note.textAlignment = .center
        note.layer.cornerRadius = 11
        note.layer.cornerCurve = .continuous
        note.clipsToBounds = true
        let size = CGSize(width: note.intrinsicContentSize.width + 20, height: 22)
        let x = min(max(box.midX - size.width / 2, 4), bubble.bounds.width - size.width - 4)
        note.frame = CGRect(origin: CGPoint(x: x, y: box.minY - size.height - 4), size: size)
        note.alpha = 0
        note.transform = CGAffineTransform(translationX: 0, y: 4)
        bubble.addSubview(note)
        note.accessibilityLabel = "Copied"
        UIAccessibility.post(notification: .announcement, argument: "Copied")
        UIView.animate(springDuration: 0.25, bounce: 0.2) {
            note.alpha = 1
            note.transform = .identity
        } completion: { _ in
            UIView.animate(withDuration: 0.25, delay: 1.0, options: []) { note.alpha = 0 } completion: { _ in note.removeFromSuperview() }
        }
    }

    // MARK: Swipe to reply

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        let travel = pan.translation(in: self)
        guard travel.x < 0, abs(travel.x) > abs(travel.y) * 1.6 else { return false }
        // A code block or table scrolls sideways first.
        return !blocks.contains { $0 is UIScrollView && $0.frame.contains(pan.location(in: bubble)) && Self.scrollsSideways($0) }
    }

    private static func scrollsSideways(_ view: UIView) -> Bool {
        guard let scroll = view as? UIScrollView else { return false }
        return scroll.contentSize.width > scroll.bounds.width + 1
    }

    /// Vertical scrolling waits for this to decide, so a leftward drag can't also move the list.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        (other.view as? UIScrollView)?.panGestureRecognizer === other && other.view is UICollectionView
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .changed:
            let offset = max(min(pan.translation(in: self).x, 0) * 0.65, -Self.reach)
            bubble.transform = CGAffineTransform(translationX: offset, y: 0)
            replyIcon.alpha = min(-offset / Self.trigger, 1)
            let nowArmed = -offset >= Self.trigger
            if nowArmed != armed {
                armed = nowArmed
                if nowArmed { Haptics.tap() }
            }
        case .ended, .cancelled, .failed:
            if pan.state == .ended, armed { actions?.reply(replyText) }
            armed = false
            UIView.animate(springDuration: 0.3, bounce: 0.25) {
                bubble.transform = .identity
                replyIcon.alpha = 0
            }
        default:
            break
        }
    }

    // MARK: Long press

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let actions else { return nil }
        let text = text, replyText = replyText, isUser = isUser, id = lineID
        // A bot's words without its picture tags, which are no use copied or read out.
        let words = isUser ? text : replyText
        if isPending, actions.isNotSent(id) {
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
                UIMenu(title: "Not sent", children: [
                    UIAction(title: "Send Again", image: UIImage(systemName: "arrow.clockwise")) { _ in actions.sendAgain() },
                    UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in Self.copyText(text) },
                    UIAction(title: "Remove", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in actions.removePending(id) },
                ])
            }
        }
        if isPending {
            return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
                var items: [UIMenuElement] = []
                if actions.canSteer {
                    items.append(UIAction(title: "Steer Now", image: UIImage(systemName: BusySend.steer.icon)) { _ in actions.changePending(id, .steer) })
                }
                items.append(UIAction(title: "Interrupt and Send", image: UIImage(systemName: BusySend.interrupt.icon)) { _ in actions.changePending(id, .interrupt) })
                items.append(UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in Self.copyText(text) })
                items.append(UIAction(title: "Remove from Queue", image: UIImage(systemName: "trash"), attributes: .destructive) { _ in actions.removePending(id) })
                return UIMenu(title: "Waiting to send", children: items)
            }
        }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            var items: [UIMenuElement] = [
                UIAction(title: "Copy", image: UIImage(systemName: "doc.on.doc")) { _ in Self.copyText(words) },
                UIAction(title: "Select Text", image: UIImage(systemName: "selection.pin.in.out")) { _ in actions.select(words) },
                UIAction(title: "Reply", image: UIImage(systemName: "arrowshape.turn.up.left")) { _ in actions.reply(replyText) },
                UIAction(title: "Share", image: UIImage(systemName: "square.and.arrow.up")) { _ in self?.share(words) },
            ]
            items.append(isUser
                ? UIAction(title: "Edit and Resend", image: UIImage(systemName: "pencil")) { _ in actions.edit(text) }
                : UIAction(title: "Read Aloud", image: UIImage(systemName: "speaker.wave.2")) { _ in actions.read(words) })
            return UIMenu(children: items)
        }
    }

    private static func copyText(_ text: String) {
        UIPasteboard.general.string = text
        Haptics.tap()
    }

    private func share(_ text: String) {
        var responder: UIResponder? = self
        while let next = responder?.next, !(next is UIViewController) { responder = next }
        guard let controller = responder?.next as? UIViewController else { return }
        let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = bubble
        controller.present(sheet, animated: true)
    }
}

/// Code that wraps to fit, with a one-tap copy button in a column of its own. It used to scroll sideways,
/// which left a long command running off the bubble with its end out of sight, and under the button.
final class CodeBlockView: UIView {
    private let label = UILabel()
    private let copyButton = UIButton(type: .system)
    private let code: String

    init(code: String) {
        self.code = code
        super.init(frame: .zero)
        backgroundColor = UIColor(Theme.codeFill)
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        label.textColor = UIColor(Theme.primary)
        label.numberOfLines = 0
        label.attributedText = MessageRendering.codeText(code)
        addSubview(label)
        copyButton.setImage(UIImage(systemName: "doc.on.doc"), for: .normal)
        copyButton.tintColor = UIColor(Theme.secondary)
        copyButton.accessibilityLabel = "Copy code"
        copyButton.addAction(UIAction { [weak self] _ in self?.copied() }, for: .touchUpInside)
        addSubview(copyButton)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func copied() {
        UIPasteboard.general.string = code
        Haptics.tap()
        UIAccessibility.post(notification: .announcement, argument: "Copied")
        show("checkmark", color: UIColor(Theme.primary))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.show("doc.on.doc", color: UIColor(Theme.secondary))
        }
    }

    private func show(_ symbol: String, color: UIColor) {
        UIView.transition(with: copyButton, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { [copyButton] in
            copyButton.setImage(UIImage(systemName: symbol), for: .normal)
            copyButton.tintColor = color
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let padding = MessageRendering.codePadding
        // The same width the bubble's height was worked out at.
        label.frame = CGRect(x: padding, y: padding, width: MessageRendering.codeWidth(in: bounds.width),
                             height: bounds.height - padding * 2)
        copyButton.frame = CGRect(x: bounds.width - 35, y: 5, width: 30, height: 30)
    }
}

/// A table that scrolls sideways when wide, so columns keep a readable width.
final class TableBlockView: UIScrollView {
    private let header: [NSAttributedString]
    private let rows: [[NSAttributedString]]
    private var labels: [[UILabel]] = []
    private var dividers: [UIView] = []

    init(header: [NSAttributedString], rows: [[NSAttributedString]]) {
        self.header = header
        self.rows = rows
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        backgroundColor = UIColor(Theme.codeFill)
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        for row in [header] + rows {
            labels.append(row.map { text in
                let label = UILabel()
                label.numberOfLines = 0
                label.attributedText = text
                addSubview(label)
                return label
            })
        }
        dividers = rows.map { _ in
            let view = UIView()
            view.backgroundColor = UIColor(Theme.hairline)
            addSubview(view)
            return view
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func cellSize(_ text: NSAttributedString) -> CGSize {
        let box = text.boundingRect(with: CGSize(width: MessageRendering.tableMaxColumn, height: .greatestFiniteMagnitude),
                                    options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return CGSize(width: ceil(box.width), height: ceil(box.height))
    }

    /// Column widths and row heights, measured once. The text never changes, and a scroll view lays
    /// itself out again on every frame of a sideways scroll, which measured every cell each time.
    private lazy var measured: (widths: [CGFloat], heights: [CGFloat]) = {
        let all = [header] + rows
        let sizes = all.map { row in row.map { cellSize($0) } }
        let widths = header.indices.map { column in sizes.map { $0.indices.contains(column) ? $0[column].width : 0 }.max() ?? 0 }
        return (widths, sizes.map { row in row.map(\.height).max() ?? 0 })
    }()

    override func layoutSubviews() {
        super.layoutSubviews()
        let (widths, heights) = measured
        let pad = MessageRendering.tablePadding, gap = MessageRendering.tableRowSpacing
        let total = widths.reduce(0, +) + CGFloat(max(0, widths.count - 1)) * 18
        var y = pad
        for index in labels.indices {
            if index > 0 {
                y += gap
                dividers[index - 1].frame = CGRect(x: pad, y: y, width: total, height: 1)
                y += 1 + gap
            }
            var x = pad
            let height = heights[index]
            for (column, label) in labels[index].enumerated() {
                label.frame = CGRect(x: x, y: y, width: widths[column], height: height)
                x += widths[column] + 18
            }
            y += height
        }
        contentSize = CGSize(width: total + pad * 2, height: bounds.height)
    }
}
