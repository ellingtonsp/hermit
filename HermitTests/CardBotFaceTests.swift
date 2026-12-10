import Foundation
import Testing
@testable import Hermit

/// A card can name a bot, and shows its face from the chat's own cache, or a fallback that's never a gap.
@Suite struct CardBotFaceTests {
    private func card(_ json: String) throws -> CardBlock {
        try JSONDecoder().decode(CardBlock.self, from: Data(json.utf8))
    }

    @Test func aKnownBotShowsItsFace() throws {
        let block = try card(#"{"type":"list","items":[{"title":"Chief of Staff","bot":"chief-of-staff","tint":"green"}]}"#)
        let item = try #require(block.items?.first)
        #expect(item.bot == "chief-of-staff")
        #expect(CardBotFace.look(hasFace: true, isPhoto: false, symbol: item.symbol, name: "Chief of Staff") == .face(photo: false))
        #expect(CardBotFace.look(hasFace: true, isPhoto: true, symbol: "circle", name: "Chief of Staff") == .face(photo: true))
    }

    @Test func anUnknownBotFallsBackToItsSymbol() throws {
        let block = try card(#"{"type":"list","items":[{"title":"Unknown","symbol":"questionmark.circle","bot":"nobody"}]}"#)
        let item = try #require(block.items?.first)
        #expect(CardBotFace.look(hasFace: false, isPhoto: false, symbol: item.symbol, name: "Nobody") == .symbol("questionmark.circle"))
    }

    @Test func aMissingFaceWithNoSymbolShowsInitials() {
        #expect(CardBotFace.look(hasFace: false, isPhoto: false, symbol: nil, name: "Chief of Staff") == .initials("CS"))
        #expect(CardBotFace.look(hasFace: false, isPhoto: false, symbol: "", name: "nobody") == .initials("N"))
        #expect(CardBotFace.initials("product-management") == "PM")
        #expect(CardBotFace.initials("") == "?")
    }

    @Test func anImageBlockCanNameABotInsteadOfAURL() throws {
        let block = try card(#"{"type":"image","bot":"sales-lead","alt":"Sales Lead"}"#)
        #expect(block.bot == "sales-lead")
        #expect(block.url == nil)
    }

    @Test func aRepeatFilledOnTheMacArrivesAsPlainItems() throws {
        // Bindings and each-repeats are filled by the plugin; the phone sees each row with its own bot.
        let block = try card(#"{"type":"list","items":[{"title":"A","bot":"chief-of-staff"},{"title":"B","bot":"sales-lead"}]}"#)
        #expect(block.items?.map(\.bot) == ["chief-of-staff", "sales-lead"])
    }

    @Test func aCardWithoutABotIsUnchanged() throws {
        let block = try card(#"{"type":"list","items":[{"title":"Ship it","symbol":"checkmark.circle","tint":"green","done":true}]}"#)
        let item = try #require(block.items?.first)
        #expect(item.bot == nil)
        #expect(item.symbol == "checkmark.circle")
        #expect(item.done == true)
        let image = try card(#"{"type":"image","url":"https://example.com/a.png"}"#)
        #expect(image.bot == nil)
        #expect(image.url == "https://example.com/a.png")
    }
}
