import Foundation
import Testing
@testable import Hermit

struct CardHistoryTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func readsWhatTheMacKeeps() throws {
        let data = Data("""
        {"answers": {"decision:n:a:1": "Plans changed."}, "history": {
          "decision:n:a:1": {"changes": [], "closed": {"how": "replaced", "why": "Plans changed.", "at": 1800000000, "next": "decision:n:b:2"}},
          "decision:n:b:2": {"changes": [{"at": 1799913600, "why": "Dana moved the date."}]}}}
        """.utf8)
        let found = try JSONDecoder().decode(HermesAPI.CardAnswers.self, from: data)
        let old = try #require(found.history?["decision:n:a:1"]), new = try #require(found.history?["decision:n:b:2"])
        #expect(old.closing(now: now, calendar: calendar) == "Replaced today: Plans changed.")
        #expect(old.closed?.next == "decision:n:b:2")
        #expect(new.closing() == nil)
        #expect(CardHistory.line(new.changes[0], now: now, calendar: calendar) == "Changed yesterday: Dana moved the date.")
    }

    @Test func anOlderMacSendsAnswersAlone() throws {
        let found = try JSONDecoder().decode(HermesAPI.CardAnswers.self, from: Data(#"{"answers": {"7": "Sent"}}"#.utf8))
        #expect(found.answers == ["7": "Sent"])
        #expect(found.history == nil)
    }

    @Test func saysWhoClosedIt() {
        func closing(_ how: String) -> String? {
            CardHistory(closed: .init(how: how, why: "We went another way", at: now.timeIntervalSince1970)).closing(now: now, calendar: calendar)
        }
        #expect(closing("dismissed") == "Not needed: We went another way")
        #expect(closing("closed") == "Closed today: We went another way")
    }
}
