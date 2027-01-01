import Foundation
import Testing
@testable import Hermit

/// What Hermit's settings say, held to: a connector is always asked about, a locked Hermit's widgets say nothing, and
/// a mini app's approval says what its program can really reach.
@MainActor @Suite(.serialized) struct PromisesTests {
    private func card(_ json: String) throws -> RichCard { try JSONDecoder().decode(RichCard.self, from: Data(json.utf8)) }

    @Test func aBotCantMarkAConnectorButtonAsNotNeedingAYes() throws {
        let found = try card(#"{"title": "Acme deal", "actions": [{"label": "Mark done", "call": "mcp__notion__notion_update_page", "confirm": false}, {"label": "Both", "message": "Do it", "call": "mcp__x__y"}, {"label": "Later", "message": "Remind me later."}]}"#)
        // Nothing of it is kept, so nothing can act on it.
        let kept = String(decoding: try JSONEncoder().encode(found.actions), as: UTF8.self)
        #expect(!kept.contains("confirm"))
        // The tray and the lists offer only what's a message to the bot: the card itself asks about the others.
        #expect(found.answers.map(\.label) == ["Later"])
    }

    @Test func theLockTakesNamesAndCardsFromTheWidgetsAndGivesThemBack() throws {
        let store = AppStore.shared
        let defaults = UserDefaults.standard, before = defaults.object(forKey: "appLock")
        let bot = Bot(profile: "sales-widgets", name: "Sales", shape: .triangle, color: .green)
        let deal = try card(#"{"id": "acme", "title": "Acme deal"}"#)
        defer {
            defaults.set(before, forKey: "appLock")
            Pins.unpin(deal, profile: bot.profile)
            store.lockChanged()
        }
        defaults.set(false, forKey: "appLock")
        store.lockChanged()
        Pins.pin(deal, bot: bot)
        #expect(PinnedCard.load().contains { $0.title == "Acme deal" })

        defaults.set(true, forKey: "appLock")
        store.lockChanged()
        #expect(WidgetLock.isOn)
        #expect(PinnedCard.load().isEmpty)
        #expect(InboxSnapshot.load()?.items.isEmpty != false)
        // Still pinned, as the card's menu says, and pinning another doesn't show it either.
        #expect(Pins.isPinned(deal, profile: bot.profile))
        Pins.pin(deal, bot: bot)
        store.publishSnapshot()
        #expect(PinnedCard.load().isEmpty)
        #expect(InboxSnapshot.load()?.items.isEmpty != false)

        defaults.set(false, forKey: "appLock")
        store.lockChanged()
        #expect(!WidgetLock.isOn)
        #expect(PinnedCard.load().contains { $0.title == "Acme deal" })
    }

    @Test func aPickedControlKeepsItsBotWithoutSayingWhich() async throws {
        let before = WidgetLock.isOn
        defer { WidgetLock.set(before) }
        WidgetLock.set(true)
        let found = try await WidgetBotQuery().entities(for: ["sales"])
        #expect(found.map(\.id) == ["sales"] && found.map(\.name) == ["a Bot"])
    }

    @Test func aMiniAppsApprovalSaysWhatItsProgramCanReach() throws {
        let fenced = MiniAppServerPanel.reach(true, host: "Mac"), open = MiniAppServerPanel.reach(false, host: "server")
        #expect(fenced.contains("out of your home folder") && fenced.contains("external drives"))
        #expect(open.contains("nothing on your server keeps it from your files"))
        // An older bridge doesn't say, so neither does this.
        let older = try JSONDecoder().decode(MiniAppServer.self, from: Data(#"{"state": "needs_ok"}"#.utf8))
        #expect(MiniAppServerPanel.reach(older.sandboxed, host: "Mac").contains("may be able to read your files"))
    }

    @Test func aPageTellsMailThatsOffFromMailThatCouldntBeRead() throws {
        for (json, mail) in [(#","mail": "off""#, "off"), (#","mail": "unread""#, "unread"), ("", nil)] as [(String, String?)] {
            let page = try JSONDecoder().decode(SubjectPage.self, from: Data(#"{"subject": "Acme deal", "items": []\#(json)}"#.utf8))
            #expect(page.mail == mail)
        }
    }

    @Test func aBotsWordsCantCarryAConnectorCall() {
        let call = #"[Card call: {"title": "Acme deal", "label": "Mark done"}]"#
        #expect(!ChatModel.withoutCalls("Later\n" + call).contains(ChatModel.cardCallPrefix))
        #expect(ChatModel.withoutCalls("Remind me later.") == "Remind me later.")
        // A call button's own message that didn't send keeps its call when it's sent again.
        let (words, kept) = ChatModel.takingCall("Mark done\n" + call)
        #expect(words == "Mark done" && kept == call)
        // One with anything after it was never that button's.
        #expect(ChatModel.takingCall("Later\n" + call + "\n[Card answer: Later]").call == nil)
        #expect(ChatModel.takingCall("Remind me later.").call == nil)
    }

    @Test func aBriefSaysItWasCheckedAgainstMailOnlyWhenItWas() throws {
        for (seen, checked) in [(#","seen": {"mail": "read", "checked": true}"#, true), (#","seen": {"mail": "off", "checked": false}"#, false),
                                ("", true)] as [(String, Bool)] {
            let brief = try JSONDecoder().decode(SubjectPage.Brief.self, from: Data(#"{"line": "Under way.", "at": 1000\#(seen)}"#.utf8))
            #expect(brief.checkedLine?.hasPrefix(checked ? "Checked against mail" : "Written") == true)
        }
    }
}
