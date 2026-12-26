import Foundation
import Testing
@testable import Hermit

struct PinnedCardTests {
    private func card(_ json: String) throws -> RichCard {
        try JSONDecoder().decode(RichCard.self, from: Data(json.utf8))
    }

    private func pinned(_ card: RichCard, at date: Date = .distantPast) -> PinnedCard? {
        PinnedCard(card: card, profile: "sales", botName: "Sales", colorHex: "8FE3D6", now: date)
    }

    @Test func aCardIsKnownByItsIdOrElseItsTitle() throws {
        #expect(PinnedCard.id(for: try card(#"{"id": "acme", "title": "Acme deal"}"#), profile: "sales") == "sales/id:acme")
        #expect(PinnedCard.id(for: try card(#"{"title": " Acme Deal "}"#), profile: "sales") == "sales/title:acme deal")
        #expect(PinnedCard.id(for: try card(#"{"body": "No heading"}"#), profile: "sales") == nil)
    }

    @Test func aCardFlattensToWhatAWidgetCanDraw() throws {
        let flat = try #require(pinned(try card(#"""
        {"id": "acme", "app": "Deals", "title": "Acme deal", "status": "Negotiating",
         "fields": [{"label": "Owner", "value": "Sales"}],
         "blocks": [{"type": "metrics", "items": [{"label": "Value", "value": "$48,000", "delta": "+4%", "tint": "green"}]},
                    {"type": "progress", "value": 1.4},
                    {"type": "list", "items": [{"title": "Contract", "trailing": "Sent"}]},
                    {"type": "text", "text": "Waiting on legal."}]}
        """#)))
        #expect(flat.title == "Acme deal" && flat.app == "Deals" && flat.status == "Negotiating")
        #expect(flat.rows == [.init(label: "Owner", value: "Sales"), .init(label: "Value", value: "$48,000 +4%", tint: "green"),
                              .init(label: "Contract", value: "Sent")])
        #expect(flat.progress == 1 && flat.body == "Waiting on legal.")
    }

    @Test func aPinnedCardFollowsTheBotsNewerOne() throws {
        let old = try #require(pinned(try card(#"{"id": "acme", "title": "Acme deal", "status": "Negotiating"}"#)))
        let other = try #require(PinnedCard(card: try card(#"{"id": "acme", "title": "Acme deal"}"#), profile: "legal",
                                            botName: "Legal", colorHex: "E5484D", now: .distantPast))
        let newer = [try card(#"{"id": "acme", "title": "Acme deal", "status": "Signed"}"#), try card(#"{"title": "Something else"}"#)]
        let next = try #require(Pins.updated([old, other], profile: "sales", cards: newer, now: .now))
        #expect(next[0].status == "Signed" && next[0].updated > old.updated && next[0].botName == "Sales")
        // Another bot's card with the same id is left alone, and nothing changes when the card is the same.
        #expect(next[1] == other)
        #expect(Pins.updated(next, profile: "sales", cards: newer) == nil)
        #expect(Pins.updated([other], profile: "sales", cards: newer) == nil)
    }

    @Test func theNewestOfSeveralWins() throws {
        let old = try #require(pinned(try card(#"{"id": "run", "title": "Deploy", "status": "Queued"}"#)))
        let cards = [try card(#"{"id": "run", "title": "Deploy", "status": "Running"}"#),
                     try card(#"{"id": "run", "title": "Deploy", "status": "Passed"}"#)]
        #expect(Pins.updated([old], profile: "sales", cards: cards)?.first?.status == "Passed")
    }
}
