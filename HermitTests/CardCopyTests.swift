import Foundation
import Testing
import UIKit
@testable import Hermit

@MainActor @Suite(.serialized) struct CardCopyTests {
    private static let text = "Hi Dana 👋🏽\n\nLoved the talk — here's the deck:\n  https://example.com/deck?a=1&b=2#top\n\n– Sam 👩‍💻\n"

    private func card(_ actions: [[String: Any]], _ more: [String: Any] = [:]) throws -> RichCard {
        let card: [String: Any] = ["app": "LinkedIn", "title": "Message to Dana", "body": Self.text, "actions": actions]
        let json = try JSONSerialization.data(withJSONObject: ["card": card.merging(more) { $1 }])
        return try #require(RichCard.parse(toolResult: String(decoding: json, as: UTF8.self)))
    }

    private var copy: [String: Any] { ["label": "Copy", "copy": Self.text] }

    @Test func lineBreaksEmojiAndLinksCopyExactly() throws {
        let board = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: board.name) }
        let action = try #require(try card([copy]).actions?.first)
        #expect(CardCopy.run(action, to: board))
        #expect(board.string.map { Array($0.utf8) } == Array(Self.text.utf8))
    }

    @Test func otherButtonsDontTouchTheClipboard() throws {
        let board = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: board.name) }
        board.string = "before"
        for action in try card([["label": "Send", "message": "Send it"], ["label": "Open", "url": "https://example.com"],
                                ["label": "Log", "call": "mcp__notion__log"]]).actions ?? [] {
            #expect(!CardCopy.run(action, to: board))
        }
        #expect(board.string == "before")
    }

    @Test func aCopyButtonAloneNeverWaitsOnYou() throws {
        #expect(!Decisions.asksSomething(try card([copy])))
        #expect(Decisions.answers(try card([copy])) == Decisions.results)
        #expect(Decisions.asksSomething(try card([copy, ["label": "Posted", "message": "I posted it"]])))
    }

    @Test func copyingLeavesTheCardOpenAndSendsNothing() throws {
        let store = AppStore()
        let bot = Bot(profile: "copy-test", name: "Test", shape: .drop, color: .white)
        let chat = ChatModel(bot: bot, store: store)
        let card = try card([copy, ["label": "Posted", "message": "I posted it"]])
        chat.show(card)
        let lines = chat.lines.count
        chat.perform(try #require(card.copyButtons.first), onCard: "999999")
        #expect(chat.answeredCards.isEmpty)
        #expect(chat.lines.count == lines)
        #expect(!chat.isRunning)
    }

    @Test func onlyCopyIsKeptOnAnAnsweredCard() throws {
        let card = try card([copy, ["label": "Posted", "style": "primary", "message": "I posted it"]])
        #expect(card.copyButtons.map(\.label) == ["Copy"])
        #expect(card.primaryAction?.label == "Posted")
    }

    @Test func aNoticeAboutMailStaysAWholeCardWhenItCopies() throws {
        let mail = ["url": "https://mail.google.com/mail/?authuser=alex@acme.example#all/1a238e0d9ae384b8"]
        #expect(MailNote.about(try card([], mail)) != nil)
        #expect(MailNote.about(try card([copy], mail)) == nil)
    }
}
