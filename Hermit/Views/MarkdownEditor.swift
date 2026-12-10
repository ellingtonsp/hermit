import SwiftUI
import UIKit

/// Edits markdown source with live styling, so it reads like a document while the file stays plain text.
struct MarkdownEditor: UIViewRepresentable {
    @Binding var text: String
    var offersEntryDivider = false

    /// Above this, restyling on every keystroke would lag, so very long files stay plain.
    static let styledLimit = 60_000

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.backgroundColor = .clear
        view.delegate = context.coordinator
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
        view.textContainer.lineFragmentPadding = 0
        view.text = text
        #if !targetEnvironment(macCatalyst)
        view.inputAccessoryView = context.coordinator.toolbar(for: view)
        #endif
        context.coordinator.restyle(view)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        guard view.text != text else { return }
        view.text = text
        context.coordinator.restyle(view)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MarkdownEditor

        init(_ parent: MarkdownEditor) { self.parent = parent }

        func textViewDidChange(_ view: UITextView) {
            parent.text = view.text
            if view.markedTextRange == nil { restyle(view) }
        }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard text == "\n", let change = MarkdownEdit.continuation(view.text, range) else { return true }
            apply(change, to: view)
            return false
        }

        private func apply(_ change: MarkdownChange, to view: UITextView) {
            guard let start = view.position(from: view.beginningOfDocument, offset: change.range.location),
                  let end = view.position(from: start, offset: change.range.length),
                  let range = view.textRange(from: start, to: end) else { return }
            // Goes through the text system, so Undo works and the change is recorded like typing.
            view.replace(range, withText: change.text)
            view.selectedRange = change.selection
        }

        func toolbar(for view: UITextView) -> UIToolbar {
            let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
            func item(_ symbol: String, _ label: String, _ edit: @escaping (String, NSRange) -> MarkdownChange) -> UIBarButtonItem {
                let button = UIBarButtonItem(image: UIImage(systemName: symbol), primaryAction: UIAction { [weak self, weak view] _ in
                    guard let self, let view else { return }
                    self.apply(edit(view.text, view.selectedRange), to: view)
                })
                button.accessibilityLabel = label
                return button
            }
            var items = [
                item("number", "Heading", MarkdownEdit.heading),
                item("bold", "Bold") { MarkdownEdit.wrap($0, $1, marker: "**") },
                item("italic", "Italic") { MarkdownEdit.wrap($0, $1, marker: "_") },
                item("list.bullet", "Bullet list", MarkdownEdit.bullet),
                item("chevron.left.forwardslash.chevron.right", "Code", MarkdownEdit.code),
            ]
            if parent.offersEntryDivider {
                items.append(item("minus", "New memory entry", MarkdownEdit.entryDivider))
            }
            let done = UIBarButtonItem(image: UIImage(systemName: "keyboard.chevron.compact.down"), primaryAction: UIAction { [weak view] _ in
                view?.resignFirstResponder()
            })
            done.accessibilityLabel = "Hide keyboard"
            bar.items = items.flatMap { [$0, .flexibleSpace()] } + [done]
            return bar
        }

        private static let bodySize: CGFloat = 16
        private static var bodyFont: UIFont { .systemFont(ofSize: bodySize) }
        private static var monoFont: UIFont { .monospacedSystemFont(ofSize: 14, weight: .regular) }
        private static var baseAttributes: [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3
            return [.font: bodyFont, .foregroundColor: UIColor(Theme.primary), .paragraphStyle: paragraph]
        }

        func restyle(_ view: UITextView) {
            let storage = view.textStorage
            let whole = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes(Self.baseAttributes, range: whole)
            if storage.length <= MarkdownEditor.styledLimit {
                for span in MarkdownSyntax.spans(in: storage.string) { style(span, in: storage) }
            }
            storage.endEditing()
            view.typingAttributes = Self.baseAttributes
        }

        private func style(_ span: MarkdownSpan, in storage: NSTextStorage) {
            switch span.kind {
            case .heading(let level):
                let size: CGFloat = level == 1 ? 24 : level == 2 ? 21 : 18
                storage.addAttribute(.font, value: UIFont.systemFont(ofSize: size, weight: .bold), range: span.range)
            case .bold: addTrait(.traitBold, span.range, in: storage)
            case .italic: addTrait(.traitItalic, span.range, in: storage)
            case .code, .codeBlock:
                storage.addAttribute(.font, value: Self.monoFont, range: span.range)
                storage.addAttribute(.backgroundColor, value: UIColor(Theme.fill), range: span.range)
            case .frontmatter:
                storage.addAttribute(.font, value: Self.monoFont, range: span.range)
                storage.addAttribute(.foregroundColor, value: UIColor(Theme.secondary), range: span.range)
            case .marker, .delimiter:
                storage.addAttribute(.foregroundColor, value: UIColor(Theme.tertiary), range: span.range)
            case .quote:
                storage.addAttribute(.foregroundColor, value: UIColor(Theme.secondary), range: span.range)
            }
        }

        private func addTrait(_ trait: UIFontDescriptor.SymbolicTraits, _ range: NSRange, in storage: NSTextStorage) {
            storage.enumerateAttribute(.font, in: range) { value, part, _ in
                guard let font = value as? UIFont,
                      let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(trait)) else { return }
                storage.addAttribute(.font, value: UIFont(descriptor: descriptor, size: font.pointSize), range: part)
            }
        }
    }
}
