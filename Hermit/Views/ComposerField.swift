import SwiftUI
import UIKit

/// A native text view. SwiftUI's vertical TextField can keep showing sent text when it's cleared
/// during autocorrect, and it can't accept pasted images.
struct ComposerField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    /// What you might send next, in the placeholder's place. Space or Tab takes it.
    var suggestion: String?
    let returnSends: Bool
    /// Dictation is writing into the box: its words flow in letter by letter, dimmed until it's done.
    var flows = false
    var onTake: () -> Void = {}
    let onSend: () -> Void
    let onImage: (UIImage) -> Void
    /// Files let go over the box itself, which would otherwise keep them from the chat around it.
    var onDrop: (([NSItemProvider]) -> Void)?

    /// At the owner's text size as it was when the composer was made. A chat opened after a change has the new size.
    private static var font: UIFont { UIFont.systemFont(ofSize: scaled(17)) }
    private static let maxHeight = font.lineHeight * 6
    private static let suggestionLines = 3

    final class PastingTextView: UITextView {
        var onImage: ((UIImage) -> Void)?
        let placeholderLabel = UILabel()

        var onSend: (() -> Void)?
        var onTake: (() -> Void)?
        var returnSends = false
        /// True while Shift-Return is adding a line, so it isn't taken for a send.
        private(set) var isAddingLine = false

        /// With a keyboard attached: Command-Return always sends, Return sends when that's the setting, and
        /// Shift-Return or Option-Return always starts a new line.
        override var keyCommands: [UIKeyCommand]? {
            var commands = [UIKeyCommand(input: "\r", modifierFlags: .command, action: #selector(send)),
                            UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(addLine)),
                            UIKeyCommand(input: "\r", modifierFlags: .alternate, action: #selector(addLine))]
            // Not while a word is still being composed, where Return picks the suggestion.
            if returnSends, markedTextRange == nil {
                commands.append(UIKeyCommand(input: "\r", modifierFlags: [], action: #selector(send)))
            }
            // Otherwise Tab moves on to the next control.
            if onTake != nil, text.isEmpty { commands.append(UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(take))) }
            commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
            return commands
        }

        @objc private func send() {
            if !text.isEmpty { onSend?() }
        }

        @objc private func take() { onTake?() }

        @objc private func addLine() {
            isAddingLine = true
            insertText("\n")
            isAddingLine = false
        }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            if action == #selector(paste(_:)), UIPasteboard.general.hasImages { return true }
            return super.canPerformAction(action, withSender: sender)
        }

        override func paste(_ sender: Any?) {
            if !UIPasteboard.general.hasStrings, let image = UIPasteboard.general.image {
                onImage?(image)
            } else {
                super.paste(sender)
            }
        }
    }

    func makeUIView(context: Context) -> PastingTextView {
        let view = PastingTextView()
        view.delegate = context.coordinator
        view.textDropDelegate = context.coordinator
        view.font = Self.font
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.textColor = .label
        view.placeholderLabel.font = Self.font
        view.placeholderLabel.textColor = .tertiaryLabel
        view.placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(view.placeholderLabel)
        NSLayoutConstraint.activate([
            view.placeholderLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            view.placeholderLabel.topAnchor.constraint(equalTo: view.topAnchor),
            view.placeholderLabel.widthAnchor.constraint(lessThanOrEqualTo: view.frameLayoutGuide.widthAnchor),
        ])
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: PastingTextView, context: Context) {
        context.coordinator.parent = self
        view.onImage = onImage
        view.onSend = onSend
        view.returnSends = returnSends
        view.returnKeyType = returnSends ? .send : .default
        view.onTake = suggestion == nil ? nil : onTake
        let hint = suggestion ?? placeholder
        if view.placeholderLabel.text != hint {
            if view.placeholderLabel.text != nil, text.isEmpty { context.coordinator.fade(view) }
            view.placeholderLabel.text = hint
            view.placeholderLabel.numberOfLines = suggestion == nil ? 1 : Self.suggestionLines
            view.accessibilityHint = suggestion.map { "Suggested: \($0)" }
            view.accessibilityCustomActions = suggestion == nil ? nil : [UIAccessibilityCustomAction(name: "Use suggestion") { [weak view] _ in
                view?.onTake?()
                return true
            }]
        }
        view.placeholderLabel.isHidden = !text.isEmpty
        if view.text != text {
            view.unmarkText()
            let old = view.text ?? ""
            view.text = text
            context.coordinator.wrote(text, over: old, in: view)
        }
        context.coordinator.tone(view)
        if isFocused, !view.isFirstResponder {
            DispatchQueue.main.async { view.becomeFirstResponder() }
        } else if !isFocused, view.isFirstResponder {
            DispatchQueue.main.async { view.resignFirstResponder() }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PastingTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 240
        let fitted = suggestionHeight(width: width) ?? context.coordinator.flowHeight(in: uiView, width: width)
            ?? uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let height = min(max(fitted, Self.font.lineHeight), Self.maxHeight)
        uiView.isScrollEnabled = fitted > Self.maxHeight
        return CGSize(width: width, height: height)
    }

    private func suggestionHeight(width: CGFloat) -> CGFloat? {
        guard text.isEmpty, let suggestion else { return nil }
        let size = (suggestion as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: Self.font], context: nil)
        return ceil(min(size.height, Self.font.lineHeight * CGFloat(Self.suggestionLines)))
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate, UITextDropDelegate {
        var parent: ComposerField

        init(_ parent: ComposerField) { self.parent = parent }

        /// Words land where they're let go, as in any text box. Files go to the chat.
        func textDroppableView(_ view: UIView & UITextDroppable, proposalForDrop drop: UITextDropRequest) -> UITextDropProposal {
            guard parent.onDrop != nil, FileDrop.holdsFiles(drop.dropSession.items.map(\.itemProvider)) else { return drop.suggestedProposal }
            let proposal = UITextDropProposal(operation: .copy)
            proposal.dropPerformer = .delegate
            return proposal
        }

        func textDroppableView(_ view: UIView & UITextDroppable, willPerformDrop drop: any UITextDropRequest) {
            let providers = drop.dropSession.items.map(\.itemProvider)
            if FileDrop.holdsFiles(providers) { parent.onDrop?(providers) }
        }

        func textViewDidChange(_ view: UITextView) {
            // Typed mid-dictation: everything shows at once, so the caret and the letters are where they look.
            if flow.isFlowing { settle(view) }
            parent.text = view.text
        }

        // MARK: Dictated words flowing in

        private var flow = WordFlow()
        private var link: CADisplayLink?
        private weak var flowing: UITextView?
        private var dimmed = false
        private var height: CGFloat = 0

        private var ink: UIColor { dimmed ? .secondaryLabel : .label }

        /// The box's text was replaced from outside. While dictating, new words at the end flow in and a second
        /// look at earlier ones fades over.
        func wrote(_ text: String, over old: String, in view: UITextView) {
            guard parent.flows, !UIAccessibility.isReduceMotionEnabled else { return settle(view) }
            let change = flow.change(from: old, to: text)
            if change == .fade { fade(view) }
            guard flow.isFlowing else { return settle(view) }
            flowing = view
            view.tintColor = .clear
            paint(view, from: 0)
            if link == nil {
                let link = CADisplayLink(target: self, selector: #selector(step))
                link.add(to: .main, forMode: .common)
                self.link = link
            }
        }

        /// Dimmed while dictation is still at work on the words, and full once they're final.
        func tone(_ view: UITextView) {
            guard dimmed != parent.flows else { return }
            dimmed = parent.flows
            fade(view)
            if flow.isFlowing { paint(view, from: 0) } else { settle(view) }
        }

        /// The height for only what has flowed in so far, so the box grows a line as the words reach it.
        func flowHeight(in view: UITextView, width: CGFloat) -> CGFloat? {
            guard flow.isFlowing else { return nil }
            let text = view.text as NSString
            let end = min(text.length, flow.laidOut)
            let part = text.substring(to: end == text.length ? end : text.rangeOfComposedCharacterSequence(at: end).location)
            let size = (part as NSString).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: ComposerField.font], context: nil)
            return ceil(size.height)
        }

        @objc private func step(_ link: CADisplayLink) {
            guard let view = flowing else { return stop() }
            let before = Int(flow.shown)
            guard flow.advance(link.targetTimestamp - link.timestamp) else { return settle(view) }
            paint(view, from: before)
            if let tall = flowHeight(in: view, width: view.bounds.width), tall != height {
                height = tall
                view.invalidateIntrinsicContentSize()
            }
            // Past the box's tallest, it follows the line being written rather than waiting at the last one shown.
            let tall = flowHeight(in: view, width: view.bounds.width) ?? 0
            view.isScrollEnabled = tall > ComposerField.maxHeight
            let offset = max(0, tall - view.bounds.height)
            if view.isScrollEnabled, abs(view.contentOffset.y - offset) > 0.5 {
                UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                    view.contentOffset.y = offset
                }
            }
        }

        /// Colors the letters from `start` on: solid up to what's shown, a soft edge, and nothing yet after it.
        private func paint(_ view: UITextView, from start: Int) {
            let storage = view.textStorage
            let length = storage.length
            let start = max(0, min(start, length))
            let solid = min(length, Int(flow.shown))
            let ink = ink
            storage.beginEditing()
            if solid > start {
                storage.addAttribute(.foregroundColor, value: ink, range: NSRange(location: start, length: solid - start))
            }
            var index = max(solid, start)
            while index < min(length, solid + WordFlow.edge + 1) {
                let alpha = ink.cgColor.alpha * flow.opacity(at: index)
                storage.addAttribute(.foregroundColor, value: ink.withAlphaComponent(alpha),
                                     range: NSRange(location: index, length: 1))
                index += 1
            }
            if index < length {
                storage.addAttribute(.foregroundColor, value: UIColor.clear, range: NSRange(location: index, length: length - index))
            }
            storage.endEditing()
        }

        /// Everything shown, in one color, as a plain text view has it.
        private func settle(_ view: UITextView) {
            stop()
            flow.finish()
            let ink = ink
            let storage = view.textStorage
            storage.addAttribute(.foregroundColor, value: ink, range: NSRange(location: 0, length: storage.length))
            view.typingAttributes = [.font: ComposerField.font, .foregroundColor: ink]
            view.tintColor = nil
            view.invalidateIntrinsicContentSize()
        }

        private func stop() {
            link?.invalidate()
            link = nil
            flowing = nil
            height = 0
        }

        func fade(_ view: UITextView) {
            guard !UIAccessibility.isReduceMotionEnabled else { return }
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.25
            view.layer.add(fade, forKey: "words")
        }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if parent.suggestion != nil, NextMessage.takes(text, into: view.text) {
                parent.onTake()
                return false
            }
            guard text == "\n", parent.returnSends, (view as? PastingTextView)?.isAddingLine != true else { return true }
            if !view.text.isEmpty { parent.onSend() }
            return false
        }

        func textViewDidBeginEditing(_ view: UITextView) { parent.isFocused = true }
        func textViewDidEndEditing(_ view: UITextView) { parent.isFocused = false }
    }
}
