import AVFoundation
import Foundation
import Observation

/// Which engine the Dictate button uses. Apple's is the default and shows words as they're spoken. The other two
/// hear whole stretches: this device records, finds each pause, and the stretch before it is written out.
enum DictationEngine: String, CaseIterable, Identifiable, Sendable {
    case apple, mac, whisper

    static let key = "dictationEngine"
    var id: String { rawValue }

    static var chosen: DictationEngine {
        UserDefaults.standard.string(forKey: key).flatMap(DictationEngine.init) ?? .apple
    }

    @MainActor var title: String {
        switch self {
        case .apple: "Apple"
        case .mac: "Your \(Host.name)"
        case .whisper: "Whisper on this \(Device.name)"
        }
    }

    /// For a Settings row's value.
    @MainActor var shortTitle: String {
        switch self {
        case .apple: "Apple"
        case .mac: Host.name.capitalized
        case .whisper: "Whisper"
        }
    }

    /// Where the audio goes, said plainly.
    @MainActor var detail: String {
        switch self {
        case .apple: "Apple's speech recognition, with words appearing as you speak"
        case .mac: "Sent to your \(Host.name), where Hermes's speech-to-text writes it out"
        case .whisper: "Stays on this \(Device.name), written out by a Whisper model you download"
        }
    }

    /// Hears whole stretches, so the composer says when it's listening and when it's writing one out.
    var hearsStretches: Bool { self != .apple }
}

/// Writes out one finished stretch of speech, given as 16 kHz mono WAV.
protocol StretchTranscriber: Sendable {
    /// Gets ready while the person starts talking, such as loading a model or waking the Mac's hearing.
    func prepare() async
    func transcribe(_ wav: Data) async throws -> String
    /// The longest sound it hears in one go, in seconds, for writing several stretches out again together.
    var window: Double { get }
}

extension StretchTranscriber {
    var window: Double { 28 }
}

/// A reason dictation stopped, written for the person.
struct DictationFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// The pieces written out so far, joined into one transcript. Whisper marks what isn't speech, such as
/// [BLANK_AUDIO] or (wind blowing), and that never reaches the composer.
struct DictationPieces {
    private(set) var text = ""

    mutating func add(_ piece: String) {
        let clean = Self.clean(piece)
        guard !clean.isEmpty else { return }
        text = text.isEmpty ? clean : text + " " + clean
    }

    static func clean(_ piece: String) -> String {
        var text = piece.replacing(/\[[^\]]*\]|<\|[^|]*\|>|♪/, with: "")
        text = text.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
        // A piece that is nothing but a note in parentheses is a sound, not words.
        if text.wholeMatch(of: /\([^)]*\)/) != nil { return "" }
        return text
    }
}

/// Dictation that hears whole stretches. This device records the whole session and finds each pause with the call's
/// own listener; each stretch is written out by a transcriber, one at a time and in order, and added to the
/// transcript. At a longer pause, and at Stop, the last stretches are written out again as one piece of sound, so
/// a sentence is heard as a whole rather than in parts. Stopping writes out what was being said too. If a stretch
/// can't be written out, dictation stops and says why, and what was already written stays: it never switches to
/// another engine.
@MainActor
@Observable
final class StretchDictation {
    private(set) var isListening = false
    /// Stretches heard and not yet written out.
    private(set) var pending = 0
    /// Writing the last stretches out again as one.
    private(set) var isRechecking = false
    private(set) var transcript = ""
    var errorText: String?

    /// One stretch, or several written out again together, and where it is in the recording.
    struct Piece: Equatable {
        var range: Range<Int>
        var text: String
    }

    @ObservationIgnored private var listener: CallListener?
    /// The whole recording, kept after Stop for the last second pass.
    @ObservationIgnored private var recording: ((Range<Int>) -> Data?)?
    @ObservationIgnored private var transcriber: (any StretchTranscriber)?
    @ObservationIgnored private var onText: ((String) -> Void)?
    @ObservationIgnored private var onRevise: ((String) -> Bool)?
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var pauseWatch: Task<Void, Never>?
    @ObservationIgnored private(set) var pieces: [Piece] = []
    /// The span last written out again, so the same one isn't done twice.
    @ObservationIgnored private var lastPass: Range<Int>?
    /// Bumped on every start and on a failure, so stretches from an old session are dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isStarting = false

    var isBusy: Bool { isListening || pending > 0 || isRechecking }
    /// How loud the microphone is, 0 to about 0.3, for the waveform.
    var level: Double { listener?.level ?? 0 }

    /// How long a pause has to be before the last stretches are written out again together.
    static let pauseForPass: Duration = .milliseconds(1_400)

    /// The call's pause finder, cut a little sooner: Whisper hears 30 seconds at a time, and a stretch also carries
    /// the moment before speech and the rest of one cut for length.
    nonisolated static func detector() -> UtteranceDetector {
        var detector = UtteranceDetector()
        detector.maxLength = 25
        // Short answers such as "yes" are words in dictation. The quiet before and after is kept around them.
        detector.minSpeech = 0.2
        // Dictating is quieter than a call: the phone is further away and people speak softly. Measured on an
        // iPhone in a quiet room, the room was 0.0003 to 0.002 and soft speech peaked at 0.006 to 0.012, under
        // a call's bar of 0.008, so nothing was ever written out. The room's own level still raises the bar.
        detector.startFloor = 0.004
        detector.stayFloor = 0.003
        return detector
    }

    func start(with transcriber: any StretchTranscriber, onText: @escaping (String) -> Void,
               onRevise: @escaping (String) -> Bool = { _ in false }) async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        cancel()
        errorText = nil
        // Only the microphone: the words are written out by the Mac or by Whisper, not by Apple.
        VoiceLog.note("dictation: starting with \(type(of: transcriber))")
        guard await AVAudioApplication.requestRecordPermission() else {
            VoiceLog.note("dictation: no microphone permission")
            errorText = "Allow the microphone for Hermit in Settings."
            return
        }
        let session = attach(transcriber, onText: onText, onRevise: onRevise)
        Task { await transcriber.prepare() }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let listener = CallListener(detector: Self.detector(), keepsListening: true, keepsWholeSession: true)
            listener.onStretch = { [weak self] wav, range in
                Task { @MainActor in self?.heard(wav, range: range, session: session) }
            }
            listener.onSpeechStarted = { [weak self] _ in Task { @MainActor in self?.pauseWatch?.cancel() } }
            #if DEBUG
            if let file = ProcessInfo.processInfo.environment["HERMES_DICTATION_FILE"] {
                try listener.play(URL(filePath: file))
            } else {
                try listener.start()
            }
            #else
            try listener.start()
            #endif
            listener.resume()
            guard session == generation else { return listener.stop() }
            self.listener = listener
            recording = listener.audio
            isListening = true
        } catch {
            VoiceLog.note("dictation: didn't start: \(error)")
            errorText = AppStore.friendly(error)
            cancel()
        }
    }

    /// A new session for this transcriber, with nothing heard yet. Tests feed it stretches without a microphone.
    @discardableResult
    func attach(_ transcriber: any StretchTranscriber, onText: @escaping (String) -> Void,
                onRevise: @escaping (String) -> Bool = { _ in false },
                recording: ((Range<Int>) -> Data?)? = nil) -> Int {
        generation += 1
        self.transcriber = transcriber
        self.onText = onText
        self.onRevise = onRevise
        self.recording = recording
        pieces = []
        lastPass = nil
        transcript = ""
        return generation
    }

    /// Waits until every stretch heard so far is written out, and any second pass has finished.
    func settle() async {
        while let queue {
            await queue.value
            if queue == self.queue { break }
        }
    }

    /// Stops listening. What was being said is still written out, and so is anything waiting, and then the
    /// last stretches are written out again together.
    func stop() {
        guard isListening, let listener else { return }
        isListening = false
        self.listener = nil
        pauseWatch?.cancel()
        let last = listener.finishStretch()
        VoiceLog.note("dictation: stopped, with \(last?.0.count ?? 0) bytes still being said and \(pending) waiting")
        releaseAudio()
        if let last { heard(last.0, range: last.1, session: generation) }
        enqueue(session: generation) { [weak self] in await self?.recheck(session: $0) }
    }

    /// Stops and drops anything not yet written out.
    func cancel() {
        generation += 1
        pauseWatch?.cancel()
        listener?.stop()
        listener = nil
        recording = nil
        if isListening { releaseAudio() }
        isListening = false
        isRechecking = false
    }

    func heard(_ wav: Data, range: Range<Int> = 0..<0, session: Int) {
        VoiceLog.note("dictation: a stretch of \(wav.count) bytes, \(session == generation ? "kept" : "from an old session, dropped")")
        guard session == generation else { return }
        pending += 1
        pauseWatch?.cancel()
        enqueue(session: session) { [weak self] in await self?.write(wav, range: range, session: $0) }
    }

    private func enqueue(session: Int, _ job: @escaping @MainActor (Int) async -> Void) {
        let previous = queue
        queue = Task {
            await previous?.value
            await job(session)
        }
    }

    private func write(_ wav: Data, range: Range<Int>, session: Int) async {
        defer { pending = max(0, pending - 1) }
        guard session == generation, let transcriber else { return }
        let asked = Date.now
        do {
            let text = try await transcriber.transcribe(wav)
            VoiceLog.note("dictation: written out in \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s, \(text.count) chars")
            guard session == generation else { return }
            let clean = DictationPieces.clean(text)
            if !clean.isEmpty { pieces.append(Piece(range: range, text: clean)) }
            publish()
            watchForPause(session: session)
        } catch {
            VoiceLog.note("dictation: couldn't be written out after \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s: \(error)")
            guard session == generation, !(error is CancellationError) else { return }
            let reason = (error as? DictationFailure)?.message ?? AppStore.friendly(error)
            errorText = transcript.isEmpty ? reason : reason + " What was written out is kept."
            // The rest would fail the same way, and listening on would lose what's said.
            cancel()
        }
    }

    private func publish() {
        let joined = pieces.map(\.text).joined(separator: " ")
        guard joined != transcript else { return }
        transcript = joined
        onText?(joined)
    }

    /// After a stretch, once nothing more is said for a moment, the last few are written out again together.
    private func watchForPause(session: Int) {
        pauseWatch?.cancel()
        guard isListening else { return }
        pauseWatch = Task { [weak self] in
            try? await Task.sleep(for: Self.pauseForPass)
            guard !Task.isCancelled, let self, self.isListening, self.pending == 0,
                  !(self.listener?.isHearing ?? false) else { return }
            self.enqueue(session: session) { [weak self] in await self?.recheck(session: $0) }
        }
    }

    /// The last stretches that fit in one hearing, written out again as one piece of sound, including anything
    /// between them too short to be kept alone. Taken only when it reads like the same words, since a model given
    /// odd sound can make up a sentence.
    func recheck(session: Int) async {
        guard session == generation, let transcriber, let recording else { return }
        let limit = Int(transcriber.window * 16_000)
        let group = pieces.indices.reversed().prefix { pieces[$0].range.lowerBound >= (pieces.last?.range.upperBound ?? 0) - limit }
            .reversed().map { $0 }
        guard group.count >= 2, let first = group.first, let last = group.last else { return }
        let span = pieces[first].range.lowerBound..<pieces[last].range.upperBound
        guard span != lastPass, let wav = recording(span) else { return }
        lastPass = span
        isRechecking = true
        defer { isRechecking = false }
        let asked = Date.now
        let before = group.map { pieces[$0].text }.joined(separator: " ")
        guard let text = try? await transcriber.transcribe(wav), session == generation else { return }
        let again = DictationPieces.clean(text)
        let kept = DictationRevision.isFaithful(again, to: before)
        VoiceLog.note("dictation: \(group.count) stretches written out again in \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s, \(again == before ? "same" : kept ? "changed" : "set aside as too different")")
        guard kept, again != before else { return }
        // The queue holds later stretches until this is done, so the pieces are as they were.
        var revised = pieces
        revised.replaceSubrange(first...last, with: [Piece(range: span, text: again)])
        let whole = revised.map(\.text).joined(separator: " ")
        // Only when the words in the box are still just what was dictated: a typed edit is never undone.
        guard onRevise?(whole) == true else { return }
        pieces = revised
        transcript = whole
    }

    private func releaseAudio() {
        // A call has the audio session to itself; dictation never runs during one, but it mustn't end the call's.
        guard !CallSession.shared.isActive else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Whether a second look at what was said is still the same words, given another way. A rewrite that loses or
/// adds a good part of them is set aside: speech-to-text given odd sound, or a model asked to tidy, can make up
/// or leave out a sentence, and that's worse than a rougher transcript.
enum DictationRevision {
    static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    static func isFaithful(_ new: String, to old: String, keep share: Double = 0.6) -> Bool {
        let a = words(old), b = words(new)
        guard !b.isEmpty else { return false }
        guard !a.isEmpty else { return true }
        let ratio = Double(b.count) / Double(a.count)
        guard ratio >= 0.6, ratio <= 1.6 else { return false }
        return Double(commonCount(a, b)) / Double(max(a.count, b.count)) >= share
    }

    /// The longest run of words both share in order.
    static func commonCount(_ a: [String], _ b: [String]) -> Int {
        var row = [Int](repeating: 0, count: b.count + 1)
        for x in a {
            var diagonal = 0
            for (j, y) in b.enumerated() {
                let above = row[j + 1]
                row[j + 1] = x == y ? diagonal + 1 : max(row[j + 1], row[j])
                diagonal = above
            }
        }
        return row[b.count]
    }
}

/// Stretches written out by Hermes's own speech-to-text on the Mac, the same hearing a call there uses.
struct MacTranscriber: StretchTranscriber {
    let api: HermesAPI
    /// The Mac takes up to a minute at a time.
    var window: Double { 55 }

    func prepare() async {
        _ = try? await api.dictationStatus(check: true)
    }

    func transcribe(_ wav: Data) async throws -> String {
        do {
            return try await api.dictate(audio: wav)
        } catch is URLError {
            throw DictationFailure(message: "Can't reach your \(Host.name), so dictation stopped.")
        } catch let error as APIError where error.status == 404 {
            throw DictationFailure(message: "Your \(Host.name) needs the newer Hermit plugin to dictate there.")
        }
    }
}
