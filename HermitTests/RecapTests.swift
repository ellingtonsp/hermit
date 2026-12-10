import Foundation
import Testing
@testable import Hermit

@Suite struct RecapTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aChatIsDueOnceItHasSatUnopenedLongEnough() {
        #expect(Recap.isDue(seen: now.addingTimeInterval(-8 * 3600), now: now, afterHours: 8))
        #expect(!Recap.isDue(seen: now.addingTimeInterval(-8 * 3600 + 60), now: now, afterHours: 8))
        #expect(Recap.isDue(seen: now.addingTimeInterval(-4 * 86400), now: now, afterHours: 72))
    }

    @Test func offOrNeverOpenedHereIsNeverDue() {
        #expect(!Recap.isDue(seen: now.addingTimeInterval(-30 * 86400), now: now, afterHours: 0))
        // The first visit on a device only starts the clock.
        #expect(!Recap.isDue(seen: nil, now: now, afterHours: 1))
    }

    @Test func timeAwayIsSaidInHoursThenDays() {
        #expect(Recap.away(seen: now.addingTimeInterval(-3600), now: now) == "1 hour")
        #expect(Recap.away(seen: now.addingTimeInterval(-30 * 3600), now: now) == "30 hours")
        #expect(Recap.away(seen: now.addingTimeInterval(-5 * 86400), now: now) == "5 days")
        #expect(Recap.away(seen: now.addingTimeInterval(-600), now: now) == "a while")
    }
}
