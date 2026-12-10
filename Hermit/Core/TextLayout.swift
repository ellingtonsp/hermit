import UIKit

/// A message's text, laid out once. The same layout gives the bubble its height and is what gets
/// drawn, so a row costs the main thread nothing but painting when it scrolls into view.
///
/// Built on any thread, then only read on the main thread.
final class TextLayout: @unchecked Sendable {
    /// Stands in for `.link`, which the text system would otherwise colour itself.
    static let link = NSAttributedString.Key("hermit.link")

    let storage: NSTextStorage
    let size: CGSize
    private let manager = NSLayoutManager()
    private let container: NSTextContainer

    init(_ text: NSAttributedString, width: CGFloat, linkColor: UIColor) {
        let prepared = NSMutableAttributedString(attributedString: text)
        prepared.enumerateAttribute(.link, in: NSRange(location: 0, length: prepared.length)) { value, range, _ in
            guard let value else { return }
            prepared.removeAttribute(.link, range: range)
            prepared.addAttributes([Self.link: value, .foregroundColor: linkColor], range: range)
        }
        storage = NSTextStorage(attributedString: prepared)
        container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        size = CGSize(width: ceil(used.maxX), height: ceil(used.maxY))
    }

    /// Paints the lines inside `rect`. The drawing context's origin is the top left of the text.
    func draw(in rect: CGRect) {
        let glyphs = manager.glyphRange(forBoundingRect: rect, in: container)
        guard glyphs.length > 0 else { return }
        manager.drawBackground(forGlyphRange: glyphs, at: .zero)
        manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
    }

    func link(at point: CGPoint) -> URL? {
        value(Self.link, at: point) as? URL
    }

    /// The inline code under a tap, as it was written, and where it sits.
    func code(at point: CGPoint) -> (text: String, box: CGRect)? {
        guard let found = value(MessageRendering.inlineCode, at: point) as? String, let glyph = glyph(at: point) else { return nil }
        var range = NSRange()
        _ = storage.attribute(MessageRendering.inlineCode, at: manager.characterIndexForGlyph(at: glyph), effectiveRange: &range)
        let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        // Only the line that was tapped, if the code wraps.
        var line = NSRange()
        let fragment = manager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: &line)
        let box = manager.boundingRect(forGlyphRange: NSIntersectionRange(glyphs, line), in: container).intersection(fragment)
        return (found, box)
    }

    private func glyph(at point: CGPoint) -> Int? {
        guard storage.length > 0 else { return nil }
        let glyph = manager.glyphIndex(for: point, in: container)
        let box = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        return box.insetBy(dx: -6, dy: -6).contains(point) ? glyph : nil
    }

    private func value(_ key: NSAttributedString.Key, at point: CGPoint) -> Any? {
        guard let glyph = glyph(at: point) else { return nil }
        return storage.attribute(key, at: manager.characterIndexForGlyph(at: glyph), effectiveRange: nil)
    }
}

/// Shows a `TextLayout` in strips, and only the strips near the screen, so a very long message
/// never needs one enormous image.
final class MessageTextView: UIView {
    static let stripHeight: CGFloat = 480
    /// Strips this far off screen are painted early, so a flick never shows a blank one.
    private static let reach: CGFloat = 320

    private(set) var layout: TextLayout?
    private var strips: [Int: Strip] = [:]
    private var spare: [Strip] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .staticText
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func set(_ layout: TextLayout) {
        guard layout !== self.layout else { return }
        self.layout = layout
        accessibilityLabel = layout.storage.string
        for (_, strip) in strips { retire(strip) }
        strips = [:]
    }

    /// Call after the frame is set, and again as the list scrolls. `visible` is in this view's coordinates.
    func show(_ visible: CGRect?) {
        guard let layout, bounds.height > 0 else { return }
        let count = Int(ceil(bounds.height / Self.stripHeight))
        var wanted = 0..<count
        if let visible {
            let near = visible.insetBy(dx: 0, dy: -Self.reach)
            let first = max(0, Int(floor(near.minY / Self.stripHeight)))
            let last = min(count - 1, Int(floor(near.maxY / Self.stripHeight)))
            wanted = first <= last ? first..<(last + 1) : 0..<0
        }
        for (index, strip) in strips where !wanted.contains(index) {
            retire(strip)
            strips[index] = nil
        }
        for index in wanted {
            let top = CGFloat(index) * Self.stripHeight
            let frame = CGRect(x: 0, y: top, width: bounds.width, height: min(Self.stripHeight, bounds.height - top))
            if let strip = strips[index] {
                if strip.frame != frame {
                    strip.frame = frame
                    strip.setNeedsDisplay()
                }
                continue
            }
            let strip = spare.popLast() ?? Strip()
            strip.layout = layout
            strip.top = top
            strip.frame = frame
            strip.setNeedsDisplay()
            addSubview(strip)
            strips[index] = strip
        }
    }

    func redraw() {
        for (_, strip) in strips { strip.setNeedsDisplay() }
    }

    private func retire(_ strip: Strip) {
        strip.removeFromSuperview()
        strip.layout = nil
        if spare.count < 4 { spare.append(strip) }
    }

    private final class Strip: UIView {
        var layout: TextLayout?
        var top: CGFloat = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isOpaque = false
            backgroundColor = .clear
            isUserInteractionEnabled = false
            contentMode = .redraw
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func draw(_ rect: CGRect) {
            guard let layout, let context = UIGraphicsGetCurrentContext() else { return }
            context.translateBy(x: 0, y: -top)
            layout.draw(in: CGRect(x: 0, y: top, width: bounds.width, height: bounds.height))
        }
    }
}
