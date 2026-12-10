import Foundation
import Testing
@testable import Hermit

@Suite(.serialized)
struct TipsTests {
    @Test func remindLaterComesBackAfterTwoWeeksAndNeverStaysGone() {
        let defaults = UserDefaults.standard
        let saved = (defaults.object(forKey: "tips.never"), defaults.object(forKey: "tips.later"))
        defer {
            defaults.set(saved.0, forKey: "tips.never")
            defaults.set(saved.1, forKey: "tips.later")
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        Tips.remindLater("test.later", now: now)
        #expect(Tips.isDismissed("test.later", now: now.addingTimeInterval(13 * 24 * 3600)))
        #expect(!Tips.isDismissed("test.later", now: now.addingTimeInterval(15 * 24 * 3600)))
        Tips.neverShow("test.never")
        #expect(Tips.isDismissed("test.never", now: now.addingTimeInterval(365 * 24 * 3600)))
        #expect(!Tips.isDismissed("test.other", now: now))
    }
}
