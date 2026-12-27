import Foundation
import Testing
@testable import Hermit

/// Choosing which of an area's stages mean a project is over, and what an older Mac doesn't know of.
struct FinishedStagesTests {
    private func area(_ more: String) throws -> Area {
        try JSONDecoder().decode(Area.self, from: Data("{\"slug\": \"trips\", \"name\": \"Trips\"\(more)}".utf8))
    }

    @Test func notChosenIsNotTheSameAsNone() throws {
        #expect(FinishedStages(try area(", \"finished\": null, \"raising\": \"\"").finished).saved == nil)
        var none = FinishedStages(try area(", \"finished\": [], \"raising\": \"\"").finished)
        #expect(none.chosen && none.saved == [])
        none.chosen = false
        #expect(none.saved == nil)
    }

    @Test func anOlderBridgeKeepsNeither() throws {
        let old = try area(", \"stages\": [\"Booked\"], \"sort\": \"stage\"")
        #expect(old.raising == nil && old.finished == nil && old.other_stages == nil && old.raising_by == nil)
    }

    @Test func aBotsChangeSaysWhoseAndWhatItWas() throws {
        let changed = try area(", \"raising\": \"Refunds\", \"raising_by\": {\"bot\": \"scout\", \"at\": 5, \"was\": \"Visas\"}")
        #expect(changed.raising_by == Area.Change(bot: "scout", at: 5, was: "Visas"))
    }

    @Test func offersTheAreasStagesThenOthersItsRecordsUse() {
        var stages = FinishedStages(["Terminé", "home again"])
        #expect(stages.offered(stages: ["Booked", "Home again", ""], others: ["Paused", "booked"]) == ["Booked", "Home again", "Paused", "Terminé"])
        #expect(stages.has("Home again") && !stages.has("Booked"))
        stages.set("Home again", false)
        stages.set("Booked", true)
        stages.set("Booked", true)
        #expect(stages.saved == ["Terminé", "Booked"])
    }

    @Test func aLongStageMatchesWhatTheBridgeKeeps() {
        let long = "Waiting for the final inspection"
        #expect(FinishedStages([String(long.prefix(24))]).has(long))
    }
}
