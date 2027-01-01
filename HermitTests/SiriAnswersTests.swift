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

    private static func bot(_ name: String, hidden: Bool? = nil, session: String? = "s") -> Bot {
        var bot = Bot(profile: name.lowercased(), name: name, shape: .drop, color: .white)
        bot.sessionId = session
        bot.hidden = hidden
        return bot
    }
    private let sales = bot("Sales"), legal = bot("Legal Desk"), family = bot("Family"), quiet = bot("Quiet", hidden: true)
    private var bots: [Bot] { [sales, legal, family, quiet] }
    private func list(_ items: [WaitingList.Item], missing: [Bot] = [], minutesAgo: Double = 0) -> WaitingList {
        WaitingList(items: items, covered: Dictionary(uniqueKeysWithValues: bots.filter { !missing.contains($0) }.map { ($0.id, "s") }),
                    checked: now.addingTimeInterval(-minutesAgo * 60))
    }
    private func item(_ bot: Bot, _ kind: String, _ title: String = "") -> WaitingList.Item { .init(bot: bot.id, kind: kind, title: title) }
    private func say(_ list: WaitingList, fresh: Bool = true) -> String { list.spoken(bots: bots, fresh: fresh, now: now) }

    @Test func nothingWaiting() {
        #expect(say(list([])) == "Nothing's waiting on you. You're all caught up.")
    }

    @Test func oneWaiting() {
        #expect(say(list([item(legal, "approval", "Send the signed copy")]))
            == "One thing is waiting on you. Legal Desk needs your OK: Send the signed copy.")
    }

    @Test func manyAreCountedAndTheFirstThreeNamed() {
        let items = [item(sales, "question", "Which price for the Acme deal?"), item(legal, "approval"), item(family, "draft", "Dinner plan"),
                     item(sales, "question", "Fourth"), item(sales, "other", "Fifth")]
        #expect(say(list(items)) == "5 things are waiting on you. Sales is asking: Which price for the Acme deal? "
            + "Legal Desk needs your OK. Family has a draft ready: Dinner plan. And 2 more in Hermit.")
    }

    @Test func aLongTitleIsCutBetweenWordsAndMarkdownGoes() {
        let long = "**Approve** the [Acme deal](https://example.com/a) with the longer payment terms and the revised delivery dates 🎉"
        let title = SpokenText.title(long)
        #expect(title == "Approve the Acme deal with the longer payment terms and the…")
        #expect(title.count <= 61)
        #expect(say(list([item(sales, "question", long)])).hasSuffix("and the…"))
    }

    @Test func aHiddenBotIsCountedAndNotNamed() {
        #expect(say(list([item(quiet, "question", "Secret")])) == "One thing is waiting on you, from a bot you've hidden.")
        #expect(say(list([item(quiet, "question", "Secret"), item(quiet, "draft")])) == "2 things are waiting on you, from bots you've hidden.")
        #expect(say(list([item(sales, "draft"), item(quiet, "question", "Secret")]))
            == "2 things are waiting on you. Sales has a draft ready. 1 is from a bot you've hidden.")
        #expect(say(list([], missing: [quiet])) == "I couldn't check a bot you've hidden. Nothing's waiting from the others.")
    }

    @Test func aSavedCopySaysHowOldItIsAndKeepsNoTitles() throws {
        let data = try JSONEncoder().encode(list([item(sales, "question", "Acme deal price")], minutesAgo: 20))
        #expect(!String(decoding: data, as: UTF8.self).contains("Acme"))
        let saved = try JSONDecoder().decode(WaitingList.self, from: data)
        #expect(say(saved, fresh: false)
            == "I couldn't reach Hermes, so this is from 20 minutes ago. One thing was waiting on you. Sales is waiting on your answer.")
    }

    @Test func nothingIsNeverClaimedWithoutChecking() {
        #expect(say(list([], minutesAgo: 120), fresh: false)
            == "I couldn't reach Hermes, so I can't say what's waiting. Nothing was, 2 hours ago.")
        #expect(say(list([], missing: [sales])) == "I couldn't check Sales. Nothing's waiting from the others.")
        #expect(say(list([], missing: bots)) == WaitingList.unknown)
        #expect(!WaitingList.unknown.contains("Nothing"))
    }

    @Test func aSavedCheckThatMissedABotSaysSo() {
        #expect(say(list([], missing: [sales], minutesAgo: 120), fresh: false)
            == "I couldn't reach Hermes, so I can't say what's waiting. My last check, 2 hours ago, missed Sales.")
        #expect(say(list([item(legal, "approval")], missing: [sales], minutesAgo: 120), fresh: false).hasSuffix("Legal Desk needs your OK. That check missed Sales."))
        // A bot added since, and a bot whose chat changed since.
        let all = list([], minutesAgo: 5)
        var moved = sales
        moved.sessionId = "another"
        #expect(all.spoken(bots: bots + [Self.bot("New")], fresh: false, now: now).hasSuffix("missed New."))
        #expect(all.spoken(bots: [moved, legal], fresh: false, now: now).hasSuffix("missed Sales."))
    }

    @Test func aRemovedBotInASavedCopyIsNotNamed() {
        #expect(!say(list([item(Self.bot("Gone"), "question")], minutesAgo: 5), fresh: false).contains("Gone"))
    }

    @Test func privateAndHiddenStayOut() throws {
        let bots = [Self.bot("Legal", session: "a"), Self.bot("Quiet", hidden: true, session: "b"), Self.bot("New", session: nil), Self.bot("Sales", session: "c")]
        let states = try JSONDecoder().decode(InboxStates.self, from: Data(#"""
        {"items": [{"session": "a", "unread": 0, "working": false, "private": true, "needs": [{"kind": "approval", "title": "Secret"}, {"kind": "question", "title": "Secret"}]},
                   {"session": "b", "unread": 0, "working": false, "needs": [{"kind": "question", "title": "Hidden"}]},
                   {"session": "c", "unread": 3, "working": false, "needs": []}]}
        """#.utf8)).items
        #expect(WaitingList(states: states, bots: bots, checked: now).spoken(bots: bots, fresh: true, now: now)
            == "3 things are waiting on you. Legal needs your OK on something private. Legal has something private for you. "
            + "1 is from a bot you've hidden. I couldn't check New.")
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
        #expect(BriefCheck.settle([.signedOut, .unreachable], asked: 2) == .signedOut)
        #expect(BriefCheck.settle([.notHere, .running], asked: 3) == .running)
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
        #expect(SpokenText.clean("One.\n```\nrm -rf build\n```\nTwo.\n```\nThree.").text == "One. Two. Three.")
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
        XCTAssertFalse(saved.contains("Acme"), "A saved title can't say whether it's private now")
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

    private func saveBrief(session: String = "chat-family") throws {
        let page = ["data": [["id": 1, "role": "user", "content": "[Cronjob \"Morning brief\" output]\n\nTwo meetings today.",
                              "timestamp": Date.now.timeIntervalSince1970]]]
        ChatCache.save(try JSONSerialization.data(withJSONObject: page), session: session)
    }

    func testARefusedKeyReadsNoSavedCopyThenOrOfflineLater() async throws {
        let (store, mac) = try await pairedForSiri()
        waiting([["kind": "question", "title": "Acme deal price"]], on: mac)
        _ = await store.sayWaiting()
        try saveBrief()
        mac.drop(key: "hd_one")
        let said = await store.sayWaiting(), brief = await store.sayBrief()
        XCTAssertEqual(said, SiriAnswers.signedOut)
        XCTAssertEqual(brief, SiriAnswers.signedOut)
        XCTAssertNil(WaitingList.load())
        mac.goSilent()
        // The next launch knows too.
        let later = AppStore()
        let waitingLater = await later.sayWaiting(within: .milliseconds(300)), briefLater = await later.sayBrief(within: .milliseconds(300))
        XCTAssertEqual(waitingLater, WaitingList.unknown)
        XCTAssertTrue(briefLater.contains("can't say whether"), briefLater)
    }

    func testOneBotsRefusalStopsEverySavedCopyUntilItAnswersAgain() async throws {
        let (store, mac) = try await pairedForSiri()
        waiting([], on: mac)
        _ = await store.sayWaiting()
        try saveBrief()
        mac.goSilent(on: "/app/hermes/family")
        mac.refusePath("/app/hermes/default/api/jobs", true)
        let mixed = await store.sayBrief(within: .milliseconds(500))
        XCTAssertEqual(mixed, SiriAnswers.signedOut)
        XCTAssertFalse(store.readsSaved)
        XCTAssertNil(WaitingList.load())
        mac.refusePath("/app/hermes/default/api/jobs", false)
        let again = await store.sayBrief(within: .milliseconds(500))
        XCTAssertTrue(store.readsSaved)
        XCTAssertTrue(again.hasSuffix("Two meetings today."), again)
    }

    func testTheLockGoingOnWhileAskingStopsTheAnswer() async throws {
        let (store, mac) = try await pairedForSiri()
        waiting([["kind": "question", "title": "Acme deal price"]], on: mac)
        _ = await store.sayWaiting()
        try saveBrief()
        mac.goSilent()
        defer { UserDefaults.standard.removeObject(forKey: "appLock") }
        async let waiting = store.sayWaiting(within: .milliseconds(600))
        async let brief = store.sayBrief(within: .milliseconds(600))
        try await Task.sleep(for: .milliseconds(200))
        UserDefaults.standard.set(true, forKey: "appLock")
        let said = await (waiting, brief)
        XCTAssertTrue(said.0.contains("locked"), said.0)
        XCTAssertTrue(said.1.contains("locked"), said.1)
    }

    func testAnOlderAnswerDoesNotReplaceANewerOne() async throws {
        let (store, _) = try await pairedForSiri()
        let bot = try XCTUnwrap(store.bots.first).id, now = Date.now
        WaitingList.forget()
        store.keepWaiting(WaitingList(items: [], covered: [bot: "s"], checked: now))
        store.keepWaiting(WaitingList(items: [.init(bot: bot, kind: "question")], covered: [bot: "s"], checked: now.addingTimeInterval(-5)))
        XCTAssertEqual(WaitingList.load()?.items.count, 0)
    }

    func testMovingToAnotherServerLeavesItsChatsBehind() async throws {
        let (store, mac) = try await pairedForSiri()
        waiting([], on: mac)
        _ = await store.sayWaiting()
        try saveBrief(session: "chat-default")
        var bot = try XCTUnwrap(store.bots.first { $0.profile == "default" })
        bot.name = "My Hermes"
        bot.color = .green
        store.upsert(bot)
        let pills = "sessionPills.\(bot.id)"
        UserDefaults.standard.set(true, forKey: pills)
        defer { UserDefaults.standard.removeObject(forKey: pills) }
        let second = try await self.mac(keys: ["hd_two"], profiles: ["default"])
        try await store.pair(PairingCode(url: second.address, bots: [.init(profile: "default")], token: "hd_two", device: "d2"),
                             approvedHTTPOrigin: second.origin)
        let kept = try XCTUnwrap(store.bots.first)
        XCTAssertEqual(store.bots.count, 1)
        XCTAssertEqual(kept.id, bot.id)
        XCTAssertEqual(kept.color, .green)
        XCTAssertNil(kept.sessionId)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: pills))
        XCTAssertNil(WaitingList.load())
        let cached = await ChatCache.snapshot(session: "chat-default")
        XCTAssertNil(cached)
        second.goSilent()
        let said = await store.sayBrief(within: .milliseconds(300))
        XCTAssertTrue(said.contains("can't say whether"), said)
    }

    func testTheLastRunSaysWhoseDayTheBriefIs() async throws {
        let (store, mac) = try await pairedForSiri()
        let root = "/app/hermes/family"
        let stamp = ISO8601DateFormatter()
        // As Hermes writes them, with microseconds.
        func iso(_ date: Date) -> String { stamp.string(from: date).replacingOccurrences(of: "Z", with: ".123456+00:00") }
        func job(_ fields: [String: Any]) {
            mac.give(root + "/api/jobs", ["jobs": [["id": "1", "name": "Morning brief", "enabled": true].merging(fields) { $1 }]])
        }
        func brief(_ on: Bool) {
            mac.give(root + "/api/sessions/chat-family/messages", ["data": on ? [["id": 1, "role": "user", "timestamp": Date.now.timeIntervalSince1970,
                "content": "[Cronjob \"Morning brief\" output]\n\nTwo meetings."]] : [[String: Any]]()])
        }
        let yesterday = iso(.now.addingTimeInterval(-86_400 * 1.5))
        brief(true)
        job(["last_run_at": yesterday, "last_status": "ok"])
        let late = await store.sayBrief()
        XCTAssertEqual(late, "There's no morning brief from today.")
        job(["last_run_at": iso(.now), "last_status": "ok"])
        let fine = await store.sayBrief()
        XCTAssertTrue(fine.hasSuffix("Two meetings."), fine)
        job(["last_run_at": yesterday, "live_execution": ["claimed_at": iso(.now.addingTimeInterval(-60))]])
        let justIn = await store.sayBrief()
        XCTAssertTrue(justIn.hasSuffix("Two meetings."), justIn)
        brief(false)
        let running = await store.sayBrief()
        XCTAssertTrue(running.contains("being written now"), running)
        job(["last_run_at": iso(.now), "last_status": "error"])
        let failed = await store.sayBrief()
        XCTAssertTrue(failed.contains("didn't finish"), failed)
        job(["last_run_at": iso(.now), "last_status": "delivery_failed"])
        let held = await store.sayBrief()
        XCTAssertTrue(held.contains("hasn't reached your chat"), held)
    }

    func testTheSavedChatScanStops() async throws {
        try saveBrief()
        let all = await ChatCache.rows(in: ["chat-family"], mentioning: "Morning brief")
        XCTAssertEqual(all.count, 1)
        let late = await ChatCache.rows(in: ["chat-family"], mentioning: "Morning brief", within: .zero)
        XCTAssertTrue(late.isEmpty)
        let scan = Task {
            while !Task.isCancelled { await Task.yield() }
            return await ChatCache.rows(in: ["chat-family"], mentioning: "Morning brief")
        }
        scan.cancel()
        let stopped = await scan.value
        XCTAssertTrue(stopped.isEmpty)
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
        try saveBrief()
        let saved = await store.sayBrief(within: .milliseconds(300))
        XCTAssertTrue(saved.contains("the copy saved here") && saved.hasSuffix("Two meetings today."), saved)
    }
}
