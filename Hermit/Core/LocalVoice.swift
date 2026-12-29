import AVFoundation
import Foundation

/// One answer from a local call's model: what it heard, what it says, and any work it hands to the bot.
struct CallReply: Sendable, Equatable {
    var heard: String?
    var say: String
    var delegate: String?
    /// Speech made elsewhere, ready to play. Nil means this device speaks `say` itself.
    var audio: Data?
    /// Seconds spent on each server stage, when the bridge reports them. No words or audio.
    var timing: [String: Double]?
}

/// The thinking half of a local call. The Mac's lives on the bridge; Apple's runs on this device.
@MainActor
protocol LocalCallBrain: AnyObject {
    /// For a brain that hears on this device: the caller's words as they talk.
    var transcript: LiveTranscript? { get }
    func start(_ setup: CallSetup) async throws
    /// A finished utterance, as 16 kHz mono WAV, with what this device made of it if it transcribes.
    func turn(audio: Data, heard: String) async throws -> CallReply
    /// Progress, a result or a cue, to be put into the model's own words.
    func update(_ text: String) async throws -> CallReply
    func end()
}

/// Speech-to-text on this device, fed from the call's microphone on the audio thread.
protocol LiveTranscript: AnyObject, Sendable {
    func feed(_ buffer: AVAudioPCMBuffer)
    /// What was said since the last `mark()`.
    var text: String { get }
    var secondsSinceChange: TimeInterval { get }
    func mark()
}

/// Decides where an utterance starts and ends from loudness, and, when this device transcribes, from words
/// arriving. Plain arithmetic, so it's tested without a microphone.
struct UtteranceDetector {
    enum Outcome: Equatable { case none, started, ended, dropped }

    /// Voice this long counts as speech starting.
    var startAfter = 0.12
    /// Quiet this long after speech ends the utterance.
    var endAfter = 0.8
    /// Less speech than this is a cough or a bump, not words.
    var minSpeech = 0.3
    var maxLength = 30.0
    /// The least that counts as speech starting, and how far above the room it must be.
    var startFloor = 0.008
    var startRatio = 2.5
    /// Off while the call's own voice plays, so what's left of it in the microphone isn't learned as the room.
    var learnsRoom = true
    private(set) var inSpeech = false
    /// The room, as far as it's known. Where it starts matters: it begins too high for a phone held at arm's
    /// length, so dictation starts it low and lets a louder room show itself.
    var noiseFloor = 0.004
    /// Learns a louder room from the quietest moment of the last three seconds, in speech or out of it. Without
    /// it, a bar low enough for soft speech never hears a pause in a room with a hum.
    var learnsFromDips = false
    private var recent: [(level: Double, seconds: Double)] = []
    private var loud = 0.0, quiet = 0.0, spoken = 0.0, length = 0.0

    /// How loud counts as speech starting. An iPhone's microphone is quiet when dictating: measured in a room,
    /// the room was about 0.005 and speech 0.01 to 0.03, far below what a call or a recording gives.
    var threshold: Double { max(startFloor, noiseFloor * startRatio) }
    /// Once speech has started, the quieter parts of words still count as speech, so a soft voice isn't cut
    /// into pieces too short to keep.
    var stayThreshold: Double { max(stayFloor, noiseFloor * 1.8) }
    /// The least that keeps speech going once it has started.
    var stayFloor = 0.005

    /// `needsText` is for a device transcriber: words must have arrived, and stopped changing, before it ends.
    mutating func feed(level: Double, seconds: Double, needsText: Bool = false, hasText: Bool = true,
                       secondsSinceText: Double = .infinity) -> Outcome {
        if learnsFromDips { learnFromDips(level: level, seconds: seconds) }
        let isLoud = level > (inSpeech ? stayThreshold : threshold)
        if !isLoud && !inSpeech && learnsRoom {
            // The room's own hum. It follows quiet down within a second and rises over half a minute, so a soft
            // voice that hasn't crossed the bar yet can't raise the bar out of its own reach, which it did.
            let pace = level < noiseFloor ? 1.0 : 30.0
            noiseFloor = min(0.05, noiseFloor + (level - noiseFloor) * (1 - exp(-seconds / pace)))
        }
        guard inSpeech else {
            loud = isLoud ? loud + seconds : 0
            guard loud >= startAfter else { return .none }
            inSpeech = true
            spoken = loud
            length = loud
            quiet = 0
            return .started
        }
        length += seconds
        if isLoud {
            spoken += seconds
            quiet = 0
        } else {
            quiet += seconds
        }
        let wordsSettled = !needsText || (hasText && secondsSinceText >= endAfter * 0.75)
        if length >= maxLength || (quiet >= endAfter && wordsSettled) || (needsText && !hasText && quiet >= endAfter * 3) {
            let enough = spoken >= minSpeech && (!needsText || hasText)
            reset()
            return enough ? .ended : .dropped
        }
        return .none
    }

    private mutating func learnFromDips(level: Double, seconds: Double) {
        recent.append((level, seconds))
        var held = recent.reduce(0) { $0 + $1.seconds }
        guard held >= 3 else { return }
        while let first = recent.first, held - first.seconds >= 3 {
            held -= first.seconds
            recent.removeFirst()
        }
        noiseFloor = min(0.05, max(noiseFloor, recent.map(\.level).min() ?? 0))
    }

    /// Ends whatever was being heard, as when dictation stops mid-sentence. True when it was enough to be words.
    mutating func finish() -> Bool {
        let enough = inSpeech && spoken >= minSpeech
        reset()
        return enough
    }

    mutating func reset() {
        inSpeech = false
        loud = 0
        quiet = 0
        spoken = 0
        length = 0
    }

    /// 16-bit mono PCM as a WAV file, which every speech-to-text takes.
    static func wav(_ samples: [Int16], rate: Int = 16_000) -> Data {
        let body = samples.withUnsafeBytes { Data($0) }
        var wav = Data("RIFF".utf8)
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { wav.append(contentsOf: $0) } }
        append(UInt32(36 + body.count))
        wav.append(Data("WAVEfmt ".utf8))
        append(UInt32(16)); append(UInt16(1)); append(UInt16(1)); append(UInt32(rate))
        append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        wav.append(Data("data".utf8))
        append(UInt32(body.count))
        wav.append(body)
        return wav
    }
}

/// The caller's microphone, as 16 kHz mono, cut into utterances. On a call it stops taking sound the moment one
/// ends and stays stopped until resumed, so the call's own voice is never heard as the caller. Dictation uses it
/// with `keepsListening`, so it goes on hearing through every pause.
///
/// With `keepsWholeSession`, as dictation uses it, every sample heard is kept, and stretches are handed over as
/// ranges of that one recording that meet end to end: a pause only decides when a stretch is written out, never
/// which sound is kept. Quiet before speech is trimmed to a moment, a stretch that runs too long is cut at its
/// quietest point rather than mid-word, and `audio(_:)` gives any span back for a second pass.
///
/// With `cancelsEcho`, on an iPhone or iPad, the microphone has the call's own voice taken out of it, as long as
/// that voice is played here with `play`. Then it can go on listening while the voice talks, with a higher bar,
/// and the caller can talk over it.
final class CallListener: @unchecked Sendable {
    /// What `play` takes.
    static let playFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    private let engine = AVAudioEngine()
    private let voice = AVAudioPlayerNode()
    private let cancelsEcho: Bool
    /// True once the microphone is really having the voice taken out of it.
    private(set) var echoCancelled = false
    private var running = false
    private var configWatch: NSObjectProtocol?
    private let base: UtteranceDetector
    /// Listening while the voice plays, under the lock like the rest.
    private var overVoice = false
    private var playToken = 0
    private var playDone: (@Sendable () -> Void)?
    private var playStarted = Date.distantPast
    private var envelope: [Double] = []
    private let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
    private var converter: AVAudioConverter?
    private let lock = NSLock()
    private var detector: UtteranceDetector
    private let keepsListening: Bool
    private var paused = true
    private var muted = false
    private var samples: [Int16] = []
    private var preroll: [Int16] = []
    private var currentLevel = 0.0
    private static let prerollSamples = 6_400
    private static let maxSamples = 16_000 * 32
    /// For the voice log: what the microphone gave in the last couple of seconds.
    private var seen = (buffers: 0, lost: 0, seconds: 0.0, peak: 0.0, sum: 0.0)

    private let keepsWholeSession: Bool
    /// The whole recording, when it's kept. `allStart` is the sample number of its first sample, since the
    /// oldest sound is let go past `maxAll`.
    private var all: [Int16] = []
    private var allStart = 0
    /// Where the next stretch starts, as a sample number of the whole recording.
    private var cut = 0
    /// Something since `cut` belongs in the next stretch, such as the rest of one that was cut for length.
    private var carried = false
    private var lastLoud = 0
    /// Seconds since `cut` that were louder than the room without setting the pause finder off: a trailing word,
    /// or one said softly. Sound like that is never trimmed as quiet; it goes with the next stretch, or alone at Stop.
    private var faint = 0.0
    /// This much of it at Stop is worth writing out by itself.
    private static let faintWords = 0.2
    /// The most a stretch carries from before its speech, so with `maxLength` it still fits one hearing.
    private static let faintSamples = 16_000 * 4
    /// The loudest moment of the whole session, and whether any stretch was handed over, so Stop can tell
    /// a recording with nothing in it from speech too soft to set the pause finder off.
    private var sessionPeak = 0.0
    private var handedOver = false
    /// Sound at least this loud somewhere in the session means something was said. A quiet room measured
    /// 0.0003 to 0.002 on an iPhone, and soft speech peaked at 0.006 to 0.012.
    static let someSound = 0.004
    private static let maxAll = 16_000 * 600

    var transcript: LiveTranscript?
    var onUtterance: (@Sendable (Data) -> Void)?
    /// With `keepsWholeSession`: a finished stretch, and which samples of the whole recording it is.
    var onStretch: (@Sendable (Data, Range<Int>) -> Void)?
    /// Speech has started. True when it started over the call's own voice.
    var onSpeechStarted: (@Sendable (Bool) -> Void)?
    /// What started turned out to be a cough or a bump.
    var onDropped: (@Sendable () -> Void)?

    init(detector: UtteranceDetector = UtteranceDetector(), keepsListening: Bool = false, cancelsEcho: Bool = false,
         keepsWholeSession: Bool = false) {
        self.detector = detector
        self.base = detector
        self.keepsListening = keepsListening
        self.cancelsEcho = cancelsEcho
        self.keepsWholeSession = keepsWholeSession
    }

    /// Part of the whole recording as WAV, or nil when it's no longer held.
    func audio(_ range: Range<Int>) -> Data? {
        lock.withLock {
            let lower = range.lowerBound - allStart, upper = min(range.upperBound - allStart, all.count)
            guard lower >= 0, upper > lower else { return nil }
            return UtteranceDetector.wav(Array(all[lower..<upper]))
        }
    }

    /// The stretch being said right now, without ending it, for writing words out as they're spoken. Nil when
    /// nobody is mid-sentence. `settled` is true once the last few tenths of a second were quiet, so the last
    /// word is whole.
    func stretchSoFar() -> (wav: Data, range: Range<Int>, settled: Bool)? {
        lock.withLock {
            let end = allStart + all.count
            guard keepsWholeSession, detector.inSpeech, cut >= allStart, end > cut else { return nil }
            return (UtteranceDetector.wav(Array(all[(cut - allStart)...])), cut..<end, end - lastLoud > 16_000 * 3 / 10)
        }
    }

    /// Stops, and hands back the stretch in progress with its range, if anything in it was speech.
    func finishStretch() -> (Data, Range<Int>)? {
        #if DEBUG
        lock.withLock { playing = false }
        #endif
        stopEngine()
        let last: (Data, Range<Int>)? = lock.withLock {
            let spoke = detector.finish() || carried || faint >= Self.faintWords
            let end = allStart + all.count
            guard keepsWholeSession else { return nil }
            // Nothing set the pause finder off, but the microphone heard something: speech too soft for it.
            // Rather than nothing at all, the whole recording is written out, as much as one hearing takes.
            if !spoke, !handedOver, sessionPeak >= Self.someSound, end > allStart {
                let from = max(allStart, end - Int(detector.maxLength * 16_000))
                VoiceLog.note("listener: nothing was loud enough to start, so the last \(Self.short(Double(end - from) / 16_000)) s go as one, peak \(Self.short(sessionPeak))")
                handedOver = true
                cut = end
                return (UtteranceDetector.wav(Array(all[(from - allStart)...])), from..<end)
            }
            guard spoke, end > cut, cut >= allStart else { return nil }
            let range = cut..<end
            cut = end
            carried = false
            faint = 0
            return (UtteranceDetector.wav(Array(all[(range.lowerBound - allStart)...])), range)
        }
        pause()
        return last
    }

    /// Called with the lock held, after `chunk` was added to the whole recording. The quietest tenth of a second in
    /// the last two, as a sample number, so a stretch cut for length doesn't split a word.
    private func quietestPoint(before end: Int) -> Int {
        let window = 1_600, span = 16_000 * 2
        let from = max(cut + window, end - span) - allStart
        var best = end - allStart, bestLevel = Double.infinity
        var start = from
        while start + window <= end - allStart {
            var sum = 0.0
            for sample in all[start..<(start + window)] { sum += Double(sample) * Double(sample) }
            if sum < bestLevel { bestLevel = sum; best = start + window / 2 }
            start += window / 2
        }
        return best + allStart
    }

    /// Called with the lock held: the whole-recording side of what the detector decided about `chunk`.
    /// Returns the finished stretch, if one ended.
    private func keep(_ chunk: [Int16], level: Double, outcome: UtteranceDetector.Outcome) -> (Data, Range<Int>)? {
        all += chunk
        if all.count > Self.maxAll {
            let extra = all.count - Self.maxAll
            all.removeFirst(extra)
            allStart += extra
            cut = max(cut, allStart)
        }
        let end = allStart + all.count
        if level > detector.stayThreshold { lastLoud = end }
        sessionPeak = max(sessionPeak, level)
        switch outcome {
        case .ended:
            // Ended while still loud means it was cut for length: cut at a quiet moment, and the rest goes on.
            let forced = end - lastLoud < 16_000 / 2
            let upTo = forced ? quietestPoint(before: end) : end
            guard upTo > cut else { return nil }
            let range = cut..<upTo
            cut = upTo
            carried = forced
            faint = 0
            handedOver = true
            VoiceLog.note("listener: stretch \(Self.short(Double(range.count) / 16_000)) s\(forced ? ", cut for length at a quiet point" : "")")
            return (UtteranceDetector.wav(Array(all[(range.lowerBound - allStart)..<(range.upperBound - allStart)])), range)
        default:
            // Quiet before anyone speaks is trimmed to a moment, so a stretch never carries a long silence. Only
            // quiet, though: anything louder than the room may be a word, and is kept for a few seconds more.
            if !detector.inSpeech {
                if outcome == .dropped || level > detector.stayThreshold { faint += Double(chunk.count) / 16_000 }
                if !carried { cut = max(cut, end - (faint > 0 ? Self.faintSamples : Self.prerollSamples)) }
            }
            return nil
        }
    }

    func start() throws {
        let input = engine.inputNode
        #if !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
        if cancelsEcho {
            do {
                try input.setVoiceProcessingEnabled(true)
                // Taking the voice out also turns other sound down, such as the typing sound. As little as it allows.
                input.voiceProcessingOtherAudioDuckingConfiguration = .init(enableAdvancedDucking: false, duckingLevel: .min)
                engine.attach(voice)
                engine.connect(voice, to: engine.mainMixerNode, format: Self.playFormat)
                echoCancelled = true
            } catch {
                VoiceLog.note("listener: the voice can't be taken out of the microphone: \(error)")
            }
        }
        #endif
        let format = input.outputFormat(forBus: 0)
        // AVAudioEngine raises an uncatchable exception for an invalid format, so it's checked first.
        guard format.sampleRate > 0, format.channelCount > 0, let converter = AVAudioConverter(from: format, to: target) else {
            throw APIError(status: 0, message: "No microphone is available.")
        }
        self.converter = converter
        VoiceLog.session("listener start")
        VoiceLog.note("listener: microphone gives \(Int(format.sampleRate)) Hz x\(format.channelCount), keeps listening \(keepsListening)")
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in self?.take(buffer) }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            VoiceLog.note("listener: engine didn't start: \(error)")
            throw error
        }
        running = true
        VoiceLog.note("listener: started, takes its own voice out \(echoCancelled)")
        // The engine stops itself when the sound moves, such as to the speaker or to AirPods.
        configWatch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine,
                                                             queue: .main) { [weak self] _ in self?.restart() }
    }

    private func restart() {
        guard running else { return }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        // A voice that was playing has stopped with the engine, and whoever waits for it must hear so.
        let done = lock.withLock {
            playToken += 1
            defer { playDone = nil }
            return playDone
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let converter = AVAudioConverter(from: format, to: target) else {
            VoiceLog.note("listener: the sound moved and no microphone came back")
            done?()
            return
        }
        self.converter = converter
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] buffer, _ in self?.take(buffer) }
        do {
            try engine.start()
            VoiceLog.session("listener restarted")
            VoiceLog.note("listener: microphone now gives \(Int(format.sampleRate)) Hz x\(format.channelCount)")
        } catch {
            VoiceLog.note("listener: didn't restart after the sound moved: \(error)")
        }
        done?()
    }

    /// Plays the call's voice through the same engine as the microphone, which is what lets it be taken out of
    /// what the microphone hears. False when it can't, and the caller plays it another way.
    func play(_ sound: AVAudioPCMBuffer, done: @escaping @Sendable () -> Void) -> Bool {
        guard echoCancelled, running, engine.isRunning, sound.format == Self.playFormat, sound.frameLength > 0 else { return false }
        let token = lock.withLock {
            playToken += 1
            playDone = done
            playStarted = .now
            envelope = Self.envelope(sound)
            return playToken
        }
        voice.scheduleBuffer(sound, at: nil, options: .interrupts, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            // Only the sound that's still the current one: a stopped or replaced one finishes silently.
            let done = self.lock.withLock {
                guard self.playToken == token else { return nil as (@Sendable () -> Void)? }
                defer { self.playDone = nil }
                return self.playDone
            }
            done?()
        }
        voice.play()
        return true
    }

    func stopPlaying() {
        lock.withLock {
            playToken += 1
            playDone = nil
        }
        if echoCancelled { voice.stop() }
    }

    /// How loud the voice being played is right now, for the call's waveform.
    var outputLevel: Double {
        lock.withLock {
            guard playDone != nil else { return 0 }
            let index = Int(Date.now.timeIntervalSince(playStarted) * 10)
            return envelope.indices.contains(index) ? envelope[index] : 0
        }
    }

    private static func envelope(_ sound: AVAudioPCMBuffer) -> [Double] {
        guard let channel = sound.floatChannelData?[0] else { return [] }
        let samples = UnsafeBufferPointer(start: channel, count: Int(sound.frameLength))
        let step = max(1, Int(sound.format.sampleRate / 10))
        return stride(from: 0, to: samples.count, by: step).map { start in
            let piece = samples[start..<min(samples.count, start + step)]
            return Double((piece.reduce(Float(0)) { $0 + $1 * $1 } / Float(piece.count)).squareRoot())
        }
    }

    private func stopEngine() {
        running = false
        if let configWatch { NotificationCenter.default.removeObserver(configWatch) }
        configWatch = nil
        stopPlaying()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
    }

    func stop() {
        #if DEBUG
        lock.withLock { playing = false }
        #endif
        stopEngine()
        pause()
    }

    #if DEBUG
    private var playing = false

    /// HERMES_DICTATION_FILE: a sound file in place of the microphone, in real time and then quiet, for testing
    /// dictation on a Mac with no microphone.
    func play(_ url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        guard let converter = AVAudioConverter(from: format, to: target) else {
            throw APIError(status: 0, message: "That file can't be played.")
        }
        self.converter = converter
        lock.withLock { playing = true }
        let source = UncheckedBox(file)
        Thread.detachNewThread { [weak self] in
            let frames = AVAudioFrameCount(format.sampleRate / 10)
            while let self, self.lock.withLock({ self.playing }) {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { break }
                if (try? source.value.read(into: buffer)) == nil || buffer.frameLength == 0 {
                    // Past the end: quiet, as a room would be.
                    buffer.frameLength = frames
                }
                self.take(buffer)
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }

    private final class UncheckedBox<Value>: @unchecked Sendable {
        let value: Value
        init(_ value: Value) { self.value = value }
    }
    #endif

    /// Stops, and hands back what was being said at that moment, if it was enough to be words.
    func finish() -> Data? {
        #if DEBUG
        lock.withLock { playing = false }
        #endif
        stopEngine()
        let last = flush()
        pause()
        return last
    }

    func pause() {
        lock.withLock {
            paused = true
            detector.reset()
            samples = []
        }
    }

    func resume() {
        transcript?.mark()
        lock.withLock {
            paused = false
            preroll = []
            cut = allStart + all.count
            carried = false
            listenNormally()
        }
    }

    /// Goes on listening while the call's own voice plays, so the caller can talk over it. The bar is higher
    /// and must be held longer, since what's left of the voice in the microphone must never set it off.
    func listenOverVoice() {
        lock.withLock {
            paused = false
            overVoice = true
            detector.reset()
            samples = []
            detector.startAfter = 0.3
            detector.startFloor = 0.03
            detector.startRatio = 5
            detector.learnsRoom = false
        }
    }

    /// Called with the lock held.
    private func listenNormally() {
        overVoice = false
        detector.startAfter = base.startAfter
        detector.startFloor = base.startFloor
        detector.startRatio = base.startRatio
        detector.learnsRoom = base.learnsRoom
    }

    func setMuted(_ value: Bool) {
        lock.withLock {
            muted = value
            detector.reset()
            samples = []
        }
    }

    /// What was being said when listening stopped, if it was enough to be words.
    func flush() -> Data? {
        lock.withLock {
            defer { samples = [] }
            return detector.finish() && !samples.isEmpty ? UtteranceDetector.wav(samples) : nil
        }
    }

    /// True while the caller is mid-sentence, so nothing talks over them.
    var isHearing: Bool { lock.withLock { detector.inSpeech } }
    var level: Double { lock.withLock { muted ? 0 : currentLevel } }

    private func take(_ buffer: AVAudioPCMBuffer) {
        guard let converted = convert(buffer), let data = converted.int16ChannelData?[0] else {
            lock.withLock { seen.lost += 1 }
            return
        }
        let count = Int(converted.frameLength)
        let chunk = Array(UnsafeBufferPointer(start: data, count: count))
        var sum = 0.0
        for sample in chunk { sum += Double(sample) * Double(sample) }
        let level = count > 0 ? (sum / Double(count)).squareRoot() / 32_768 : 0
        let transcript = self.transcript
        var finished: Data?
        var started: Bool?
        var dropped = false
        lock.lock()
        currentLevel = level
        if VoiceLog.isOn { tally(level: level, seconds: Double(count) / 16_000) }
        guard !paused, !muted else { return lock.unlock() }
        transcript?.feed(converted)
        let outcome = detector.feed(level: level, seconds: Double(count) / 16_000, needsText: transcript != nil,
                                    hasText: !(transcript?.text.isEmpty ?? true),
                                    secondsSinceText: transcript?.secondsSinceChange ?? .infinity)
        switch outcome {
        case .started:
            samples = preroll + chunk
            VoiceLog.note("listener: speech started\(overVoice ? " over the voice" : "") at level \(Self.short(level)), threshold \(Self.short(detector.threshold))")
            started = overVoice
            // From here it's the caller talking, heard the usual way.
            if overVoice { listenNormally() }
        case .ended:
            samples += chunk
            finished = UtteranceDetector.wav(samples)
            VoiceLog.note("listener: stretch ended, \(Self.short(Double(samples.count) / 16_000)) s")
            samples = []
            // On a call, nothing more is heard until the voice has answered.
            paused = !keepsListening
        case .dropped:
            VoiceLog.note("listener: stretch dropped as too short, \(Self.short(Double(samples.count) / 16_000)) s")
            samples = []
            dropped = true
        case .none:
            if detector.inSpeech {
                samples += chunk
                if samples.count > Self.maxSamples { samples.removeFirst(samples.count - Self.maxSamples) }
            }
        }
        if !detector.inSpeech {
            preroll += chunk
            if preroll.count > Self.prerollSamples { preroll.removeFirst(preroll.count - Self.prerollSamples) }
        }
        var stretch: (Data, Range<Int>)?
        if keepsWholeSession {
            stretch = keep(chunk, level: level, outcome: outcome)
            finished = nil
        }
        lock.unlock()
        if let started { onSpeechStarted?(started) }
        if dropped { onDropped?() }
        if let finished { onUtterance?(finished) }
        if let stretch { onStretch?(stretch.0, stretch.1) }
    }

    /// Called with the lock held. A line every two seconds: how loud it was against what counts as speech.
    private func tally(level: Double, seconds: Double) {
        seen.buffers += 1
        seen.seconds += seconds
        seen.peak = max(seen.peak, level)
        seen.sum += level
        guard seen.seconds >= 2 else { return }
        let state = muted ? "muted" : paused ? "paused" : detector.inSpeech ? "in speech" : overVoice ? "under its own voice" : "waiting"
        VoiceLog.note("listener: \(seen.buffers) buffers (\(seen.lost) lost), level avg \(Self.short(seen.sum / Double(seen.buffers))) "
                      + "peak \(Self.short(seen.peak)), threshold \(Self.short(detector.threshold)), floor \(Self.short(detector.noiseFloor)), \(state)")
        seen = (0, 0, 0, 0, 0)
    }

    private static func short(_ value: Double) -> String { String(format: "%.4f", value) }

    private func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else { return nil }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var given = false
        var error: NSError?
        converter.convert(to: converted, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && converted.frameLength > 0 ? converted : nil
    }
}

/// A call whose voice is local: this device listens and finds where the caller stops, a brain (on the Mac or
/// here) decides what to say and whether to hand work to the bot, and the answer is played or spoken.
/// Talk over the Mac's voice on an iPhone or iPad and it stops and listens; a tap does the same everywhere.
/// See docs/VOICE.md.
@MainActor
final class LocalVoice: NSObject, CallVoice {
    enum Mode { case starting, listening, thinking, speaking, closed }

    var onEvent: ((CallVoiceEvent) -> Void)?
    private let brain: LocalCallBrain
    private let usesCallKit: Bool
    private let listener: CallListener
    private(set) var mode = Mode.starting
    private var updates: [String] = []
    /// Bumped by an interruption, so an answer that arrives after it isn't spoken.
    private var generation = 0
    private var connected = false
    private var audioReady: Bool
    private var failures = 0
    private var player: AVAudioPlayer?
    private let synthesizer = AVSpeechSynthesizer()
    /// Off only in tests, which have no microphone and set up no audio.
    private let usesMicrophone: Bool
    /// Where the caller wants the sound. The phone forgets a switch to the speaker whenever the audio's route
    /// is set up again, which starting the microphone does a moment after the call opens, so it's put back.
    private var wantsSpeaker = false
    private var routeWatch: NSObjectProtocol?
    /// An answer that arrived while the caller was mid-word. Said if that turns out to be a cough, dropped if
    /// it turns out to be more words.
    private var held: CallReply?
    /// The update being put into words, kept until it's spoken, so the caller talking can't lose a result.
    private var pendingUpdate: String?

    init(brain: LocalCallBrain, usesCallKit: Bool, usesMicrophone: Bool = true) {
        self.brain = brain
        self.usesCallKit = usesCallKit
        self.usesMicrophone = usesMicrophone
        listener = CallListener(cancelsEcho: usesMicrophone)
        audioReady = !usesCallKit
        super.init()
        synthesizer.delegate = self
    }

    var canInterrupt: Bool { mode == .speaking || mode == .thinking }
    var isThinking: Bool { mode == .thinking }

    func connect(_ setup: CallSetup) async throws {
        // WebRTC asked for the microphone by itself. With CallKit nothing else does, so it's asked here.
        if usesCallKit, usesMicrophone, !(await AVAudioApplication.requestRecordPermission()) {
            throw APIError(status: 0, message: "Hermit needs the microphone for calls. Allow it in Settings.")
        }
        if !usesCallKit && usesMicrophone {
            // Without CallKit nothing else sets up the audio.
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try audio.setActive(true)
        }
        VoiceLog.note("call: connecting, CallKit \(usesCallKit), audio ready \(audioReady)")
        do {
            try await brain.start(setup)
        } catch {
            VoiceLog.note("call: the brain didn't start: \(error)")
            throw error
        }
        listener.transcript = brain.transcript
        connected = true
        VoiceLog.note("call: brain started, audio ready \(audioReady)")
        try begin()
    }

    func audio(active: Bool, session: AVAudioSessionBox) {
        VoiceLog.note("call: CallKit audio \(active ? "activated" : "deactivated"), connected \(connected)")
        guard active else { return }
        audioReady = true
        do {
            try begin()
        } catch {
            onEvent?(.lost(AppStore.friendly(error)))
        }
    }

    /// Once both the brain and the audio are ready, the call is open.
    private func begin() throws {
        guard connected, audioReady, mode == .starting else { return }
        listener.onUtterance = { [weak self] wav in Task { @MainActor in self?.heard(wav) } }
        listener.onSpeechStarted = { [weak self] over in Task { @MainActor in self?.callerStarted(overVoice: over) } }
        listener.onDropped = { [weak self] in Task { @MainActor in self?.callerDropped() } }
        // The speaker first: moving the sound after the microphone starts makes the microphone start again.
        if usesMicrophone { _ = startOnSpeakerIfNeeded() }
        do {
            if usesMicrophone { try listener.start() }
        } catch {
            #if DEBUG
            // HERMES_CALL=nomic connects without a microphone, on a Mac that has none.
            if ProcessInfo.processInfo.environment["HERMES_CALL"] != "nomic" { throw error }
            #else
            throw error
            #endif
        }
        VoiceLog.note("call: open and listening")
        if usesMicrophone, routeWatch == nil {
            routeWatch = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
                Task { @MainActor in self?.keepSpeaker() }
            }
        }
        listen()
        onEvent?(.opened)
    }

    func say(_ text: String, endsJob: Bool) {
        updates.append(text)
        next()
    }

    /// Puts the oldest waiting update into words, unless the caller is talking or the voice is busy.
    private func next() {
        guard mode == .listening, !listener.isHearing, !updates.isEmpty else { return }
        let text = updates.removeFirst()
        pendingUpdate = text
        think { [brain] in try await brain.update(text) }
    }

    /// The caller can keep talking while an answer is on its way, when nothing here is transcribing as they go.
    private var hearsWhileThinking: Bool { usesMicrophone && listener.transcript == nil }

    /// Speech began. Over the voice, the voice stops at once and what the caller says is the next turn.
    private func callerStarted(overVoice: Bool) {
        guard overVoice, mode == .speaking else { return }
        VoiceLog.note("call: the caller talked over the voice, so it stopped")
        generation += 1
        listener.stopPlaying()
        updates.removeAll()
        mode = .listening
    }

    /// It was a cough, not words: an answer that waited for it is said after all.
    private func callerDropped() {
        guard mode == .thinking, let reply = held else { return }
        held = nil
        onEvent?(.said(reply.say))
        speak(reply)
    }

    /// A finished utterance from the listener.
    func heard(_ wav: Data) {
        VoiceLog.note("call: heard a stretch of \(wav.count) bytes while \(mode)")
        if mode == .thinking, hearsWhileThinking {
            // The caller went on talking, so the answer to the first part is out of date. A result that was
            // being put into words is kept for after.
            VoiceLog.note("call: the caller went on talking, so the earlier answer is dropped")
            generation += 1
            held = nil
            if let pendingUpdate { updates.insert(pendingUpdate, at: 0) }
            pendingUpdate = nil
            mode = .listening
        }
        guard mode == .listening else { return }
        let text = listener.transcript?.text ?? ""
        think { [brain] in try await brain.turn(audio: wav, heard: text) }
    }

    private func think(_ work: @escaping @MainActor () async throws -> CallReply) {
        mode = .thinking
        if hearsWhileThinking { listener.resume() } else { listener.pause() }
        let mine = generation
        Task {
            let asked = Date.now
            do {
                let reply = try await work()
                if let timing = reply.timing {
                    for stage in ["hear", "think", "speak"] {
                        if let seconds = timing[stage], seconds.isFinite, seconds >= 0 {
                            VoiceLog.note("call server: \(stage) \(String(format: "%.3f", seconds)) s")
                        }
                    }
                }
                VoiceLog.note("call: answer in \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s, heard \(reply.heard?.count ?? -1) chars, "
                              + "says \(reply.say.count) chars, sound \(reply.audio?.count ?? 0) bytes, hands over \(reply.delegate != nil)")
                failures = 0
                guard mode != .closed else { return }
                // Even when interrupted, what was heard and any work handed over still count.
                if let heard = reply.heard, !heard.isEmpty { onEvent?(.heard(heard)) }
                if let request = reply.delegate { onEvent?(.delegate(id: nil, request: request)) }
                guard mine == generation else { return }
                guard !reply.say.isEmpty else {
                    pendingUpdate = nil
                    return listen()
                }
                if hearsWhileThinking, listener.isHearing {
                    VoiceLog.note("call: the caller is mid-word, so the answer waits")
                    held = reply
                    return
                }
                onEvent?(.said(reply.say))
                speak(reply)
            } catch {
                VoiceLog.note("call: no answer after \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s: \(error)")
                guard mode != .closed, mine == generation else { return }
                failures += 1
                if failures >= 3 || (error as? APIError)?.status == 404 {
                    onEvent?(.lost(AppStore.friendly(error)))
                    return
                }
                // A result that was being put into words isn't lost to one bad moment: it's tried again.
                if let pendingUpdate { updates.insert(pendingUpdate, at: 0) }
                pendingUpdate = nil
                // One miss is passed over in silence, and the caller simply says it again. The device's own
                // voice breaking into a call in another voice was worse than the miss. A second in a row is
                // said aloud, by this device since the Mac just failed twice, and a third ends the call.
                guard failures >= 2 else { return listen() }
                speak(CallReply(say: "Sorry, I missed that. Could you say it again?"))
            }
        }
    }

    private func speak(_ reply: CallReply) {
        mode = .speaking
        pendingUpdate = nil
        listener.pause()
        if listener.echoCancelled, let audio = reply.audio, let sound = SpeechSound.forCall(audio),
           listener.play(sound, done: { [weak self] in Task { @MainActor in self?.finishedSpeaking() } }) {
            // Played beside the microphone, so the caller can talk over it.
            listener.listenOverVoice()
            return
        }
        let louder = reply.audio.flatMap { SpeechSound.louder($0) }
        if let audio = louder ?? reply.audio, let player = try? AVAudioPlayer(data: audio) {
            self.player = player
            player.delegate = self
            player.isMeteringEnabled = true
            if player.play() { return }
            VoiceLog.note("call: the answer's sound wouldn't play")
        } else if reply.audio != nil {
            VoiceLog.note("call: the answer's sound couldn't be opened")
        }
        let utterance = AVSpeechUtterance(string: reply.say)
        utterance.voice = AppleVoice.best
        synthesizer.speak(utterance)
    }

    fileprivate func finishedSpeaking() {
        guard mode == .speaking else { return }
        player = nil
        let mine = generation
        // A moment for the room to go quiet, so the end of the voice isn't heard as the caller.
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard mine == generation, mode == .speaking else { return }
            listen()
        }
    }

    private func listen() {
        guard mode != .closed else { return }
        mode = .listening
        listener.resume()
        next()
    }

    func interrupt() {
        guard canInterrupt else { return }
        generation += 1
        held = nil
        pendingUpdate = nil
        listener.stopPlaying()
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
        // The caller wants to talk: what was waiting to be said can wait for the next one.
        updates.removeAll()
        listen()
    }

    func setMuted(_ muted: Bool) {
        listener.setMuted(muted)
        // Muting ends whatever was being heard, so an answer that waited for it is said.
        callerDropped()
    }

    func levels() async -> (input: Double?, output: Double?) {
        var output = listener.outputLevel
        if output > 0 {
            output = min(1, output * 2)
        } else if let player, player.isPlaying {
            player.updateMeters()
            output = pow(10, Double(player.averagePower(forChannel: 0)) / 20)
        } else if synthesizer.isSpeaking {
            output = Double.random(in: 0.2...0.6)
        }
        return (listener.level, output)
    }

    func setSpeaker(_ on: Bool) -> Bool {
        wantsSpeaker = on
        return CallSpeaker.set(on)
    }

    func startOnSpeakerIfNeeded() -> Bool {
        wantsSpeaker = CallSpeaker.startIfNeeded()
        return wantsSpeaker
    }

    /// Back to the speaker when the route fell to the earpiece by itself. Headphones and Bluetooth keep the call.
    private func keepSpeaker() {
        guard wantsSpeaker, mode != .closed,
              VoiceLink.shouldStartOnSpeaker(AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portType)) else { return }
        VoiceLog.note("speaker: the route fell back to the earpiece, switching again")
        _ = CallSpeaker.set(true)
    }
    var isOnSpeaker: Bool { CallSpeaker.isOn }

    func close() {
        guard mode != .closed else { return }
        mode = .closed
        generation += 1
        listener.stop()
        if let routeWatch { NotificationCenter.default.removeObserver(routeWatch) }
        routeWatch = nil
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
        brain.end()
        if !usesCallKit && usesMicrophone {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}

extension LocalVoice: AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finishedSpeaking() }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.finishedSpeaking() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finishedSpeaking() }
    }
}

/// Speech made on the Mac arrives quiet: Hermes's voice peaked at -9 dB and averaged -27 dB, measured, which on a
/// call's speaker sounded like an earpiece. This brings the spoken parts up to an even, full level, the way a
/// voice service's own speech arrives. Raising only the loudest moment wasn't enough: one sharp sound in a reply
/// kept the rest of it low (a gain of 1.2 where others got 3, measured on the phone).
enum SpeechSound {
    /// The same speech as WAV, louder, or nil when it's already loud enough or can't be read.
    static func louder(_ sound: Data, level target: Float = 0.25, most: Float = 8) -> Data? {
        guard let buffer = decoded(sound), raise(buffer, level: target, most: most) > 1.1,
              let channel = buffer.floatChannelData?[0] else { return nil }
        let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        return UtteranceDetector.wav(samples.map { Int16($0 * 32_767) }, rate: Int(buffer.format.sampleRate))
    }

    /// The speech at a full level, in the form the call's listener plays beside the microphone.
    static func forCall(_ sound: Data) -> AVAudioPCMBuffer? {
        guard let buffer = decoded(sound) else { return nil }
        raise(buffer)
        return converted(buffer, to: CallListener.playFormat)
    }

    private static func decoded(_ sound: Data) -> AVAudioPCMBuffer? {
        let url = FileManager.default.temporaryDirectory.appending(path: "said-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? sound.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url), file.length > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, buffer.floatChannelData != nil, buffer.frameLength > 0 else {
            VoiceLog.note("speech: couldn't be read to make it louder, \(sound.count) bytes")
            return nil
        }
        return buffer
    }

    /// Raises the sound where it is, and says by how much. 1 means it was left alone.
    @discardableResult
    private static func raise(_ buffer: AVAudioPCMBuffer, level target: Float = 0.25, most: Float = 8) -> Float {
        guard let channels = buffer.floatChannelData else { return 1 }
        let count = Int(buffer.frameLength)
        // Only the spoken parts are measured, so the pauses between words don't make it seem quieter than it is.
        var sum = Float(0), spoken = 0
        for sample in UnsafeBufferPointer(start: channels[0], count: count) where abs(sample) > 0.01 {
            sum += sample * sample
            spoken += 1
        }
        guard spoken > 0 else { return 1 }
        let level = (sum / Float(spoken)).squareRoot()
        let gain = min(most, target / level)
        VoiceLog.note("speech: level \(String(format: "%.3f", level)), gain \(String(format: "%.2f", gain))")
        guard gain > 1.1 else { return 1 }
        for channel in 0..<Int(buffer.format.channelCount) {
            let samples = UnsafeMutableBufferPointer(start: channels[channel], count: count)
            for index in samples.indices { samples[index] = limited(samples[index] * gain) }
        }
        return gain
    }

    private static func converted(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        guard let converter = AVAudioConverter(from: buffer.format, to: format) else { return nil }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 4096
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var given = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, state in
            if given {
                state.pointee = .endOfStream
                return nil
            }
            given = true
            state.pointee = .haveData
            return buffer
        }
        return error == nil && status != .error && out.frameLength > 0 ? out : nil
    }

    /// Unchanged up to 0.7, then eased toward full, so a loud moment is rounded off instead of clipped.
    static func limited(_ value: Float) -> Float {
        let size = abs(value)
        guard size > 0.7 else { return value }
        return (value < 0 ? -1 : 1) * (0.7 + 0.29 * tanh((size - 0.7) / 0.29))
    }
}

/// The best of Apple's voices installed for the device's language: premium, then enhanced, then any.
enum AppleVoice {
    static var best: AVSpeechSynthesisVoice? {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let prefix = String(language.prefix(2))
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language }
        let near = voices.isEmpty ? AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(prefix) } : voices
        return near.max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: language)
    }
}
