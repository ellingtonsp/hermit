import Foundation
import Testing
@testable import Hermit

/// A project's dashboard: what it says at a glance, whichever kind it is.
struct ProjectDashboardTests {
    private var calendar: Calendar { .current }
    private func day(_ text: String) -> Date { ProjectDashboard.day(text)! }

    private func board(_ json: String) throws -> ProjectDashboard {
        try JSONDecoder().decode(ProjectDashboard.self, from: Data(json.utf8))
    }

    private let evidence = #""evidence": [{"kind": "you", "title": "What you wrote", "at": 1}]"#

    @Test func aChecklistLeadsWithItsDeadline() throws {
        let board = try board(#"{"kind": "checklist", "parts": [{"text": "Aims", "state": "done", \#(evidence)}, {"text": "Plan", "state": "open", \#(evidence)}, {"text": "Budget", "state": "you", \#(evidence)}]}"#)
        let due = ProjectList.Project.Due(date: "2027-01-22")
        #expect(board.headline(due: due, now: day("2026-12-23"))?.text == "30 days")
        #expect(board.headline(due: due, now: day("2027-01-21"))?.text == "1 day")
        #expect(board.headline(due: due, now: day("2027-01-22"))?.text == "Today")
        #expect(board.headline(due: due, now: day("2027-01-24"))?.text == "2 days late")
        #expect(board.headline(due: due, now: day("2027-01-24"))?.late == true)
        #expect(board.headline(due: nil)?.text == "1 of 3")
        #expect(board.ordered.map(\.text) == ["Budget", "Plan", "Aims"])
    }

    @Test func aTripCountsDownThenCountsItsDays() throws {
        let board = try board(#"{"kind": "itinerary", "legs": [{"when": "2027-04-10", "text": "Fly out", "type": "flight", "state": "booked", \#(evidence)}, {"when": "2027-04-14", "until": "2027-04-18", "text": "Porto", "type": "stay", "state": "open", \#(evidence)}], "budget": {"label": "booked", "unit": "$", "amount": 3140, "of": 6000, \#(evidence)}}"#)
        func text(_ now: String) -> String? { board.headline(due: nil, now: day(now))?.text }
        #expect(text("2026-12-23") == "108 days")
        #expect(text("2027-04-10") == "Day 1 of 9")
        #expect(text("2027-04-18") == "Day 9 of 9")
        #expect(text("2027-04-19") == "Over")
        #expect(board.legs?.map(\.status) == ["Booked", "To plan"])
        let budget = try #require(board.budget)
        #expect(budget.written(budget.amount) == "$" + 3140.formatted() && abs(budget.share - 0.523) < 0.001)
    }

    @Test func aTrendLeadsWithItsLatest() throws {
        let board = try board(#"{"kind": "trend", "label": "overhead reach", "unit": "°", "goal": 170, "points": [{"date": "2026-10-28", "value": 118, \#(evidence)}, {"date": "2026-12-20", "value": 152, "evidence": [{"kind": "you", "title": "You logged it", "at": 1}]}], "week": {"label": "sessions", "target": 3, "done": ["2026-12-21"], "planned": ["2026-12-23"]}}"#)
        #expect(board.headline(due: nil) == .init(text: "152°", detail: "Overhead reach"))
        #expect(board.lastIsLogged)
        let week = try #require(board.week)
        #expect(week.words(now: day("2026-12-23")) == "1 of 3 sessions")
        #expect(week.days(now: day("2026-12-23")).filter { $0.day != .off }.map(\.day) == [.done, .planned])
        #expect(week.words(now: day("2027-01-06")) == "0 of 3 sessions")
        #expect(ProjectDashboard.written(81.5, unit: "kg") == "\(81.5.formatted()) kg")
    }

    @Test func aNumberIsReadAsTyped() {
        let us = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE")
        #expect(ProjectDashboardCard<Never>.value(" 131.5 ", locale: us) == 131.5)
        #expect(ProjectDashboardCard<Never>.value("1,200", locale: us) == 1200)
        #expect(ProjectDashboardCard<Never>.value("131,5", locale: german) == 131.5)
        #expect(ProjectDashboardCard<Never>.value("", locale: us) == nil)
    }

    @Test func anOpenItemSaysWhatItWaitsOn() throws {
        let page = try JSONDecoder().decode(SubjectPage.self, from: Data(#"""
            {"subject": "A", "items": [], "brief": {"line": "Fine.", "actions": [
                {"text": "Introduce Lee", "who": "you", "evidence": [], "waits_on": "the order is signed"}, {"text": "Call Pam", "who": "you", "evidence": []}]}}
            """#.utf8))
        #expect(page.brief?.actions?.map(\.waits_on) == ["the order is signed", nil])
    }

    @Test func aKindThisAppDoesntKnowIsLeftOut() throws {
        #expect(try !board(#"{"kind": "gauge"}"#).isDrawable)
        #expect(try !board(#"{"kind": "checklist", "parts": []}"#).isDrawable)
        #expect(try board(#"{"kind": "figures", "figures": [{"label": "a year", "value": "$48,000", \#(evidence)}]}"#).headline(due: nil)?.text == "$48,000")
        let older = try JSONDecoder().decode(SubjectPage.self, from: Data(#"{"subject": "A", "items": [], "brief": {"line": "Fine."}}"#.utf8))
        #expect(older.dashboard_choice == nil && older.brief?.dashboard == nil)
        #expect(ProjectDashboard.asked("itinerary") == "an itinerary" && ProjectDashboard.asked("none") == nil && ProjectDashboard.asked(nil) == nil)
        #expect(ProjectChange.dashboard("none").fields["dashboard"] as? String == "none")
    }

    @Test func aRecordShowsHowFarAlongItIs() throws {
        func record(_ stage: String, _ fields: String = "") throws -> SubjectPage.Record {
            try JSONDecoder().decode(SubjectPage.Record.self, from: Data("""
                {"source": "CRM", "stage": "\(stage)", "fields": [{"label": "Status", "value": "\(stage)"}\(fields)]}
                """.utf8))
        }
        let stages = ["Lead", "Demo", "Proposal", "Won", "Lost"]
        #expect(try record("proposal").reached(in: stages) == 2)
        #expect(try record("Lost").reached(in: stages) == nil)
        #expect(try record("Paused").reached(in: stages) == nil)
        #expect(try record("Demo").reached(in: []) == nil)
        #expect(try record("Demo", #", {"label": "Deal Value", "value": "$48,000"}"#).amount?.value == "$48,000")
        #expect(try record("Demo", #", {"label": "Budget date", "value": "2027-01-04"}, {"label": "Value prop", "value": "Saves time"}"#).amount == nil)
    }
}
