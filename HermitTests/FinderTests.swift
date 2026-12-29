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

    @Test func aCardSaysWhatItsAnswerIsDoing() throws {
        let found = try JSONDecoder().decode(Suggestion.self, from: Data(#"{"id": "a", "kind": "project", "name": "Shoulder rehab"}"#.utf8))
        #expect(found.words(accept: true, rename: nil, area: "Health", into: nil) == ("Adding Shoulder rehab…", "Added to Health"))
        #expect(found.words(accept: true, rename: "Left shoulder", area: nil, into: nil) == ("Adding Left shoulder…", "Added"))
        #expect(found.words(accept: true, rename: nil, area: nil, into: "Fitness") == ("Merging into Fitness…", "Merged into Fitness"))
        #expect(found.words(accept: false, rename: nil, area: nil, into: nil).done == nil)
    }

    @MainActor @Test func anAnsweredSuggestionStaysGoneAndAFailedOneComesBack() async throws {
        let answers = SuggestionAnswers()
        let one = try JSONDecoder().decode(Suggestion.self, from: Data(#"{"id": "a", "kind": "project", "name": "A"}"#.utf8))
        await answers.send("a", working: "Adding", done: "Added", hold: .zero) {
            #expect(answers.steps["a"] == .working("Adding"))
            throw URLError(.timedOut)
        } finished: { _ in Issue.record("finished") }
        guard case .failed = answers.steps["a"] else { Issue.record("should say it failed"); return }
        #expect(answers.left([one]).count == 1)
        await answers.send("a", working: "Adding", done: "Added", hold: .zero) {} finished: { #expect($0 == false) }
        #expect(answers.left([one]).isEmpty)
        #expect(answers.steps["a"] == nil)
    }

    @MainActor @Test func twoAnswersAtOnceLoadThePageAgainOnce() async {
        let answers = SuggestionAnswers()
        var reloads = 0
        await answers.send("a", working: "", done: nil) {
            await answers.send("b", working: "", done: nil) {} finished: { if $0 { reloads += 1 } }
        } finished: { if $0 { reloads += 1 } }
        #expect(reloads == 1)
    }
}
