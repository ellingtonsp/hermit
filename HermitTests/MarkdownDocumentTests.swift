import Foundation
import Testing
@testable import Hermit

struct MarkdownDocumentTests {
    private func plain(_ text: AttributedString) -> String { String(text.characters) }

    @Test func parsesEachBlockKind() {
        let blocks = MarkdownDocument("# Title\n\nHello **there**\n\n- one\n2. two\n\n```\nlet x = 1\n```").blocks
        #expect(blocks.count == 5)
        guard case .heading(let title) = blocks[0], case .paragraph(let body) = blocks[1],
              case .bullet(let bullet) = blocks[2], case .numbered(let number, let item) = blocks[3],
              case .code(let code) = blocks[4] else {
            Issue.record("Unexpected blocks: \(blocks)")
            return
        }
        #expect(plain(title) == "Title")
        #expect(plain(body) == "Hello there")
        #expect(plain(bullet) == "one")
        #expect(number == "2" && plain(item) == "two")
        #expect(code == "let x = 1")
    }

    @Test func fillsShortTableRows() {
        let blocks = MarkdownDocument("| A | B |\n|---|---|\n| 1 |").blocks
        guard case .table(let header, let rows) = blocks.first else {
            Issue.record("Not a table: \(blocks)")
            return
        }
        #expect(header.map(plain) == ["A", "B"])
        #expect(rows.first?.count == 2)
    }

    @Test func markdownInsideCodeStaysLiteral() {
        guard case .code(let code) = MarkdownDocument("```\n# not a heading\n```").blocks.first else {
            Issue.record("Not code")
            return
        }
        #expect(code == "# not a heading")
    }

    @Test func collectsLinkedHosts() {
        #expect(MarkdownDocument("See [docs](https://example.com/a)").hosts == ["example.com"])
    }

    @Test func unclosedCodeStillShows() {
        #expect(MarkdownDocument("```\nstill typing").blocks == [.code("still typing")])
    }

    @Test func cachedMatchesFreshParse() {
        let text = "Cached **text** \(UUID())"
        #expect(MarkdownDocument.cached(text).blocks == MarkdownDocument(text).blocks)
    }
}
