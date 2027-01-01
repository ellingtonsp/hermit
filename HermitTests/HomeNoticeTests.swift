import Foundation
import Testing
@testable import Hermit

struct HomeNoticeTests {
    private func update(available: Bool) -> HermesAPI.BridgeUpdate {
        HermesAPI.BridgeUpdate(installed: "0.33.1", latest: available ? "0.33.2" : "0.33.1", available: available, canUpdate: true)
    }

    @Test func aNewerPluginShowsUntilClosedAndNeverInTheDemo() {
        #expect(HomeNotices.showsPluginUpdate(update(available: true), closed: false, demo: false))
        #expect(!HomeNotices.showsPluginUpdate(update(available: true), closed: true, demo: false))
        #expect(!HomeNotices.showsPluginUpdate(update(available: true), closed: false, demo: true))
        #expect(!HomeNotices.showsPluginUpdate(update(available: false), closed: false, demo: false))
        #expect(!HomeNotices.showsPluginUpdate(nil, closed: false, demo: false))
    }

    @Test func aComputerThatUpdatesItselfIsLeftToItUnlessThatFailed() {
        var update = update(available: true)
        update.auto = true
        #expect(!HomeNotices.showsPluginUpdate(update, closed: false, demo: false))
        update.failed = true
        #expect(HomeNotices.showsPluginUpdate(update, closed: false, demo: false))
    }

    @Test func anOlderPluginIsToldApartByNumberNotSpelling() {
        func needs(_ installed: String?) -> Bool {
            HomeNotices.needsPluginUpdate(.init(installed: installed, latest: nil, available: false, canUpdate: true))
        }
        #expect(needs("0.33.1"))
        #expect(needs("0.75.9"))
        #expect(!needs(HomeNotices.neededPlugin))
        #expect(!needs("0.100.0"))
        #expect(!needs(nil))
    }

    /// A bridge from before the switch says nothing about it, which hides the switch.
    @Test func anOlderBridgesAnswerStillReads() throws {
        let old = Data(#"{"installed": "0.75.1", "latest": "0.75.2", "available": true, "canUpdate": true}"#.utf8)
        #expect(try JSONDecoder().decode(HermesAPI.BridgeUpdate.self, from: old).auto == nil)
        let new = Data(#"{"installed": "0.75.60", "latest": "0.75.61", "available": true, "canUpdate": true, "auto": true, "failed": false}"#.utf8)
        #expect(try JSONDecoder().decode(HermesAPI.BridgeUpdate.self, from: new).auto == true)
    }

    private func read(_ fields: String) throws -> HermesAPI.BridgeUpdate {
        try JSONDecoder().decode(HermesAPI.BridgeUpdate.self, from: Data(#"{"installed": "0.75.72", "latest": "0.75.73", "available": true, "canUpdate": true\#(fields)}"#.utf8))
    }

    private func line(_ request: String, now: Double = 1000) throws -> String? {
        try read(#", "waits": true, "request": {\#(request)}"#).request?.line(now: Date(timeIntervalSince1970: now)) { $0.name ?? $0.profile.capitalized }
    }

    /// Only a bridge that waits may be said to wait. An older one stops replies, and the question still says so.
    @Test func theQuestionIsTrueOfTheBridgeThatAnswersIt() throws {
        let old = try read("")
        #expect(old.waits == nil && old.request == nil)
        #expect(old.confirmation(host: "Mac").detail.hasSuffix("Any reply in progress stops."))
        #expect(old.confirmation(host: "Mac").button == "Update and Restart")
        let new = try read(#", "waits": true, "request": null"#)
        #expect(new.request == nil)
        #expect(new.confirmation(host: "Mac").button == "Update when idle")
        #expect(new.confirmation(host: "Mac").detail.hasPrefix("It waits for your bots to finish"))
        #expect(!new.confirmation(host: "Mac").detail.contains("reply in progress"))
    }

    @Test func anUpdateSaysWhatItWaitsFor() throws {
        let then = " Then your bots are away for a minute or two."
        #expect(try line(#""stage": "waiting", "bots": [{"profile": "sales", "name": null}, {"profile": "family", "name": "Family"}], "more": true, "holding": "a bot is working""#)
            == "Waiting for Sales and Family to finish." + then)
        #expect(try line(#""stage": "waiting", "bots": [], "more": true, "holding": "a bot is working""#) == "Waiting for work to finish." + then)
        #expect(try line(#""stage": "waiting", "bots": [], "more": false, "holding": "a terminal""#) == "Waiting for a terminal to end." + then)
        #expect(try line(#""stage": "waiting", "holding": "a restart""#) == "Waiting for Hermes to restart." + then)
        #expect(try line(#""stage": "waiting", "holding": "the download""#) == "Downloading the update." + then)
        #expect(try line(#""stage": "waiting", "holding": "something newer""#) == "Waiting for work to finish." + then)
        // All a device that may not ask is told.
        #expect(try line(#""stage": "waiting", "since": 990, "why": null"#) == "Waiting for a quiet moment." + then)
    }

    @Test func howAnUpdateWentIsSaidForAWhile() throws {
        #expect(try line(#""stage": "restarting""#) == "Updating. Your bots are away for a minute or two.")
        #expect(try line(#""stage": "done", "since": 990"#) == "Updated")
        #expect(try line(#""stage": "done", "since": 990"#, now: 9000) == nil)
        #expect(try line(#""stage": "done", "since": 990, "why": "Restart Hermes to finish.""#, now: 9000) == "Restart Hermes to finish.")
        #expect(try line(#""stage": "cancelled", "since": 990, "why": "It was downloaded.""#) == "The update was cancelled. It was downloaded.")
        #expect(try line(#""stage": "failed", "since": 990, "why": "There was no quiet moment.""#, now: 9000) == "There was no quiet moment.")
        #expect(try line(#""stage": "failed", "since": 990, "why": "There was no quiet moment.""#, now: 90_000) == nil)
        #expect(try line(#""stage": "a word from a newer bridge", "since": 990"#) == nil)
    }

    /// "Up to date" is only said when it's known, and a failure isn't hidden because GitHub can't be reached.
    @Test func settingsSaysOnlyWhatIsKnown() throws {
        func detail(_ latest: String?, _ stage: String?, _ progress: String?) -> String {
            HermesAPI.BridgeUpdate(installed: "0.75.72", latest: latest, available: latest == "0.75.73", canUpdate: true, waits: true,
                                   request: stage.map { .init(stage: $0) }).detail(progress: progress, going: false, auto: false, host: "Mac")
        }
        #expect(detail(nil, nil, nil) == "Hermit couldn't check for a newer version")
        #expect(detail(nil, "failed", "It didn't work.") == "It didn't work.")
        #expect(detail("0.75.73", "failed", "It didn't work.") == "It didn't work.")
        #expect(detail("0.75.72", "failed", "It didn't work.") == "Up to date")
        #expect(detail("0.75.72", "done", "Updated") == "Updated")
        #expect(detail("0.75.72", nil, nil) == "Up to date")
        #expect(detail("0.75.73", nil, nil) == "Version 0.75.73 is available")
    }

    @Test func anUpdateThatWasAskedForShowsOnAComputerThatUpdatesItself() throws {
        #expect(try HomeNotices.showsPluginUpdate(read(#", "auto": true, "request": {"stage": "waiting"}"#), closed: false, demo: false))
        #expect(try !HomeNotices.showsPluginUpdate(read(#", "auto": true, "request": {"stage": "cancelled"}"#), closed: false, demo: false))
        #expect(try !HomeNotices.showsPluginUpdate(read(#", "request": {"stage": "waiting"}"#), closed: true, demo: false))
    }

    @Test func tidingsIsOfferedOnceWhenItsOffAndNothingElseNeedsDoing() {
        #expect(HomeNotices.showsTidingsOffer(tidingsOn: false, seen: false, demo: false, busy: false))
        #expect(!HomeNotices.showsTidingsOffer(tidingsOn: true, seen: false, demo: false, busy: false))
        #expect(!HomeNotices.showsTidingsOffer(tidingsOn: false, seen: true, demo: false, busy: false))
        #expect(!HomeNotices.showsTidingsOffer(tidingsOn: false, seen: false, demo: true, busy: false))
        #expect(!HomeNotices.showsTidingsOffer(tidingsOn: false, seen: false, demo: false, busy: true))
    }

    /// A Mac whose bridge is older than Tidings never answers, and there's nothing to offer.
    @Test func aMacWithoutTidingsIsNeverOffered() {
        #expect(!HomeNotices.showsTidingsOffer(tidingsOn: nil, seen: false, demo: false, busy: false))
    }

    /// The Call Bot shortcut says why it can't call, where the chat's own button would just be missing.
    @Test func theCallShortcutSaysWhyItCant() {
        #expect(CallBotIntent.problem(name: "Family", callsAllowed: true, demo: false, inCall: false) == nil)
        #expect(CallBotIntent.problem(name: "Family", callsAllowed: false, demo: false, inCall: false) == "Voice calls are off for Family.")
        #expect(CallBotIntent.problem(name: "Family", callsAllowed: true, demo: true, inCall: false) == "Calls aren't part of the demo.")
        #expect(CallBotIntent.problem(name: "Family", callsAllowed: true, demo: false, inCall: true) == "You're already on a call in Hermit.")
    }

    @Test func aPhonesBarHoldsOnlyThePlacesThatAreOn() {
        #expect(HomePlace.bar(projects: true, tidings: true) == [.chats, .projects, .waiting, .tidings])
        #expect(HomePlace.bar(projects: false, tidings: false) == [.chats, .waiting])
        #expect(!HomePlace.bar(projects: true, tidings: true).contains(.routines))
        #expect(HomePlace.waiting.short == "Waiting")
        #expect(HomePlace.tidings.short == "Tidings")
    }

    @Test func aPlaceThatLeavesTheBarFallsBackToTheChats() {
        let bar = HomePlace.bar(projects: false, tidings: true)
        #expect(HomePlace.shown(.tidings, among: bar) == .tidings)
        #expect(HomePlace.shown(.projects, among: bar) == .chats)
    }
}
