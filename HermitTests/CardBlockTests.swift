import Foundation
import Testing
@testable import Hermit

/// A card's blocks are read leniently: a newer plugin's block, or a value of the wrong kind, never costs the card.
@Suite struct CardBlockTests {
    private func card(_ json: String) -> RichCard? {
        RichCard.parse(toolResult: #"{"card": {"app": "X", "title": "T", "blocks": "# + json + "}}")
    }

    @Test func blocksArriveWithTheCard() throws {
        let parsed = try #require(card(#"[{"type": "metrics", "items": [{"label": "ARR", "value": "$42k", "trend": "up"}]}, {"type": "sparkline", "values": [1, 2, 3]}]"#))
        #expect(parsed.blocks?.map(\.type) == ["metrics", "sparkline"])
        #expect(parsed.blocks?.first?.items?.first?.value == "$42k")
        #expect(parsed.blocks?.last?.values == [1, 2, 3])
    }

    @Test func oddBlocksDontLoseTheCard() throws {
        let parsed = try #require(card(#"[{"type": "hologram", "depth": 3}, {"items": "not a list"}, {"type": "metrics", "items": [{"label": "Seats", "value": 118}]}]"#))
        #expect(parsed.title == "T")
        #expect(parsed.blocks?.map(\.type) == ["hologram", "unknown", "metrics"])
        // A number where text was expected still reads.
        #expect(parsed.blocks?.last?.items?.first?.value == "118")
    }

    @Test func callingButtonsKeepTheirArguments() throws {
        let parsed = try #require(RichCard.parse(toolResult: #"{"card": {"app": "Notion", "title": "T", "actions": [{"label": "Done", "style": "primary", "call": "mcp__notion__notion_update_page", "with": {"page": "p1", "props": {"status": "Done"}, "count": 2, "urgent": true}, "confirm": true, "done": "Marked done"}]}}"#))
        let action = try #require(parsed.actions?.first)
        #expect(action.call == "mcp__notion__notion_update_page")
        #expect(action.with?["page"] == .string("p1"))
        #expect(action.with?["props"]?.summary == "status: Done")
        #expect(action.with?["count"]?.summary == "2")
        #expect(action.done == "Marked done")
        #expect(RichCardView.describe(call: "mcp__notion__notion_update_page") == "Notion: update page")
        #expect(RichCardView.describe(call: "mcp__wispr_flow__list_folders") == "Wispr flow: list folders")
    }

    @Test func aCardCallTurnShowsOnlyTheLabelAndItsPlaceholderNothing() {
        let sent = "Mark Done\n" + ChatModel.cardCallPrefix + #" {"title":"T","label":"Mark Done"}]"#
        #expect(ChatModel.split(sent).text == "Mark Done")
        #expect(ChatModel.userLines(ChatModel.withheldPrompt, id: "1").isEmpty)
    }

    @Test func inputsReadTheirKindsAndStartingValues() throws {
        let parsed = try #require(card(#"[{"type": "input", "id": "what", "kind": "text", "value": "Lunch"}, {"type": "input", "id": "billable", "kind": "toggle", "value": true}, {"type": "input", "id": "amount", "kind": "number", "value": 48.5}, {"type": "input", "id": "category", "kind": "choice", "options": ["Meals", "Travel"]}]"#))
        let values = CardBlocksView.defaults(parsed.blocks)
        #expect(values["what"] == .string("Lunch"))
        #expect(values["billable"] == .bool(true))
        #expect(values["amount"] == .number(48.5))
        #expect(values["category"] == .string("Meals"))
    }

    @Test func aCardWithTheSameIdReplacesTheEarlierOneInPlace() throws {
        let running = try #require(RichCard.parse(toolResult: #"{"card": {"app": "GitHub", "title": "Deploy", "status": "Running", "id": "deploy-142"}}"#))
        let passed = try #require(RichCard.parse(toolResult: #"{"card": {"app": "GitHub", "title": "Deploy", "status": "Passed", "id": "deploy-142"}}"#))
        let other = try #require(RichCard.parse(toolResult: #"{"card": {"app": "Mail", "title": "Note"}}"#))
        var lines = [ChatLine(id: "10", kind: .card(running)), ChatLine(id: "11", kind: .assistant("Deploying."))]
        #expect(ChatModel.update(passed, in: &lines))
        #expect(lines.count == 2)
        #expect(lines[0].id == "10")
        if case .card(let card) = lines[0].kind { #expect(card.status == "Passed") } else { Issue.record("not a card") }
        #expect(!ChatModel.update(other, in: &lines))
    }
}
