import SwiftUI
import UIKit

/// A message in a plain text view, so you can drag the handles to select just part of it.
/// SwiftUI's own text selection only copies a whole message on iPhone.
struct SelectTextSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chatTextSize") private var textSize = 17.0
    @State private var copied = false

    var body: some View {
        NavigationStack {
            SelectableText(attributed: Self.attributed(text, size: textSize))
                .padding(.horizontal, 12)
                .background(Theme.background)
                .navigationTitle("Select Text")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(copied ? "Copied" : "Copy All", systemImage: copied ? "checkmark" : "doc.on.doc") {
                            UIPasteboard.general.string = Self.plain(text)
                            Haptics.tap()
                            copied = true
                        }
                    }
                }
        }
        .presentationDetents([.large])
    }

    /// Inline markdown kept (bold, links), code fences dropped so code reads as its own lines.
    static func attributed(_ text: String, size: Double) -> NSAttributedString {
        let body = UIFont.systemFont(ofSize: size)
        let mono = UIFont.monospacedSystemFont(ofSize: max(size - 3, 12), weight: .regular)
        let result = NSMutableAttributedString()
        var inCode = false
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                inCode.toggle()
                continue
            }
            if index > 0, result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            if inCode {
                result.append(NSAttributedString(string: line, attributes: [.font: mono, .foregroundColor: UIColor.label]))
                continue
            }
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            var piece = (try? AttributedString(markdown: line, options: options)) ?? AttributedString(line)
            piece.font = body
            piece.foregroundColor = UIColor.label
            let converted = NSMutableAttributedString(piece)
            // Keep bold and italics from the markdown on top of the base font.
            converted.enumerateAttribute(.inlinePresentationIntent, in: NSRange(location: 0, length: converted.length)) { value, range, _ in
                guard let raw = value as? Int else { return }
                let intent = InlinePresentationIntent(rawValue: UInt(raw))
                var traits: UIFontDescriptor.SymbolicTraits = []
                if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
                if intent.contains(.emphasized) { traits.insert(.traitItalic) }
                if intent.contains(.code) {
                    converted.addAttribute(.font, value: mono, range: range)
                } else if !traits.isEmpty, let descriptor = body.fontDescriptor.withSymbolicTraits(traits) {
                    converted.addAttribute(.font, value: UIFont(descriptor: descriptor, size: size), range: range)
                }
            }
            result.append(converted)
        }
        return result
    }

    /// The message without markdown symbols, for Copy All.
    static func plain(_ text: String) -> String { attributed(text, size: 17).string }
}

private struct SelectableText: UIViewRepresentable {
    let attributed: NSAttributedString

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.backgroundColor = .clear
        view.dataDetectorTypes = [.link]
        view.textContainerInset = UIEdgeInsets(top: 16, left: 4, bottom: 32, right: 4)
        view.adjustsFontForContentSizeCategory = true
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if view.attributedText != attributed { view.attributedText = attributed }
    }
}
