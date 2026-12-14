import UIKit

/// Turns a parsed message into native text, and works out exactly how tall it will be before it's
/// drawn. Safe away from the main thread, so nothing has to resize while you scroll.
enum MessageRendering {
    static let blockSpacing: CGFloat = 10
    static let lineSpacing: CGFloat = 3
    static let codeFontSize: CGFloat = 14
    static let codePadding: CGFloat = 10
    static let tablePadding: CGFloat = 12
    static let tableRowSpacing: CGFloat = 8
    static let tableMaxColumn: CGFloat = 220
    /// Marks where a link's icon goes. The icon is a fixed size, so its arrival never changes height.
    static let iconHost = NSAttributedString.Key("hermit.iconHost")
    static let iconSize: CGFloat = 22
    /// Marks inline code, holding the code itself, so a tap copies it.
    static let inlineCode = NSAttributedString.Key("hermit.inlineCode")
    static let inlineCodeFill = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.1) : UIColor(white: 0, alpha: 0.06) }
    /// Room on the right of a code block for its copy button, so the code never runs under it.
    static let codeButtonGutter: CGFloat = 30

    /// A code block's text, wrapped to fit. A wrapped line's continuation is indented, so it reads as one line.
    static func codeText(_ code: String) -> NSAttributedString {
        let font = UIFont.monospacedSystemFont(ofSize: codeFontSize, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        paragraph.headIndent = ceil(("  " as NSString).size(withAttributes: [.font: font]).width)
        return NSAttributedString(string: code, attributes: [.font: font, .paragraphStyle: paragraph])
    }

    static func codeWidth(in width: CGFloat) -> CGFloat {
        max(40, width - codePadding * 2 - codeButtonGutter)
    }

    enum Segment {
        case text(NSAttributedString)
        case code(String)
        case table(header: [NSAttributedString], rows: [[NSAttributedString]], fontSize: CGFloat)
        /// Pictures the bot sent, in a grid of their own.
        case media([MediaRef])
    }

    /// `owner` is the profile of the bot whose message this is, which says whose folder a picture's name is in.
    static func segments(_ document: MarkdownDocument, textSize: CGFloat, owner: String = "") -> [Segment] {
        var result: [Segment] = []
        var text = NSMutableAttributedString()

        func flush() {
            if text.length > 0 { result.append(.text(text)) }
            text = NSMutableAttributedString()
        }
        func add(_ piece: NSAttributedString) {
            if text.length > 0 { text.append(NSAttributedString(string: "\n", attributes: [.font: UIFont.systemFont(ofSize: textSize)])) }
            text.append(piece)
        }
        let body = UIFont.systemFont(ofSize: textSize)
        let heading = UIFont.systemFont(ofSize: textSize, weight: .semibold)

        for block in document.blocks {
            switch block {
            case .paragraph(let value): add(styled(native(value, font: body), indent: nil))
            case .heading(let value): add(styled(native(value, font: heading), indent: nil))
            case .bullet(let value): add(listItem("•", value, font: body))
            case .numbered(let number, let value): add(listItem("\(number).", value, font: body))
            case .code(let code):
                flush()
                result.append(.code(code))
            case .table(let header, let rows):
                flush()
                let size = max(textSize - 2, 13)
                let cell = UIFont.systemFont(ofSize: size)
                let bold = UIFont.systemFont(ofSize: size, weight: .semibold)
                result.append(.table(header: header.map { native($0, font: bold) },
                                     rows: rows.map { $0.map { native($0, font: cell) } }, fontSize: size))
            case .media(let items):
                flush()
                result.append(.media(items.map { MediaRef(item: $0, owner: owner) }))
            }
        }
        flush()
        return result
    }

    private static func listItem(_ marker: String, _ value: AttributedString, font: UIFont) -> NSAttributedString {
        let item = NSMutableAttributedString(string: marker + "\t", attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel])
        item.append(native(value, font: font))
        return styled(item, indent: 26)
    }

    private static func styled(_ text: NSAttributedString, indent: CGFloat?) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.paragraphSpacing = blockSpacing
        if let indent {
            paragraph.headIndent = indent
            paragraph.tabStops = [NSTextTab(textAlignment: .left, location: indent)]
        }
        let result = NSMutableAttributedString(attributedString: text)
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func native(_ value: AttributedString, font base: UIFont) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for run in value.runs {
            var font = base
            let intent = run.inlinePresentationIntent ?? []
            var traits = base.fontDescriptor.symbolicTraits
            if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
            if intent.contains(.emphasized) { traits.insert(.traitItalic) }
            if let descriptor = base.fontDescriptor.withSymbolicTraits(traits) { font = UIFont(descriptor: descriptor, size: base.pointSize) }
            if intent.contains(.code) { font = .monospacedSystemFont(ofSize: base.pointSize - 1, weight: .regular) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font]
            // Inline code copies with a tap, so it's shaded to show it's a thing to tap.
            if intent.contains(.code), run.link == nil {
                attributes[inlineCode] = String(value[run.range].characters)
                attributes[.backgroundColor] = inlineCodeFill
            }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link {
                attributes[.link] = link
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                if link.scheme == FileLinks.scheme {
                    // A page symbol, so a file reads differently from a web link.
                    let symbol = UIImage(systemName: "doc.text", withConfiguration: UIImage.SymbolConfiguration(pointSize: base.pointSize - 2))?
                        .withTintColor(.secondaryLabel, renderingMode: .alwaysOriginal)
                    let attachment = NSTextAttachment()
                    attachment.image = symbol
                    let size = symbol?.size ?? CGSize(width: 14, height: 16)
                    attachment.bounds = CGRect(x: 0, y: -2, width: size.width, height: size.height)
                    result.append(NSAttributedString(attachment: attachment))
                    result.append(NSAttributedString(string: " ", attributes: [.font: font]))
                } else if let host = link.host(), !host.isEmpty {
                    let attachment = NSTextAttachment()
                    attachment.bounds = CGRect(x: 0, y: -3, width: iconSize, height: iconSize)
                    let icon = NSMutableAttributedString(attachment: attachment)
                    icon.addAttribute(iconHost, value: host, range: NSRange(location: 0, length: icon.length))
                    icon.append(NSAttributedString(string: " ", attributes: [.font: font]))
                    result.append(icon)
                }
            }
            result.append(NSAttributedString(string: String(value[run.range].characters), attributes: attributes))
        }
        return result
    }

    // MARK: Height

    static func height(of text: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                               options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    /// The height of each of a message's parts, at the width of the text inside the bubble.
    static func heights(of segments: [Segment], width: CGFloat) -> [CGFloat] {
        segments.map { segment in
            switch segment {
            case .text(let text):
                return height(of: text, width: width)
            case .code(let code):
                // At least the copy button's height, so a one-line block doesn't crowd it.
                return max(height(of: codeText(code), width: codeWidth(in: width)) + codePadding * 2, 40)
            case .table(let header, let rows, _):
                let rowHeights = ([header] + rows).map { row in row.map { height(of: $0, width: tableMaxColumn) }.max() ?? 0 }
                // A hairline divider and row spacing sit above every row but the header.
                return rowHeights.reduce(0, +) + CGFloat(rows.count) * (tableRowSpacing * 2 + 1) + tablePadding * 2
            case .media(let refs):
                return mediaFrames(refs, width: width).size.height
            }
        }
    }

    /// Where a message's pictures go, from the sizes known right now. One not seen yet holds a fixed shape,
    /// and the row is measured again when its real one arrives.
    static func mediaFrames(_ refs: [MediaRef], width: CGFloat) -> MediaLayout.Frames {
        MediaLayout.frames(refs.map { MediaSizes.shared.state($0.id) }, width: width)
    }

    static func height(of segments: [Segment], width: CGFloat) -> CGFloat {
        let parts = heights(of: segments, width: width)
        return parts.reduce(0, +) + CGFloat(max(0, parts.count - 1)) * blockSpacing
    }

    // MARK: Whole messages

    /// A message ready to draw: its parts, and exactly how big its bubble is.
    final class Rendered: @unchecked Sendable {
        let segments: [Segment]
        /// One for each text part, already laid out. Nil for code and tables.
        let layouts: [TextLayout?]
        let heights: [CGFloat]
        /// One for each part: where its pictures go, or nil for anything else.
        let media: [MediaLayout.Frames?]
        let bubble: CGSize
        let padding: UIEdgeInsets

        /// Every picture in the message, so the transcript knows which rows to measure again when one arrives.
        var pictures: [MediaRef] {
            segments.flatMap { segment in if case .media(let refs) = segment { refs } else { [MediaRef]() } }
        }

        init(segments: [Segment], layouts: [TextLayout?], heights: [CGFloat], media: [MediaLayout.Frames?], bubble: CGSize, padding: UIEdgeInsets) {
            self.segments = segments
            self.layouts = layouts
            self.heights = heights
            self.media = media
            self.bubble = bubble
            self.padding = padding
        }
    }

    struct Source: Sendable {
        let text: String
        let isUser: Bool
        /// The profile of the bot whose chat this is.
        var owner = ""
    }

    /// NSCache is thread-safe, though it isn't marked Sendable.
    nonisolated(unsafe) private static let rendered: NSCache<NSString, Rendered> = {
        let cache = NSCache<NSString, Rendered>()
        cache.countLimit = 1200
        return cache
    }()

    static func clearCache() { rendered.removeAllObjects() }

    /// What the transcript on screen last drew with: its column, text size and colours.
    struct Screen: Sendable {
        let column: CGFloat
        let textSize: CGFloat
        let user: UIColor
        let bot: UIColor
    }

    /// Set by the transcript as it measures, so rows can be made ready before they're handed to it.
    @MainActor static var screen: Screen?

    /// Parses and lays out the newest of these, which are the ones on screen when they arrive. Meant to
    /// be called away from the main thread: the transcript then finds them ready, where before a finished
    /// reply was parsed and laid out on the main thread in the very frame it replaced the streamed one.
    static func warm(_ sources: [Source], for screen: Screen, newest: Int = 25) {
        let timing = PerformanceTrace("text layout")
        var misses = 0
        for source in sources.suffix(newest) {
            if !isReady(source, for: screen) { misses += 1 }
            _ = render(source, column: screen.column, textSize: screen.textSize, primary: source.isUser ? screen.user : screen.bot)
        }
        timing.mark("prepared", count: misses)
    }

    private static func key(_ source: Source, column: CGFloat, textSize: CGFloat) -> NSString {
        "\(source.isUser)|\(Int(column))|\(textSize)|\(source.owner)|\(source.text)" as NSString
    }

    /// Whether this row is already laid out for that screen.
    static func isReady(_ source: Source, for screen: Screen) -> Bool {
        rendered.object(forKey: key(source, column: screen.column, textSize: screen.textSize)) != nil
    }

    /// Drops one message's layout, because a picture in it turned out a different shape.
    static func forget(_ source: Source, column: CGFloat, textSize: CGFloat) {
        rendered.removeObject(forKey: key(source, column: column, textSize: textSize))
    }

    static func render(_ source: Source, column: CGFloat, textSize: CGFloat, primary: UIColor) -> Rendered {
        let key = key(source, column: column, textSize: textSize)
        if let known = rendered.object(forKey: key) { return known }
        let padding = source.isUser ? UIEdgeInsets(top: 11, left: 16, bottom: 11, right: 16)
                                    : UIEdgeInsets(top: 13, left: 16, bottom: 13, right: 16)
        let widest = column - (source.isUser ? 48 : 36) - padding.left - padding.right
        let segments: [Segment]
        if source.isUser {
            let color: UIColor = primary
            segments = [.text(NSAttributedString(string: source.text, attributes: [.font: UIFont.systemFont(ofSize: textSize), .foregroundColor: color]))]
        } else {
            segments = colored(self.segments(MarkdownDocument.cached(source.text), textSize: textSize, owner: source.owner), primary)
        }
        var layouts: [TextLayout?] = []
        var heights: [CGFloat] = []
        var media: [MediaLayout.Frames?] = []
        var contentWidth: CGFloat = 0
        for segment in segments {
            switch segment {
            case .text(let text):
                let layout = TextLayout(text, width: widest, linkColor: primary)
                layouts.append(layout)
                media.append(nil)
                heights.append(layout.size.height)
                contentWidth = max(contentWidth, layout.size.width)
            case .media(let refs):
                // A picture narrower than the bubble leaves the bubble as narrow as its text.
                let frames = mediaFrames(refs, width: widest)
                layouts.append(nil)
                media.append(frames)
                heights.append(frames.size.height)
                contentWidth = max(contentWidth, frames.size.width)
            case .code, .table:
                layouts.append(nil)
                media.append(nil)
                heights.append(Self.heights(of: [segment], width: widest)[0])
                contentWidth = widest
            }
        }
        let content = heights.reduce(0, +) + CGFloat(max(0, heights.count - 1)) * blockSpacing
        let result = Rendered(segments: segments, layouts: layouts, heights: heights, media: media,
                              bubble: CGSize(width: min(widest, contentWidth) + padding.left + padding.right,
                                             height: content + padding.top + padding.bottom),
                              padding: padding)
        rendered.setObject(result, forKey: key)
        return result
    }

    private static func colored(_ segments: [Segment], _ primary: UIColor) -> [Segment] {
        func paint(_ text: NSAttributedString) -> NSAttributedString {
            let result = NSMutableAttributedString(attributedString: text)
            result.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: result.length)) { value, range, _ in
                if value == nil { result.addAttribute(.foregroundColor, value: primary, range: range) }
            }
            return result
        }
        return segments.map { segment in
            switch segment {
            case .text(let text): .text(paint(text))
            case .code, .media: segment
            case .table(let header, let rows, let size): .table(header: header.map(paint), rows: rows.map { $0.map(paint) }, fontSize: size)
            }
        }
    }
}
