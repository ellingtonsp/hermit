import Foundation
import Testing
@testable import Hermit

struct TriageTests {
    private func card(_ json: String) -> RichCard {
        RichCard.parse(toolResult: #"{"card": \#(json)}"#)!
    }

    private func route(_ label: String, on card: RichCard, running: Bool = true, fresh: Bool = false,
                       helpers: Bool = true, canSteer: Bool = true) -> Triage.Route {
        let action = card.actions!.first { $0.label == label }!
        return Triage.route(action, on: card, running: running, fresh: fresh, helpers: helpers, canSteer: canSteer)
    }

    @Test func aFreeBotGetsEveryTapInItsChat() {
        let brief = card(#"{"app": "Mail", "title": "Jordan", "actions": [{"label": "Draft reply", "message": "Draft it"}]}"#)
        #expect(route("Draft reply", on: brief, running: false) == .chat)
    }

    @Test func whileItWorksAskingForWorkGoesToAHelper() {
        let brief = card(#"{"app": "Mail", "title": "Jordan", "actions": [{"label": "Draft reply", "message": "Draft it"}]}"#)
        #expect(route("Draft reply", on: brief) == .helper)
        // Switched off, or a chat that can't run them: it waits in the queue instead.
        #expect(route("Draft reply", on: brief, helpers: false) == .queue)
    }

    @Test func aSimpleChoiceIsQueuedNotGivenAHelper() {
        let ask = card(#"{"app": "Question", "title": "Which?", "actions": [{"label": "Red", "style": "option", "message": "Red"}]}"#)
        let approve = card(#"{"app": "Deploy", "title": "Roll back?", "actions": [{"label": "Approve", "message": "Go ahead"}]}"#)
        #expect(route("Red", on: ask) == .queue)
        #expect(route("Approve", on: approve) == .queue)
    }

    @Test func theRunningTurnsOwnQuestionSteersIt() {
        let ask = card(#"{"app": "Question", "title": "Which?", "actions": [{"label": "Red", "style": "option", "message": "Red"}]}"#)
        #expect(route("Red", on: ask, fresh: true) == .steer)
        #expect(route("Red", on: ask, fresh: true, canSteer: false) == .queue)
    }

    @Test func aButtonTheBotPinnedStaysInItsChat() {
        let pinned = card(#"{"app": "CRM", "title": "Birch", "actions": [{"label": "Update CRM", "message": "Update it", "solo": false}]}"#)
        #expect(route("Update CRM", on: pinned) == .queue)
    }
}
