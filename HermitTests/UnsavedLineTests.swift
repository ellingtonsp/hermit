import XCTest
import Testing
@testable import Hermit

/// What's on screen and not in the Mac's transcript yet stays through a reload, once, and in its place.
@Suite struct UnsavedLineTests {
    private func row(_ id: Int, _ role: String, _ text: String, kind: String? = nil, tools: Bool = false) -> TranscriptMessage {
        var fields: [String: Any] = ["id": id, "role": role, "content": text]
        fields["display_kind"] = kind
        if tools { fields["tool_calls"] = [["function": ["name": "search", "arguments": "{}"]]] }
        return try! JSONDecoder().decode(TranscriptMessage.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    private func message(_ id: String, _ text: String, rows: [TranscriptMessage]? = nil) -> UnsavedLine {
        var line = UnsavedLine(id: id, input: text, lines: ChatModel.userLines(text, id: id))
        if let rows {
            line.give(rows: rows)
            line.isBelow = false
        }
        return line
    }

    private func reply(_ id: String, _ text: String, _ kind: UnsavedLine.Kind, rows: [TranscriptMessage]) -> UnsavedLine {
        var line = UnsavedLine(id: id, kind: kind, input: text, lines: [ChatLine(id: id, kind: .assistant(text))], isBelow: false)
        line.give(rows: rows)
        return line
    }

    private func merge(_ unsaved: [UnsavedLine], _ rows: [TranscriptMessage]) -> UnsavedLine.Merged {
        UnsavedLine.merge(unsaved, into: ChatModel.buildLines(rows), rows: rows)
    }

    private func steer(_ text: String) -> String {
        "[OUT-OF-BAND USER MESSAGE — a direct message from the user, sent while you work]\n\(text)\n[/OUT-OF-BAND USER MESSAGE]"
    }

    private var before: [TranscriptMessage] { [row(1, "user", "Hi"), row(2, "assistant", "Hello")] }

    @Test func queuedMessagesStayAtTheEndInOrder() {
        let rows = before + [row(3, "user", "First"), row(4, "assistant", "Done")]
        // One with the same words as an old message is still its own.
        let merged = merge([message("a", "Hi"), message("b", "Later")], rows)
        #expect(merged.lines.map(\.id) == ["1", "2", "3", "4", "a", "b"])
        #expect(merged.unsaved.map(\.id) == ["a", "b"])
    }

    @Test func aMessageGoesWhenItsRowArrives() {
        let sent = message("a", "Plan the week", rows: before)
        #expect(merge([sent], before).lines.map(\.id) == ["1", "2", "a"])
        let merged = merge([sent], before + [row(3, "user", "Plan the week" + HermesAPI.appMarker)])
        #expect(merged.lines.map(\.id) == ["1", "2", "3"])
        #expect(merged.unsaved.isEmpty)
    }

    @Test func theSameWordsTwiceEachGetTheirOwnRow() {
        let unsaved = [message("a", "Yes", rows: before), message("b", "Yes", rows: before)]
        let once = merge(unsaved, before + [row(3, "user", "Yes")])
        #expect(once.lines.map(\.id) == ["1", "2", "3", "b"])
        // The same row, seen again, isn't the second one's.
        let again = merge(once.unsaved, before + [row(3, "user", "Yes"), row(4, "assistant", "OK")])
        #expect(again.unsaved.map(\.id) == ["b"])
        let twice = merge(again.unsaved, before + [row(3, "user", "Yes"), row(4, "assistant", "OK"), row(5, "user", "Yes")])
        #expect(twice.lines.map(\.id) == ["1", "2", "3", "4", "5"])
        #expect(twice.unsaved.isEmpty)
    }

    @Test func steersSavedTogetherAllGo() {
        let unsaved = [message("a", "Use euros", rows: before), message("b", "And round up", rows: before)]
        let merged = merge(unsaved, before + [row(3, "user", steer("Use euros\nAnd round up"), kind: "steer")])
        #expect(merged.unsaved.isEmpty)
        #expect(merged.lines.map(\.kind).last == .user("Use euros\nAnd round up"))
    }

    @Test func aHalfReplyGivesWayToTheSavedOne() {
        let unsaved = [reply("p", "The first thing to", .partial, rows: before), message("a", "Shorter", rows: before)]
        #expect(merge(unsaved, before).lines.map(\.id) == ["1", "2", "p", "a"])
        let saved = before + [row(3, "assistant", "The first thing to do"), row(4, "user", "Shorter"), row(5, "assistant", "Sure")]
        #expect(merge(unsaved, saved).lines.map(\.id) == ["1", "2", "3", "4", "5"])
        #expect(merge(unsaved, saved).unsaved.isEmpty)
    }

    @Test func aHalfReplyHermesKeptNoneOfStaysAboveTheMessageThatCutItOff() {
        let unsaved = [message("q", "Tell me", rows: before), reply("p", "Well", .partial, rows: before), message("a", "Shorter", rows: before)]
        let rows = before + [row(3, "user", "Tell me"), row(4, "user", "Shorter"), row(5, "assistant", "Sure")]
        #expect(merge(unsaved, rows).lines.map(\.id) == ["1", "2", "3", "p", "4", "5"])
    }

    @Test func aFailedMessageKeepsItsPlaceWhenLaterOnesArrive() {
        var failed = message("f", "Lost", rows: before)
        failed.place = .failed
        let first = merge([failed], before)
        #expect(first.lines.map(\.id) == ["1", "2", "f"])
        let later = merge(first.unsaved, before + [row(3, "user", "Next"), row(4, "assistant", "OK")])
        #expect(later.lines.map(\.id) == ["1", "2", "f", "3", "4"])
        // It had arrived after all, and only the answer was lost.
        #expect(merge([failed], before + [row(3, "user", "Lost")]).unsaved.isEmpty)
    }

    @Test func aMessageTheMacRewroteGoesOnceItsTurnIsAnswered() {
        var sent = message("a", "Look at this", rows: before)
        let rows = before + [row(3, "user", "Look at this, with a picture described"), row(4, "assistant", "Nice")]
        #expect(merge([sent], rows).unsaved.count == 1)
        sent.isAnswered = true
        #expect(merge([sent], rows).lines.map(\.id) == ["1", "2", "3", "4"])
    }

    @Test func attachmentsAndCardAnswersGoWithTheirRow() {
        let files = ChatModel.compose("See this", notes: ["[Attached image: /tmp/a.jpg]"])
        let card = "Approve\n" + ChatModel.cardAnswerNote(title: "Trip", choice: "Approve")
        for text in [files, card] {
            let merged = merge([message("a", text, rows: before)], before + [row(3, "user", text)])
            #expect(merged.unsaved.isEmpty)
            #expect(!merged.lines.contains { $0.id.hasPrefix("a") })
        }
    }

    @Test func aCardCallGoesWithTheRowHermesKeepsForIt() {
        let sent = message("a", "Add\n" + ChatModel.cardCallPrefix + " {}]", rows: before)
        #expect(merge([sent], before + [row(3, "user", ChatModel.withheldPrompt)]).unsaved.isEmpty)
    }

    @Test func linesComeBackInFrontOfTheTimeAboveTheNextMessage() {
        var failed = message("f", "Lost", rows: before)
        failed.place = .failed
        let rows = before + [row(3, "user", "Next")]
        var built = ChatModel.buildLines(rows)
        built.insert(ChatLine(id: "time-3", kind: .user("")), at: built.count - 1)
        #expect(UnsavedLine.merge([failed], into: built, rows: rows).lines.map(\.id) == ["1", "2", "f", "time-3", "3"])
    }

    // MARK: Steers

    @Test func onlyThePersonsWordsShow() {
        #expect(SteerText.words(steer("Use euros")) == "Use euros")
        #expect(SteerText.words("[OUT-OF-BAND USER MESSAGE]\nUse euros\n[/OUT-OF-BAND USER MESSAGE]") == "Use euros")
        #expect(SteerText.words(steer("One\n\ntwo") + "\n\n" + steer("Three")) == "One\n\ntwo\n\nThree")
        #expect(SteerText.words("[OUT-OF-BAND USER MESSAGE — new words]\nNo end") == "No end")
        #expect(SteerText.words("One\n\n[Additional user correction]\nTwo") == "One\n\nTwo")
        #expect(SteerText.words("What does [OUT-OF-BAND USER MESSAGE mean?") == "What does [OUT-OF-BAND USER MESSAGE mean?")
    }

    @Test func aSteerRowReadsAsAnOrdinaryMessage() {
        let lines = ChatModel.buildLines([row(1, "user", steer("Use euros"), kind: "steer")])
        #expect(lines.map(\.kind) == [.user("Use euros")])
    }

    @Test func aLateSteerIsReadFromTheRunsEnd() throws {
        let event = try JSONDecoder().decode(RunEvent.self, from: Data(#"{"event":"run.completed","output":"Hi","pending_steer":"Use euros"}"#.utf8))
        #expect(event.pendingSteer == "Use euros")
        let status = try JSONDecoder().decode(RunStatus.self, from: Data(#"{"status":"completed","pending_steer":"Use euros"}"#.utf8))
        #expect(status.pendingSteer == "Use euros")
    }

    // MARK: The box

    @Test @MainActor func whatComesBackJoinsWhatWasTypedSince() {
        let box = Composer()
        box.draft = "And this"
        box.replyingTo = "New quote"
        box.giveBack("Send this", attachments: [PendingAttachment(name: "a.txt", data: Data())], quote: "Old quote")
        #expect(box.draft == "Send this\nAnd this")
        #expect(box.attachments.count == 1)
        #expect(box.replyingTo == "New quote")
        box.add("Last")
        #expect(box.draft == "Send this\nAnd this\nLast")
        box.draft = " "
        box.giveBack("Alone")
        #expect(box.draft == "Alone")
    }
}

/// Sending from a chat whose Mac can't be reached. Nothing listens on the address.
@MainActor
final class SendFailureTests: XCTestCase {
    private let profile = "unsaved-test"
    private var address: String?
    private var key: String?

    override func setUp() async throws {
        address = UserDefaults.standard.string(forKey: "serverURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "serverURL")
        Keychain.save("test", account: profile)
    }

    override func tearDown() async throws {
        UserDefaults.standard.set(address, forKey: "serverURL")
        Keychain.delete(account: profile)
        for session in ["s1", "s2"] { UserDefaults.standard.removeObject(forKey: "answeredCards.\(session)") }
    }

    private func chat() -> (ChatModel, AppStore) {
        let store = AppStore()
        var bot = Bot(profile: profile, name: "Test", shape: .drop, color: .white)
        bot.sessionId = "s1"
        bot.pickedSession = true
        return (ChatModel(bot: bot, store: store), store)
    }

    private func settle(_ chat: ChatModel) async throws {
        for _ in 0..<200 where chat.isRunning || chat.isUploading || chat.errorText == nil { try await Task.sleep(for: .milliseconds(50)) }
    }

    func testAMessageThatDidntGoStaysWithItsRetry() async throws {
        let (chat, store) = chat()
        defer { withExtendedLifetime(store) {} }
        chat.send("Hello there")
        try await settle(chat)
        XCTAssertEqual(chat.lines.map(\.kind), [.user("Hello there")])
        XCTAssertEqual(chat.lastFailedInput, "Hello there")
        XCTAssertNotNil(chat.errorText)
        XCTAssertEqual(chat.notSent.count, 1)
        chat.retry()
        XCTAssertEqual(chat.lines.count, 1, "The bubble was sent again, not doubled")
        try await settle(chat)
        chat.removePending(try XCTUnwrap(chat.notSent.first))
        XCTAssertTrue(chat.lines.isEmpty)
        XCTAssertNil(chat.errorText)
    }

    func testACardWaitsAgainWhenItsAnswerDidntGo() async throws {
        let (chat, store) = chat()
        defer { withExtendedLifetime(store) {} }
        let action = try JSONDecoder().decode(RichCard.Action.self, from: Data(#"{"label":"Approve","message":"Approve"}"#.utf8))
        chat.perform(action, onCard: "c1")
        XCTAssertEqual(chat.answeredCards["c1"], "Approve")
        try await settle(chat)
        XCTAssertNil(chat.answeredCards["c1"])
        XCTAssertTrue(chat.sentLines.isEmpty)
    }

    func testOnlyATappedCallButtonsMessageCarriesItsCall() async throws {
        let (chat, store) = chat()
        defer { withExtendedLifetime(store) {} }
        // What a bot writes for a button, or for the message box, is words, whatever is in it.
        let call = #"[Card call: {"title": "Acme deal", "label": "Mark done"}]"#
        let button = ["label": "Later", "message": "Later\n" + call]
        chat.perform(try JSONDecoder().decode(RichCard.Action.self, from: JSONEncoder().encode(button)), onCard: "c1")
        chat.send("Suggested\n" + call)
        chat.send("Edited\n" + call, attachments: [])
        XCTAssertEqual(chat.unsaved.count, 3)
        XCTAssertFalse(chat.unsaved.contains { $0.input.contains(ChatModel.cardCallPrefix) })
        chat.runCardCall(try JSONDecoder().decode(RichCard.Action.self, from: Data(#"{"label":"Mark done","call":"mcp__notion__update"}"#.utf8)),
                         onCard: "c2")
        XCTAssertTrue(try XCTUnwrap(chat.unsaved.last).input.hasPrefix("Mark done\n" + ChatModel.cardCallPrefix))
        // It keeps that when it didn't go and is sent again.
        try await settle(chat)
        chat.retry()
        XCTAssertEqual(chat.unsaved.filter { $0.input.hasPrefix("Mark done\n" + ChatModel.cardCallPrefix) }.count, 1)
        try await settle(chat)
    }

    func testAFailedUploadGivesEverythingBack() async throws {
        let (chat, store) = chat()
        defer { withExtendedLifetime(store) {} }
        chat.send("See this", attachments: [PendingAttachment(name: "a.txt", data: Data("a".utf8))], quote: "What file?")
        XCTAssertFalse(chat.canSwitch)
        chat.composer.draft = "Typed since"
        try await settle(chat)
        XCTAssertEqual(chat.composer.draft, "See this\nTyped since")
        XCTAssertEqual(chat.composer.attachments.map(\.name), ["a.txt"])
        XCTAssertEqual(chat.composer.replyingTo, "What file?")
        XCTAssertTrue(chat.lines.isEmpty)
        XCTAssertTrue(chat.canSwitch)
    }

    func testEachSessionKeepsItsBoxAndItsUnsentMessage() async throws {
        let (chat, store) = chat()
        defer { withExtendedLifetime(store) {} }
        chat.send("Lost")
        try await settle(chat)
        chat.composer.draft = "Half a thought"
        chat.open(session: "s2")
        XCTAssertEqual(chat.composer.draft, "")
        XCTAssertTrue(chat.lines.isEmpty)
        chat.open(session: "s1")
        XCTAssertEqual(chat.composer.draft, "Half a thought")
        XCTAssertEqual(chat.lines.map(\.kind), [.user("Lost")])
        XCTAssertEqual(chat.lastFailedInput, "Lost")
    }

    func testACommandWithNoSessionComesBack() async throws {
        let (chat, store) = chat()
        defer { withExtendedLifetime(store) {} }
        chat.startNewConversation()
        await chat.runCommand("/usage")
        XCTAssertEqual(chat.composer.draft, "/usage")
        XCTAssertNotNil(chat.errorText)
    }
}
