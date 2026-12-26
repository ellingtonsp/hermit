import Foundation
import Testing
@testable import Hermit

/// One suite, in order: the request sits in one place in the app group.
@Suite(.serialized) struct BotActionTests {
    @Test func aRequestIsTakenOnce() {
        BotAction.leave(.dictate, profile: "family")
        let taken = BotAction.take()
        #expect(taken?.action == .dictate && taken?.profile == "family")
        #expect(BotAction.take() == nil)
    }

    @Test func anOldRequestIsDropped() {
        BotAction.leave(.call, profile: "family", now: .now.addingTimeInterval(-120))
        #expect(BotAction.take() == nil)
    }

    @Test func aWidgetsLinkNamesTheActionAndTheBot() {
        let url = BotAction.call.url(profile: "family")
        #expect(url.host() == "call" && url.pathComponents.last == "family")
        #expect(BotAction(rawValue: URL(string: "hermit://chat/family")!.host() ?? "") == nil)
    }

    @Test @MainActor func theAppOpensTheChatListeningOrCalling() {
        let store = AppStore.shared
        let before = (store.pendingProfile, store.pendingDictation, store.pendingCall)
        defer { (store.pendingProfile, store.pendingDictation, store.pendingCall) = before }
        store.act(.dictate, profile: "family")
        #expect(store.pendingDictation == "family" && store.pendingProfile == "family")
        store.act(.call, profile: "sales")
        #expect(store.pendingCall == "sales" && store.pendingProfile == "sales")
    }
}
