import Foundation
import Testing
@testable import Hermit

/// A bot's call as the bridge sends it, and what the call screen shows.
@MainActor
@Suite struct IncomingCallsTests {
    @Test func readsTheBridgesCall() {
        let call = IncomingCalls.Call(["profile": "chief-of-staff", "session": "s1", "name": "Chief of Staff",
                                       "reason": "Morning brief", "id": "x"])
        #expect(call.profile == "chief-of-staff")
        #expect(call.session == "s1")
        #expect(call.callerName == "Chief of Staff: Morning brief")
    }

    @Test func withHermitsLockOnACallSaysOnlyHermit() {
        let call = IncomingCalls.Call(["profile": "sales", "session": "s1", "name": "Sales", "reason": "The Acme deal"])
        #expect(call.shown(locked: true) == ("Hermit", "Hermit"))
        #expect(call.shown(locked: false) == ("Sales", "Sales: The Acme deal"))
        // Answering goes by these.
        #expect(call.profile == "sales" && call.session == "s1")
    }

    @Test func aCallWithNoReasonShowsJustTheBot() {
        let call = IncomingCalls.Call(["profile": "family", "session": "", "name": "Family"])
        #expect(call.session == nil)
        #expect(call.callerName == "Family")
    }

    @Test func aCallBringsWhatTheBotWroteAsPlainText() {
        let call = IncomingCalls.Call(["profile": "chief-of-staff", "name": "Chief of Staff", "reason": "Morning brief",
                                       "routine": "Morning brief", "said": "Your only meeting is **9:00** with Hassan."])
        #expect(call.said == "Your only meeting is 9:00 with Hassan.")
        #expect(call.routine == "Morning brief")
        #expect(IncomingCalls.Call(["profile": "family"]).said.isEmpty)
    }

    @Test func aCallYouMakeOpensWithTheBotsNameAndTheChat() {
        let plain = CallSession.answering(name: "Family", context: nil)
        #expect(plain.contains("You are Family"))
        #expect(plain.contains("\"Hi, it's Family.\""))
        let caughtUp = CallSession.answering(name: "Family", context: "Caller: Book the dentist\nYou: Booked for Tuesday")
        #expect(caughtUp.hasSuffix("You: Booked for Tuesday"))
        // One piece, inside GPT-Live's 500 tokens for text sent during a call.
        let long = CallSession.answering(name: "Family", context: String(repeating: "word ", count: 2000))
        #expect(long.count <= 1700)
    }

    @Test func theOpeningGreetsThenHandsOverThePreparedBrief() {
        let opening = CallSession.opening(saying: "Your only meeting is 9:00 with Hassan.", name: "Chief of Staff",
                                          routine: "Morning brief")
        #expect(opening.count == 2)
        #expect(opening[0].hasSuffix("Hi, this is Chief of Staff calling with your morning brief."))
        #expect(opening[1].hasSuffix("Your only meeting is 9:00 with Hassan."))
        #expect(opening[1].contains("don't look anything up"))
        #expect(!opening[1].contains("parts"))
        #expect(CallSession.opening(saying: "Flight moved.", name: "Family", routine: nil)[0].hasSuffix("Hi, this is Family."))
        #expect(CallSession.lowered("PR digest") == "PR digest")
    }

    /// GPT-Live takes 500 tokens a piece, so a long brief goes over in parts, split between sentences.
    @Test func aLongBriefGoesInPartsThatFit() {
        let sentence = "At 9:00 you meet Hassan about Forma, and Alex at Beacon sent a Teams invite for later. "
        let brief = String(repeating: sentence, count: 40)
        let opening = CallSession.opening(saying: brief, name: "Chief of Staff", routine: "Morning brief")
        let parts = opening.count - 1
        #expect(parts > 1)
        #expect(opening[1].contains("It comes in \(parts) parts"))
        #expect(opening.last!.hasPrefix("Part \(parts) of \(parts)"))
        let pieces = CallSession.pieces(brief, limit: CallSession.pieceLimit)
        #expect(pieces.allSatisfy { $0.count <= CallSession.pieceLimit && $0.hasSuffix("later.") })
        #expect(pieces.joined(separator: " ") == brief.trimmingCharacters(in: .whitespaces))
        let unbroken = String(repeating: "word ", count: 600)
        #expect(CallSession.pieces(unbroken, limit: 100).allSatisfy { $0.count <= 100 })
    }

    @Test func eachCallIsItsOwn() {
        let payload: [AnyHashable: Any] = ["profile": "family", "name": "Family"]
        #expect(IncomingCalls.Call(payload).id != IncomingCalls.Call(payload).id)
    }
}
