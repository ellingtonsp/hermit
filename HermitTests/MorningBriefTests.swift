import Foundation
import Testing
@testable import Hermit

/// The brief's schedule goes out as a cron line and comes back as the same time and days.
@Suite struct MorningBriefTests {
    @Test func weekdaysAtHalfSeven() throws {
        let time = try #require(Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()))
        #expect(MorningBrief.cron(time: time, weekdaysOnly: true) == "30 7 * * 1-5")
        #expect(MorningBrief.cron(time: time, weekdaysOnly: false) == "30 7 * * *")
        let read = try #require(MorningBrief.read("30 7 * * 1-5"))
        #expect(read.weekdaysOnly)
        #expect(Calendar.current.component(.hour, from: read.time) == 7)
        #expect(MorningBrief.read("15 6 * * *")?.weekdaysOnly == false)
    }

    @Test func aScheduleChangedElsewhereIsLeftAlone() {
        #expect(MorningBrief.read("0 */2 * * *") == nil)
        #expect(MorningBrief.read("30 7 * * 1,3") == nil)
    }

    @Test func theNameMatchesWhatTheMacLooksFor() {
        #expect(MorningBriefView.name == "Morning brief")
    }

    /// Hermes lets a routine answer [SILENT] to send nothing. A brief always arrives, even on a quiet day.
    @Test func theBriefIsNeverSilent() {
        #expect(MorningBrief.prompt.contains("Never answer [SILENT]."))
    }
}
