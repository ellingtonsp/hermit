import Foundation
import Testing
@testable import Hermit

/// What a project's page puts to you: choices, and drafts to approve.
struct ProjectDecisionTests {
    private func page(_ json: String) throws -> SubjectPage {
        try JSONDecoder().decode(SubjectPage.self, from: Data(json.utf8))
    }

    @Test func choicesComeBeforeWhatsAnsweredInWords() throws {
        let page = try page(#"{"subject": "Acme", "items": [], "brief": {"at": 1, "questions": ["How many seats?"], "decisions": [{"question": "Which terms?", "options": ["45 days", "60 days"], "suggest": "60 days", "why": "They asked.", "evidence": []}]}}"#)
        let ask = try #require(page.brief?.toDecide)
        #expect(ask.map(\.question) == ["Which terms?", "How many seats?"])
        #expect(ask[0].suggest == "60 days" && ask[1].options.isEmpty)
    }

    @Test func anOlderBridgeStillAsksItsQuestions() throws {
        let page = try page(#"{"subject": "Acme", "items": [], "brief": {"at": 1, "questions": ["How many seats?"]}}"#)
        #expect(page.brief?.toDecide.count == 1 && page.drafts == nil && page.sent == nil)
    }

    @Test func aDraftSaysWhatsLeftToFill() {
        #expect(SubjectPage.Draft.gaps(in: "We'll take [which hotel] for [dates].") == ["[which hotel]", "[dates]"])
        // However long the gap, it holds the email back.
        #expect(SubjectPage.Draft.gaps(in: "We can do [the payment terms, and any signing date they depend on].").count == 1)
        #expect(SubjectPage.Draft.gaps(in: "See [the plan](https://acme.io), thanks.").isEmpty)
    }

    @Test func aHoldSaysWhenItIs() throws {
        let page = try page(#"{"subject": "Acme", "items": [], "drafts": [{"id": "1", "kind": "hold", "for": "Read it", "evidence": [], "title": "Read it", "start": "2026-12-28T10:00:00-08:00", "end": "2026-12-28T11:00:00-08:00"}, {"id": "2", "kind": "hold", "for": "x", "evidence": [], "start": "soon", "end": "later"}]}"#)
        let drafts = try #require(page.drafts)
        #expect(drafts[0].time?.contains("Dec") == true && drafts[1].time == nil)
    }
}
