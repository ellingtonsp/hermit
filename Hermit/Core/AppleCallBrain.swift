import AVFoundation
import CoreMedia
import Foundation
import Speech
import Synchronization
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Whether this device can carry a call by itself: Apple's speech recognition, its on-device model and its
/// voices. If the model can't run, the service can't either. It never falls back to plain dictation.
@MainActor
enum AppleCallSupport {
    /// Why the service can't be used here, worded for Settings, or nil when it can.
    static var problem: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26, macCatalyst 26, *) { return AppleCallBrain.problem }
        #endif
        return "Needs iOS 26 or later"
    }

    static func brain() -> LocalCallBrain {
        #if canImport(FoundationModels)
        if #available(iOS 26, macCatalyst 26, *) { return AppleCallBrain() }
        #endif
        return UnavailableCallBrain()
    }
}

/// Stands in where Apple's model can't exist, so a call says why instead of starting.
@MainActor
private final class UnavailableCallBrain: LocalCallBrain {
    var transcript: LiveTranscript? { nil }
    func start(_ setup: CallSetup) async throws { throw APIError(status: 0, message: "Needs iOS 26 or later") }
    func turn(audio: Data, heard: String) async throws -> CallReply { CallReply(say: "") }
    func update(_ text: String) async throws -> CallReply { CallReply(say: "") }
    func end() {}
}

/// The rules the Mac's model gets, cut down for Apple's smaller one and its 4,096-token window. They follow
/// Hermes's GPT-Live persona: delegate anything that needs doing or facts, never guess, say you're checking.
enum CallRules {
    static let device = """
    You are Hermes, a calm and friendly voice on a phone call. You are only the voice: you can't do anything \
    yourself and you know nothing about the caller's messages, calendar, reminders, files, accounts, plans, the \
    news or the weather. The Hermes agent can, and the delegate tool is the only way to reach it. Saying you're \
    checking or doing something without calling delegate does nothing.

    Whenever the caller wants anything done, checked, found, set, booked, sent, changed or remembered, or asks \
    anything that needs facts, call delegate with their request in their own words, then say in a few words that \
    you're on it. Never answer those yourself and never guess. Answer without the tool only for greetings, small \
    talk, a short clarifying question, or repeating something already said on this call.

    Write only what should be spoken: one or two short sentences, plain words, no lists or symbols.

    A message that starts with [Update] comes from the agent, not the caller. Put it into your own short words \
    for the caller. A progress update means the work isn't finished. A result: say what it says, briefly, keeping \
    names, numbers and times exact. Never call delegate for an update.
    """

    /// Said when the model hands work over without a word of its own, so the caller is never left in silence.
    static let checking = ["Let me check on that.", "On it, one moment.", "Sure, give me a second.", "Okay, checking now."]

    /// Plain words for a speech voice: no markdown symbols, single spaces.
    static func spoken(_ text: String) -> String {
        text.replacing(/[*_#`>]+/, with: "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

#if canImport(FoundationModels)
/// Receives the request the model hands over. The tool runs off the main actor, so it's guarded.
final class Handoff: Sendable {
    private let request = Mutex<String?>(nil)
    func put(_ value: String) { request.withLock { $0 = value } }
    func take() -> String? { request.withLock { value in defer { value = nil }; return value } }
}

@available(iOS 26, macCatalyst 26, *)
struct DelegateTool: Tool {
    let handoff: Handoff
    let name = "delegate"
    let description = """
    Hand the caller's request to the Hermes agent, which does the real work and knows the facts. Use it for \
    anything to do, check, find, make, send, fix, schedule or remember, any question that needs facts or the \
    caller's own data, and any change to work already asked for.
    """

    @Generable
    struct Arguments {
        @Guide(description: "What the caller wants, in their own words, with every detail they gave.")
        var request: String
    }

    func call(arguments: Arguments) async throws -> String {
        handoff.put(arguments.request)
        return "Handed to the agent. It's working on it now, and progress and the result will arrive as [Update] messages."
    }
}

/// A call carried by this device: SpeechAnalyzer hears, Apple's on-device model talks and delegates, and
/// AVSpeechSynthesizer speaks (in LocalVoice).
@available(iOS 26, macCatalyst 26, *)
@MainActor
final class AppleCallBrain: LocalCallBrain {
    static var problem: String? {
        switch SystemLanguageModel.default.availability {
        case .available: break
        case .unavailable(.deviceNotEligible): return "This \(Device.name) can't run Apple Intelligence"
        case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in Settings first"
        case .unavailable(.modelNotReady): return "Apple Intelligence is still getting ready. Try again later."
        case .unavailable: return "Apple Intelligence isn't available on this \(Device.name)"
        }
        if !SpeechTranscriber.isAvailable { return "Speech recognition isn't available on this \(Device.name)" }
        return nil
    }

    private static let contextLimit = 1_500
    private let handoff = Handoff()
    private let hearing = AppleTranscript()
    private var session: LanguageModelSession?
    private var instructions = ""
    /// The call so far in plain lines, for starting the model over when its window fills.
    private var lines: [String] = []

    var transcript: LiveTranscript? { hearing }

    func start(_ setup: CallSetup) async throws {
        if let problem = Self.problem { throw APIError(status: 0, message: problem) }
        guard await AVAudioApplication.requestRecordPermission(), await requestSpeechAccess() else {
            throw APIError(status: 0, message: "Allow Microphone and Speech Recognition in Settings.")
        }
        try await hearing.start()
        // The chat goes in short: the window holds the rules, the chat and the call together.
        let context = setup.context.map { String($0.prefix(Self.contextLimit)) }
        instructions = [CallRules.device, setup.briefing, context, setup.status].compactMap { $0 }.joined(separator: "\n\n")
        session = makeSession()
        session?.prewarm()
    }

    private func makeSession() -> LanguageModelSession {
        let recent = lines.suffix(8).joined(separator: "\n")
        let text = recent.isEmpty ? instructions : instructions + "\n\nEarlier on this call:\n" + recent
        return LanguageModelSession(tools: [DelegateTool(handoff: handoff)], instructions: text)
    }

    func turn(audio: Data, heard: String) async throws -> CallReply {
        let words = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return CallReply(heard: "", say: "") }
        let (say, request) = try await respond(to: words, update: false)
        return CallReply(heard: words, say: say, delegate: request)
    }

    func update(_ text: String) async throws -> CallReply {
        CallReply(say: try await respond(to: "[Update] " + text, update: true).say)
    }

    private func respond(to prompt: String, update: Bool) async throws -> (say: String, request: String?) {
        _ = handoff.take()
        let options = GenerationOptions(temperature: 0.5, maximumResponseTokens: 120)
        let answer: String
        do {
            answer = try await (session ?? makeSession()).respond(to: prompt, options: options).content
        } catch {
            // Most often the window is full. A fresh session with the call's last lines carries on.
            session = makeSession()
            answer = try await session!.respond(to: prompt, options: options).content
        }
        let handed = handoff.take()
        var say = CallRules.spoken(answer)
        lines.append(update ? "Update: \(prompt.dropFirst(9))" : "Caller: \(prompt)")
        if update || handed == nil {
            if !say.isEmpty { lines.append("You: \(say)") }
            return (say, nil)
        }
        if say.isEmpty { say = CallRules.checking[lines.count % CallRules.checking.count] }
        let request = handed.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? prompt
        lines.append("You handed this to the agent: \(request)")
        lines.append("You: \(say)")
        return (say, request)
    }

    func end() {
        session = nil
        hearing.stop()
    }

    // Speech permission is asked by `requestSpeechAccess` in VoiceSession.swift, which sits outside any
    // main-actor type. iOS answers on a background queue, and the same closure written here crashed every
    // call on this service at the moment it started (see "Swift 6" in docs/ENGINEERING.md).
}

/// SpeechAnalyzer fed from the call's microphone. Results carry their place in the audio, so an utterance's
/// words are the ones heard after the last `mark()`, and an earlier sentence finishing late never leaks in.
@available(iOS 26, macCatalyst 26, *)
final class AppleTranscript: LiveTranscript, @unchecked Sendable {
    private struct Heard {
        var finals: [(start: Double, text: String)] = []
        var volatile: (start: Double, text: String)?
        var changed = Date.distantPast
        var markedAt = 0.0
    }

    private let state = Mutex(Heard())
    private let fed = Mutex(0.0)
    private var analyzer: SpeechAnalyzer?
    private var reader: Task<Void, Never>?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var converter: AVAudioConverter?
    private var format: AVAudioFormat?

    func start() async throws {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) else {
            throw APIError(status: 0, message: "Apple's speech recognition doesn't support this device's language yet")
        }
        let module = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        // The language model downloads once, the first time.
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            try await install.downloadAndInstall()
        }
        let given = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: given) else {
            throw APIError(status: 0, message: "Speech recognition isn't available on this device")
        }
        self.format = format
        converter = format == given ? nil : AVAudioConverter(from: given, to: format)
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .unbounded)
        self.continuation = continuation
        let analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.prepareToAnalyze(in: format)
        try await analyzer.start(inputSequence: stream)
        self.analyzer = analyzer
        reader = Task { [weak self] in
            do {
                for try await result in module.results {
                    self?.note(String(result.text.characters), start: result.range.start.seconds, isFinal: result.isFinal)
                }
            } catch {}
        }
    }

    func stop() {
        continuation?.finish()
        reader?.cancel()
        let analyzer = self.analyzer
        Task { await analyzer?.cancelAndFinishNow() }
    }

    private func note(_ text: String, start: Double, isFinal: Bool) {
        state.withLock { heard in
            if isFinal {
                heard.finals.append((start, text))
                if heard.finals.count > 200 { heard.finals.removeFirst(heard.finals.count - 200) }
                heard.volatile = nil
            } else {
                heard.volatile = (start, text)
            }
            heard.changed = .now
        }
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        guard let continuation, let format else { return }
        var input = buffer
        if let converter {
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 16
            guard let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var given = false
            var error: NSError?
            converter.convert(to: converted, error: &error) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, converted.frameLength > 0 else { return }
            input = converted
        }
        let start = fed.withLock { seconds in
            defer { seconds += Double(input.frameLength) / input.format.sampleRate }
            return seconds
        }
        continuation.yield(AnalyzerInput(buffer: input, bufferStartTime: CMTime(seconds: start, preferredTimescale: 16_000)))
    }

    var text: String {
        state.withLock { heard in
            let mark = heard.markedAt - 0.05
            var parts = heard.finals.filter { $0.start >= mark }.map(\.text)
            if let volatile = heard.volatile, volatile.start >= mark { parts.append(volatile.text) }
            return CallRules.spoken(parts.joined(separator: " "))
        }
    }

    var secondsSinceChange: TimeInterval { Date.now.timeIntervalSince(state.withLock { $0.changed }) }

    func mark() {
        let now = fed.withLock { $0 }
        state.withLock { $0.markedAt = now }
    }
}
#endif
