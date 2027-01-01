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
        case .mac: "Sent to your \(Host.name), for the speech-to-text Hermes is set up with, which may be online"
        case .whisper: "The sound stays on this \(Device.name), written out by a Whisper model you download"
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
    /// The same for a stretch still being said, which is only for show: it may give up sooner, and nothing is lost.
    func glance(_ wav: Data) async throws -> String
    /// The longest sound it hears in one go, in seconds, for writing several stretches out again together.
    var window: Double { get }
    /// Quick enough, and near enough, to write out the stretch being said about once a second.
    var writesAsYouSpeak: Bool { get }
}

extension StretchTranscriber {
    var window: Double { 28 }
    var writesAsYouSpeak: Bool { false }
    func glance(_ wav: Data) async throws -> String { try await transcribe(wav) }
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
/// transcript. Nothing is read over while listening: the transcriber does one thing at a time, so a second look in
/// a pause held up the words said after it. `reread()` does that once listening is over. Stopping writes out what was being said too. If a stretch
/// can't be written out, dictation stops and says why, and what was already written stays: it never switches to
/// another engine.
@MainActor
@Observable
final class StretchDictation {
    private(set) var isListening = false
    /// Stretches heard and not yet written out.
    private(set) var pending = 0
    private(set) var transcript = ""
    var errorText: String?

    /// One stretch, or several written out again together, and where it is in the recording.
    struct Piece: Equatable, Sendable {
        var range: Range<Int>
        var text: String
    }

    @ObservationIgnored private var listener: CallListener?
    /// The whole recording, kept after Stop for reading it over.
    @ObservationIgnored private var recording: (@Sendable (Range<Int>) -> Data?)?
    @ObservationIgnored private var transcriber: (any StretchTranscriber)?
    @ObservationIgnored private var onText: ((String) -> Void)?
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private(set) var pieces: [Piece] = []
    /// Bumped on every start and on a failure, so stretches from an old session are dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isStarting = false
    /// Replaced in tests, which can't answer the system's question.
    @ObservationIgnored var askPermission: () async -> Bool = { await AVAudioApplication.requestRecordPermission() }
    /// The stretch being said, as last written out, shown after the finished pieces until its own piece lands.
    @ObservationIgnored private(set) var saying = ""
    @ObservationIgnored private var liveWatch: Task<Void, Never>?
    /// Stretches up to this sample are finished, so a late look at one of them is dropped.
    @ObservationIgnored private var finishedUpTo = 0
    /// How many times the stretch being said was written out this session, and the seconds that took.
    @ObservationIgnored private(set) var live = (passes: 0, busy: 0.0)

    /// Words as you speak, for the engines that can: the stretch in progress is written out about once a second.
    static let liveKey = "dictationLive"
    /// The least sound worth writing out, and the least new sound before doing it again, in samples.
    nonisolated static let liveLeast = 16_000 * 12 / 10, liveStep = 16_000 * 8 / 10
    /// Each look hears the whole stretch again, so looks spread out as it grows.
    nonisolated static func liveStep(at length: Int) -> Int { max(liveStep, length / 10) }

    var isBusy: Bool { isListening || pending > 0 }
    /// How loud the microphone is, 0 to about 0.3, for the waveform.
    var level: Double { listener?.level ?? 0 }

    /// The call's pause finder, cut a little sooner: Whisper hears 30 seconds at a time, and a stretch also carries
    /// the moment before speech and the rest of one cut for length.
    nonisolated static func detector() -> UtteranceDetector {
        var detector = UtteranceDetector()
        detector.maxLength = 25
        // Short answers such as "yes" are words in dictation. The quiet before and after is kept around them.
        detector.minSpeech = 0.2
        // Dictating is quieter than a call: the phone is further away and people speak softly. Measured on an
        // iPhone in a quiet room, the room was 0.0003 to 0.002 and soft speech peaked at 0.006 to 0.012. Peaks
        // aren't words, though: most of a sentence is far below its loudest moment, and a bar at 0.004 threw away
        // a fifth to a half of the words. So the bar sits just over a quiet room, and a louder room raises it.
        detector.startFloor = 0.0016
        detector.stayFloor = 0.0011
        detector.noiseFloor = 0.0005
        detector.learnsFromDips = true
        return detector
    }

    func start(with transcriber: any StretchTranscriber, onText: @escaping (String) -> Void) async {
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        cancel()
        errorText = nil
        // Only the microphone: the words are written out by the Mac or by Whisper, not by Apple.
        VoiceLog.note("dictation: starting with \(type(of: transcriber))")
        // The question can sit there while the chat is left, which cancels this one: the microphone stays off.
        let asked = generation
        let allowed = await askPermission()
        guard asked == generation else { return }
        guard allowed else {
            VoiceLog.note("dictation: no microphone permission")
            errorText = "Allow the microphone for Hermit in Settings."
            return
        }
        let session = attach(transcriber, onText: onText)
        Task { await transcriber.prepare() }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
            let listener = CallListener(detector: Self.detector(), keepsListening: true, keepsWholeSession: true)
            listener.onStretch = { [weak self] wav, range in
                Task { @MainActor in self?.heard(wav, range: range, session: session) }
            }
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
            var asYouSpeak = transcriber.writesAsYouSpeak
            #if DEBUG
            // HERMES_DICTATION_LIVE: any engine writes as you speak, to try it where Whisper has no model.
            if ProcessInfo.processInfo.environment["HERMES_DICTATION_LIVE"] != nil { asYouSpeak = true }
            #endif
            if asYouSpeak, UserDefaults.standard.object(forKey: Self.liveKey) as? Bool ?? true {
                watchLive(listener, session: session)
            }
        } catch {
            VoiceLog.note("dictation: didn't start: \(error)")
            errorText = AppStore.friendly(error)
            cancel()
        }
    }

    /// A new session for this transcriber, with nothing heard yet. Tests feed it stretches without a microphone.
    @discardableResult
    func attach(_ transcriber: any StretchTranscriber, onText: @escaping (String) -> Void,
                recording: (@Sendable (Range<Int>) -> Data?)? = nil) -> Int {
        generation += 1
        self.transcriber = transcriber
        self.onText = onText
        self.recording = recording
        pieces = []
        transcript = ""
        saying = ""
        finishedUpTo = 0
        live = (0, 0)
        return generation
    }

    /// Waits until every stretch heard so far is written out.
    func settle() async {
        while let queue {
            await queue.value
            if queue == self.queue { break }
        }
    }

    /// Stops listening. What was being said is still written out, and so is anything waiting.
    func stop() {
        guard isListening, let listener else { return }
        isListening = false
        self.listener = nil
        liveWatch?.cancel()
        if live.passes > 0 {
            VoiceLog.note("dictation: wrote as you spoke \(live.passes) times, busy \(String(format: "%.1f", live.busy)) s")
        }
        let last = listener.finishStretch()
        VoiceLog.note("dictation: stopped, with \(last?.0.count ?? 0) bytes still being said and \(pending) waiting")
        releaseAudio()
        // Nothing is being said any more, so a look still on its way back has nothing to show.
        finishedUpTo = .max
        if let last {
            heard(last.0, range: last.1, session: generation)
        } else if !saying.isEmpty {
            // What was shown as it was said turned out to be no stretch at all.
            saying = ""
            publish()
        }
    }

    /// Stops and drops anything not yet written out.
    func cancel() {
        generation += 1
        liveWatch?.cancel()
        listener?.stop()
        listener = nil
        recording = nil
        if isListening { releaseAudio() }
        isListening = false
    }

    func heard(_ wav: Data, range: Range<Int> = 0..<0, session: Int) {
        VoiceLog.note("dictation: a stretch of \(wav.count) bytes, \(session == generation ? "kept" : "from an old session, dropped")")
        guard session == generation else { return }
        pending += 1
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
            // The finished stretch takes the place of what was shown while it was being said.
            finishedUpTo = max(finishedUpTo, range.upperBound)
            saying = ""
            publish()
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
        let joined = whole(pieces)
        guard joined != transcript else { return }
        transcript = joined
        onText?(joined)
    }

    /// The pieces, and after them the stretch still being said.
    private func whole(_ pieces: [Piece]) -> String {
        (pieces.map(\.text) + (saying.isEmpty ? [] : [saying])).joined(separator: " ")
    }

    /// While someone is mid-sentence and nothing finished is waiting, writes out what they've said so far, then
    /// again once there's more of it. Each look waits for the one before, so a slow phone does fewer.
    private func watchLive(_ listener: CallListener, session: Int) {
        liveWatch?.cancel()
        liveWatch = Task { [weak self] in
            var last: (start: Int, end: Int, settled: Bool)?
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                guard let self, !Task.isCancelled, session == self.generation, self.isListening else { return }
                guard self.pending == 0, let now = listener.stretchSoFar(),
                      now.range.count >= Self.liveLeast else { continue }
                // Nothing new since the last look, unless the speaker has since stopped and the last word is whole.
                if let last, last.start == now.range.lowerBound {
                    let more = now.range.upperBound - last.end
                    guard more >= Self.liveStep(at: now.range.count) || (now.settled && !last.settled && more > 0) else { continue }
                }
                last = (now.range.lowerBound, now.range.upperBound, now.settled)
                await self.look(now.wav, range: now.range, settled: now.settled, session: session)
            }
        }
    }

    /// One look at the stretch being said. The last word of someone still talking is usually cut short and
    /// misheard, so it waits for the next look.
    func look(_ wav: Data, range: Range<Int>, settled: Bool, session: Int) async {
        guard session == generation, let transcriber else { return }
        let asked = Date.now
        guard let text = try? await transcriber.glance(wav) else { return }
        let took = Date.now.timeIntervalSince(asked)
        live.passes += 1
        live.busy += took
        VoiceLog.note("dictation: \(String(format: "%.1f", Double(range.count) / 16_000)) s so far written out in \(String(format: "%.2f", took)) s")
        // Its stretch finished meanwhile, or a new session began: the finished words are already there.
        guard session == generation, range.lowerBound >= finishedUpTo, pending == 0 else { return }
        var clean = DictationPieces.clean(text)
        if !settled, let space = clean.lastIndex(of: " ") { clean = String(clean[..<space]) } else if !settled { clean = "" }
        // Fewer words than a moment ago is the model wavering on half a word, not the speaker taking words back.
        guard clean.count >= saying.count || !saying.hasPrefix(clean) else { return }
        saying = clean
        publish()
    }

    /// The finished stretches read again in longer pieces of sound, for once listening is over. Nil when there's
    /// nothing to gain: a single stretch was already heard whole.
    func reread() -> Reread? {
        guard let transcriber, let recording else { return nil }
        let session = generation
        let job = Reread(pieces: pieces, transcriber: transcriber, recording: recording,
                         isWanted: { [weak self] in self?.generation == session })
        return job.groups.contains { $0.count > 1 } ? job : nil
    }

    private func releaseAudio() {
        // A call has the audio session to itself; dictation never runs during one, but it mustn't end the call's.
        guard !CallSession.shared.isActive else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Stretches read again as longer pieces of sound, so a sentence is heard as a whole rather than in parts, including
/// anything between them too short to be kept alone. It stands on its own, so a sent message can carry it.
struct Reread: Sendable {
    let pieces: [StretchDictation.Piece]
    let transcriber: any StretchTranscriber
    let recording: @Sendable (Range<Int>) -> Data?
    /// False once a newer dictation needs the transcriber.
    let isWanted: @MainActor @Sendable () -> Bool

    /// The stretches in order, in groups that each fit in one hearing.
    var groups: [[StretchDictation.Piece]] {
        let limit = Int(transcriber.window * 16_000)
        return pieces.reduce(into: []) { groups, piece in
            if let first = groups.last?.first, piece.range.upperBound - first.range.lowerBound <= limit {
                groups[groups.count - 1].append(piece)
            } else {
                groups.append([piece])
            }
        }
    }

    /// The whole text. A group keeps its first version when the second doesn't read like the same words, since a
    /// model given odd sound can make up a sentence, or when it can't be had.
    func text() async -> String {
        var parts: [String] = []
        for group in groups {
            let before = group.map(\.text).joined(separator: " ")
            parts.append(await again(group, before: before) ?? before)
        }
        return parts.joined(separator: " ")
    }

    private func again(_ group: [StretchDictation.Piece], before: String) async -> String? {
        guard group.count > 1, let first = group.first, let last = group.last, !Task.isCancelled, await isWanted(),
              let wav = recording(first.range.lowerBound..<last.range.upperBound) else { return nil }
        let asked = Date.now
        guard let text = try? await transcriber.transcribe(wav) else { return nil }
        let again = DictationPieces.clean(text)
        let kept = DictationRevision.isFaithful(again, to: before)
        VoiceLog.note("dictation: \(group.count) stretches written out again in \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s, \(again == before ? "same" : kept ? "changed" : "set aside as too different")")
        return kept ? again : nil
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
    /// A look takes the Mac well under a tenth of the time between two of them.
    var writesAsYouSpeak: Bool { true }

    func glance(_ wav: Data) async throws -> String { try await api.dictate(audio: wav, stillTalking: true) }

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
