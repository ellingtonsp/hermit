import SwiftUI
import UIKit

/// A native text view. SwiftUI's vertical TextField can keep showing sent text when it's cleared
/// during autocorrect, and it can't accept pasted images.
struct ComposerField: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let placeholder: String
    let returnSends: Bool
    let onSend: () -> Void
    let onImage: (UIImage) -> Void

    /// At the owner's text size as it was when the composer was made. A chat opened after a change has the new size.
    private static var font: UIFont { UIFont.systemFont(ofSize: scaled(17)) }
    private static let maxHeight = font.lineHeight * 6

    final class PastingTextView: UITextView {
        var onImage: ((UIImage) -> Void)?
        let placeholderLabel = UILabel()

        var onSend: (() -> Void)?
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
            commands.forEach { $0.wantsPriorityOverSystemBehavior = true }
            return commands
        }

        @objc private func send() {
            if !text.isEmpty { onSend?() }
        }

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
        view.placeholderLabel.text = placeholder
        view.placeholderLabel.isHidden = !text.isEmpty
        if view.text != text {
            view.unmarkText()
            view.text = text
        }
        if isFocused, !view.isFirstResponder {
            DispatchQueue.main.async { view.becomeFirstResponder() }
        } else if !isFocused, view.isFirstResponder {
            DispatchQueue.main.async { view.resignFirstResponder() }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PastingTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 240
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let height = min(max(fitted, Self.font.lineHeight), Self.maxHeight)
        uiView.isScrollEnabled = fitted > Self.maxHeight
        return CGSize(width: width, height: height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ComposerField

        init(_ parent: ComposerField) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) { parent.text = view.text }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n", parent.returnSends, (view as? PastingTextView)?.isAddingLine != true else { return true }
            if !view.text.isEmpty { parent.onSend() }
            return false
        }

        func textViewDidBeginEditing(_ view: UITextView) { parent.isFocused = true }
        func textViewDidEndEditing(_ view: UITextView) { parent.isFocused = false }
    }
}
