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
