import Testing
import UIKit
@testable import Hermit

@MainActor
struct TranscriptRowTests {
    private let card = RichCard(title: "Saturday at the coast", body: "Leave at nine, tide pools at eleven, lunch at the harbour cafe, home by five")

    /// Only a reply that folds under its card is drawn as a row of its own kind. Any reply after a card
    /// used to be, and none of those rows were ever reused.
    @Test func onlyARepeatOfTheCardIsKeptApart() {
        let lines = [
            ChatLine(id: "1", kind: .user("Plan Saturday")),
            ChatLine(id: "2", kind: .card(card)),
            ChatLine(id: "3", kind: .assistant("Saturday at the coast: leave at nine, tide pools at eleven, lunch at the harbour cafe, home by five.")),
            ChatLine(id: "4", kind: .assistant("One thing to check first is whether the road past the headland has reopened since the storm.")),
            ChatLine(id: "5", kind: .user("Thanks")),
            ChatLine(id: "6", kind: .assistant("Saturday at the coast: leave at nine, tide pools at eleven, lunch at the harbour cafe, home by five.")),
        ]
        let echoes = TranscriptContext().value(for: lines).echoes
        #expect(echoes == ["3"])
    }

    /// Rows made ready ahead of time are the very ones the transcript is then given, so it lays nothing
    /// out in the frame a finished reply arrives.
    @Test func rowsMadeReadyAreTheOnesTheTranscriptGets() {
        MessageRendering.clearCache()
        let screen = MessageRendering.Screen(column: 390, textSize: 17, user: .white, bot: .white)
        let reply = MessageRendering.Source(text: "A reply made ready **before** it arrives.\n\n- one\n- two", isUser: false)
        let question = MessageRendering.Source(text: "A question", isUser: true)
        MessageRendering.warm([question, reply], for: screen)
        let first = MessageRendering.render(reply, column: 390, textSize: 17, primary: .white)
        #expect(first === MessageRendering.render(reply, column: 390, textSize: 17, primary: .white))
        #expect(first.bubble.height > 0)
        #expect(MessageRendering.isReady(question, for: screen) && MessageRendering.isReady(reply, for: screen))
        #expect(!MessageRendering.isReady(.init(text: "Never seen", isUser: false), for: screen))
    }
}
