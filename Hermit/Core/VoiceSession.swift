import AVFoundation
import Observation
import Speech

/// On-device dictation for the mic button, and reading a message aloud. Phone calls live in CallSession.
///
/// iOS 26 and later use Apple's newer speech engine (SpeechAnalyzer), which is more accurate, keeps going
/// through pauses and punctuates as you talk. Older systems use SFSpeechRecognizer.
///
/// The microphone starts the moment you tap and holds what it hears until the recognizer is ready, so the first
/// words aren't lost while it gets going. It follows the sound to AirPods or the speaker, and comes back after an
/// interruption such as Siri. Stop lets the recognizer finish what it already heard instead of throwing it away,
/// and `recheck()` then writes out the whole recording again in one go, so it's read as a whole.
@MainActor
@Observable
final class VoiceSession: NSObject {
    /// Everything heard since dictation started.
    private(set) var transcript = ""
    private(set) var isListening = false
    /// After Stop, until the recognizer has finished the words it already heard.
    private(set) var isFinishing = false
    var errorText: String?
    /// Where the sound goes and comes from, once it moves during dictation, such as "AirPods Pro".
    private(set) var routeNote: String?

    @ObservationIgnored private var mic: MicCapture?
    @ObservationIgnored private var run: (any DictationRun)?
    @ObservationIgnored private var isStarting = false
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var onText: ((String) -> Void)?
    /// Bumped on every start and cancel, so late results from an old session are dropped.
    @ObservationIgnored private var generation = 0

    /// How loud the microphone is, 0 to about 0.3, for the waveform.
    var level: Double { mic?.level ?? 0 }

    /// Streams the whole transcript so far to `onText` until `finish()` or `stopListening()`. `vocabulary` is
    /// names and words the recognizer should expect, such as the bots' names.
    func dictate(vocabulary: [String] = [], onText: @escaping (String) -> Void) async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        stopListening()
        generation += 1
        let session = generation
        // The question can sit there while the chat is left, which stops this one: the microphone stays off.
        let allowed = await askPermission()
        guard session == generation else { return }
        guard allowed else {
            errorText = "Allow Microphone and Speech Recognition in Settings."
            return
        }
        transcript = ""
        errorText = nil
        routeNote = nil
        self.onText = onText
        VoiceLog.session("apple dictation")
        let asked = Date.now
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            // The microphone first, so nothing said while the recognizer gets ready is lost.
            let mic = MicCapture()
            mic.onMoved = { [weak self] name in Task { @MainActor in self?.moved(to: name, session: session) } }
            mic.onLost = { [weak self] reason in Task { @MainActor in self?.failed(reason, session: session) } }
            try mic.start()
            self.mic = mic
            isListening = true
            VoiceLog.note("apple dictation: microphone on in \(Self.seconds(since: asked)) s")
            let update: @Sendable (String) -> Void = { [weak self] text in
                Task { @MainActor in self?.heard(text, session: session) }
            }
            let failure: @Sendable (String) -> Void = { [weak self] reason in
                Task { @MainActor in self?.failed(reason, session: session) }
            }
            var started: (any DictationRun)?
            if #available(iOS 26, macCatalyst 26, *) {
                started = try await AnalyzerRun.start(mic: mic, vocabulary: vocabulary, onText: update, onError: failure)
            }
            if started == nil {
                guard session == generation else { return }
                started = try LegacyRun.start(mic: mic, onText: update)
            }
            guard session == generation else { started?.cancel(); return }
            run = started
            VoiceLog.note("apple dictation: recognizer ready in \(Self.seconds(since: asked)) s, using \(type(of: started!))")
        } catch {
            VoiceLog.note("apple dictation: didn't start: \(error)")
            guard session == generation else { return }
            errorText = (error as? DictationError)?.message ?? error.localizedDescription
            stopListening()
        }
    }

    /// Stops the microphone and waits, a few seconds at most, for the words already heard.
    func finish() async {
        guard isListening || run != nil else { return }
        let session = generation
        isListening = false
        isFinishing = true
        defer { if session == generation { isFinishing = false } }
        mic?.stop()
        let asked = Date.now
        await run?.finish()
        VoiceLog.note("apple dictation: finished in \(Self.seconds(since: asked)) s, \(transcript.count) chars")
        guard session == generation else { return }
        releaseAudio()
        onText = nil
    }

    /// The whole recording written out again in one go, for reading it as a whole. Nil when it can't be, such as
    /// a recording longer than two minutes, or before iOS 26.
    func recheck() async -> String? {
        guard let run, !isListening else { return nil }
        let asked = Date.now
        let text = await run.recheck()
        VoiceLog.note("apple dictation: written out again in \(Self.seconds(since: asked)) s, \(text == nil ? "not done" : text == transcript ? "same" : "changed")")
        return text
    }

    /// Stops at once and drops anything not yet written out.
    func stopListening() {
        generation += 1
        mic?.stop()
        mic = nil
        run?.cancel()
        run = nil
        onText = nil
        if isListening || isFinishing { releaseAudio() }
        isListening = false
        isFinishing = false
    }

    /// Reads a message aloud on request.
    func readAloud(_ text: String) {
        synthesizer.stopSpeaking(at: .immediate)
        synthesizer.speak(AVSpeechUtterance(string: text))
    }

    private func heard(_ text: String, session: Int) {
        guard session == generation else { return }
        transcript = text
        onText?(text)
    }

    private func moved(to name: String, session: Int) {
        guard session == generation, isListening else { return }
        VoiceLog.note("apple dictation: the sound moved")
        routeNote = name
        Task {
            try? await Task.sleep(for: .seconds(3))
            if routeNote == name { routeNote = nil }
        }
    }

    /// The recognizer or the microphone gave out. What was written stays in the composer.
    private func failed(_ reason: String, session: Int) {
        guard session == generation, isListening || isFinishing else { return }
        VoiceLog.note("apple dictation: stopped by itself: \(reason)")
        errorText = transcript.isEmpty ? reason : reason + " What was written out is kept."
        stopListening()
    }

    private func releaseAudio() {
        guard !CallSession.shared.isActive else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Replaced in tests, which can't answer the system's question.
    @ObservationIgnored var askPermission: () async -> Bool = {
        let speech = await requestSpeechAccess()
        let microphone = await AVAudioApplication.requestRecordPermission()
        return speech && microphone
    }

    private static func seconds(since date: Date) -> String { String(format: "%.2f", Date.now.timeIntervalSince(date)) }
}

private struct DictationError: Error {
    let message: String
    static let noMicrophone = DictationError(message: "No microphone is available.")
    static let unavailable = DictationError(message: "Speech recognition isn't available.")
}

// Speech, audio and permission callbacks arrive on background queues. Their closures must be written
// outside the actor: inside a @MainActor type they inherit its isolation, and Swift 6 traps at runtime.

func requestSpeechAccess() async -> Bool {
    await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
    }
}

/// Runs `work`, giving up after `seconds`. True when it finished in time.
private func within(_ seconds: Double, _ work: @escaping @Sendable () async -> Void) async -> Bool {
    await withTaskGroup(of: Bool.self) { group in
        group.addTask { await work(); return true }
        group.addTask { try? await Task.sleep(for: .seconds(seconds)); return false }
        let first = await group.next() ?? false
        group.cancelAll()
        return first
    }
}

/// The microphone for Apple's dictation. It holds what it hears until something takes it, so recording can start
/// before the recognizer is ready, and it starts itself again when the sound moves or after an interruption.
final class MicCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var sink: ((AVAudioPCMBuffer) -> Void)?
    private var held: [AVAudioPCMBuffer] = []
    private var heldFrames = 0.0
    private var currentLevel = 0.0
    private var running = false
    private var watchers: [NSObjectProtocol] = []
    /// The sound moved, to the device named.
    var onMoved: (@Sendable (String) -> Void)?
    /// It can't go on, said for the person.
    var onLost: (@Sendable (String) -> Void)?

    /// What the microphone gives now. AVAudioEngine raises an uncatchable exception for an invalid format, so
    /// this is checked before a tap is installed.
    var format: AVAudioFormat? {
        let format = engine.inputNode.outputFormat(forBus: 0)
        return format.sampleRate > 0 && format.channelCount > 0 ? format : nil
    }

    var level: Double { lock.withLock { currentLevel } }

    func start() throws {
        guard let format else { throw DictationError.noMicrophone }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in self?.take(buffer) }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw error
        }
        running = true
        VoiceLog.note("apple dictation: microphone gives \(Int(format.sampleRate)) Hz x\(format.channelCount)")
        let center = NotificationCenter.default
        // The engine stops itself when the sound moves, such as to AirPods, and the tap must be put back.
        watchers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.restart(moved: true)
        })
        watchers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let kind = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            VoiceLog.note("apple dictation: interrupted, \(kind == .began ? "began" : "ended")")
            if kind == .ended {
                try? AVAudioSession.sharedInstance().setActive(true, options: .notifyOthersOnDeactivation)
                self?.restart(moved: false)
            }
        })
    }

    /// Hands over what was held, then every buffer as it comes.
    func deliver(to sink: @escaping (AVAudioPCMBuffer) -> Void) {
        lock.withLock {
            for buffer in held { sink(buffer) }
            held = []
            heldFrames = 0
            self.sink = sink
        }
    }

    func stop() {
        lock.withLock {
            guard running else { return }
            running = false
            sink = nil
        }
        for watcher in watchers { NotificationCenter.default.removeObserver(watcher) }
        watchers = []
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }

    private func restart(moved: Bool) {
        guard lock.withLock({ running }) else { return }
        engine.inputNode.removeTap(onBus: 0)
        guard let format else {
            VoiceLog.note("apple dictation: the sound moved and no microphone came back")
            onLost?("Dictation stopped: the microphone went away.")
            return
        }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in self?.take(buffer) }
        do {
            try engine.start()
            VoiceLog.note("apple dictation: microphone back at \(Int(format.sampleRate)) Hz x\(format.channelCount)")
            if moved, let input = AVAudioSession.sharedInstance().currentRoute.inputs.first { onMoved?(input.portName) }
        } catch {
            VoiceLog.note("apple dictation: microphone didn't come back: \(error)")
            onLost?("Dictation stopped: the microphone didn't come back.")
        }
    }

    private func take(_ buffer: AVAudioPCMBuffer) {
        let level = Self.level(of: buffer)
        lock.lock()
        defer { lock.unlock() }
        currentLevel = level
        guard running else { return }
        if let sink { return sink(buffer) }
        // Until the recognizer is ready: a copy, since the engine reuses its buffers. Twenty seconds at most.
        guard heldFrames < buffer.format.sampleRate * 20, let copy = Self.copy(buffer) else { return }
        held.append(copy)
        heldFrames += Double(buffer.frameLength)
    }

    static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        return Double((samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count)).squareRoot())
    }

    static func copy(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength),
              let from = buffer.floatChannelData, let to = copy.floatChannelData else { return nil }
        copy.frameLength = buffer.frameLength
        for channel in 0..<Int(buffer.format.channelCount) {
            to[channel].update(from: from[channel], count: Int(buffer.frameLength))
        }
        return copy
    }
}

/// One dictation's recognizer.
protocol DictationRun: AnyObject, Sendable {
    /// The microphone has stopped: write out what was heard, and return once that's done.
    func finish() async
    func cancel()
    /// The whole recording, written out again in one go. Nil when it can't be.
    func recheck() async -> String?
}

// MARK: - iOS 26: SpeechAnalyzer

@available(iOS 26, macCatalyst 26, *)
private final class AnalyzerRun: DictationRun, @unchecked Sendable {
    private let analyzer: SpeechAnalyzer
    private let feeder: AudioFeeder
    private let reader: Task<Void, Never>
    private let locale: Locale?
    private let vocabulary: [String]

    private init(analyzer: SpeechAnalyzer, feeder: AudioFeeder, reader: Task<Void, Never>, locale: Locale?, vocabulary: [String]) {
        self.analyzer = analyzer
        self.feeder = feeder
        self.reader = reader
        self.locale = locale
        self.vocabulary = vocabulary
    }

    /// Nil when this language isn't handled, so the caller uses the older recognizer.
    static func start(mic: MicCapture, vocabulary: [String], onText: @escaping @Sendable (String) -> Void,
                      onError: @escaping @Sendable (String) -> Void) async throws -> AnalyzerRun? {
        guard let micFormat = mic.format else { throw DictationError.noMicrophone }
        let module: any SpeechModule
        var locale: Locale?
        if SpeechTranscriber.isAvailable, let found = await SpeechTranscriber.supportedLocale(equivalentTo: .current) {
            module = SpeechTranscriber(locale: found, preset: .progressiveTranscription)
            locale = found
        } else if let found = await DictationTranscriber.supportedLocale(equivalentTo: .current) {
            module = DictationTranscriber(locale: found, preset: .progressiveLongDictation)
        } else {
            return nil
        }
        // The language model downloads once, the first time. It's quick, and skipped once installed.
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            VoiceLog.note("apple dictation: downloading the language model")
            try await install.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module], considering: micFormat),
              let feeder = AudioFeeder(to: format) else { return nil }
        let analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.prepareToAnalyze(in: format)
        if let context = Self.context(vocabulary) { try? await analyzer.setContext(context) }
        try await analyzer.start(inputSequence: feeder.stream)
        let reader = Task {
            do {
                try await readResults(of: module, onText: onText)
            } catch is CancellationError {
            } catch {
                VoiceLog.note("apple dictation: the recognizer failed: \(error)")
                onError("Dictation stopped: speech recognition gave out.")
            }
        }
        mic.deliver { feeder.feed($0) }
        return AnalyzerRun(analyzer: analyzer, feeder: feeder, reader: reader, locale: locale, vocabulary: vocabulary)
    }

    static func context(_ vocabulary: [String]) -> AnalysisContext? {
        let words = Array(Set(vocabulary.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })).prefix(100)
        guard !words.isEmpty else { return nil }
        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(words)
        return context
    }

    func finish() async {
        feeder.finish()
        let analyzer = analyzer, reader = reader
        let done = await within(4) {
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            await reader.value
        }
        if !done {
            VoiceLog.note("apple dictation: the last words took too long, stopped waiting")
            reader.cancel()
            await analyzer.cancelAndFinishNow()
        }
    }

    func cancel() {
        feeder.finish()
        reader.cancel()
        let analyzer = analyzer
        Task { await analyzer.cancelAndFinishNow() }
    }

    func recheck() async -> String? {
        guard let locale, let buffers = feeder.recording() else { return nil }
        let inputs = buffers.map { AnalyzerInput(buffer: $0) }
        let format = feeder.output
        let vocabulary = vocabulary
        let box = ResultBox()
        _ = await within(8) {
            do {
                let module = SpeechTranscriber(locale: locale, preset: .transcription)
                let analyzer = SpeechAnalyzer(modules: [module])
                try await analyzer.prepareToAnalyze(in: format)
                if let context = Self.context(vocabulary) { try? await analyzer.setContext(context) }
                let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
                for item in inputs { input.yield(item) }
                input.finish()
                let reader = Task {
                    var text = ""
                    for try await result in module.results where result.isFinal { text += String(result.text.characters) }
                    return text
                }
                try await analyzer.start(inputSequence: stream)
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                box.text = tidy(try await reader.value)
            } catch {
                VoiceLog.note("apple dictation: couldn't write it out again: \(error)")
            }
        }
        return box.text
    }

    private final class ResultBox: @unchecked Sendable { var text: String? }
}

/// Finished phrases stay put and the phrase still being heard is added after them, so nothing said
/// earlier is ever dropped, however long the pauses.
@available(iOS 26, macCatalyst 26, *)
private func readResults(of module: any SpeechModule, onText: @escaping @Sendable (String) -> Void) async throws {
    var finished = ""
    func handle(_ text: AttributedString, isFinal: Bool) {
        let piece = String(text.characters)
        if isFinal {
            finished += piece
            onText(tidy(finished))
        } else {
            onText(tidy(finished + piece))
        }
    }
    if let transcriber = module as? SpeechTranscriber {
        for try await result in transcriber.results { handle(result.text, isFinal: result.isFinal) }
    } else if let transcriber = module as? DictationTranscriber {
        for try await result in transcriber.results { handle(result.text, isFinal: result.isFinal) }
    }
}

private func tidy(_ text: String) -> String {
    text.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
}

/// Converts microphone buffers to the analyzer's format on the audio thread and hands them over, keeping up to
/// two minutes of them for writing the whole recording out again. The microphone's format can change when the
/// sound moves, and the converter follows it.
@available(iOS 26, macCatalyst 26, *)
private final class AudioFeeder: @unchecked Sendable {
    let stream: AsyncStream<AnalyzerInput>
    let output: AVAudioFormat
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private var converter: AVAudioConverter?
    private let lock = NSLock()
    private var kept: [AVAudioPCMBuffer] = []
    private var keptFrames = 0.0
    private var overflowed = false
    private static let keepSeconds = 120.0

    init?(to output: AVAudioFormat) {
        self.output = output
        (stream, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    func feed(_ buffer: AVAudioPCMBuffer) {
        if converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: output) }
        guard let converter else { return }
        let ratio = output.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
        let given = Flag()
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if given.value {
                status.pointee = .noDataNow
                return nil
            }
            given.value = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, converted.frameLength > 0 else { return }
        continuation.yield(AnalyzerInput(buffer: converted))
        lock.withLock {
            guard !overflowed else { return }
            kept.append(converted)
            keptFrames += Double(converted.frameLength)
            if keptFrames > output.sampleRate * Self.keepSeconds {
                overflowed = true
                kept = []
            }
        }
    }

    /// The whole recording, or nil when it ran past two minutes.
    func recording() -> [AVAudioPCMBuffer]? {
        lock.withLock { overflowed || kept.isEmpty ? nil : kept }
    }

    func finish() { continuation.finish() }

    private final class Flag: @unchecked Sendable { var value = false }
}

// MARK: - Before iOS 26: SFSpeechRecognizer

private final class LegacyRun: DictationRun, @unchecked Sendable {
    private let request: SFSpeechAudioBufferRecognitionRequest
    private var task: SFSpeechRecognitionTask?
    private let ended = Ended()

    private init(request: SFSpeechAudioBufferRecognitionRequest) {
        self.request = request
    }

    static func start(mic: MicCapture, onText: @escaping @Sendable (String) -> Void) throws -> LegacyRun {
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else { throw DictationError.unavailable }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.addsPunctuation = true
        let run = LegacyRun(request: request)
        let keeper = LegacyTranscript()
        let ended = run.ended
        run.task = recognizer.recognitionTask(with: request) { result, error in
            if let result { onText(keeper.update(result.bestTranscription.formattedString, isFinal: result.isFinal)) }
            if result?.isFinal == true || error != nil { ended.mark() }
        }
        mic.deliver { request.append($0) }
        return run
    }

    func finish() async {
        request.endAudio()
        let ended = ended
        if !(await within(3) { await ended.wait() }) { task?.cancel() }
    }

    func cancel() {
        request.endAudio()
        task?.cancel()
    }

    func recheck() async -> String? { nil }

    private final class Ended: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func mark() {
            let resume = lock.withLock {
                done = true
                defer { waiting = [] }
                return waiting
            }
            for continuation in resume { continuation.resume() }
        }

        func wait() async {
            await withCheckedContinuation { continuation in
                let now = lock.withLock {
                    if done { return true }
                    waiting.append(continuation)
                    return false
                }
                if now { continuation.resume() }
            }
        }
    }
}

/// On-device recognition starts its text over after a pause, which used to wipe out what you'd
/// already said. This keeps the earlier part and adds the new part after it.
final class LegacyTranscript: @unchecked Sendable {
    private var kept = ""
    private var current = ""

    func update(_ text: String, isFinal: Bool) -> String {
        if Self.startedOver(from: current, to: text) { kept = join(kept, current) }
        current = text
        let whole = join(kept, current)
        if isFinal {
            kept = whole
            current = ""
        }
        return whole
    }

    /// True when the new text isn't a revision of the old one but a fresh start: it's shorter, and it
    /// doesn't begin with the old text's first word.
    static func startedOver(from old: String, to new: String) -> Bool {
        guard !old.isEmpty, !new.isEmpty, new.count < old.count else { return false }
        let firstWord = { (s: String) in s.split(separator: " ").first.map { $0.lowercased() } ?? "" }
        return firstWord(old) != firstWord(new)
    }

    private func join(_ a: String, _ b: String) -> String {
        a.isEmpty ? b : b.isEmpty ? a : a + " " + b
    }
}

/// Puts dictated words after the text already in the composer, and keeps anything you type while
/// dictating: the next words go after your edit instead of replacing it.
struct DictationDraft {
    private var base = ""
    private var skip = 0
    private var shown = ""
    private var heard = ""

    init(base: String = "") {
        self.base = base
        shown = base
    }

    mutating func apply(_ transcript: String, to draft: String) -> String {
        if draft != shown {
            base = draft
            skip = heard.count
        }
        heard = transcript
        let spoken = String(transcript.dropFirst(min(skip, transcript.count))).trimmingCharacters(in: .whitespaces)
        let gap = base.isEmpty || spoken.isEmpty || base.last?.isWhitespace == true ? "" : " "
        shown = base + gap + spoken
        return shown
    }

    /// Nothing has been typed since dictation started, so the dictated words can be replaced as a whole.
    func canRevise(_ draft: String) -> Bool { draft == shown && skip == 0 }

    /// The dictated words, as they stand in the composer.
    var dictated: String { heard }

    /// The start of the words, when this dictation goes on from one that was still being tidied. Both are then
    /// one piece of dictation, tidied together.
    private(set) var carried = ""

    /// This dictation gone on with, or nil when something was typed since.
    func continued(in draft: String) -> DictationDraft? {
        guard canRevise(draft), !heard.isEmpty else { return nil }
        var next = self
        next.carried = heard
        return next
    }

    /// `transcript` after the words carried over from the dictation before it.
    func whole(_ transcript: String) -> String {
        carried.isEmpty ? transcript : transcript.isEmpty ? carried : carried + " " + transcript
    }

    /// The dictated words replaced by a second look at them, or nil when something was typed since, which is
    /// never undone.
    mutating func revise(_ transcript: String, in draft: String) -> String? {
        guard canRevise(draft) else { return nil }
        return apply(transcript, to: draft)
    }
}
