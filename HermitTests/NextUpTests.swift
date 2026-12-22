import Foundation
import Testing
@testable import Hermit

struct NextUpTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }
    /// Monday, December 21, 2026, late in the evening there.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 23, minute: 30))! }

    private func list(_ projects: [(String, String?, String, String)], nextUp: Bool? = true) throws -> ProjectList {
        let rows = projects.map { name, date, state, area in
            let due = date.map { "{\"date\": \"\($0)\", \"text\": \"Call\"}" } ?? "null"
            return """
            {"slug": "\(name)", "name": "\(name)", "state": "\(state)", "cards": 0, "waiting": 0, "bots": [], "tasks": 0, "at": 1,
             "area": "\(area)", "due": \(due)}
            """
        }
        let shown = nextUp.map { ", \"next_up\": \($0)" } ?? ""
        let json = "{\"projects\": [\(rows.joined(separator: ","))], \"areas\": [{\"slug\": \"sales\", \"name\": \"Sales\"\(shown)}]}"
        return try JSONDecoder().decode(ProjectList.self, from: Data(json.utf8))
    }

    @Test func groupsByDayInTheOwnersTimeZone() throws {
        let due = DueGroups.nextUp(try list([
            ("Old", "2026-12-12", "active", "sales"), ("Slipped", "2026-12-20", "active", "sales"),
            ("Now", "2026-12-21", "focus", "sales"), ("Next", "2026-12-22", "active", "sales"),
            ("Week", "2026-12-28", "active", "sales"), ("Far", "2027-01-04", "active", "sales"),
            ("Hushed", "2026-12-22", "quiet", "sales"), ("Undated", nil, "active", "sales"), ("Loose", "2026-12-22", "active", "other"),
        ]), now: now, calendar: calendar)
        #expect(due.late.map(\.name) == ["Slipped", "Old"])
        #expect(due.today.map(\.name) == ["Now"])
        #expect(due.soon.map(\.name) == ["Next", "Week"])
        #expect(due.later.map(\.name) == ["Far"])
        #expect(due.undated.isEmpty)
    }

    @Test func anAreaCanStayOutAndAnOlderBridgeShowsNothing() throws {
        for shown in [false, nil] as [Bool?] {
            let due = DueGroups.nextUp(try list([("Now", "2026-12-21", "active", "sales")], nextUp: shown), now: now, calendar: calendar)
            #expect(due.today.isEmpty)
        }
    }

    @Test func labelsReadPlainly() {
        func label(_ date: String) -> String { ProjectList.Project.Due(date: date).label(from: now, calendar: calendar) }
        #expect(label("2026-12-12") == "9 days late")
        #expect(label("2026-12-20") == "1 day late")
        #expect(label("2026-12-21") == "Today")
        #expect(label("2026-12-22") == "Tomorrow")
        #expect(label("soon") == "soon")
    }
}
