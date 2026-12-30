import SwiftUI
import UIKit

/// Lets the chat screen move the transcript.
@MainActor
final class TranscriptScroller {
    fileprivate var toBottom: ((Bool) -> Void)?
    fileprivate var toLine: ((String) -> Void)?

    func scrollToBottom(animated: Bool = false) { toBottom?(animated) }
    func scroll(to line: String) { toLine?(line) }
}

/// The messages, in a recycling list: only what's on screen is built, however long the chat is.
/// A SwiftUI lazy stack estimated heights badly enough to leave chats blank, and a plain stack had to
/// build every message up front.
struct ChatTranscript<Top: View, Row: View, Live: View>: UIViewRepresentable {
    let lines: [ChatLine]
    /// How many of the last lines sit under the live row: messages the bot hasn't read yet.
    var belowLive = 0
    /// Changes when the content above the messages does.
    let topKey: AnyHashable
    let insets: UIEdgeInsets
    let scroller: TranscriptScroller
    let onFollowing: (Bool) -> Void
    /// True while a field inside a row, such as a mail card's, has the keyboard.
    var onRowEditing: (Bool) -> Void = { _ in }
    /// Rows holding something you're typing get a cell of their own, so scrolling away can't lose it.
    let keepsState: (ChatLine) -> Bool
    /// Whether the row under the messages is empty right now.
    let liveIsBare: () -> Bool
    /// Whether it holds no reply, though it may have a line saying what the bot is doing.
    let liveIsShort: () -> Bool
    /// Messages still waiting for the bot.
    let pending: Set<String>
    /// The bot's profile, which says whose folder a picture named in a message is in.
    var owner = ""
    let width: CGFloat
    let textSize: CGFloat
    let userStyle: MessageCell.Palette
    let botStyle: MessageCell.Palette
    let actions: MessageCell.Actions
    @ViewBuilder let top: () -> Top
    @ViewBuilder let row: (ChatLine) -> Row
    /// Watches the chat itself, so streaming text updates this one row and nothing else.
    @ViewBuilder let live: () -> Live

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PinnedCollectionView {
        let layout = TranscriptLayout()
        let view = PinnedCollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.contentInsetAdjustmentBehavior = .never
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.allowsSelection = false
        view.selfSizingInvalidation = .enabled
        view.delegate = context.coordinator
        context.coordinator.attach(view)
        ScrollMeter.shared.open()
        return view
    }

    static func dismantleUIView(_ view: PinnedCollectionView, coordinator: Coordinator) {
        ScrollMeter.shared.stop()
        coordinator.detach()
    }

    func updateUIView(_ view: PinnedCollectionView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(view)
    }

    enum Item: Hashable, Sendable {
        case top
        case line(String)
        case live
    }

    @MainActor
    final class Coordinator: NSObject, UICollectionViewDelegate {
        var parent: ChatTranscript
        private var dataSource: UICollectionViewDiffableDataSource<Int, Item>?
        private weak var view: PinnedCollectionView?
        private var byID: [String: ChatLine] = [:]
        private var topKey: AnyHashable?
        /// The rows as last given, to tell an update that changes nothing from one that does.
        private var shownLines: [ChatLine]?
        private var shownBelow = 0
        private var ownCells = Set<String>()
        private var following = true
        /// Until when a jump to a message is moving the list, so passing near the end doesn't count as reaching it.
        private var seekingUntil: CFTimeInterval = 0
        /// When the rows last changed, as opposed to one of them growing.
        private var rowsChanged: CFTimeInterval = 0
        private var arrivalIDs = Set<String>()
        private var arrivalUntil: CFTimeInterval = 0
        private var lastHeight: CGFloat = 0
        private var lastViewport: CGFloat = 0
        private var measuring = 0
        private var shownPending = Set<String>()
        private var measuredWidth: CGFloat = 0
        private var iconObserver: NSObjectProtocol?
        private var mediaObserver: NSObjectProtocol?
        /// Which rows hold each picture, so the right ones are measured again when its shape arrives.
        private var mediaRows: [String: Set<String>] = [:]
        private var editObservers: [NSObjectProtocol] = []
        /// A field in one of the rows that has the keyboard, such as a mail card's To or its body.
        private weak var editingField: UIView?

        init(_ parent: ChatTranscript) { self.parent = parent }

        /// Every chat opened added one of these, and none were ever taken away.
        func detach() {
            view?.motion.stop()
            if let iconObserver { NotificationCenter.default.removeObserver(iconObserver) }
            iconObserver = nil
            if let mediaObserver { NotificationCenter.default.removeObserver(mediaObserver) }
            mediaObserver = nil
            editObservers.forEach(NotificationCenter.default.removeObserver)
            editObservers = []
        }

        /// Notices a field inside a row taking or giving up the keyboard. The composer isn't in this list,
        /// so its own field never counts.
        private func watchEditing() {
            let began = [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification]
            let ended = [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification]
            for name in began + ended {
                let starts = began.contains(name)
                editObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let field = note.object as? UIView
                    MainActor.assumeIsolated { self?.editing(field, starts: starts) }
                })
            }
        }

        private func editing(_ field: UIView?, starts: Bool) {
            guard let view, let field, field.isDescendant(of: view) else { return }
            if starts {
                let was = editingField != nil
                editingField = field
                if !was { parent.onRowEditing(true) }
                // Moving from one field to another with the keyboard already up changes no inset, so
                // nothing else would bring this one's card into view.
                DispatchQueue.main.async { [weak self] in self?.keepEditingInView() }
            } else if editingField === field {
                editingField = nil
                parent.onRowEditing(false)
            }
        }

        /// While a card's field has the keyboard, the card's bottom, where Send is, is kept above the
        /// keyboard, as long as the field being typed in stays in view under the header.
        private func keepEditingInView() {
            guard let view, let field = editingField, field.window != nil,
                  let cell = view.visibleCells.first(where: { field.isDescendant(of: $0) }) else { return }
            let insets = view.contentInset
            let height = view.bounds.height
            let row = cell.frame
            let typing = field.convert(field.bounds, to: view)
            let current = view.contentOffset.y
            var target = current
            // Low enough that the card ends above the keyboard...
            target = max(target, row.maxY + 8 - (height - insets.bottom))
            // ...but never so low that the field goes under the header. A long body is left to UIKit,
            // which keeps the caret in view as you type.
            if typing.height < (height - insets.top - insets.bottom) / 2 {
                target = min(target, typing.minY - insets.top - 12)
                target = max(target, typing.maxY + 12 - (height - insets.bottom))
            }
            let end = max(-insets.top, view.contentSize.height + insets.bottom - height)
            target = min(max(target, -insets.top), end)
            guard abs(target - current) > 0.5 else { return }
            view.setContentOffset(CGPoint(x: 0, y: target), animated: true)
        }

        func attach(_ view: PinnedCollectionView) {
            self.view = view
            view.afterLayout = { [weak self] in self?.layoutChanged() }
            (view.collectionViewLayout as? TranscriptLayout)?.liveIsBare = { [weak self] in
                guard let self else { return false }
                // The next turn can start in the same step as the last one's reply arrives, so the row is never
                // empty, but what it reports in that step is still the streamed reply.
                return parent.liveIsBare() || (parent.liveIsShort() && CACurrentMediaTime() - rowsChanged < 0.3)
            }
            (view.collectionViewLayout as? TranscriptLayout)?.liveJumped = { [weak view] in view?.land() }
            view.register(MessageCell.self, forCellWithReuseIdentifier: "message")
            watchEditing()
            iconObserver = NotificationCenter.default.addObserver(forName: AppIconCache.iconArrived, object: nil, queue: .main) { [weak view] _ in
                MainActor.assumeIsolated {
                    view?.visibleCells.forEach { ($0 as? MessageCell)?.refreshIcons() }
                }
            }
            mediaObserver = NotificationCenter.default.addObserver(forName: MediaSizes.changed, object: nil, queue: .main) { [weak self] note in
                let id = note.object as? String
                MainActor.assumeIsolated { if let id { self?.mediaArrived(id) } }
            }
            let shared = UICollectionView.CellRegistration<TranscriptCell, Item> { [weak self] cell, _, item in
                self?.configure(cell, item)
            }
            dataSource = UICollectionViewDiffableDataSource(collectionView: view) { [weak self] collection, path, item in
                if case .line(let id) = item, let self, let line = self.byID[id], let source = self.source(line) {
                    let cell = collection.dequeueReusableCell(withReuseIdentifier: "message", for: path) as! MessageCell
                    let rendered = self.rendered(source)
                    self.note(rendered.pictures, in: id)
                    cell.configure(rendered, isUser: source.isUser, line: line, isPending: self.parent.pending.contains(id),
                                   palette: source.isUser ? self.parent.userStyle : self.parent.botStyle,
                                   actions: self.parent.actions)
                    return cell
                }
                if case .line(let id) = item, let self, let line = self.byID[id], self.parent.keepsState(line) {
                    let reuse = "own-\(id)"
                    if self.ownCells.insert(id).inserted {
                        collection.register(TranscriptCell.self, forCellWithReuseIdentifier: reuse)
                    }
                    let cell = collection.dequeueReusableCell(withReuseIdentifier: reuse, for: path)
                    self.configure(cell, item)
                    return cell
                }
                return collection.dequeueConfiguredReusableCell(using: shared, for: path, item: item)
            }
            parent.scroller.toBottom = { [weak self] animated in
                self?.following = true
                self?.pin(animated: animated)
                self?.parent.onFollowing(true)
            }
            parent.scroller.toLine = { [weak self] id in self?.reveal(id) }
        }

        /// Plain messages are drawn natively. Anything with controls stays in SwiftUI.
        private func source(_ line: ChatLine) -> MessageRendering.Source? {
            guard !parent.keepsState(line) else { return nil }
            switch line.kind {
            case .user(let text): return .init(text: text, isUser: true)
            case .assistant(let text): return .init(text: text, isUser: false, owner: parent.owner)
            default: return nil
            }
        }

        private func note(_ pictures: [MediaRef], in line: String) {
            for picture in pictures { mediaRows[picture.id, default: []].insert(line) }
        }

        /// A picture's shape was learned, or it turned out not to be available. Its rows were measured with
        /// a guess, so they're measured again now. A row above the screen moves the scroll by the same
        /// amount, and the list stays at its end if it was there, so what's being read doesn't shift.
        private func mediaArrived(_ id: String) {
            guard let view, let layout = view.collectionViewLayout as? TranscriptLayout, let dataSource,
                  let rows = mediaRows[id], !rows.isEmpty else { return }
            var heights: [String: CGFloat] = [:]
            for row in rows {
                guard let line = byID[row], let source = source(line) else { continue }
                MessageRendering.forget(source, column: column, textSize: parent.textSize)
                heights[row] = rendered(source).bubble.height
            }
            guard layout.correct(heights, column: column) else { return }
            var snapshot = dataSource.snapshot()
            snapshot.reconfigureItems(heights.keys.map(Item.line).filter { snapshot.indexOfItem($0) != nil })
            dataSource.apply(snapshot, animatingDifferences: false)
        }

        private var column: CGFloat { TranscriptLayout.column(in: parent.width).width }

        private func rendered(_ source: MessageRendering.Source) -> MessageRendering.Rendered {
            MessageRendering.render(source, column: column, textSize: parent.textSize,
                                    primary: source.isUser ? parent.userStyle.text : parent.botStyle.text)
        }

        /// What's on screen first, and the rest of the history away from the main thread.
        private func measure(_ lines: [ChatLine], layout: TranscriptLayout) {
            let onScreen = 25
            MessageRendering.screen = .init(column: column, textSize: parent.textSize, user: parent.userStyle.text, bot: parent.botStyle.text)
            // Pictures are decoded to about the size this column draws them.
            MediaStore.maxPixel = column > 500 ? 1440 : 1024
            for line in lines.suffix(onScreen) {
                guard let source = source(line) else { continue }
                let rendered = rendered(source)
                note(rendered.pictures, in: line.id)
                layout.setHeight(rendered.bubble.height, key: line.id, column: column)
            }
            let rest = lines.dropLast(onScreen).compactMap { line in source(line).map { (line.id, $0) } }
            guard !rest.isEmpty else { return }
            measuring += 1
            let generation = measuring
            let column = column, textSize = parent.textSize, user = parent.userStyle.text, bot = parent.botStyle.text
            Task.detached(priority: .userInitiated) { [weak self] in
                let heights = rest.map { id, source in
                    let rendered = MessageRendering.render(source, column: column, textSize: textSize, primary: source.isUser ? user : bot)
                    return (id, rendered.bubble.height, rendered.pictures)
                }
                await self?.measured(heights, generation: generation, column: column)
            }
        }

        private func measured(_ heights: [(String, CGFloat, [MediaRef])], generation: Int, column: CGFloat) {
            guard generation == measuring, let view, let layout = view.collectionViewLayout as? TranscriptLayout else { return }
            for (id, height, pictures) in heights {
                layout.setHeight(height, key: id, column: column)
                note(pictures, in: id)
            }
            layout.invalidateLayout()
        }

        private func configure(_ cell: UICollectionViewCell, _ item: Item) {
            cell.backgroundConfiguration = .clear()
            switch item {
            case .top:
                cell.contentConfiguration = UIHostingConfiguration { parent.top().frame(minHeight: 1) }.margins(.all, 0)
            case .live:
                cell.contentConfiguration = UIHostingConfiguration { parent.live().frame(minHeight: 1) }.margins(.all, 0)
            case .line(let id):
                guard let line = byID[id] else { return }
                cell.contentConfiguration = UIHostingConfiguration { parent.row(line) }.margins(.all, 0)
            }
        }

        func update(_ view: PinnedCollectionView) {
            if view.contentInset != parent.insets {
                let rise = parent.insets.bottom - view.contentInset.bottom
                view.contentInset = parent.insets
                view.verticalScrollIndicatorInsets = parent.insets
                if following {
                    pin(animated: false)
                } else if rise != 0, !view.isTracking, !view.isDecelerating {
                    // Scrolled up, the keyboard used to rise over what you were reading. The messages now
                    // move with it, as they do at the end of the chat, and come back down when it goes.
                    let end = max(-view.contentInset.top, view.contentSize.height + view.contentInset.bottom - view.bounds.height)
                    let moved = min(end, max(-view.contentInset.top, view.contentOffset.y + rise))
                    view.setContentOffset(CGPoint(x: 0, y: moved), animated: false)
                }
                if editingField != nil { keepEditingInView() }
            }
            guard let dataSource else { return }
            // The chat screen's body runs on every keystroke and for much else that leaves the rows alone.
            // The same rows at the same width need none of what follows, which walked every row to find that out.
            let same = shownLines == parent.lines && topKey == parent.topKey && measuredWidth == parent.width
                && shownPending == parent.pending && shownBelow == parent.belowLive
            guard !same else { return }
            shownLines = parent.lines
            var lineIDs: [String] = []
            var fresh: [String: ChatLine] = [:]
            for line in parent.lines where fresh[line.id] == nil {
                fresh[line.id] = line
                lineIDs.append(line.id)
            }
            let current = dataSource.snapshot()
            let isFirst = current.numberOfItems == 0
            let topChanged = topKey != parent.topKey
            let previousIDs = current.itemIdentifiers.compactMap { item -> String? in
                if case .line(let id) = item { id } else { nil }
            }
            let above = lineIDs.dropLast(parent.belowLive), below = lineIDs.suffix(parent.belowLive)
            let previousAbove = previousIDs.dropLast(shownBelow)
            let order = lineIDs == previousIDs && shownBelow == parent.belowLive
            shownBelow = parent.belowLive
            // Only new messages at the end enter with motion. Opening a chat, loading older history,
            // changing an existing card, and reading away from the end must retain their position.
            let arriving = !isFirst && following && !view.isTracking && !view.isDecelerating
                && lineIDs.count > previousIDs.count && above.starts(with: previousAbove)
            if arriving {
                if CACurrentMediaTime() >= arrivalUntil { arrivalIDs.removeAll() }
                arrivalIDs.formUnion(Set(lineIDs).subtracting(previousIDs))
                arrivalUntil = CACurrentMediaTime() + 0.45
            }
            let changed = lineIDs.filter { byID[$0] != nil && byID[$0] != fresh[$0] }
            let widthChanged = measuredWidth != parent.width
            let pendingChanged = parent.pending.symmetricDifference(shownPending).filter { fresh[$0] != nil && byID[$0] != nil }
            shownPending = parent.pending
            guard isFirst || topChanged || !order || !changed.isEmpty || widthChanged || !pendingChanged.isEmpty else { return }
            measuredWidth = parent.width
            byID = fresh
            topKey = parent.topKey
            // A finished reply arrives as the streamed one goes, in one step, so the row that held the
            // streamed one gives up its height in that step too. The layout refuses the old height if the
            // row reports it once more.
            if !isFirst, parent.liveIsBare() {
                (view.collectionViewLayout as? TranscriptLayout)?.setHeight(1, key: "live", column: column)
            } else if !isFirst, parent.liveIsShort(), let layout = view.collectionViewLayout as? TranscriptLayout,
                      layout.holdsReply(column: column) {
                layout.setHeight(TranscriptLayout.workingLine, key: "live", column: column)
            }
            let entry = { (id: String) in fresh[id].map { TranscriptLayout.Entry(key: id, estimate: TranscriptLayout.estimate($0)) } }
            (view.collectionViewLayout as? TranscriptLayout)?.entries =
                [.init(key: "top", estimate: 1)] + above.compactMap(entry) + [.init(key: "live", estimate: 8)] + below.compactMap(entry)
            if let layout = view.collectionViewLayout as? TranscriptLayout {
                measure(lineIDs.compactMap { fresh[$0] }, layout: layout)
            }
            var snapshot = NSDiffableDataSourceSnapshot<Int, Item>()
            snapshot.appendSections([0])
            snapshot.appendItems([.top] + above.map(Item.line) + [.live] + below.map(Item.line))
            var refresh = Set(changed).union(pendingChanged).map(Item.line)
            if topChanged, !isFirst { refresh.append(.top) }
            snapshot.reconfigureItems(refresh)
            rowsChanged = CACurrentMediaTime()
            dataSource.apply(snapshot, animatingDifferences: false)
        }

        private func distanceFromEnd(_ view: UICollectionView) -> CGFloat {
            view.contentSize.height + view.contentInset.bottom - (view.contentOffset.y + view.bounds.height)
        }

        /// The only code that moves the list to the end.
        private func pin(animated: Bool) {
            guard let view, !view.isTracking, !view.isDecelerating else { return }
            let end = max(-view.contentInset.top, view.contentSize.height + view.contentInset.bottom - view.bounds.height)
            if animated { view.motion.follow(to: end); return }
            view.motion.stop()
            guard abs(view.contentOffset.y - end) > 0.5 else { return }
            view.setContentOffset(CGPoint(x: 0, y: end), animated: animated)
        }

        /// Moves to the end over a moment. Snapping up a line at a time made a streaming reply judder.
        private func glide() {
            guard let view, !view.isTracking, !view.isDecelerating else { return }
            let end = max(-view.contentInset.top, view.contentSize.height + view.contentInset.bottom - view.bounds.height)
            guard abs(view.contentOffset.y - end) > 0.5 else { return }
            view.motion.follow(to: end)
        }

        /// Keeps the newest text in view as it grows, unless you've scrolled away.
        private func layoutChanged() {
            guard let view else { return }
            let height = view.contentSize.height
            let viewport = view.bounds.height
            guard height != lastHeight || viewport != lastViewport else { return }
            // New tail rows and growing replies share one retargetable movement. Opening history and
            // changes to the viewport still settle immediately.
            let grew = height - lastHeight
            // Not just after the rows themselves changed, when the list should simply be where it belongs.
            let arriving = CACurrentMediaTime() < arrivalUntil
            let glides = lastHeight > 1 && viewport == lastViewport && grew > 0
                && (arriving || CACurrentMediaTime() - rowsChanged > 0.5)
            lastHeight = height
            lastViewport = viewport
            if height > 1 { ScrollMeter.shared.shown() }
            if following { glides ? glide() : pin(animated: false) }
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            // A finger always wins over an animated move to the end.
            view?.motion.stop()
            arrivalIDs.removeAll()
            arrivalUntil = 0
            scrollView.setContentOffset(scrollView.contentOffset, animated: false)
        }

        func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell,
                            forItemAt indexPath: IndexPath) {
            guard let item = dataSource?.itemIdentifier(for: indexPath), case .line(let id) = item,
                  arrivalIDs.remove(id) != nil, CACurrentMediaTime() < arrivalUntil,
                  !UIAccessibility.isReduceMotionEnabled else { return }
            cell.contentView.alpha = 0
            cell.contentView.transform = CGAffineTransform(translationX: 0, y: 10)
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                cell.contentView.alpha = 1
                cell.contentView.transform = .identity
            }
        }

        func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell,
                            forItemAt indexPath: IndexPath) {
            cell.contentView.layer.removeAllAnimations()
            cell.contentView.alpha = 1
            cell.contentView.transform = .identity
        }

        private func reveal(_ id: String) {
            guard let view, let path = dataSource?.indexPath(for: .line(id)) else { return }
            view.motion.stop()
            following = false
            parent.onFollowing(false)
            // Leaving the end, the first scroll is still near it, which would turn following back on and
            // pin the list there again.
            seekingUntil = CACurrentMediaTime() + 1
            // At once: animating past hundreds of rows still at their estimated heights missed.
            view.scrollToItem(at: path, at: .centeredVertically, animated: false)
            // Rows near it are measured as they appear and may be taller than estimated, so settle once more.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak view] in
                view?.scrollToItem(at: path, at: .centeredVertically, animated: true)
            }
        }

        private func setFollowing(_ value: Bool) {
            guard value != following else { return }
            following = value
            parent.onFollowing(value)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let view else { return }
            for cell in view.visibleCells { (cell as? MessageCell)?.showVisibleText() }
            ScrollMeter.shared.scrolling(view.isTracking || view.isDecelerating)
            let distance = distanceFromEnd(view)
            if view.isTracking || view.isDecelerating {
                setFollowing(distance < 60)
            } else if distance < 80, CACurrentMediaTime() > seekingUntil {
                setFollowing(true)
            }
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { ScrollMeter.shared.scrolling(false) }
            if !decelerate, let view { setFollowing(distanceFromEnd(view) < 80) }
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            ScrollMeter.shared.scrolling(false)
            if let view { setFollowing(distanceFromEnd(view) < 80) }
        }
    }
}

final class PinnedCollectionView: UICollectionView {
    var afterLayout: (() -> Void)?
    lazy var motion = TranscriptMotion(view: self)

    /// None, whatever the screen says. The chat screen already gives this list its insets, and a row
    /// drawn by SwiftUI adds any safe area it overlaps to its own height. Rows grew by the status bar's
    /// height as they passed under it and by the composer's as they neared it, then shrank again, so
    /// cards changed height a dozen times in one scroll and everything around them wobbled.
    override var safeAreaInsets: UIEdgeInsets { .zero }

    /// Set while a row's change of height is being put in place at once.
    private var landing = false

    /// Puts the rows where they belong in this pass, with no slide. A row that sizes itself is resized by
    /// the list with an animation, which suits a reply growing by a line. A reply that gains a picture
    /// grows by a few hundred points: the list jumped to its end while the row was still stretching, so
    /// for a third of a second the reply was drawn under the message above it.
    func land() {
        landing = true
    }

    override func layoutSubviews() {
        if landing {
            landing = false
            UIView.performWithoutAnimation { super.layoutSubviews() }
        } else {
            super.layoutSubviews()
        }
        afterLayout?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Every list comes with a drop handler that does nothing here, and it kept files dropped on the messages from
        // the chat's own (`FileDrop`).
        if Device.isMac {
            for drop in interactions where drop is UIDropInteraction { removeInteraction(drop) }
        }
        if window == nil { motion.stop() }
    }
}

/// Sizes itself to its SwiftUI content at the width the layout gives it.
final class TranscriptCell: UICollectionViewCell {
    override func preferredLayoutAttributesFitting(_ attributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        let fitted = attributes
        let size = contentView.systemLayoutSizeFitting(
            CGSize(width: attributes.size.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        fitted.size.height = ceil(size.height)
        return fitted
    }
}

/// One column of messages. Heights are estimated from each message's text and remembered once
/// measured. A correction above the top of the screen moves the scroll by the same amount, so what
/// you're looking at never shifts under your finger.
final class TranscriptLayout: UICollectionViewLayout {
    struct Entry {
        let key: String
        let estimate: CGFloat
    }

    var entries: [Entry] = []
    /// By column width, then by message, so a lookup builds no strings.
    private static var measured: [Int: [String: CGFloat]] = [:]
    private static let spacing: CGFloat = 14
    private var frames: [CGRect] = []
    private var height: CGFloat = 0

    static func estimate(_ line: ChatLine) -> CGFloat {
        func text(_ value: String, reserved: CGFloat, padding: CGFloat) -> CGFloat {
            let perLine = max(20, Int((UIScreen.main.bounds.width - 24 - 32 - reserved) / 8.4))
            let rows = value.split(separator: "\n", omittingEmptySubsequences: false)
                .reduce(0) { $0 + max(1, ($1.count + perLine - 1) / perLine) }
            return CGFloat(rows) * 24 + padding
        }
        switch line.kind {
        case .user(let value): return text(value, reserved: 48, padding: 22)
        case .assistant(let value): return text(value, reserved: 36, padding: 26)
        case .card: return 300
        case .attachments: return 120
        case .time, .answered: return 30
        default: return 56
        }
    }

    static func column(in width: CGFloat) -> (side: CGFloat, width: CGFloat) {
        // A readable column on iPad and Mac.
        // The same gutter as the header and the composer, so everything in a chat shares its edges.
        let side = max(Theme.gutter, (width - 760) / 2 + Theme.gutter)
        return (side, width - side * 2)
    }

    func setHeight(_ height: CGFloat, key: String, column: CGFloat) {
        Self.measured[Int(column), default: [:]][key] = height
    }

    /// The row under the messages while it only says what the bot is doing.
    static let workingLine: CGFloat = 42

    /// Whether the row under the messages is still as tall as a reply.
    func holdsReply(column: CGFloat) -> Bool {
        (Self.measured[Int(column)]?["live"] ?? 0) > Self.bareLiveLimit
    }

    /// New heights for rows already laid out. Rows above the top of the screen move the scroll by what they
    /// changed, as a self-sizing row's correction does. False when nothing changed.
    func correct(_ heights: [String: CGFloat], column: CGFloat) -> Bool {
        guard let view = collectionView else { return false }
        var shift: CGFloat = 0, changed = false
        for (index, entry) in entries.enumerated() {
            guard let height = heights[entry.key], frames.indices.contains(index), abs(frames[index].height - height) > 0.5 else { continue }
            if frames[index].minY < view.contentOffset.y { shift += height - frames[index].height }
            changed = true
        }
        for (key, height) in heights { setHeight(height, key: key, column: column) }
        guard changed else { return false }
        let context = UICollectionViewLayoutInvalidationContext()
        context.contentOffsetAdjustment = CGPoint(x: 0, y: shift)
        invalidateLayout(with: context)
        return true
    }

    override func prepare() {
        super.prepare()
        guard let view = collectionView, view.numberOfSections > 0 else { return }
        let (side, width) = Self.column(in: view.bounds.width)
        let count = min(entries.count, view.numberOfItems(inSection: 0))
        var y: CGFloat = 0
        let known = Self.measured[Int(width)] ?? [:]
        frames = (0..<count).map { index in
            let entry = entries[index]
            let rowHeight = known[entry.key] ?? entry.estimate
            defer { y += rowHeight + Self.spacing }
            return CGRect(x: side, y: y, width: width, height: rowHeight)
        }
        height = max(0, y - Self.spacing)
    }

    override var collectionViewContentSize: CGSize { CGSize(width: collectionView?.bounds.width ?? 0, height: height) }

    private func attributes(_ index: Int) -> UICollectionViewLayoutAttributes {
        let item = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: index, section: 0))
        item.frame = frames[index]
        return item
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        // Rows are in order from the top, so find the first one in view and walk down from there.
        var low = 0, high = frames.count
        while low < high {
            let middle = (low + high) / 2
            if frames[middle].maxY < rect.minY { low = middle + 1 } else { high = middle }
        }
        var found: [UICollectionViewLayoutAttributes] = []
        var index = low
        while index < frames.count, frames[index].minY <= rect.maxY {
            found.append(attributes(index))
            index += 1
        }
        return found
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        frames.indices.contains(indexPath.item) ? attributes(indexPath.item) : nil
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.width != collectionView?.bounds.width
    }

    /// Whether the row under the messages is empty right now. Asked when that row reports its height.
    var liveIsBare: () -> Bool = { false }
    /// Called when the row under the messages grows by more than a few lines at once, as it does when a
    /// reply gains a picture.
    var liveJumped: () -> Void = {}
    private static let jump: CGFloat = 90
    /// The most a live row with no reply can honestly ask for: a working line or a line of error text.
    private static let bareLiveLimit: CGFloat = 60

    override func shouldInvalidateLayout(forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes,
                                         withOriginalAttributes original: UICollectionViewLayoutAttributes) -> Bool {
        // In the pass where a finished reply arrives, the row that held the streamed one is already empty
        // but still reports the streamed reply's height, and only corrects itself a pass later. Taking that
        // made the list a whole reply too tall for a frame: it showed its blank far end, then slid back.
        if entries.indices.contains(preferred.indexPath.item), entries[preferred.indexPath.item].key == "live",
           preferred.size.height > Self.bareLiveLimit, liveIsBare() {
            return false
        }
        return abs(preferred.size.height - original.size.height) > 0.5
    }

    override func invalidationContext(forPreferredLayoutAttributes preferred: UICollectionViewLayoutAttributes,
                                      withOriginalAttributes original: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutInvalidationContext {
        let context = super.invalidationContext(forPreferredLayoutAttributes: preferred, withOriginalAttributes: original)
        guard entries.indices.contains(preferred.indexPath.item) else { return context }
        Self.measured[Int(original.size.width), default: [:]][entries[preferred.indexPath.item].key] = preferred.size.height
        let delta = preferred.size.height - original.size.height
        if entries[preferred.indexPath.item].key == "live", delta >= Self.jump { liveJumped() }
        context.contentSizeAdjustment = CGSize(width: 0, height: delta)
        if let view = collectionView, original.frame.minY < view.contentOffset.y {
            context.contentOffsetAdjustment = CGPoint(x: 0, y: delta)
        }
        return context
    }
}
