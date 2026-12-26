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

    @Test func aStepComesWithOtherWaysToGo() throws {
        let page = try page(#"{"subject": "Acme", "items": [], "state": "active", "next": {"id": "a", "do": "archive", "text": "Archive it", "label": "Archive it", "why": "They signed elsewhere.", "evidence": [], "options": [{"id": "b", "do": "ask", "label": "Draft a note", "detail": "Sales prepares it."}]}, "did": {"text": "Archived", "at": 1, "undo": true}}"#)
        let step = try #require(page.next)
        #expect(step.do == "archive" && step.symbol == "archivebox" && step.options?.first?.label == "Draft a note")
        #expect(page.did?.undo == true && page.state == "active")
        let older = try self.page(#"{"subject": "Acme", "items": []}"#)
        #expect(older.next == nil && older.did == nil && older.state == nil)
    }

    @Test func aPrivateProjectKeepsToTheApp() throws {
        #expect(try page(#"{"subject": "Knee", "items": [], "private": true}"#).private == true)
        #expect(try page(#"{"subject": "Knee", "items": []}"#).private == nil)
        #expect(ProjectChange.keepPrivate(false).fields["private"] as? Bool == false)
    }

    @Test @MainActor func widgetsLeaveOutWhatsPrivate() {
        let bot = Bot(profile: "family", name: "Family", shape: .triangle, color: .green)
        var entry = InboxEntry(item: .bot(bot), needs: [.init(kind: "question", title: "Which day for the knee?")])
        #expect(entry.onWidgets(preview: "Hi").need?.contains("knee") == true && entry.onWidgets(preview: "Hi").preview == "Hi")
        entry.isPrivate = true
        #expect(entry.onWidgets(preview: "Knee is Friday") == (need: "Waiting on you", preview: "Something private"))
        entry.needs = []
        #expect(entry.onWidgets(preview: "Knee is Friday").need == nil)
    }

    @Test @MainActor func aWidgetAnswersOnlyAnApprovalItCanShow() throws {
        let bot = Bot(profile: "family", name: "Family", shape: .triangle, color: .green)
        let need = try JSONDecoder().decode(InboxState.Need.self, from: Data(
            #"{"kind": "approval", "title": "Run the export", "prompt": "p1", "generation": 7}"#.utf8))
        var entry = InboxEntry(item: .bot(bot), needs: [need])
        #expect(entry.approval(session: "s1") == .init(session: "s1", prompt: "p1", generation: 7, detail: "Run the export"))
        #expect(entry.approval(session: nil) == nil)
        entry.isPrivate = true
        #expect(entry.approval(session: "s1") == nil)
        // A question, or an approval from a Mac that sends no ID, opens the app instead.
        entry = InboxEntry(item: .bot(bot), needs: [.init(kind: "approval", title: "Run the export")])
        #expect(entry.approval(session: "s1") == nil)
    }
}
