import Foundation
import Testing
@testable import Hermit

@MainActor
@Suite struct StreamingTests {
    @Test func aWordArrivesWhole() {
        #expect(StreamPace.wordEnd(in: "tide pools work", atLeast: 2) == 4)
        #expect(StreamPace.wordEnd(in: "tide pools work", atLeast: 5) == 10)
        #expect(StreamPace.wordEnd(in: "a", atLeast: 3) == 1)
        // A long address is cut a little past what was owed, not held back whole.
        #expect(StreamPace.wordEnd(in: String(repeating: "x", count: 80), atLeast: 4) == 16)
    }

    @Test func thePaceCatchesUpWithLargeBursts() {
        #expect(StreamPace.speed(backlog: 3, ending: false) == StreamPace.slowest)
        #expect(StreamPace.speed(backlog: 5000, ending: false) > StreamPace.fastest)
        #expect(StreamPace.speed(backlog: 5000, ending: true) > StreamPace.speed(backlog: 5000, ending: false))
        #expect(StreamPace.speed(backlog: 10, ending: true) == StreamPace.fastest)
    }

    @Test func aLargeBurstDoesNotLeaveSecondsOfUnreadText() {
        var backlog = 5_000.0
        var speed = StreamPace.slowest
        for _ in 0..<Int(2 / StreamPace.tick) {
            speed += (StreamPace.speed(backlog: Int(backlog), ending: false) - speed) * StreamPace.easing
            backlog = max(0, backlog - speed * StreamPace.tick)
        }
        #expect(backlog < 500)
    }

    @Test(arguments: [
        ("Pools are **small", "Pools are **small**"),
        ("Pools are **", "Pools are "),
        ("Pools are **small** and `cod", "Pools are **small** and `cod`"),
        ("See [the chart](https://exam", "See the chart"),
        ("See [the chart](https://example.com) now", "See [the chart](https://example.com) now"),
        ("Done **bold** text.", "Done **bold** text."),
        ("```\nlet a = **b", "```\nlet a = **b"),
    ])
    func halfTypedMarksStayOutOfSight(tail: String, shown: String) {
        #expect(StreamingMarkdown.tidied(tail) == shown)
    }

    /// A reply fed in a few letters at a time has to end up as the same blocks as the whole reply parsed
    /// at once, or the bubble would change shape when the finished message takes its place.
    @Test(arguments: [
        "First paragraph.\n\nSecond with **bold** and a [link](https://example.com).\n\nThird.",
        "Shopping:\n- apples\n- **pears** and `plums`\n- a | bar\n\nThen:\n1. wash\n2. chop\n3. serve\nA closing line.",
        "# Title\nIntro line\nsecond line\n## Next\n- one\n- two\n\n```\n- not a list\n\n# not a heading\n```\n- after code\ndone",
        "| a | b |\n|---|---|\n| 1 | 2 |\n- item | with bar\n|---|\n| x |\n\nend",
        "- one\r\n- two\r\n\r\npara\r\n",
        "Here is the chart.\nMEDIA:/Users/sam/bot/out/chart.png\n\nAnd two more:\nMEDIA:/tmp/a.png\nMEDIA:/tmp/b.gif\nDone.",
        "See ![the chart](https://example.com/c.png) inline.\n\n- saved `a.png`\n- next\n\nMEDIA:/tmp/a.png\n# Shot ![s](/tmp/s.png)",
        "MEDIA:/tmp/a.png\n\nMEDIA:/tmp/a.png\nwords\n[[as_document]] MEDIA:/tmp/notes.md\n\n```\nMEDIA:/tmp/code.png\n```\nMEDIA:/tmp/b.png",
    ])
    func aReplyFedInPiecesMatchesTheWholeReply(text: String) {
        for step in [1, 3, 7] {
            _ = StreamingMarkdown.blocks("")
            var shown = ""
            var fixed: [MarkdownDocument.Block] = []
            var rest = Substring(text)
            while !rest.isEmpty {
                shown += rest.prefix(step)
                rest = rest.dropFirst(step)
                let blocks = StreamingMarkdown.blocks(shown)
                // What was called finished stays as it was.
                #expect(Array(blocks.prefix(fixed.count)) == fixed)
                fixed = Array(blocks.prefix(StreamingMarkdown.finished.count))
            }
            #expect(StreamingMarkdown.blocks(text) == MarkdownDocument(text, autoLink: false).blocks)
        }
    }

    /// A long list has no blank lines. Each item is finished as soon as its line ends.
    @Test func listItemsAreFinishedAsTheirLinesEnd() {
        _ = StreamingMarkdown.blocks("")
        _ = StreamingMarkdown.blocks("- one\n- two\n- thr")
        #expect(StreamingMarkdown.finished.count == 2)
        let before = StreamingMarkdown.finished.reply
        _ = StreamingMarkdown.blocks("A different reply")
        #expect(StreamingMarkdown.finished.count == 0)
        #expect(StreamingMarkdown.finished.reply != before)
    }
}
