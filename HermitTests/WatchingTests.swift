import Foundation
import Testing
@testable import Hermit

/// The Watching switches as the Mac sends them, and the words under each.
@Suite struct WatchingTests {
    @Test func readsWhatTheMacSends() throws {
        let json = #"""
        {"sources": [{"id": "calendar", "title": "Calendar", "detail": "Your events", "where": "phone", "uses": ["Tidings"], "on": true},
                     {"id": "mail", "title": "Mail", "detail": "New mail", "where": "mac", "uses": [], "on": false}],
         "bots": [{"bot": "family", "title": "Family", "available": true,
                   "connectors": [{"name": "gmail", "ready": true, "on": true}, {"name": "slack", "ready": false, "on": false}]},
                  {"bot": "work", "title": "Work", "available": false, "connectors": []}]}
        """#
        let watching = try JSONDecoder().decode(Watching.self, from: Data(json.utf8))
        #expect(watching.sources.map(\.id) == ["calendar", "mail"])
        #expect(watching.sources[0].on && !watching.sources[1].on)
        #expect(watching.bots[0].connectors.map(\.name) == ["gmail", "slack"])
        #expect(!watching.bots[0].connectors[1].ready)
        #expect(!watching.bots[1].available)
    }

    @Test func saysWhatReadsEachSource() {
        #expect(Watching.usage([]) == "Nothing uses this yet")
        #expect(Watching.usage(["Tidings"]) == "Used by Tidings")
    }

    @Test func onlyCalendarAndRemindersNeedThisDevicesAccess() {
        #expect(WatchingView.appleKind("calendar") == .event)
        #expect(WatchingView.appleKind("reminders") == .reminder)
        #expect(WatchingView.appleKind("mail") == nil)
        #expect(WatchingView.appleKind("location") == nil)
    }
}
