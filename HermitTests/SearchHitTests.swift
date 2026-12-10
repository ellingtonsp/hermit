import Foundation
import Testing
@testable import Hermit

struct SearchHitTests {
    private func decode(_ json: String) throws -> SearchHit {
        try JSONDecoder().decode(SearchHit.self, from: Data(json.utf8))
    }

    @Test func anOlderBridgesHitIsInTheBotChat() throws {
        let hit = try decode(#"{"profile":"family","session":"s1","id":"7","role":"user","at":1,"snippet":"x"}"#)
        #expect(hit.inBotChat)
        #expect(hit.place == "Bot Chat")
        #expect(hit.newer == nil)
    }

    @Test func aHitElsewhereNamesItsSession() throws {
        let hit = try decode(#"""
        {"profile":"family","session":"s2","id":"8","role":"assistant","at":1,"snippet":"x",
         "title":"Trip plan","source":"telegram","bot_chat":false,"newer":1280}
        """#)
        #expect(!hit.inBotChat)
        #expect(hit.place == "Telegram · Trip plan")
        #expect(hit.newer == 1280)
    }
}
