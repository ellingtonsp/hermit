import Foundation
import Testing
@testable import Hermit

/// The watch guide as the Mac sends it: waiting lines apart from the ones in use.
@Suite struct WatchGuideTests {
    @Test func splitsWaitingFromActive() throws {
        let json = #"""
        {"owner": "Flag investors", "limit": 1500, "entries": [
          {"id": "a", "text": "Replies from Dana", "reason": "Lease", "by": "family", "status": "pending",
           "until": "2026-12-01", "scope": "bot", "title": "Family"},
          {"id": "b", "text": "School pickups", "reason": "", "by": "owner", "status": "active",
           "until": null, "scope": "everywhere", "title": "You"}]}
        """#
        let guide = try JSONDecoder().decode(WatchGuide.self, from: Data(json.utf8))
        #expect(guide.owner == "Flag investors")
        #expect(guide.waiting.map(\.id) == ["a"])
        #expect(guide.active.map(\.id) == ["b"])
        #expect(guide.waiting[0].untilText?.hasPrefix("Until Dec") == true)
        #expect(guide.active[0].untilText == nil)
    }
}
