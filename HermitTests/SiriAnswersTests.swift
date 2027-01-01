import Foundation
import Testing
import XCTest
@testable import Hermit

/// What Siri says is waiting, and today's brief read aloud.
@Suite struct SiriAnswersTests {
    private let now = Date(timeIntervalSince1970: 1_798_900_000)  // 2 Jan 2027, 14:26 in UTC
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }
    /// The space before AM and PM is a narrow one.
    private func plain(_ text: String) -> String { text.replacingOccurrences(of: "\u{202F}", with: " ") }

    // MARK: What can't be read

    @Test func demoUnpairedAndLockedEachSaySo() {
        #expect(SiriAnswers.refusal(demo: true, paired: true, locked: false)?.contains("demo") == true)
        #expect(SiriAnswers.refusal(demo: false, paired: false, locked: false)?.contains("isn't connected") == true)
        #expect(SiriAnswers.refusal(demo: false, paired: true, locked: true) == "Hermit is locked with Face ID. Open it to see what's there.")
        #expect(SiriAnswers.refusal(demo: false, paired: true, locked: false) == nil)
    }

    @Test func siriNeedsThisPhoneUnlocked() {
        #expect(WhatsWaitingIntent.authenticationPolicy == .requiresLocalDeviceAuthentication)
        #expect(BriefMeIntent.authenticationPolicy == .requiresLocalDeviceAuthentication)
        #expect(!WhatsWaitingIntent.openAppWhenRun && !BriefMeIntent.openAppWhenRun)
        #expect(HermitShortcuts.appShortcuts.count <= 10)
    }

    // MARK: What's waiting

    private let sales = UUID(), legal = UUID(), family = UUID()
    private var names: [UUID: String] { [sales: "Sales", legal: "Legal Desk", family: "Family"] }
    private func list(_ items: [WaitingList.Item], unchecked: [UUID] = [], minutesAgo: Double = 0) -> WaitingList {
        WaitingList(items: items, unchecked: unchecked, checked: now.addingTimeInterval(-minutesAgo * 60))
    }
    private func say(_ list: WaitingList, fresh: Bool = true) -> String { list.spoken(names: names, fresh: fresh, now: now) }

    @Test func nothingWaiting() {
        #expect(say(list([])) == "Nothing's waiting on you. You're all caught up.")
    }

    @Test func oneWaiting() {
        #expect(say(list([.init(bot: legal, kind: "approval", title: "Send the signed copy")]))
            == "One thing is waiting on you. Legal Desk needs your OK: Send the signed copy.")
    }

    @Test func manyAreCountedAndTheFirstThreeNamed() {
        let items = [WaitingList.Item(bot: sales, kind: "question", title: "Which price for the Acme deal?"),
                     .init(bot: legal, kind: "approval", title: ""), .init(bot: family, kind: "draft", title: "Dinner plan"),
                     .init(bot: sales, kind: "question", title: "Fourth"), .init(bot: sales, kind: "other", title: "Fifth")]
        #expect(say(list(items)) == "5 things are waiting on you. Sales is asking: Which price for the Acme deal? "
            + "Legal Desk needs your OK. Family has a draft ready: Dinner plan. And 2 more in Hermit.")
    }

    @Test func aLongTitleIsCutBetweenWordsAndMarkdownGoes() {
        let long = "**Approve** the [Acme deal](https://example.com/a) with the longer payment terms and the revised delivery dates 🎉"
        let title = SpokenText.title(long)
        #expect(title == "Approve the Acme deal with the longer payment terms and the…")
        #expect(title.count <= 61)
        #expect(say(list([.init(bot: sales, kind: "question", title: long)])).hasSuffix("and the…"))
    }

    @Test func aSavedCopySaysHowOldItIs() {
        let said = say(list([.init(bot: sales, kind: "question", title: "Acme deal price")], minutesAgo: 20), fresh: false)
        #expect(said == "I couldn't reach Hermes, so this is from 20 minutes ago. One thing was waiting on you. Sales is asking: Acme deal price.")
    }

    @Test func nothingIsNeverClaimedWithoutChecking() {
        #expect(say(list([], minutesAgo: 120), fresh: false)
            == "I couldn't reach Hermes, so I can't say what's waiting. Nothing was, 2 hours ago.")
        #expect(say(list([], unchecked: [sales])) == "I couldn't check Sales. Nothing's waiting from the others.")
        #expect(say(list([], unchecked: [sales, legal, family])) == WaitingList.unknown)
        #expect(!WaitingList.unknown.contains("Nothing"))
    }

    @Test func aRemovedOrHiddenBotInASavedCopyIsNotNamed() {
        let said = say(list([.init(bot: UUID(), kind: "question", title: "Gone")], minutesAgo: 5), fresh: false)
        #expect(!said.contains("Gone"))
    }

    @Test func privateAndHiddenStayOut() throws {
        func bot(_ name: String, hidden: Bool? = nil, session: String? = nil) -> Bot {
            var bot = Bot(profile: name.lowercased(), name: name, shape: .drop, color: .white)
            bot.sessionId = session
            bot.hidden = hidden
            return bot
        }
        let bots = [bot("Legal", session: "a"), bot("Quiet", hidden: true, session: "b"), bot("New"), bot("Sales", session: "c")]
        let states = try JSONDecoder().decode(InboxStates.self, from: Data(#"""
        {"items": [{"session": "a", "unread": 0, "working": false, "private": true, "needs": [{"kind": "approval", "title": "Secret"}, {"kind": "question", "title": "Secret"}]},
                   {"session": "b", "unread": 0, "working": false, "needs": [{"kind": "question", "title": "Hidden"}]},
                   {"session": "c", "unread": 3, "working": false, "needs": []}]}
        """#.utf8)).items
        let list = WaitingList(states: states, bots: bots, checked: now)
        #expect(list.items.count == 2 && list.unchecked == [bots[2].id])
        let said = list.spoken(names: Dictionary(uniqueKeysWithValues: bots.map { ($0.id, $0.name) }), fresh: true, now: now)
        #expect(said == "2 things are waiting on you. Legal needs your OK on something private. Legal has something private for you. I couldn't check New.")
    }

    // MARK: The brief

    private func rows(_ items: [(role: String, text: String, at: Date?)]) throws -> [TranscriptMessage] {
        let data = try JSONSerialization.data(withJSONObject: ["data": items.enumerated().map { index, item -> [String: Any] in
            var row: [String: Any] = ["id": index, "role": item.role, "content": item.text]
            if let at = item.at { row["timestamp"] = at.timeIntervalSince1970 }
            return row
        }])
        return try JSONDecoder().decode(TranscriptPage.self, from: data).data
    }
    private func wrapped(_ text: String, name: String = "Morning brief") -> String {
        "[Cronjob \"\(name)\" output — scheduled job, not the user. Review it, act on anything that needs action, and summarize for the chat.]\n\n\(text)"
    }

    @Test @MainActor func theRoutineIsTheOneSettingsMakes() { #expect(SpokenBrief.routine == MorningBriefView.name) }

    @Test func todaysBriefIsReadAsWritten() throws {
        let at = now.addingTimeInterval(-7 * 3600)
        let found = SpokenBrief.today(in: try rows([("user", wrapped("Old one."), at.addingTimeInterval(-86_400)),
                                                    ("user", wrapped("The Acme deal closes today [draft]."), at),
                                                    ("assistant", "Nothing new in this brief.", at.addingTimeInterval(5)),
                                                    ("user", wrapped("Other.", name: "Morning briefing"), now)]),
                                      now: now, calendar: calendar("UTC"))
        #expect(found == .ready(SpokenBrief(text: "The Acme deal closes today [draft].", at: at)))
        #expect(plain(found?.spoken(saved: nil, now: now, calendar: calendar("UTC")) ?? "")
            == "Here's your brief from 7:26 AM. The Acme deal closes today [draft].")
    }

    @Test func yesterdaysBriefIsNotTodaysInWhicheverZoneThePhoneIs() throws {
        // 03:00 UTC on the 2nd: that day already in London, still the 1st in New York.
        let at = Date(timeIntervalSince1970: 1_798_858_800)
        let brief = try rows([("user", wrapped("Two meetings."), at)])
        #expect(SpokenBrief.today(in: brief, now: now, calendar: calendar("Europe/London")) != nil)
        #expect(SpokenBrief.today(in: brief, now: now, calendar: calendar("America/New_York")) == nil)
        #expect(SpokenBrief.today(in: try rows([("user", wrapped("No time."), nil)]), now: now, calendar: calendar("UTC")) == nil)
    }

    @Test func aFailedRunIsNotReadAsABrief() throws {
        let failure = try rows([("user", wrapped("⚠️ Cron 'Morning brief' failed: the model timed out."), now)])
        #expect(SpokenBrief.today(in: failure, now: now, calendar: calendar("UTC")) == .failed)
        let plainSign = try rows([("user", wrapped("⚠ Cron job 'Morning brief' was auto-paused"), now)])
        #expect(SpokenBrief.today(in: plainSign, now: now, calendar: calendar("UTC")) == .failed)
        #expect(SpokenBrief.today(in: try rows([("user", wrapped("[SILENT]"), now)]), now: now, calendar: calendar("UTC")) == nil)
    }

    @Test func noneTodaySaysSoAndWhenTheNextComes() {
        let utc = calendar("UTC")
        func say(_ check: BriefCheck) -> String { plain(check.spoken(saved: nil, now: now, calendar: utc)) }
        #expect(say(.notYet(next: nil, paused: false)) == "There's no morning brief from today.")
        #expect(say(.notYet(next: now.addingTimeInterval(3600), paused: false)) == "Today's morning brief isn't here yet. It's due at 3:26 PM.")
        #expect(say(.notYet(next: now.addingTimeInterval(-60), paused: false)) == "Today's morning brief isn't here yet.")
        #expect(say(.notYet(next: now.addingTimeInterval(20 * 3600), paused: false)).hasPrefix("There's no morning brief from today. The next one is due tomorrow at"))
        #expect(say(.notYet(next: nil, paused: true)).contains("paused"))
        #expect(say(.notHere).contains("don't have a morning brief"))
        #expect(say(.unreachable).contains("can't say whether"))
        let saved = SpokenBrief(text: "Two meetings.", at: now.addingTimeInterval(-3600))
        #expect(plain(BriefCheck.unreachable.spoken(saved: saved, now: now, calendar: utc))
            == "I couldn't reach Hermes, so this is the copy saved here, from 1:26 PM today. Two meetings.")
    }

    @Test func aBotThatDidNotAnswerCouldBeTheOne() {
        #expect(BriefCheck.settle([.notHere, .notHere], asked: 2) == .notHere)
        #expect(BriefCheck.settle([.notHere], asked: 2) == .unreachable)
        #expect(BriefCheck.settle([.notHere, .unreachable], asked: 2) == .unreachable)
        #expect(BriefCheck.settle([.signedOut, .signedOut], asked: 2) == .signedOut)
        #expect(BriefCheck.settle([.unreachable, .notYet(next: nil, paused: false)], asked: 3) == .notYet(next: nil, paused: false))
        #expect(BriefCheck.settle([], asked: 0) == .unreachable)
    }

    // MARK: Words for listening

    @Test func markdownIsStripped() {
        let text = """
        ## Today 🌞

        The **Acme deal** closes at _noon_, see [the notes](https://example.com/notes) or https://example.com/a?b=1.

        - Call `Legal` back ☎️
        - [ ] Approve 2 drafts ✅

        | Who | When |
        |---|---|
        | Sales | 3 PM |

        ```
        rm -rf build
        ```
        > Nothing else © 2027
        """
        let said = SpokenText.clean(text)
        #expect(said.text == "Today. The Acme deal closes at noon, see the notes or a link. Call Legal back. Approve 2 drafts. Nothing else © 2027.")
        #expect(said.leftOut)
    }

    @Test func ordinaryWordsAreLeftAlone() {
        for text in ["Use snake_case for 5 * 3 and a < b.", "Room #4 costs $40.50, or 25% less.", "Café at 9:30: bring the draft!", "家族 dinner"] {
            #expect(SpokenText.clean(text).text == text)
        }
        #expect(SpokenText.clean("One line\nwrapped here.\nNext").text == "One line wrapped here. Next.")
        #expect(SpokenText.clean("Name | Time\n--- | ---\nSales | 3 PM\n\nDone.").text == "Done.")
        #expect(SpokenText.clean("```\nNever closed").text == "Never closed")
    }

    @Test func aLongBriefStopsAtASentence() {
        let brief = SpokenBrief(text: String(repeating: "The Acme deal needs a decision today. ", count: 40), at: now)
        #expect(brief.words.hasSuffix("today. The rest is in Hermit."))
        #expect(brief.words.count < SpokenBrief.limit + 40)
        #expect(SpokenBrief(text: "| a | b |\n|---|---|", at: now).words == "It doesn't read well aloud, so open Hermit to see it.")
    }
}

/// The same, asked of a stand-in Mac. Part of `PairedMacTests` for its setup and its clearing up: on their own,
/// after tests that leave a bot behind, these took the app for a paired one and were skipped.
extension PairedMacTests {
    private func pairedForSiri() async throws -> (AppStore, FakeMac) {
        let mac = try await mac(keys: ["hd_one"])
        for name in ["default", "family"] {
            let root = "/app/hermes/\(name)"
            mac.give(root + "/api/sessions", ["data": [["id": "chat-\(name)", "title": "Bot Chat"]]])
            mac.give(root + "/api/sessions/chat-\(name)/messages", ["data": [[String: Any]]()])
            mac.give(root + "/api/jobs", ["jobs": [[String: Any]]()])
        }
        let store = AppStore()
        try await pair(store, mac, device: "hd_one")
        return (store, mac)
    }

    private func waiting(_ needs: [[String: Any]], on mac: FakeMac) {
        mac.give("/app/inbox/state", ["items": [["session": "chat-default", "unread": 0, "working": false, "needs": needs],
                                                 ["session": "chat-family", "unread": 0, "working": false, "needs": [[String: Any]]()]]])
    }

    func testWaitingIsFreshThenSavedThenNothingOnceDisconnected() async throws {
        let (store, mac) = try await pairedForSiri()
        waiting([["kind": "question", "title": "Acme deal price"]], on: mac)
        mac.forget()
        let fresh = await store.sayWaiting()
        XCTAssertTrue(fresh.hasPrefix("One thing is waiting on you."), fresh)
        XCTAssertTrue(fresh.hasSuffix("is asking: Acme deal price."), fresh)
        XCTAssertEqual(mac.requests.map(\.path), ["/app/inbox/state"], "It did more than ask")
        mac.goSilent()
        let start = Date.now
        let saved = await store.sayWaiting(within: .milliseconds(300), now: .now.addingTimeInterval(1200))
        XCTAssertLessThan(Date.now.timeIntervalSince(start), 3)
        XCTAssertTrue(saved.hasPrefix("I couldn't reach Hermes, so this is from 20 minutes ago. One thing was waiting on you."), saved)
        store.disconnect()
        XCTAssertNil(WaitingList.load())
        let after = await store.sayWaiting()
        XCTAssertEqual(after, SiriAnswers.refusal(demo: false, paired: false, locked: false))
    }

    func testAServerThatNeverAnsweredIsNotNothing() async throws {
        let (store, mac) = try await pairedForSiri()
        WaitingList.forget()
        mac.set(reachable: false)
        let said = await store.sayWaiting()
        XCTAssertEqual(said, WaitingList.unknown)
    }

    func testARefusedKeyReadsNoSavedCopy() async throws {
        let (store, mac) = try await pairedForSiri()
        waiting([["kind": "question", "title": "Acme deal price"]], on: mac)
        _ = await store.sayWaiting()
        mac.drop(key: "hd_one")
        let said = await store.sayWaiting(), brief = await store.sayBrief()
        XCTAssertEqual(said, SiriAnswers.signedOut)
        XCTAssertEqual(brief, SiriAnswers.signedOut)
    }

    func testTheLockAsksNothingAndReadsNothing() async throws {
        let (store, mac) = try await pairedForSiri()
        waiting([["kind": "question", "title": "Acme deal price"]], on: mac)
        UserDefaults.standard.set(true, forKey: "appLock")
        defer { UserDefaults.standard.removeObject(forKey: "appLock") }
        mac.forget()
        let said = await store.sayWaiting(), brief = await store.sayBrief()
        XCTAssertTrue(said.contains("locked") && brief.contains("locked"))
        XCTAssertTrue(mac.requests.isEmpty)
    }

    func testTodaysBriefIsFoundOnTheBotThatWritesIt() async throws {
        let (store, mac) = try await pairedForSiri()
        let root = "/app/hermes/family"
        mac.give(root + "/api/jobs", ["jobs": [["id": "1", "name": "Morning brief", "enabled": true]]])
        func chat(_ at: Date) {
            mac.give(root + "/api/sessions/chat-family/messages",
                     ["data": [["id": 1, "role": "user", "content": "[Cronjob \"Morning brief\" output — scheduled job.]\n\n**Two** meetings today.",
                                "timestamp": at.timeIntervalSince1970]]])
        }
        chat(.now)
        mac.forget()
        let today = await store.sayBrief()
        XCTAssertTrue(today.hasPrefix("Here's your brief from ") && today.hasSuffix("Two meetings today."), today)
        XCTAssertTrue(mac.requests.allSatisfy { $0.body.isEmpty }, "It sent something")
        chat(.now.addingTimeInterval(-86_400 * 1.5))
        let old = await store.sayBrief()
        XCTAssertEqual(old, "There's no morning brief from today.")
    }

    func testOutOfReachTodaysBriefComesFromTheSavedChat() async throws {
        let (store, mac) = try await pairedForSiri()
        mac.goSilent()
        let none = await store.sayBrief(within: .milliseconds(300))
        XCTAssertTrue(none.contains("can't say whether"), none)
        let page = ["data": [["id": 1, "role": "user", "content": "[Cronjob \"Morning brief\" output]\n\nTwo meetings today.",
                              "timestamp": Date.now.timeIntervalSince1970]]]
        ChatCache.save(try JSONSerialization.data(withJSONObject: page), session: "chat-family")
        let saved = await store.sayBrief(within: .milliseconds(300))
        XCTAssertTrue(saved.contains("the copy saved here") && saved.hasSuffix("Two meetings today."), saved)
    }
}
