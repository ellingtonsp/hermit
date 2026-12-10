import Foundation
import Testing
@testable import Hermit

struct MessageMediaTests {
    private let on = MessageMedia.Options(images: true, namedPaths: true)

    private func take(_ line: String, _ options: MessageMedia.Options? = nil) -> (text: String, items: [MessageMedia.Item]) {
        MessageMedia.take(from: line, options: options ?? on)
    }

    private func paths(_ items: [MessageMedia.Item]) -> [String] {
        items.map { item in
            switch item.source {
            case .path(let path): path
            case .remote(let url): url.absoluteString
            }
        }
    }

    // MARK: MEDIA tags

    @Test(arguments: [
        ("MEDIA:/Users/sam/bot/out/chart.png", "/Users/sam/bot/out/chart.png"),
        ("MEDIA:~/bot/out/chart.JPG", "~/bot/out/chart.JPG"),
        ("MEDIA: /tmp/shot.webp", "/tmp/shot.webp"),
        ("`MEDIA:/tmp/shot.gif`", "/tmp/shot.gif"),
        ("**MEDIA:/tmp/shot.heic**", "/tmp/shot.heic"),
        ("MEDIA:\"/tmp/my shot.png\"", "/tmp/my shot.png"),
        ("MEDIA:`/tmp/my shot.png`", "/tmp/my shot.png"),
        ("MEDIA:/tmp/my shot.png", "/tmp/my shot.png"),
        ("[[as_document]] MEDIA:/tmp/shot.jpeg", "/tmp/shot.jpeg"),
    ])
    func aMediaTagBecomesAnImageAndLeavesTheText(line: String, path: String) {
        let found = take(line)
        #expect(found.text == "")
        #expect(paths(found.items) == [path])
    }

    @Test func aTagInASentenceIsCutOutOfIt() {
        let found = take("Here is the chart MEDIA:/tmp/chart.png.")
        #expect(found.text == "Here is the chart")
        #expect(paths(found.items) == ["/tmp/chart.png"])
    }

    @Test func tagsGluedTogetherStaySeparate() {
        let found = take("MEDIA:/tmp/a.png MEDIA:/tmp/b.png")
        #expect(found.text == "")
        #expect(paths(found.items) == ["/tmp/a.png", "/tmp/b.png"])
        #expect(paths(take("MEDIA:/tmp/a.pngMEDIA:/tmp/b.png").items) == ["/tmp/a.png", "/tmp/b.png"])
    }

    @Test func aTagForADocumentBecomesAFileLink() {
        let found = take("MEDIA:/Users/sam/bot/notes/brief.md")
        #expect(found.items.isEmpty)
        #expect(found.text == "[brief.md](\(FileLinks.url(for: "/Users/sam/bot/notes/brief.md")!.absoluteString))")
        // With files off there is nothing to open, so it reads as its name.
        #expect(take("MEDIA:/tmp/voice.ogg", .init(images: true, namedPaths: false)).text == "voice.ogg")
    }

    @Test(arguments: [
        "Write `MEDIA:/absolute/path/shot.png` to send a file.",
        "social media: /tmp/x.png was mentioned",
        "MEDIA:/path",
        "MEDIA:relative/shot.png",
        "MEDIA:\"not a path.png\"",
    ])
    func whatOnlyLooksLikeATagIsLeftAlone(line: String) {
        let found = take(line, .init(images: true, namedPaths: false))
        #expect(found.text == line)
        #expect(found.items.isEmpty)
    }

    @Test func deliveryFlagsAreHidden() {
        #expect(take("[[audio_as_voice]]").text == "")
        #expect(take("Done. [[as_document]]").text == "Done.")
        #expect(take("Use `[[as_document]]` for that.").text == "Use `[[as_document]]` for that.")
    }

    // MARK: Markdown images

    @Test func aMarkdownImageWithAnAddressLoadsDirectly() {
        let found = take("![Sales by month](https://example.com/charts/sales?id=4)")
        #expect(found.text == "")
        #expect(found.items.map(\.alt) == ["Sales by month"])
        #expect(paths(found.items) == ["https://example.com/charts/sales?id=4"])
    }

    @Test(arguments: [
        ("![shot](/tmp/shot.png)", "/tmp/shot.png"),
        ("![shot](</tmp/my shot.png>)", "/tmp/my shot.png"),
        ("![shot](~/out/shot.gif \"A title\")", "~/out/shot.gif"),
        ("![shot](out/shot.png)", "out/shot.png"),
    ])
    func aMarkdownImageWithAPathComesFromTheMac(line: String, path: String) {
        let found = take("Look: \(line) there")
        #expect(found.text == "Look: there")
        #expect(paths(found.items) == [path])
    }

    @Test(arguments: [
        "![x](http://example.com/a.png)",
        "![x](file:///etc/passwd.png)",
        "![x](javascript:alert(1))",
        "![x](/tmp/notes.md)",
        "`![x](/tmp/a.png)`",
    ])
    func otherSchemesAndKindsAreNotImages(line: String) {
        let found = take(line, .init(images: true, namedPaths: false))
        #expect(found.items.isEmpty)
        #expect(found.text == line)
    }

    @Test func anImageWrittenIntoTheTextIsDropped() {
        let blob = String(repeating: "iVBORw0KGgo", count: 2000)
        let found = take("Here you go ![image](data:image/png;base64,\(blob)) done")
        #expect(found.text == "Here you go done")
        #expect(found.items.isEmpty)
    }

    // MARK: Named files

    @Test func aNamedImageShowsAndKeepsItsText() {
        let found = take("Saved it as `out/chart.png` and /Users/sam/bot/shot.jpg today.")
        #expect(found.text == "Saved it as `out/chart.png` and /Users/sam/bot/shot.jpg today.")
        #expect(paths(found.items) == ["out/chart.png", "/Users/sam/bot/shot.jpg"])
    }

    @Test func aNamedFileThatIsNoImageOrIsALinkAlreadyIsNoImage() {
        #expect(take("See `notes/plan.md` and /tmp/data.csv").items.isEmpty)
        #expect(take("[the shot](https://example.com/tmp/shot.png)").items.isEmpty)
        #expect(take("`let image = \"/tmp/a.png\"`").items.isEmpty)
        #expect(take("https://example.com/a/shot.png").items.isEmpty)
    }

    @Test func namedImagesNeedFilesTurnedOn() {
        #expect(take("Saved `chart.png`", .init(images: true, namedPaths: false)).items.isEmpty)
    }

    // MARK: The setting

    @Test func withImagesOffNothingChanges() {
        let off = MessageMedia.Options(images: false, namedPaths: true)
        for line in ["MEDIA:/tmp/chart.png", "![a](https://example.com/a.png)", "Saved `chart.png`", "[[as_document]]"] {
            let found = take(line, off)
            #expect(found.text == line)
            #expect(found.items.isEmpty)
        }
    }

    // MARK: Whole messages

    @Test func imagesSitWhereTheyWereNamedAndNeighboursShareAGrid() {
        let blocks = MarkdownDocument("Two shots.\nMEDIA:/tmp/a.png\n\nMEDIA:/tmp/b.png\n\nAnd a chart: ![c](https://example.com/c.png)\n\n```\nMEDIA:/tmp/code.png\n```",
                                      autoLink: false, media: on).blocks
        #expect(blocks.count == 5)
        guard case .paragraph = blocks[0], case .media(let pair) = blocks[1], case .paragraph(let words) = blocks[2],
              case .media(let chart) = blocks[3], case .code(let code) = blocks[4] else {
            Issue.record("Unexpected blocks: \(blocks)")
            return
        }
        #expect(paths(pair) == ["/tmp/a.png", "/tmp/b.png"])
        #expect(String(words.characters) == "And a chart:")
        #expect(paths(chart) == ["https://example.com/c.png"])
        #expect(code == "MEDIA:/tmp/code.png")
    }

    @Test func anImageNamedTwiceShowsOnce() {
        let blocks = MarkdownDocument("Saved `chart.png`.\n\nMEDIA:/Users/sam/bot/out/chart.png\nMEDIA:/Users/sam/bot/out/chart.png\nMEDIA:/Users/sam/bot/out/other.png",
                                      autoLink: false, media: on).blocks
        let items = blocks.flatMap { block in if case .media(let items) = block { items } else { [MessageMedia.Item]() } }
        #expect(paths(items) == ["chart.png", "/Users/sam/bot/out/other.png"])
    }

    @Test func listItemsAndHeadingsCarryTheirImages() {
        let blocks = MarkdownDocument("- before `a.png`\n- after `b.png`\n# Shot /tmp/c.png", autoLink: false, media: on).blocks
        #expect(blocks.count == 6)
        guard case .bullet = blocks[0], case .media(let first) = blocks[1], case .bullet = blocks[2],
              case .media(let second) = blocks[3], case .heading = blocks[4], case .media(let third) = blocks[5] else {
            Issue.record("Unexpected blocks: \(blocks)")
            return
        }
        #expect(paths(first) == ["a.png"])
        #expect(paths(second) == ["b.png"])
        #expect(paths(third) == ["/tmp/c.png"])
    }

    @Test func aMessageThatIsOnlyAPictureHasNoEmptyText() {
        let blocks = MarkdownDocument("MEDIA:/tmp/a.png\n", autoLink: false, media: on).blocks
        #expect(blocks.count == 1)
        guard case .media = blocks.first else {
            Issue.record("Unexpected blocks: \(blocks)")
            return
        }
    }

    // MARK: Previews and speech

    @Test func previewsCarryNoTagsOrImageData() {
        let blob = String(repeating: "QUJD", count: 50_000)
        let text = "Deploy passed.\n\nMEDIA:/tmp/a.png\n![image](data:image/png;base64,\(blob))\n[[as_document]]"
        #expect(MessageMedia.plain(text, options: on) == "Deploy passed.")
        // The data is dropped even with images off: it was never meant to be read.
        let off = MessageMedia.plain(text, options: .init(images: false, namedPaths: false))
        #expect(!off.contains("base64"))
        #expect(off.contains("MEDIA:/tmp/a.png"))
    }

    @Test func aPictureAloneStillHasAPreview() {
        #expect(MessageMedia.preview("MEDIA:/tmp/a.png", options: on) == "Sent a picture")
        #expect(MessageMedia.preview("MEDIA:/tmp/a.png\nMEDIA:/tmp/b.png", options: on) == "Sent 2 pictures")
        #expect(MessageMedia.preview("Here.\nMEDIA:/tmp/a.png", options: on) == "Here.")
        #expect(MessageMedia.preview("```\nMEDIA:/tmp/a.png\n```", options: on) == "```\nMEDIA:/tmp/a.png\n```")
    }

    // MARK: While a reply streams

    @Test(arguments: [
        ("Here it is.\nMED", "Here it is.\n"),
        ("Here it is.\nMEDIA:/Users/sam/bot/cha", "Here it is.\n"),
        ("Here it is.\nMEDIA:/Users/sam/bot/chart.png", "Here it is.\nMEDIA:/Users/sam/bot/chart.png"),
        ("See ![the chart](https://exam", "See "),
        ("See ![the chart", "See "),
        ("Wow!", "Wow!"),
        ("Median income rose", "Median income rose"),
        ("```\nMEDIA:/tmp/a", "```\nMEDIA:/tmp/a"),
    ])
    func aHalfTypedTagStaysOutOfSight(tail: String, shown: String) {
        #expect(MessageMedia.heldBack(tail, options: on) == shown)
    }

    @Test func nothingIsHeldBackWithImagesOff() {
        let off = MessageMedia.Options(images: false, namedPaths: false)
        #expect(MessageMedia.heldBack("Here.\nMEDIA:/tmp/cha", options: off) == "Here.\nMEDIA:/tmp/cha")
    }
}
