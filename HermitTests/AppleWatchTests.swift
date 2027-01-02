import Foundation
import Testing
import XCTest
@testable import Hermit

/// What the watch says, from what the iPhone last told it.
@Suite struct WristTests {
    private let now = Date(timeIntervalSince1970: 1_798_900_000)
    private func ready(_ needs: [WristSummary.Need] = [], missed: Int = 0, secondsAgo: Double = 0) -> WristSummary {
        WristSummary(state: .ready, needs: needs, missed: missed, checked: now.addingTimeInterval(-secondsAgo), made: now.addingTimeInterval(-secondsAgo))
    }
    private func need(_ title: String = "", kind: String = "approval", isPrivate: Bool = false) -> WristSummary.Need {
        .init(id: "1", bot: .init(id: UUID(), name: "Sales", shape: .drop, colorHex: "FFFFFF"), kind: kind, title: title, isPrivate: isPrivate)
    }
    private func says(_ summary: WristSummary?, asking: Bool = false, problem: WristProblem? = nil) -> WristHeadline {
        WristHeadline(summary, asking: asking, problem: problem, now: now)
    }

    @Test func caughtUpOnlyAfterAFullRecentCheckThatWorked() {
        #expect(says(ready()) == .caughtUp)
        #expect(says(ready(), problem: .phone) == .nothingThen)
        #expect(says(ready(), problem: .hermes) == .nothingThen)
        #expect(says(ready(missed: 1)) == .partly(1))
        #expect(says(ready(secondsAgo: 121)) == .nothingThen)
        #expect(says(ready(secondsAgo: 600), asking: true) == .checking)
        #expect(says(ready(secondsAgo: -3600)) == .nothingThen, "A check from the future says nothing about now")
        #expect(says(WristSummary(state: .ready, made: now)) == .checking, "Nothing has been checked")
        #expect(says(WristSummary(state: .ready, made: now), problem: .hermes) == .unknown(.hermes))
    }

    @Test func whatWaitsShowsEvenWhenTheLastCheckFailed() {
        #expect(says(ready([need()], secondsAgo: 900), problem: .phone) == .waiting(1))
        var many = ready([need()])
        many.more = 4
        #expect(says(many) == .waiting(5))
    }

    @Test func eachOtherStateIsItsOwn() {
        #expect(says(nil) == .checking)
        #expect(says(nil, asking: true, problem: .phone) == .checking)
        #expect(says(nil, problem: .phone) == .unknown(.phone))
        #expect(says(nil, problem: .noApp) == .unknown(.noApp))
        for (state, headline) in [(WristSummary.State.locked, WristHeadline.locked), (.unpaired, .unpaired), (.signedOut, .signedOut)] {
            #expect(says(WristSummary(state: state, made: now), problem: .phone) == headline)
        }
    }

    @Test func theKeptCopyHasNoWords() throws {
        let kept = ready([need("Export the Acme deal list"), need("Which price?", kind: "question")]).kept
        let text = String(decoding: try JSONEncoder().encode(kept), as: UTF8.self)
        #expect(!text.contains("Acme") && !text.contains("price"))
        #expect(kept.needs.map(\.line) == ["Needs your OK", "Has a question"])
    }

    @Test func aKeptCopyLeavesTheWordsOnScreenUnlessTheyBecamePrivateOrLocked() {
        let live = ready([need("Export the Acme deal list")])
        #expect(live.kept.keepingWords(of: live).needs[0].title == "Export the Acme deal list")
        var hidden = live.kept
        hidden.needs[0].isPrivate = true
        #expect(hidden.keepingWords(of: live).needs[0].title.isEmpty)
        #expect(WristSummary(state: .locked, made: now).keepingWords(of: live).needs.isEmpty)
    }

    @Test func anOlderSummaryNeverReplacesANewerOne() {
        let locked = WristSummary(state: .locked, made: now)
        #expect(!ready(secondsAgo: 5).replaces(locked, now: now))
        #expect(locked.replaces(ready(secondsAgo: 5), now: now))
        // The iPhone's clock was ahead and has been set back.
        #expect(ready().replaces(WristSummary(state: .ready, made: now.addingTimeInterval(3600)), now: now))
    }

    @Test func onlyAnAnswerHermesTookIsCalledOne() {
        #expect(WristOutcome.allCases.filter(\.settled) == [.allowed, .denied])
        #expect(WristOutcome(.answered, allow: true) == .allowed && WristOutcome(.answered, allow: false) == .denied)
        #expect(WristOutcome(.failed(.unsure), allow: true) == .unsure)
        #expect(WristOutcome.unsure.words(allow: true).contains("may not have gone through"))
        for outcome in WristOutcome.allCases where !outcome.settled {
            #expect(!["Allowed", "Denied"].contains(outcome.words(allow: true)))
        }
        #expect(WristOutcome(.expired(running: true), allow: true) == .gone && WristOutcome(.choose, allow: true) == .choose)
    }

    @Test func messagesSurviveTheTripAndNothingElseIsRead() {
        let answer = WristAsk.answer(.init(approval: .init(bot: UUID(), prompt: "p", generation: 2, about: "a", command: "b"), allow: true, sent: now))
        #expect(WristWire.read(WristAsk.self, from: WristWire.pack(answer)) == answer)
        #expect(WristWire.read(WristAsk.self, from: ["hermit": Data("{}".utf8)]) == nil)
        #expect(WristWire.read(WristAsk.self, from: [:]) == nil)
    }

    @Test func aWatchFaceShowsANumberOnlyWhileItsRecent() {
        func mark(_ summary: WristSummary?) -> WristGlance.Mark { WristGlance(summary, now: now).mark }
        #expect(mark(ready([need()], secondsAgo: 899)) == .count(1))
        #expect(mark(ready([need()], secondsAgo: 900)) == .unknown && mark(ready(secondsAgo: 900)) == .unknown)
        #expect(mark(ready()) == .count(0))
        #expect(mark(ready(missed: 1)) == .unknown, "A bot wasn't checked")
        #expect(mark(ready([need()], missed: 1)) == .count(1))
        #expect(mark(ready(secondsAgo: -3600)) == .unknown, "From a clock that was ahead")
        #expect(mark(nil) == .unknown && mark(WristSummary(state: .signedOut, made: now)) == .unknown)
        #expect(mark(WristSummary(state: .locked, made: now)) == .locked)
        #expect(WristGlance(ready([need()], secondsAgo: 900), now: now).first == nil)
        // A check that failed since leaves what was waiting, and takes back "caught up".
        let before = ready(secondsAgo: 60), some = ready([need()], secondsAgo: 60)
        #expect(WristGlance(before, failed: now, now: now).mark == .unknown)
        #expect(WristGlance(some, failed: now, now: now).mark == .count(1))
        #expect(WristGlance(before, failed: now.addingTimeInterval(-120), now: now).mark == .count(0))
    }

    @Test func whatsOpenGoesOnceItsGonePrivateOrHidden() {
        let open = need("Export the Acme deal list")
        #expect(ready([open]).stillShows(open) && ready([open]).kept.stillShows(open))
        #expect(!ready().stillShows(open))
        #expect(!WristSummary(state: .locked, made: now).stillShows(open))
        var changed = open
        changed.isPrivate = true
        #expect(!ready([changed]).stillShows(open))
        changed = open
        changed.bot = nil
        #expect(!ready([changed]).stillShows(open))
    }

    @Test @MainActor func aMessageIsRepliedToAndEndedOnce() {
        var replies: [Int] = [], ends = 0
        let late = WristTurn { replies.append($0.count) }
        late.ending = { ends += 1 }
        late.end()
        late.say(["hermit": 1])
        late.end()
        #expect(replies == [0] && ends == 1, "iOS called time before the answer")
        replies = []
        let usual = WristTurn { replies.append($0.count) }
        usual.say(["hermit": 1])
        usual.end()
        #expect(replies == [1])
    }

    @Test func aWatchsDoubleTapOnAnApprovalIsNeverAllow() throws {
        let category = try #require(NotificationActions.categories.first { $0.identifier == NotificationActions.approval })
        #expect(category.actions.first { !$0.options.contains(.destructive) }?.identifier == "deny")
        #expect(category.actions.map(\.identifier) == ["deny", "allow"])
        #expect(category.actions.allSatisfy { $0.options.contains(.authenticationRequired) })
    }

    @Test func aRequestMissingSomethingIsKnownToBe() throws {
        func incomplete(_ more: String) throws -> Bool {
            try JSONDecoder().decode(PendingControl.self, from: Data(#"{"kind": "approval", "prompt_id": "p", "execution_generation": 1\#(more)}"#.utf8)).isIncomplete
        }
        #expect(try !incomplete(#", "description": "a", "command": "b""#))
        #expect(try !incomplete(#", "description": "a", "command": null, "file_diff": null"#))
        #expect(try incomplete(#", "description": "a", "command": {"b": 1}"#))
        #expect(try incomplete(#", "description": 5, "command": "b""#))
        #expect(try incomplete(#", "description": "a", "command": "b", "file_diff": {"path": "c"}"#))
        #expect(try incomplete(#", "description": "a", "command": "b\n⚠ partial preview: 2,000 characters not shown, check the size"#+"\""))
    }

    @Test func agesReadPlainly() {
        func age(_ seconds: Double) -> String { WristWords.checked(now.addingTimeInterval(-seconds), now: now) }
        #expect([age(5), age(720), age(7200), age(90_000)] == ["Checked just now", "Checked 12 min ago", "Checked 2 hr ago", "Checked 1 day ago"])
        #expect(WristWords.checked(nil, now: now) == "Not checked yet")
    }
}

/// The iPhone answering the watch, against a stand-in Mac. Part of `PairedMacTests` for its setup and clearing up.
extension PairedMacTests {
    /// Family waits on an approval, and approving from the watch is on.
    private func wristStore() async throws -> (AppStore, FakeMac, Bot) {
        let mac = try await mac(keys: ["hd_one"])
        for name in ["default", "family"] {
            let root = "/app/hermes/\(name)"
            mac.give(root + "/api/sessions", ["data": [["id": "chat-\(name)", "title": "Bot Chat"]]])
            mac.give(root + "/api/sessions/chat-\(name)/messages", ["data": [[String: Any]]()])
        }
        let store = AppStore()
        try await pair(store, mac, device: "hd_one")
        UserDefaults.standard.set(true, forKey: WatchRelay.approvesKey)
        store.wrist.hasWatch = true
        waits(on: mac)
        mac.forget()
        return (store, mac, try XCTUnwrap(store.bots.first { $0.profile == "family" }))
    }

    private func inbox(_ mac: FakeMac, needs: [[String: Any]], isPrivate: Bool = false, both: Bool = true) {
        var family: [String: Any] = ["session": "chat-family", "unread": 0, "working": true, "needs": needs]
        if isPrivate { family["private"] = true }
        let other: [String: Any] = ["session": "chat-default", "unread": 0, "working": true, "needs": [[String: Any]]()]
        mac.give("/app/inbox/state", ["items": both ? [other, family] : [family]])
    }

    private func waits(on mac: FakeMac, command: String = "tool export acme", generation: Int = 4, more: String = "", isPrivate: Bool = false) {
        inbox(mac, needs: [["kind": "approval", "title": "Export the Acme deal list", "prompt": "p1", "generation": generation]], isPrivate: isPrivate)
        mac.wait(on: #"{"running": true, "generation": \#(generation), "pending": [{"kind": "approval", "prompt_id": "p1", "execution_generation": \#(generation), "choices": ["once", "deny"], "description": "Export the Acme deal list", "command": "\#(command)"\#(more)}]}"#)
    }

    private func approval(_ bot: Bot, command: String = "tool export acme", generation: Int = 4) -> WristApproval {
        .init(bot: bot.id, prompt: "p1", generation: generation, about: "Export the Acme deal list", command: command)
    }

    private func wristAnswer(_ store: AppStore, _ approval: WristApproval, allow: Bool = true, sent: Date = .now) async -> WristOutcome? {
        guard case .outcome(let outcome) = await store.answer(.answer(.init(approval: approval, allow: allow, sent: sent))) else { return nil }
        return outcome
    }

    func testTheWatchReadsTheWholeRequestAndAnswersIt() async throws {
        let (store, mac, bot) = try await wristStore()
        guard case .now(let summary?) = await store.answer(.now) else { return XCTFail("No summary") }
        XCTAssertEqual(summary.needs.map(\.line), ["Needs your OK: Export the Acme deal list"])
        XCTAssertEqual(summary.needs.first?.prompt, "p1")
        XCTAssertEqual(summary.working.count, 1, "One that needs you isn't also listed as working")
        XCTAssertEqual(summary.missed, 0)
        let request = await store.answer(.request(bot: bot.id, prompt: "p1"))
        XCTAssertEqual(request, .request(.ready(approval(bot)), nil))
        let outcome = await wristAnswer(store, approval(bot))
        XCTAssertEqual(outcome, .allowed)
        let sent = mac.sent("/controls/respond")
        XCTAssertEqual(sent.count, 1)
        XCTAssertEqual(sent.first?["choice"] as? String, "once")
        XCTAssertEqual(sent.first?["prompt"] as? String, "p1")
        XCTAssertEqual(sent.first?["generation"] as? Int, 4)
        XCTAssertEqual(sent.first?["profile"] as? String, "family")
        let denied = await wristAnswer(store, approval(bot), allow: false)
        XCTAssertEqual(denied, .denied)
        XCTAssertEqual(mac.sent("/controls/respond").last?["choice"] as? String, "deny")
    }

    func testTheWatchSendsNothingUnlessEverythingStillHolds() async throws {
        let (store, mac, bot) = try await wristStore()
        defer { UserDefaults.standard.removeObject(forKey: "appLock") }
        func refused(_ expected: WristOutcome, _ approval: WristApproval? = nil, sent: Date = .now, why: String) async {
            let outcome = await wristAnswer(store, approval ?? self.approval(bot), sent: sent)
            XCTAssertEqual(outcome, expected, why)
        }
        UserDefaults.standard.removeObject(forKey: WatchRelay.approvesKey)
        await refused(.switchedOff, why: "The switch is off until it's turned on")
        UserDefaults.standard.set(true, forKey: WatchRelay.approvesKey)
        UserDefaults.standard.set(true, forKey: "appLock")
        await refused(.locked, why: "Hermit's lock is on")
        UserDefaults.standard.set(false, forKey: "appLock")
        await refused(.late, sent: .now.addingTimeInterval(-60), why: "It waited somewhere")
        await refused(.changed, approval(bot, command: "tool export everything"), why: "Other words were shown")
        await refused(.changed, approval(bot, generation: 3), why: "An earlier turn's")
        waits(on: mac, isPrivate: true)
        await refused(.choose, why: "It's about a private project now")
        waits(on: mac, more: #", "jobs": [{"index": 1, "name": "A", "summary": "a"}]"#)
        await refused(.choose, why: "It lists jobs")
        waits(on: mac, more: #", "file_diff": {"path": "notes.md", "partial": true, "diff": "+a"}"#)
        await refused(.choose, why: "The watch doesn't show the change to the file")
        inbox(mac, needs: [])
        mac.wait(on: #"{"running": false, "generation": 4, "pending": []}"#)
        await refused(.gone, why: "It's no longer waiting")
        waits(on: mac)
        mac.set(reachable: false)
        await refused(.notSent, why: "Hermes can't be reached")
        mac.set(reachable: true)
        var hidden = bot
        hidden.hidden = true
        store.upsert(hidden)
        await refused(.choose, why: "The bot is hidden")
        XCTAssertTrue(mac.sent("/controls/respond").isEmpty, "Something was sent")
    }

    /// Between the look at Hermes and the answer, the phone asks itself again.
    func testTheLockOrTheSwitchChangingWhileHermesIsAskedStopsTheAnswer() async throws {
        let (store, mac, bot) = try await wristStore()
        defer { UserDefaults.standard.removeObject(forKey: "appLock") }
        for (key, value, expected) in [("appLock", true, WristOutcome.locked), (WatchRelay.approvesKey, false, .switchedOff)] {
            mac.hold("/inbox/state")
            let ask = WristAsk.answer(.init(approval: approval(bot), allow: true, sent: .now))
            let answering = Task { await store.answer(ask) }
            for _ in 0..<60 where mac.heldCount == 0 { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(mac.heldCount, 1)
            UserDefaults.standard.set(value, forKey: key)
            mac.letGo()
            let said = await answering.value
            XCTAssertEqual(said, .outcome(expected))
            UserDefaults.standard.set(!value, forKey: key)
        }
        XCTAssertTrue(mac.sent("/controls/respond").isEmpty)
    }

    func testTheBotChangingWhileHermesIsAskedStopsTheAnswer() async throws {
        let (store, mac, bot) = try await wristStore()
        for (change, expected) in [({ $0.hidden = true }, WristOutcome.choose), ({ $0.sessionId = "chat-other" }, .gone)] as [((inout Bot) -> Void, WristOutcome)] {
            store.upsert(bot)
            mac.hold("/inbox/state")
            let ask = WristAsk.answer(.init(approval: approval(bot), allow: true, sent: .now))
            let answering = Task { await store.answer(ask) }
            for _ in 0..<60 where mac.heldCount == 0 { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(mac.heldCount, 1)
            var changed = bot
            change(&changed)
            store.upsert(changed)
            mac.letGo()
            let said = await answering.value
            XCTAssertEqual(said, .outcome(expected))
        }
        XCTAssertTrue(mac.sent("/controls/respond").isEmpty)
    }

    func testAYesLeftByTheDemoIsNotOneForTheFirstComputer() async throws {
        let mac = try await mac(keys: ["hd_one"])
        let store = AppStore()
        UserDefaults.standard.set(true, forKey: WatchRelay.approvesKey)
        try await pair(store, mac, device: "hd_one")
        XCTAssertFalse(WatchRelay.approves)
    }

    func testWhatTheWatchSavesCantBeReadInItsMarks() async throws {
        let (store, mac, _) = try await wristStore()
        inbox(mac, needs: [["kind": "question", "title": "Which price?", "card": "acme-acquisition"]], isPrivate: true)
        guard case .now(let one?) = await store.answer(.now), case .now(let two?) = await store.answer(.now) else { return XCTFail("No summary") }
        let text = String(decoding: try JSONEncoder().encode(one.kept), as: UTF8.self)
        XCTAssertFalse(text.contains("acme"), text)
        XCTAssertEqual(one.needs.map(\.id), two.needs.map(\.id))
    }

    func testWithoutAWatchAPollMakesNothingForOne() async throws {
        let (store, _, _) = try await wristStore()
        var given = 0
        store.wrist.send = { _ in given += 1; return true }
        store.wrist.hasWatch = false
        store.wrist.note([], checked: .now, store: store)
        XCTAssertEqual(given, 0)
        store.wrist.hasWatch = true
        store.wrist.note([], checked: .now, store: store)
        XCTAssertEqual(given, 1)
    }

    func testAnAnswerWithNoWordBackIsNeitherAndIsSentOnce() async throws {
        let (store, mac, bot) = try await wristStore()
        mac.answerOddly("/app/controls/respond", 504)
        let outcome = await wristAnswer(store, approval(bot))
        XCTAssertEqual(outcome, .unsure)
        XCTAssertEqual(mac.sent("/controls/respond").count, 1)
    }

    func testPrivateAndHiddenKeepTheirWordsAndNamesFromTheWatch() async throws {
        let (store, mac, bot) = try await wristStore()
        waits(on: mac, isPrivate: true)
        guard case .now(let closed?) = await store.answer(.now) else { return XCTFail("No summary") }
        XCTAssertEqual(closed.needs.map(\.title), [""])
        XCTAssertNil(closed.needs.first?.prompt)
        let request = await store.answer(.request(bot: bot.id, prompt: "p1"))
        XCTAssertEqual(request, .request(.elsewhere(.privateProject), nil))
        waits(on: mac)
        var hidden = bot
        hidden.hidden = true
        store.upsert(hidden)
        guard case .now(let unnamed?) = await store.answer(.now) else { return XCTFail("No summary") }
        let text = String(decoding: try JSONEncoder().encode(unnamed), as: UTF8.self)
        XCTAssertEqual(unnamed.count, 1)
        XCTAssertFalse(text.contains(bot.name) || text.contains("Acme"), text)
        let face = await store.answer(.face(bot: bot.id))
        XCTAssertEqual(face, .face(nil))
    }

    func testAPartialOrFailedCheckIsNotAnEmptyOne() async throws {
        let (store, mac, _) = try await wristStore()
        inbox(mac, needs: [], both: false)
        guard case .now(let partial?) = await store.answer(.now) else { return XCTFail("No summary") }
        XCTAssertEqual(WristHeadline(partial, asking: false, problem: nil, now: .now), .partly(1))
        mac.set(reachable: false)
        let failed = await store.answer(.now)
        XCTAssertEqual(failed, .now(nil))
    }

    /// Everything handed to the watch to keep: no words, and only a lock, or nothing, once it mustn't have more.
    func testWhatTheWatchKeepsIsClearedByTheLockAndByLeaving() async throws {
        let (store, mac, _) = try await wristStore()
        defer { UserDefaults.standard.removeObject(forKey: "appLock") }
        var kept: [WristSummary] = []
        store.wrist.send = { kept.append($0); return true }
        _ = await store.answer(.now)
        XCTAssertEqual(kept.last?.count, 1)
        XCTAssertEqual(kept.last?.needs.map(\.title), [""])
        let before = kept.count
        _ = await store.answer(.now)
        XCTAssertEqual(kept.count, before, "The same again isn't sent")
        UserDefaults.standard.set(true, forKey: "appLock")
        store.wrist.lockChanged(store)
        XCTAssertEqual(kept.last?.state, .locked)
        XCTAssertEqual(kept.last?.count, 0)
        guard case .now(let locked?) = await store.answer(.now) else { return XCTFail("No summary") }
        XCTAssertEqual(locked.state, .locked)
        UserDefaults.standard.set(false, forKey: "appLock")
        store.wrist.lockChanged(store)
        XCTAssertEqual(kept.last?.state, .ready, "The watch would go on saying it's locked")
        XCTAssertNil(kept.last?.checked)
        _ = await store.answer(.now)
        XCTAssertEqual(kept.last?.count, 1)
        mac.drop(key: "hd_one")
        guard case .now(let refused?) = await store.answer(.now) else { return XCTFail("No summary") }
        XCTAssertEqual(refused.state, .signedOut)
        XCTAssertEqual(kept.last?.state, .signedOut)
        store.disconnect()
        XCTAssertEqual(kept.last?.state, .unpaired)
        XCTAssertFalse(WatchRelay.approves, "A yes for one computer isn't one for the next")
    }

    func testTheDemosApprovalCanBeTriedFromTheWatch() async throws {
        let store = AppStore()
        store.enterDemo()
        defer { store.disconnect() }
        UserDefaults.standard.set(true, forKey: WatchRelay.approvesKey)
        guard case .now(let summary?) = await store.answer(.now), let need = summary.needs.first(where: { $0.prompt != nil }), let bot = need.bot,
              case .request(.ready(let approval), _) = await store.answer(.request(bot: bot.id, prompt: "a")) else { return XCTFail("No approval") }
        XCTAssertTrue(summary.isDemo)
        XCTAssertTrue(approval.command.contains("rollback"))
        let outcome = await wristAnswer(store, approval)
        XCTAssertEqual(outcome, .allowed)
        let after = await store.answer(.request(bot: bot.id, prompt: "a"))
        XCTAssertEqual(after, .request(.gone, nil))
        var kept: WristSummary?
        store.wrist.send = { kept = $0; return true }
        store.wrist.sent = nil
        store.wrist.hasWatch = true
        await store.refreshInbox()
        XCTAssertEqual(kept?.state, .ready)
        XCTAssertEqual(kept?.needs.filter { $0.kind == "approval" }.count, 0, "The next check brought it back")
    }

    func testWhatTheWatchCanAnswerComesFirst() async throws {
        let (store, mac, _) = try await wristStore()
        inbox(mac, needs: [["kind": "question", "title": "Which price?", "card": "7"],
                           ["kind": "approval", "title": "Export the Acme deal list", "prompt": "p1", "generation": 4]])
        guard case .now(let summary?) = await store.answer(.now) else { return XCTFail("No summary") }
        XCTAssertEqual(summary.needs.map(\.kind), ["approval", "question"])
    }
}
