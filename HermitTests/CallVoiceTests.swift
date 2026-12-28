import Foundation
import Testing
@testable import Hermit

@Suite struct CallTimingTests {
    @Test func olderBridgesNeedNotSendStageTimings() throws {
        let answer = try JSONDecoder().decode(HermesAPI.LocalCallAnswer.self, from: Data(#"{"say":"Hello"}"#.utf8))
        #expect(answer.reply.say == "Hello")
        #expect(answer.reply.timing == nil)
    }

    @Test func serverStageTimingsReachTheCall() throws {
        let answer = try JSONDecoder().decode(HermesAPI.LocalCallAnswer.self,
            from: Data(#"{"say":"Hello","timing":{"hear":0.2,"think":0.3,"speak":0.4}}"#.utf8))
        #expect(answer.reply.timing == ["hear": 0.2, "think": 0.3, "speak": 0.4])
    }
}

/// Where an utterance starts and ends. A quiet room is about 0.003, speech about 0.05.
@Suite struct UtteranceDetectorTests {
    private func run(_ detector: inout UtteranceDetector, level: Double, seconds: Double, step: Double = 0.02,
                     needsText: Bool = false, hasText: Bool = true, sinceText: Double = .infinity) -> [UtteranceDetector.Outcome] {
        var outcomes: [UtteranceDetector.Outcome] = []
        var elapsed = 0.0
        while elapsed < seconds - 1e-9 {
            let outcome = detector.feed(level: level, seconds: step, needsText: needsText, hasText: hasText, secondsSinceText: sinceText)
            if outcome != .none { outcomes.append(outcome) }
            elapsed += step
        }
        return outcomes
    }

    @Test func speechThenSilenceIsOneUtterance() {
        var detector = UtteranceDetector()
        #expect(run(&detector, level: 0.003, seconds: 1).isEmpty)
        #expect(run(&detector, level: 0.06, seconds: 1.2) == [.started])
        // A breath between words isn't the end.
        #expect(run(&detector, level: 0.003, seconds: 0.5).isEmpty)
        #expect(run(&detector, level: 0.06, seconds: 0.4).isEmpty)
        #expect(run(&detector, level: 0.003, seconds: 0.9) == [.ended])
        #expect(!detector.inSpeech)
    }

    @Test func aClickIsNotSpeech() {
        var detector = UtteranceDetector()
        #expect(run(&detector, level: 0.08, seconds: 0.06).isEmpty)
        #expect(run(&detector, level: 0.003, seconds: 1).isEmpty)
        // Long enough to start, too short to count.
        #expect(run(&detector, level: 0.08, seconds: 0.16) == [.started])
        #expect(run(&detector, level: 0.003, seconds: 1) == [.dropped])
    }

    @Test func aLoudRoomRaisesTheBar() {
        var detector = UtteranceDetector()
        let quiet = detector.threshold
        #expect(run(&detector, level: 0.009, seconds: 30).isEmpty)
        #expect(detector.threshold > quiet)
        #expect(run(&detector, level: 0.011, seconds: 1).isEmpty)
    }

    /// The levels an iPhone gave while dictating in a room: about 0.005 of room, words at 0.02 with 0.008 between.
    @Test func aSoftVoiceOnAPhoneIsOneStretch() {
        var detector = UtteranceDetector()
        #expect(run(&detector, level: 0.005, seconds: 2, step: 0.1).isEmpty)
        var outcomes: [UtteranceDetector.Outcome] = []
        for _ in 0..<8 {
            outcomes += run(&detector, level: 0.02, seconds: 0.2, step: 0.1)
            outcomes += run(&detector, level: 0.008, seconds: 0.2, step: 0.1)
        }
        #expect(outcomes == [.started])
        #expect(run(&detector, level: 0.005, seconds: 0.9, step: 0.1) == [.ended])
    }

    /// Speech too soft to start used to raise the bar until nothing could. Now the next clear words still start.
    @Test func softSpeechDoesNotRaiseTheBarOutOfReach() {
        var detector = UtteranceDetector()
        _ = run(&detector, level: 0.0045, seconds: 2, step: 0.1)
        #expect(run(&detector, level: 0.009, seconds: 8, step: 0.1).isEmpty)
        #expect(run(&detector, level: 0.018, seconds: 0.3, step: 0.1) == [.started])
    }

    @Test func aLongUtteranceIsCutAtTheLimit() {
        var detector = UtteranceDetector()
        detector.maxLength = 2
        #expect(run(&detector, level: 0.06, seconds: 2.1, step: 0.1) == [.started, .ended])
        // Still talking after the cut is the next utterance.
        #expect(run(&detector, level: 0.06, seconds: 0.2, step: 0.1) == [.started])
    }

    @Test func onDeviceHearingWaitsForWordsToSettle() {
        var detector = UtteranceDetector()
        _ = run(&detector, level: 0.06, seconds: 1, needsText: true, hasText: true, sinceText: 0)
        // Quiet, but words are still arriving: not yet.
        #expect(run(&detector, level: 0.003, seconds: 1, needsText: true, hasText: true, sinceText: 0.1).isEmpty)
        #expect(run(&detector, level: 0.003, seconds: 0.1, needsText: true, hasText: true, sinceText: 1) == [.ended])
        // Noise that never became words is dropped.
        _ = run(&detector, level: 0.06, seconds: 1, needsText: true, hasText: false)
        #expect(run(&detector, level: 0.003, seconds: 2.5, needsText: true, hasText: false) == [.dropped])
    }

    @Test func wavHeaderDescribesSixteenKilohertzMono() {
        let wav = UtteranceDetector.wav([0, 1000, -1000, 0])
        #expect(wav.count == 44 + 8)
        #expect(String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF")
        #expect(String(decoding: wav[8..<16], as: UTF8.self) == "WAVEfmt ")
        let rate = wav[24..<28].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        let channels = wav[22..<24].withUnsafeBytes { $0.loadUnaligned(as: UInt16.self) }
        #expect(rate == 16_000)
        #expect(channels == 1)
    }
}

@Suite struct SpeechSoundTests {
    private func peak(_ wav: Data) -> Int {
        Data(wav.dropFirst(44)).withUnsafeBytes { $0.bindMemory(to: Int16.self).map { abs(Int($0)) }.max() ?? 0 }
    }

    @Test func quietSpeechIsRaisedToAFullLevel() throws {
        // A steady tone at 0.09: raised until its level is 0.25, so its top is about 0.35.
        let quiet = UtteranceDetector.wav((0..<16_000).map { Int16(3_000 * sin(Double($0) / 10)) })
        let louder = try #require(SpeechSound.louder(quiet))
        #expect(peak(louder) > 10_500 && peak(louder) < 12_500)
    }

    @Test func oneSharpSoundDoesNotKeepTheRestLow() throws {
        var samples = (0..<16_000).map { Int16(3_000 * sin(Double($0) / 10)) }
        samples[8_000] = 30_000
        let louder = try #require(SpeechSound.louder(UtteranceDetector.wav(samples)))
        let body = Data(louder.dropFirst(44)).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        // The words around it still come up, and the sharp sound is rounded off, not wrapped or clipped flat.
        #expect(body[..<7_000].map { abs(Int($0)) }.max() ?? 0 > 10_000)
        #expect(abs(Int(body[8_000])) > 30_000 && abs(Int(body[8_000])) <= 32_767)
    }

    @Test func loudSpeechAndNoiseThatIsNotSoundAreLeftAlone() {
        let loud = UtteranceDetector.wav((0..<16_000).map { Int16(30_000 * sin(Double($0) / 10)) })
        #expect(SpeechSound.louder(loud) == nil)
        #expect(SpeechSound.louder(Data("not a sound".utf8)) == nil)
    }

    @Test func nearSilenceIsRaisedOnlySoFar() throws {
        let faint = UtteranceDetector.wav((0..<16_000).map { Int16(500 * sin(Double($0) / 10)) })
        let louder = try #require(SpeechSound.louder(faint))
        #expect(peak(louder) < 4_100)
    }
}

@Suite struct CallServiceTests {
    @Test func theOldKeyKeepsItsValues() {
        #expect(CallService(rawValue: "api") == .api)
        #expect(CallService(rawValue: "subscription") == .subscription)
        #expect(CallService.api.isLive && CallService.subscription.isLive)
        #expect(!CallService.mac.isLive && !CallService.apple.isLive)
    }

    @Test func onlyGPTLiveHasVoicesToPick() {
        #expect(VoiceCatalog.picksVoices("api") && VoiceCatalog.picksVoices("subscription"))
        #expect(!VoiceCatalog.picksVoices("mac") && !VoiceCatalog.picksVoices("apple"))
        #expect(VoiceCatalog.voices(for: "mac").isEmpty)
        #expect(VoiceCatalog.voices(for: "apple").isEmpty)
    }

    @Test func spokenTextHasNoMarkdown() {
        #expect(CallRules.spoken("**Two** replies,\n  from _Sam_ and `Pat`.") == "Two replies, from Sam and Pat.")
    }

    @Test func theMacsAnswerIsRead() throws {
        let sound = Data("sound".utf8)
        let json = #"{"heard": "Check mail", "say": "On it.", "delegate": "Check mail", "audio": "\#(sound.base64EncodedString())", "audioType": "audio/mp4", "timing": {"hear": 0.1}}"#
        let reply = try JSONDecoder().decode(HermesAPI.LocalCallAnswer.self, from: Data(json.utf8)).reply
        #expect(reply == CallReply(heard: "Check mail", say: "On it.", delegate: "Check mail", audio: sound,
                                  timing: ["hear": 0.1]))
        let quiet = try JSONDecoder().decode(HermesAPI.LocalCallAnswer.self, from: Data(#"{"heard": "", "say": "", "delegate": null}"#.utf8)).reply
        #expect(quiet == CallReply(heard: "", say: ""))
    }

    @Test func anOlderMacSaysNothingAboutItsOwnCalls() throws {
        let old = try JSONDecoder().decode(VoiceStatus.self, from: Data(#"{"subscription": {"available": true}, "api": {"available": false}}"#.utf8))
        #expect(old.mac == nil)
        let new = try JSONDecoder().decode(VoiceStatus.self, from: Data(#"""
        {"subscription": {"available": true}, "api": {"available": false}, "mac": {"available": true, "reason": null,
         "models": [{"id": "omlx/Qwen3.5-4B-4bit", "name": "Qwen3.5-4B-4bit", "provider": "omlx", "local": true}], "model": "omlx/Qwen3.5-4B-4bit"}}
        """#.utf8))
        #expect(new.mac?.models.first?.local == true)
        #expect(new.mac?.model == "omlx/Qwen3.5-4B-4bit")
    }
}

/// A brain that answers from a script, and can hold an answer back until the test lets it go.
@MainActor
private final class ScriptedBrain: LocalCallBrain {
    var replies: [CallReply] = []
    var asked: [String] = []
    var ended = false
    private var held: CheckedContinuation<Void, Never>?
    var holds = false

    var transcript: LiveTranscript? { nil }
    func start(_ setup: CallSetup) async throws {}

    func turn(audio: Data, heard: String) async throws -> CallReply { try await answer("turn") }
    func update(_ text: String) async throws -> CallReply { try await answer("update: \(text)") }

    private func answer(_ what: String) async throws -> CallReply {
        asked.append(what)
        if holds { await withCheckedContinuation { held = $0 } }
        guard !replies.isEmpty else { throw APIError(status: 500, message: "no answer") }
        return replies.removeFirst()
    }

    var isHolding: Bool { held != nil }

    func release() {
        held?.resume()
        held = nil
    }

    func end() { ended = true }
}

@MainActor
@Suite(.serialized) struct LocalVoiceTests {
    private func open(_ brain: ScriptedBrain) async throws -> (LocalVoice, Box) {
        let voice = LocalVoice(brain: brain, usesCallKit: false, usesMicrophone: false)
        let events = Box()
        voice.onEvent = { events.items.append($0) }
        let api = HermesAPI(baseURL: URL(string: "https://mac.example:8444")!, profile: "family", key: "k")
        try await voice.connect(CallSetup(api: api, bot: Bot(profile: "family", name: "Family", shape: .drop, color: .white),
                                          service: .mac, briefing: "", context: nil, session: nil, status: nil))
        return (voice, events)
    }

    final class Box { var items: [CallVoiceEvent] = [] }

    private func names(_ events: [CallVoiceEvent]) -> [String] {
        events.map {
            switch $0 {
            case .opened: "opened"
            case .heard(let text): "heard \(text)"
            case .said(let text): "said \(text)"
            case .delegate(_, let request): "delegate \(request ?? "")"
            case .closed: "closed"
            case .lost: "lost"
            }
        }
    }

    private func settle(_ voice: LocalVoice, until: @escaping () -> Bool) async {
        for _ in 0..<200 where !until() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func aRequestIsHandedOverBeforeTheVoiceSpeaks() async throws {
        let brain = ScriptedBrain()
        brain.replies = [CallReply(heard: "Check my mail", say: "", delegate: "Check my mail")]
        let (voice, events) = try await open(brain)
        #expect(names(events.items) == ["opened"])
        voice.heard(Data())
        await settle(voice) { voice.mode == .listening && events.items.count > 1 }
        // Nothing to say, so it's straight back to listening.
        #expect(names(events.items) == ["opened", "heard Check my mail", "delegate Check my mail"])
        #expect(voice.mode == .listening)
        voice.close()
        #expect(brain.ended)
    }

    @Test func updatesWaitTheirTurnAndAreAskedInOrder() async throws {
        let brain = ScriptedBrain()
        brain.holds = true
        brain.replies = [CallReply(say: ""), CallReply(say: "")]
        let (voice, _) = try await open(brain)
        voice.say("Progress: reading mail", endsJob: false)
        voice.say("Done: two replies", endsJob: true)
        await settle(voice) { brain.isHolding }
        #expect(voice.isThinking)
        #expect(brain.asked == ["update: Progress: reading mail"])
        brain.release()
        await settle(voice) { brain.isHolding }
        #expect(brain.asked == ["update: Progress: reading mail", "update: Done: two replies"])
        brain.release()
        voice.close()
    }

    @Test func aTapWhileThinkingDropsTheAnswerButKeepsTheJob() async throws {
        let brain = ScriptedBrain()
        brain.holds = true
        brain.replies = [CallReply(heard: "Book it", say: "Booking it now.", delegate: "Book it")]
        let (voice, events) = try await open(brain)
        voice.heard(Data())
        await settle(voice) { brain.isHolding }
        #expect(voice.canInterrupt)
        voice.interrupt()
        #expect(voice.mode == .listening)
        brain.release()
        await settle(voice) { events.items.count >= 3 }
        #expect(names(events.items) == ["opened", "heard Book it", "delegate Book it"])
        voice.close()
    }

    @Test func oneMissIsPassedOverInSilenceAndThreeInARowEndTheCall() async throws {
        let brain = ScriptedBrain()
        let (voice, events) = try await open(brain)
        voice.heard(Data())
        await settle(voice) { brain.asked.count == 1 && voice.mode == .listening }
        // Nothing said in the device's own voice, and no event: the caller just says it again.
        #expect(voice.mode == .listening)
        #expect(names(events.items) == ["opened"])
        voice.heard(Data())
        await settle(voice) { voice.mode == .speaking }
        // A second miss in a row is said aloud.
        #expect(voice.mode == .speaking)
        voice.interrupt()
        voice.heard(Data())
        await settle(voice) { events.items.contains { if case .lost = $0 { true } else { false } } }
        #expect(names(events.items).last == "lost")
        voice.close()
    }

    @Test func aMissDoesNotLoseAResultThatWasBeingSaid() async throws {
        let brain = ScriptedBrain()
        brain.holds = true
        let (voice, events) = try await open(brain)
        voice.say("Done: two replies", endsJob: true)
        await settle(voice) { brain.isHolding }
        brain.release()
        // The first try failed, so the same result is asked for again.
        await settle(voice) { brain.asked.count == 2 && brain.isHolding }
        #expect(brain.asked == ["update: Done: two replies", "update: Done: two replies"])
        brain.replies = [CallReply(say: "")]
        brain.release()
        await settle(voice) { voice.mode == .listening }
        #expect(voice.mode == .listening)
        #expect(names(events.items) == ["opened"])
        voice.close()
    }
}

@Suite struct LiveVoiceMessageTests {
    @Test func aLineOutsideAJobSaysSoToEachService() throws {
        let key = LiveVoice.speakable("Hi", billing: "api", delegation: nil)
        #expect(key["type"] as? String == "session.commentary.append")
        let sent = String(decoding: try JSONSerialization.data(withJSONObject: key), as: UTF8.self)
        #expect(sent.contains("\"delegation_id\":null"))
        #expect(LiveVoice.speakable("Hi", billing: "subscription", delegation: nil)["type"] as? String == "session.context.append")
    }

    @Test func aResultNamesItsJob() {
        #expect(LiveVoice.speakable("Done", billing: "api", delegation: "item_1")["delegation_id"] as? String == "item_1")
        #expect(LiveVoice.speakable("Done", billing: "subscription", delegation: "item_1")["delegation_item_id"] as? String == "item_1")
    }

    @MainActor @Test func bothServicesTranscriptsAreHeard() {
        let voice = LiveVoice()
        var heard = "", said = ""
        voice.onEvent = { event in
            if case .heard(let text) = event { heard += text }
            if case .said(let text) = event { said += text }
        }
        voice.handle(Data(#"{"type":"session.input_transcript.delta","delta":" Can you"}"#.utf8))
        voice.handle(Data(#"{"type":"input_transcript.added","item":{"text":" check"}}"#.utf8))
        voice.handle(Data(#"{"type":"session.output_transcript.delta","delta":" Sure"}"#.utf8))
        #expect(heard == " Can you check")
        #expect(said == " Sure")
    }
}
