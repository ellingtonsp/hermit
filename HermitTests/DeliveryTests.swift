import Foundation
import Testing
@testable import Hermit

/// What's said, and kept, when an answer or a message doesn't get through.
@MainActor struct DeliveryTests {
    @Test func onlyARequestThatNeverConnectedIsCertainlyUnsent() {
        #expect(Delivery(URLError(.cannotConnectToHost)) == .notSent)
        #expect(Delivery(URLError(.notConnectedToInternet)) == .notSent)
        #expect(Delivery(URLError(.timedOut)) == .unsure)
        #expect(Delivery(URLError(.networkConnectionLost)) == .unsure)
        #expect(Delivery(APIError(status: 409, message: "no")) == .refused)
        #expect(Delivery(APIError(status: 504, message: "Request failed (504)")) == .unsure)
        #expect(Delivery(DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: ""))) == .unsure)
    }

    /// Not measured by the clock, since a busy machine can hold up a whole test run for longer than any fair limit.
    /// Waiting for the answer would take an hour.
    @Test(.timeLimit(.minutes(5))) func aSlowAnswerCountsAsTimedOut() async {
        do {
            try await Delivery.within(0.1) { try await Task.sleep(for: .seconds(3600)) }
            Issue.record("It should have given up.")
        } catch {
            #expect((error as? URLError)?.code == .timedOut)
        }
    }

    // MARK: Allow and Deny

    private func answer(_ error: Error?, waiting: Bool? = nil, running: Bool = false) async -> ApprovalAnswer {
        await ApprovalAnswer.send({ if let error { throw error } }, standing: {
            guard let waiting else { throw URLError(.cannotConnectToHost) }
            return .init(waiting: waiting, running: running)
        })
    }

    @Test func anAnswerTheMacTookIsAnswered() async {
        #expect(await answer(nil) == .answered)
        #expect(ApprovalAnswer.answered.problem == nil)
    }

    @Test func aFailedAnswerKeepsWaiting() async {
        #expect(await answer(URLError(.cannotConnectToHost), waiting: false) == .failed(.notSent))
        #expect(await answer(URLError(.timedOut)) == .failed(.unsure))
        #expect(await answer(APIError(status: 502, message: ""), waiting: true) == .failed(.unsure))
        #expect(await answer(APIError(status: 409, message: ""), waiting: true) == .failed(.refused))
        #expect(ApprovalAnswer.failed(.notSent).problem?.contains("Couldn't reach") == true)
    }

    @Test func anApprovalThatListsJobsIsChosenInTheChat() async {
        let outcome = await ApprovalAnswer.send({ throw APIError(status: 502, message: "") }, standing: {
            .init(waiting: true, running: true, choosesJobs: true)
        })
        #expect(outcome == .choose)
        #expect(outcome.problem?.contains("Open the chat") == true)
        #expect(NotificationActions.body(.approval(allow: true, .choose), words: "Schedule 2 jobs", host: "Mac").contains("Nothing was scheduled"))
    }

    @Test func anApprovalTheMacNoLongerHoldsHasExpired() async {
        #expect(await answer(APIError(status: 502, message: ""), waiting: false, running: true) == .expired(running: true))
        #expect(await answer(URLError(.timedOut), waiting: false) == .expired(running: false))
    }

    @Test func anAnswerThatCameSecondIsNoLongerWaiting() async {
        let second = APIError(status: 409, message: "That was already answered.", code: APIError.alreadyAnswered)
        #expect(await answer(second, waiting: true, running: true) == .expired(running: true))
        #expect(await answer(second, waiting: false) == .expired(running: false))
        // Known even when the Mac can't be asked anything more.
        #expect(await answer(second) == .expired(running: true))
    }

    #if !targetEnvironment(macCatalyst)
    /// The Mac's pushes and activities already running know nothing of `problem`.
    @Test func anActivityWithoutAProblemStillReads() throws {
        let sent = #"{"phase":"needs","status":"Needs your OK","detail":"Run it","icon":"hand.raised.fill","prompt":"p1","generation":3}"#
        var state = try JSONDecoder().decode(BotActivityAttributes.ContentState.self, from: Data(sent.utf8))
        #expect(state.problem == nil)
        #expect(!String(decoding: try JSONEncoder().encode(state), as: UTF8.self).contains("problem"))
        state.problem = "Couldn't reach your Mac. Try again."
        #expect(try JSONDecoder().decode(BotActivityAttributes.ContentState.self, from: JSONEncoder().encode(state)) == state)
    }
    #endif

    @Test func theWidgetNotesAFailedAnswerAndDropsASettledOne() throws {
        func item(_ prompt: String) -> InboxSnapshot.Item {
            .init(profile: prompt, name: prompt, preview: "", unread: 0, need: "Needs your OK", colorHex: "FFFFFF",
                  approval: .init(session: "s", prompt: prompt, generation: 1, detail: "Run it"))
        }
        let saved = InboxSnapshot(items: [item("a"), item("b")], updated: .distantPast)
        let noted = saved.noting("No answer", prompt: "a", at: .now)
        #expect(noted.items[0].approval?.problem == "No answer")
        #expect(noted.items[0].approval?.detail == "Run it")
        #expect(noted.items[1] == saved.items[1])
        let settled = noted.settling(prompt: "a")
        #expect(settled.items[0].approval == nil)
        #expect(settled.items[1].approval != nil)
        // A copy saved by the build before still reads.
        let old = #"{"items":[{"profile":"a","name":"A","preview":"","unread":0,"colorHex":"","approval":{"session":"s","prompt":"p","generation":1,"detail":"d"}}],"updated":0}"#
        #expect(try JSONDecoder().decode(InboxSnapshot.self, from: Data(old.utf8)).items[0].approval?.problem == nil)
    }

    // MARK: Notifications

    private var push: NotificationActions.Info {
        .init(["profile": "sales", "session": "s1", "prompt": "p1", "generation": 4], words: "Run the export script")
    }

    @Test func aLostReplyKeepsItsWordsAndItsChat() {
        let lost = NotificationActions.Lost.reply("See you at nine", .notSent)
        #expect(NotificationActions.body(lost, words: "", host: "Mac") == "Your reply didn't go through: See you at nine")
        // Tapping the note reads the same fields back.
        let tapped = NotificationActions.Info(NotificationActions.userInfo(lost, info: push), words: "")
        #expect(tapped.profile == "sales")
        #expect(tapped.session == "s1")
        #expect(tapped.unsent == "See you at nine")
    }

    @Test func aTimeoutNeverClaimsTheReplyWasLost() {
        let body = NotificationActions.body(.reply("See you at nine", .unsure), words: "", host: "Mac")
        #expect(body.contains("may not have gone through"))
        #expect(body.contains("See you at nine"))
        #expect(NotificationActions.body(.choice("Yes", .unsure), words: "", host: "Mac").contains("may not have"))
        #expect(NotificationActions.body(.approval(allow: true, .failed(.unsure)), words: "Run it", host: "Mac").contains("may not have"))
    }

    @Test func aFailedApprovalCanBeAnsweredFromItsNote() {
        let lost = NotificationActions.Lost.approval(allow: true, .failed(.notSent))
        #expect(NotificationActions.body(lost, words: push.words, host: "Mac") == "Allow didn't go through. Run the export script")
        let again = NotificationActions.Info(NotificationActions.userInfo(lost, info: push),
                                             words: "Allow didn't go through. Run the export script")
        #expect(again.prompt == "p1")
        #expect(again.generation == 4)
        // A second failure names the command once, not the note about it.
        #expect(again.words == "Run the export script")
        #expect(again.unsent == nil)
    }
}

@MainActor struct ChatOpeningTests {
    private let main = Bot(profile: "sales", name: "Sales", shape: .drop, color: .white)
    private let other = Bot(profile: "family", name: "Family", shape: .drop, color: .white)

    @Test func theSessionNeverOutlivesItsBot() {
        let store = AppStore()
        store.pendingOpen = ChatOpening(profile: "sales", session: "s1", message: "m1")
        store.pendingProfile = "family"
        #expect(store.pendingOpen == ChatOpening(profile: "family"))
        store.openChat(main, session: "s2", message: "m2")
        #expect(store.pendingOpen?.session == "s2")
        store.pendingChat = other
        #expect(store.pendingOpen?.session == nil)
        #expect(store.pendingOpen?.message == nil)
        store.pendingChat = nil
        #expect(store.pendingProfile == nil)
    }

    @Test func aBotNotKnownYetIsWaitedFor() {
        let opening = ChatOpening(profile: "sales", session: "s1")
        #expect(opening.bot(in: [other]) == nil)
        #expect(opening.bot(in: [other, main])?.id == main.id)
        #expect(ChatOpening(profile: "sales", bot: main.id).bot(in: [main])?.id == main.id)
    }
}

@MainActor struct HomePaceTests {
    @Test func itSlowsAfterAQuietMinuteAndWakes() {
        let pace = HomePace()
        for _ in 0..<(HomePace.patience - 1) { pace.round(changed: false, busy: false) }
        #expect(pace.wait(besideChat: false) == HomePace.quick)
        pace.round(changed: false, busy: false)
        #expect(pace.wait(besideChat: false) == HomePace.slow)
        #expect(pace.wait(besideChat: true) == HomePace.slowBesideChat)
        #expect(pace.fullWait == HomePace.fullSlow)
        pace.round(changed: true, busy: false)
        #expect(pace.wait(besideChat: false) == HomePace.quick)
        for _ in 0..<50 { pace.round(changed: false, busy: true) }
        #expect(!pace.isSlow)
        for _ in 0..<50 { pace.round(changed: false, busy: false) }
        pace.wake()
        #expect(!pace.isSlow)
    }

    @Test func everyRowIsReloadedNowAndThen() {
        let pace = HomePace(), start = Date.now
        #expect(!pace.wantsFull(at: start.addingTimeInterval(20)))
        #expect(pace.wantsFull(at: start.addingTimeInterval(40)))
        #expect(!pace.wantsFull(at: start.addingTimeInterval(60)))
        for _ in 0..<50 { pace.round(changed: false, busy: false) }
        #expect(!pace.wantsFull(at: start.addingTimeInterval(120)))
        #expect(pace.wantsFull(at: start.addingTimeInterval(170)))
    }
}

@MainActor struct TerminalOutboxTests {
    /// Stands in for the Mac: holds each request until told how it ends.
    @MainActor private final class Wire {
        var sent: [String] = []
        var ends: [CheckedContinuation<Void, Error>] = []

        func send(_ data: Data) async throws {
            sent.append(String(decoding: data, as: UTF8.self))
            try await withCheckedThrowingContinuation { ends.append($0) }
        }

    }

    @MainActor private final class Clock {
        var now = Date(timeIntervalSince1970: 0)
    }

    /// Waits for something to happen, however slow the machine. A minute without it is a failure.
    private func wait(_ what: Comment, until done: () -> Bool) async throws {
        let limit = ContinuousClock.now + .seconds(60)
        while !done(), ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(5)) }
        try #require(done(), what)
    }

    @Test func keysGoInOrderAndTogetherWhileOneIsOut() async throws {
        let wire = Wire()
        let outbox = TerminalOutbox { try await wire.send($0) }
        outbox.add(Data("l".utf8))
        try await wait("the first key") { wire.ends.count == 1 }
        outbox.add(Data("s".utf8))
        outbox.add(Data("\r".utf8))
        wire.ends[0].resume()
        try await wait("the rest") { wire.ends.count == 2 }
        #expect(wire.sent == ["l", "s\r"])
        wire.ends[1].resume()
    }

    @Test func aFailureDropsTheRestOfTheCommand() async throws {
        let wire = Wire(), clock = Clock()
        let outbox = TerminalOutbox(clock: { clock.now }) { try await wire.send($0) }
        outbox.add(Data("rm -r ".utf8))
        try await wait("the first keys") { wire.ends.count == 1 }
        outbox.add(Data("./old".utf8))
        wire.ends[0].resume(throwing: URLError(.timedOut))
        try await wait("the failure") { outbox.problem != nil }
        #expect(outbox.problem?.contains("Not connected") == true)
        // Still typing the same command, each key soon after the last.
        clock.now += 0.5
        outbox.add(Data("/logs".utf8))
        clock.now += 1.1
        outbox.add(Data("\r".utf8))
        #expect(wire.sent == ["rm -r "])
        // Stopped, saw it, and typed again.
        clock.now += 2.4
        outbox.add(Data("ls".utf8))
        try await wait("what's typed again") { wire.ends.count == 2 }
        #expect(wire.sent == ["rm -r ", "ls"])
        wire.ends[1].resume()
        try await wait("the problem to clear") { outbox.problem == nil }
    }

    @Test func theMacsOwnRefusalIsShown() async throws {
        let outbox = TerminalOutbox { _ in throw APIError(status: 403, message: "The terminal is off.") }
        outbox.add(Data("l".utf8))
        try await wait("the refusal") { outbox.problem != nil }
        #expect(outbox.problem == "The terminal is off.")
    }
}

@MainActor struct GroupSendTests {
    private let room = GroupRoom(id: "room", name: "Launch", members: ["sales", "family"], updated: nil)

    @Test func aFailedMessageSaysSoAndTheNextOneClearsIt() async {
        let unreachable = GroupChatModel(room: room, api: HermesAPI(baseURL: URL(string: "http://127.0.0.1:1")!, profile: "sales", key: "k"))
        #expect(await unreachable.send("Hello") == false)
        #expect(unreachable.errorText != nil)
        #expect(await unreachable.disband() == false)

        let reachable = GroupChatModel(room: room, api: HermesAPI(baseURL: DemoServer.baseURL, profile: "default", key: "demo"))
        reachable.errorText = "Can't reach Hermes."
        #expect(await reachable.send("Hello"))
        #expect(reachable.errorText == nil)
        #expect(await reachable.disband())
    }
}

/// The chat can be left while iOS is still asking about the microphone.
@MainActor struct DictationPermissionTests {
    private struct Silent: StretchTranscriber {
        var window: Double { 30 }
        func prepare() async {}
        func transcribe(_ wav: Data) async throws -> String { "" }
    }

    @Test func appleDictationLeftWhileAskingNeverStarts() async {
        let voice = VoiceSession()
        voice.askPermission = { [weak voice] in
            voice?.stopListening()
            return true
        }
        await voice.dictate { _ in }
        #expect(!voice.isListening)
        #expect(voice.errorText == nil)
    }

    @Test func stretchDictationLeftWhileAskingNeverStarts() async {
        let dictation = StretchDictation()
        dictation.askPermission = { [weak dictation] in
            dictation?.cancel()
            return true
        }
        await dictation.start(with: Silent(), onText: { _ in })
        #expect(!dictation.isListening)
        #expect(dictation.errorText == nil)
    }

    @Test func aRefusalIsStillSaid() async {
        let voice = VoiceSession()
        voice.askPermission = { false }
        await voice.dictate { _ in }
        #expect(voice.errorText?.contains("Settings") == true)
    }
}
