import Testing
@testable import Hermit

/// Mini apps taken off the row under a chat's header, per bot.
@Suite struct HiddenMiniAppsTests {
    @Test func hidingOneLeavesTheOthers() {
        var stored = HiddenMiniApps.set("budget", hidden: true, profile: "family", in: "")
        stored = HiddenMiniApps.set("budget", hidden: true, profile: "cfo", in: stored)
        #expect(HiddenMiniApps.isHidden("budget", profile: "family", in: stored))
        #expect(!HiddenMiniApps.isHidden("meals", profile: "family", in: stored))
        stored = HiddenMiniApps.set("budget", hidden: false, profile: "family", in: stored)
        #expect(!HiddenMiniApps.isHidden("budget", profile: "family", in: stored))
        #expect(HiddenMiniApps.isHidden("budget", profile: "cfo", in: stored))
    }

    @Test func hidingTwiceKeepsOneLine() {
        let once = HiddenMiniApps.set("budget", hidden: true, profile: "family", in: "")
        #expect(HiddenMiniApps.set("budget", hidden: true, profile: "family", in: once) == once)
    }
}
