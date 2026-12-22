import Foundation
import Testing
@testable import Hermit

struct FinderTests {
    private func list(_ json: String) throws -> ProjectList {
        try JSONDecoder().decode(ProjectList.self, from: Data(json.utf8))
    }

    @Test func readsAnOlderBridgeAndOneWhereNothingIsChosen() throws {
        #expect(try list(#"{"projects": []}"#).finder == nil)
        let new = try list(#"{"projects": [], "finder": {"on": null, "bots": ["fitness"], "ran": null, "problem": null, "running": false}}"#)
        #expect(new.finder != nil)
        #expect(new.finder?.on == nil)
        #expect(new.finder?.bots == ["fitness"])
    }

    @Test func aFoundProjectCarriesItsBotsAndDate() throws {
        let found = try list(#"""
        {"projects": [], "suggestions": [{"id": "a", "kind": "project", "name": "Shoulder rehab", "by": "fitness", "at": 1.5,
         "why": "It's better", "found": ["Fitness: less pain"], "bots": ["fitness", "family"], "due": "2027-01-05",
         "talk": [], "cards": ["family:1"], "aliases": []}]}
        """#).suggestions?.first
        #expect(found?.bots == ["fitness", "family"])
        #expect(found?.area == nil)
        #expect(found?.due.flatMap { ProjectList.Project.Due(date: $0).day } != nil)
        #expect(ProjectList.Project.Due(date: "soon").day == nil)
    }
}
