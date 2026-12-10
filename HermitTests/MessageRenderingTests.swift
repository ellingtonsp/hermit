import Testing
import UIKit
@testable import Hermit

@MainActor
struct MessageRenderingTests {
    private func segments(_ text: String) -> [MessageRendering.Segment] {
        MessageRendering.segments(MarkdownDocument(text, autoLink: false), textSize: 17)
    }

    /// A plain text view using the same text engine, as the reference for size.
    private func reference(_ text: NSAttributedString) -> UITextView {
        let view = UITextView(usingTextLayoutManager: false)
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.attributedText = text
        return view
    }

    private func measured(_ text: NSAttributedString, width: CGFloat) -> CGFloat {
        reference(text).sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
    }

    @Test(arguments: [
        "Short line",
        "A much longer paragraph that needs to wrap across several lines inside a chat bubble on a phone screen, with **bold** and *italic* words.",
        "# Heading\n\nBody text after it.\n\n- first item that is long enough to wrap onto a second line in the bubble\n- second\n\n3. numbered",
        "With a [link](https://example.com/page) in the middle of the text so an icon is inline.",
        "Intro line.\n\n1. **First:** a numbered item long enough to wrap onto a second line here.\n2. **Second:** another one.\n\n**A bold line.**\n\n- **Bullet:** text that wraps across more than one line inside the bubble for sure.\n- Short.\n\nClosing line that also wraps onto a second line when the bubble is narrow.",
    ])
    func predictedHeightMatchesTheRealTextView(text: String) throws {
        guard case .text(let native)? = segments(text).first else {
            Issue.record("Expected text")
            return
        }
        for width in [240.0, 300.0, 340.0] {
            #expect(abs(TextLayout(native, width: width, linkColor: .label).size.height - measured(native, width: width)) <= 1)
        }
    }

    @Test func codeSplitsTheTextAroundIt() {
        let parts = segments("Before\n\n```\none\ntwo\n```\n\nAfter")
        #expect(parts.count == 3)
        guard case .code("one\ntwo") = parts[1] else {
            Issue.record("Expected code in the middle")
            return
        }
    }

    @Test func codeHeightGrowsByLine() {
        let one = MessageRendering.height(of: segments("```\na\n```"), width: 300)
        let three = MessageRendering.height(of: segments("```\na\nb\nc\n```"), width: 300)
        #expect(three > one)
    }

    @Test func longCodeWrapsInsteadOfRunningOff() {
        let line = "gh secret set SCHEMA_DRIFT_APP_PRIVATE_KEY --repo acme-fertility/acme-mvp < ~/Downloads/key.pem"
        let short = MessageRendering.height(of: segments("```\nls\n```"), width: 300)
        let long = MessageRendering.height(of: segments("```\n\(line)\n```"), width: 300)
        #expect(long > short + 30)
    }

    @Test func inlineCodeCarriesWhatATapCopies() {
        guard case .text(let text) = segments("Run `gh auth login` first.")[0] else {
            Issue.record("Expected text")
            return
        }
        var found: [String] = []
        text.enumerateAttribute(MessageRendering.inlineCode, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let value = value as? String { found.append(value) }
        }
        #expect(found == ["gh auth login"])
    }

    /// The row is as tall as its pictures before any of them has arrived, and takes their real shape after.
    @Test func aRowHoldsRoomForItsPicturesAndTakesTheirShapeWhenKnown() throws {
        let path = "/tmp/render-\(UUID().uuidString).png"
        let source = MessageRendering.Source(text: "The chart.\nMEDIA:\(path)", isUser: false, owner: "tester")
        let words = MessageRendering.render(.init(text: "The chart.", isUser: false), column: 360, textSize: 17, primary: .label)
        let before = MessageRendering.render(source, column: 360, textSize: 17, primary: .label)
        let ref = try #require(before.pictures.first)
        #expect(ref.id.hasPrefix("tester"))
        let guess = try #require(before.media.compactMap { $0 }.first)
        #expect(guess.size.height == ceil(guess.size.width * 3 / 4))
        #expect(before.bubble.height == words.bubble.height + MessageRendering.blockSpacing + guess.size.height)

        MediaSizes.shared.set(ref.id, pixels: CGSize(width: 1600, height: 900))
        defer { MediaSizes.shared.forget(ref.id) }
        MessageRendering.forget(source, column: 360, textSize: 17)
        let after = MessageRendering.render(source, column: 360, textSize: 17, primary: .label)
        let real = try #require(after.media.compactMap { $0 }.first)
        #expect(real.size.height == ceil(real.size.width * 9 / 16))
        #expect(after.bubble.height == words.bubble.height + MessageRendering.blockSpacing + real.size.height)
    }

    @Test func aMessageThatIsOnlyAPictureIsABubbleItsSize() {
        let rendered = MessageRendering.render(.init(text: "MEDIA:/tmp/only-\(UUID().uuidString).png", isUser: false),
                                               column: 360, textSize: 17, primary: .label)
        #expect(rendered.segments.count == 1)
        // 360 across, less the margin beside a bot's bubble and its padding, at four to three.
        #expect(rendered.media.first??.size == CGSize(width: 292, height: 219))
        // The picture and the bubble's padding, with no empty line of text beside it.
        #expect(rendered.bubble == CGSize(width: 292 + 32, height: 219 + 26))
        // What someone typed is never read as a picture.
        let typed = MessageRendering.render(.init(text: "MEDIA:/tmp/typed.png", isUser: true), column: 360, textSize: 17, primary: .label)
        #expect(typed.pictures.isEmpty)
    }

    @Test func narrowerIsTaller() {
        let parts = segments(String(repeating: "word ", count: 80))
        #expect(MessageRendering.height(of: parts, width: 200) > MessageRendering.height(of: parts, width: 340))
    }

    @Test func tableHasARowForEachLine() {
        let two = MessageRendering.height(of: segments("| A |\n|---|\n| 1 |"), width: 300)
        let three = MessageRendering.height(of: segments("| A |\n|---|\n| 1 |\n| 2 |"), width: 300)
        #expect(three > two)
    }

    @Test func iconIsMarkedWithItsSite() {
        let parts = MessageRendering.segments(MarkdownDocument("[a](https://example.com/x)", autoLink: false), textSize: 17)
        guard case .text(let native)? = parts.first else {
            Issue.record("Expected text")
            return
        }
        #expect(native.attribute(MessageRendering.iconHost, at: 0, effectiveRange: nil) as? String == "example.com")
    }

    // MARK: Drawn text

    private static let long = (1...40).map { "**Point \($0):** a sentence long enough to wrap onto a second line inside the bubble." }
        .joined(separator: "\n\n")

    @Test func aLinkIsFoundWhereItIsDrawn() {
        guard case .text(let native)? = segments("[tap here](https://example.com/page)").first else {
            Issue.record("Expected text")
            return
        }
        let layout = TextLayout(native, width: 300, linkColor: .label)
        #expect(layout.link(at: CGPoint(x: 60, y: 10))?.host() == "example.com")
        #expect(layout.link(at: CGPoint(x: 290, y: 200)) == nil)
    }

    @Test func drawingPutsInkOnThePage() {
        guard case .text(let native)? = segments("Some words to draw.").first else {
            Issue.record("Expected text")
            return
        }
        let layout = TextLayout(native, width: 300, linkColor: .label)
        let image = UIGraphicsImageRenderer(size: layout.size).image { _ in layout.draw(in: CGRect(origin: .zero, size: layout.size)) }
        let pixels = image.cgImage?.dataProvider?.data.map { Data(referencing: $0) } ?? Data()
        #expect(pixels.contains { $0 != 0 })
    }

    @Test func aLongMessageIsCutIntoStripsNearTheScreen() {
        let rendered = MessageRendering.render(.init(text: Self.long, isUser: false), column: 360, textSize: 17, primary: .label)
        guard let layout = rendered.layouts.first ?? nil else {
            Issue.record("Expected a layout")
            return
        }
        #expect(layout.size.height > MessageTextView.stripHeight * 3)
        let view = MessageTextView(frame: CGRect(origin: .zero, size: layout.size))
        view.set(layout)
        view.show(CGRect(x: 0, y: 0, width: layout.size.width, height: 600))
        let near = view.subviews.count
        view.show(nil)
        #expect(near < view.subviews.count)
        #expect(view.subviews.count == Int(ceil(layout.size.height / MessageTextView.stripHeight)))
    }

    @Test func layoutCanBeBuiltAwayFromTheMainThread() async {
        let text = Self.long + " off main"
        let height = await Task.detached {
            MessageRendering.render(.init(text: text, isUser: false), column: 360, textSize: 17, primary: .label).bubble.height
        }.value
        let again = MessageRendering.render(.init(text: text, isUser: false), column: 360, textSize: 17, primary: .label)
        #expect(height == again.bubble.height)
    }

    /// Prints what the main thread pays to show a long message that was measured in the background:
    /// before, a text view laid it out again; now it only paints.
    @Test func mainThreadCostOfShowingALongMessage() {
        guard case .text(let native)? = segments(Self.long).first else {
            Issue.record("Expected text")
            return
        }
        let width = 308.0, rounds = 30
        func time(_ work: () -> Void) -> Double {
            let start = CACurrentMediaTime()
            for _ in 0..<rounds { work() }
            return (CACurrentMediaTime() - start) / Double(rounds) * 1000
        }
        let layout = TextLayout(native, width: width, linkColor: .label)
        let screen = CGSize(width: width, height: 800)
        let before = time {
            let view = reference(native)
            view.frame = CGRect(x: 0, y: 0, width: width, height: layout.size.height)
            view.layoutIfNeeded()
            _ = UIGraphicsImageRenderer(size: screen).image { context in view.layer.render(in: context.cgContext) }
        }
        let after = time {
            _ = UIGraphicsImageRenderer(size: screen).image { _ in layout.draw(in: CGRect(origin: .zero, size: screen)) }
        }
        print("BENCH long message (\(native.length) characters, \(Int(layout.size.height)) pt tall): text view \(String(format: "%.2f", before)) ms, drawn \(String(format: "%.2f", after)) ms")
        #expect(after < before)
    }
}
