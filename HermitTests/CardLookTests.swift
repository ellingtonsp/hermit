import SwiftUI
import Testing
@testable import Hermit

/// Cards with a look of their own: what arrives, what's drawn, and that odd values never cost the card.
@MainActor @Suite struct CardLookTests {
    private func card(_ inner: String) -> RichCard? {
        RichCard.parse(toolResult: #"{"card": {"app": "X", "title": "T", "# + inner + "}}")
    }

    @Test func theLookArrivesWithTheCard() throws {
        let parsed = try #require(card(#""icon": {"symbol": "airplane"}, "tint": "teal", "cover": {"style": "waves", "emoji": "✈️"}, "blocks": [{"type": "sparkline", "look": "chart", "style": "bar", "values": [1, 2], "series": [{"values": [1, 2], "name": "Won"}], "labels": ["a", "b"], "unit": "$", "target": 3}, {"type": "list", "look": "timeline", "items": [{"title": "Lunch", "trailing": "12:00", "now": true}]}]"#))
        #expect(parsed.icon?.symbol == "airplane")
        #expect(parsed.tint == "teal")
        #expect(parsed.cover?.style == "waves")
        #expect(parsed.blocks?.first?.look == "chart")
        #expect(parsed.blocks?.first?.series?.first?.name == "Won")
        #expect(parsed.blocks?.first?.target == 3)
        #expect(parsed.blocks?.last?.items?.first?.now == true)
        // It survives being saved, as an edited card is.
        #expect(try JSONDecoder().decode(RichCard.self, from: JSONEncoder().encode(parsed)) == parsed)
    }

    @Test func aSymbolThatDoesntExistIsLeftOut() {
        #expect(CardLook.symbol("airplane") == "airplane")
        #expect(CardLook.symbol("flying.saucer.of.doom") == nil)
    }

    @Test func barsStartFromZeroAndALineShowsItsOwnRange() {
        #expect(CardChart.range([[50, 60]], target: nil, fromZero: true) == 0...60)
        #expect(CardChart.range([[50, 60]], target: 70, fromZero: false) == 50...70)
        #expect(CardChart.range([[-5, -2]], target: nil, fromZero: true) == -5...0)
        #expect(CardChart.range([[4, 4]], target: nil, fromZero: false) == 4...8)
        #expect(CardChart.range([[0, 0]], target: nil, fromZero: true) == 0...1)
    }

    @Test func labelsThinOutAndKeepTheLast() {
        #expect(CardChart.shownLabels(5) == [0, 1, 2, 3, 4])
        let shown = CardChart.shownLabels(30)
        #expect(shown.count <= 7)
        #expect(shown.last == 29)
    }

    @Test func amountsAreShort() {
        #expect(CardChart.short(48_000, unit: "$") == "$48k")
        #expect(CardChart.short(-1_250_000, unit: "$") == "-$1.2M")
        #expect(CardChart.short(55, unit: "bpm") == "55 bpm")
        #expect(CardChart.short(12.5, unit: "%") == "12.5%")
        #expect(CardChart.short(9, unit: nil) == "9")
    }

    @Test func partsWithoutAColorGetDifferentOnes() {
        let colors = CardLook.colors(6, tints: [nil, "red"], base: .teal)
        #expect(colors[0] == .teal)
        #expect(colors[1] == .red)
        #expect(Set(colors).count == 6)
    }
}
