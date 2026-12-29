import Foundation
import Observation

/// The Mac's tidy of words sent before it came back: the whole text as it should go to the bot, or nil when the
/// tidy failed, changed nothing or wasn't faithful to what was said. Off the main actor: nothing in it needs the
/// screen, and it must never wait on it. With the Mac's or Whisper's hearing it first reads the stretches over.
typealias TidyLater = @Sendable () async -> String?

/// One composer's dictation, whichever engine hears it: what the waveform and the line above the composer show,
/// where the words go, and what happens after Stop. Stop first lets the engine finish what it heard, then has
/// the whole of it read over, never while you're still talking, then has the model calls use on the Mac
/// tidy it (Settings → Voice → Tidy dictation). A second look only ever replaces words that are still just as they
/// were dictated: anything typed meanwhile is kept, and that dictation keeps its first version. Send never waits
/// on the tidy: `send(then:)` hands it to the message, which shows at once and goes to the bot tidied.
@MainActor
@Observable
final class DictationController {
    enum Phase: Equatable {
        case idle, starting, listening, finishing, rechecking, tidying
    }

    private(set) var phase: Phase = .idle
    private(set) var engine: DictationEngine = .apple
    private(set) var startedAt: Date?
    /// Recent loudness, oldest first, 0 to 1, for the waveform.
    private(set) var levels: [Double] = Array(repeating: 0, count: DictationController.bars)
    /// Nothing at all has come in from the microphone since it started.
    private(set) var cantHear = false
    /// The last tidy, while it can still be undone.
    private(set) var tidied: Tidied?
    private var ownError: String?
    /// Shown in place of "Listening" while the Dictate button is held: what letting go will do.
    var holdHint: String?

    struct Tidied: Equatable {
        let before: String
        let after: String
        let dictated: String
    }

    let apple = VoiceSession()
    let stretches = StretchDictation()

    @ObservationIgnored private var draft = DictationDraft()
    @ObservationIgnored private var read: (() -> String)?
    @ObservationIgnored private var write: ((String) -> Void)?
    @ObservationIgnored private var api: HermesAPI?
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var finishing: Task<TidyLater?, Never>?
    @ObservationIgnored private var tidiedClear: Task<Void, Never>?
    @ObservationIgnored private var peak = 0.0
    /// Stop was tapped while the microphone was still starting: it stops as soon as it has.
    @ObservationIgnored private var stopOnceStarted: (sending: Bool, done: ((TidyLater?) -> Void)?)?
    /// Send was tapped: the tidy goes with the message instead of into the composer.
    @ObservationIgnored private var sending = false
    /// The tidy being asked for in the composer, so Send can take it over.
    @ObservationIgnored private var asking: (said: String, answer: Task<String?, Never>)?
    /// The tidy of the dictation this one goes on from, for the words `draft` carries over.
    @ObservationIgnored private var before: Task<String?, Never>?
    /// Which dictation this is, so one that finishes after a newer one started leaves it alone.
    @ObservationIgnored private var round = 0

    static let bars = 28
    /// Quieter than this, the whole time, means nothing is coming in. A quiet room measured 0.0003 to 0.002 on an
    /// iPhone, and soft speech peaked at 0.006 or more.
    static let hearsSomething = CallListener.someSound

    /// Recording, or about to.
    var isRecording: Bool { phase == .starting || phase == .listening }
    /// Anything still to come into the composer, so nothing is sent without it.
    var isBusy: Bool { phase != .idle }
    /// A new one can start while the last is only being tidied: its words are all in the box.
    var canStart: Bool { phase == .idle || phase == .tidying }
    /// Words still being written out after Stop. Send waits on these, but not on the tidy.
    var holdsSend: Bool { phase == .finishing || phase == .rechecking }
    var errorText: String? { ownError ?? apple.errorText ?? stretches.errorText }

    /// What the line above the composer says.
    var label: String {
        switch phase {
        case .idle: return tidied == nil ? "" : "Tidied"
        case .starting: return "Starting"
        case .listening:
            if let route = apple.routeNote { return "Now using \(route)" }
            if cantHear { return "Can't hear you · Check the microphone" }
            if let holdHint { return holdHint }
            return stretches.pending > 0 ? "Listening · writing out" : "Listening"
        case .finishing: return "Writing out"
        case .rechecking: return "Reading it over"
        case .tidying: return Self.tidies ? "Tidying" : "Reading it over"
        }
    }

    /// Starts listening with `engine`. `read` and `write` are the composer's text; dictated words go after
    /// whatever it held, including anything typed meanwhile.
    func start(engine: DictationEngine, transcriber: (any StretchTranscriber)?, api: HermesAPI?, vocabulary: [String],
               read: @escaping () -> String, write: @escaping (String) -> Void) async {
        guard canStart else { return }
        // Going on while the last dictation is being tidied doesn't wait for it. Its words are carried into this one,
        // so they're still tidied at the end, unless something was typed after them.
        let goingOn = phase == .tidying ? draft.continued(in: read()) : nil
        before = goingOn == nil ? nil : asking?.answer
        if phase == .tidying { stopped() }
        cancelTidiedUndo()
        round += 1
        sending = false
        asking = nil
        self.engine = engine
        self.api = api
        self.read = read
        self.write = write
        ownError = nil
        draft = goingOn ?? DictationDraft(base: read())
        if Self.tidies, let api { Task { try? await api.wakeTidy() } }
        phase = .starting
        startedAt = .now
        peak = 0
        cantHear = false
        levels = Array(repeating: 0, count: Self.bars)
        switch engine {
        case .apple:
            await apple.dictate(vocabulary: vocabulary) { [weak self] in self?.apply($0) }
        case .mac, .whisper:
            if let transcriber {
                await stretches.start(with: transcriber, onText: { [weak self] in self?.apply($0) })
            }
        }
        // Cancelled meanwhile, such as by leaving the chat.
        guard phase == .starting else { return }
        guard engine == .apple ? apple.isListening : stretches.isListening else {
            stopOnceStarted = nil
            return stopped()
        }
        phase = .listening
        startedAt = .now
        Haptics.tap()
        watch()
        if let waiting = stopOnceStarted {
            stopOnceStarted = nil
            stop(sending: waiting.sending, then: waiting.done)
        }
    }

    /// Stops listening, then finishes what was heard, reads it over and tidies it. `then` runs once all of that
    /// is in the composer.
    func stop(then done: (() -> Void)? = nil) {
        stop(sending: false) { _ in done?() }
    }

    /// Stops for Send: `then` runs as soon as the words are written out, with the tidy still owed on them, if
    /// any, for the message to carry. A tidy already under way in the composer is handed over too.
    func send(then done: @escaping (TidyLater?) -> Void) {
        stop(sending: true, then: done)
    }

    private func stop(sending: Bool, then done: ((TidyLater?) -> Void)?) {
        if sending { self.sending = true }
        switch phase {
        case .idle:
            done?(nil)
        case .starting:
            stopOnceStarted = (sending, done)
        case .listening:
            Haptics.step()
            phase = .finishing
            meter?.cancel()
            levels = Array(repeating: 0, count: Self.bars)
            finishing = Task { [weak self] in
                let later = await self?.finish() ?? nil
                done?(later)
                return later
            }
        case .tidying where sending:
            // The composer's tidy becomes the message's: Send goes now, and the words left in the box are sent.
            let later = asking.flatMap { asking in read.map { owed(asking, sent: $0()) } }
            VoiceLog.note("dictation: sent while tidying")
            stopped()
            done?(later)
        case .finishing, .rechecking, .tidying:
            let previous = finishing
            finishing = Task {
                let later = await previous?.value ?? nil
                done?(later)
                return later
            }
        }
    }

    /// Stops and drops anything not yet written out.
    func cancel() {
        stopOnceStarted = nil
        holdHint = nil
        meter?.cancel()
        finishing?.cancel()
        apple.stopListening()
        stretches.cancel()
        phase = .idle
        startedAt = nil
    }

    /// Puts back the words as they were before the tidy, if the composer still holds the tidied ones.
    func undoTidy() {
        guard let tidied, let read, let write, read() == tidied.after,
              let shown = draft.revise(tidied.dictated, in: tidied.after) else { return }
        Haptics.step()
        write(shown)
        cancelTidiedUndo()
    }

    /// The words written out and read over, then tidied in the composer, or after Send, the tidy the message
    /// carries.
    private func finish() async -> TidyLater? {
        let round = round
        let timing = PerformanceTrace("dictation finish")
        defer { timing.mark("finished") }
        switch engine {
        case .apple:
            await apple.finish()
            timing.mark("final words")
            if let read, draft.canRevise(read()), !draft.dictated.isEmpty {
                phase = .rechecking
                if let again = await apple.recheck().map(draft.whole), again != draft.dictated,
                   DictationRevision.isFaithful(again, to: draft.dictated) {
                    _ = revise(again)
                }
                timing.mark("rechecked")
            }
        case .mac, .whisper:
            stretches.stop()
            await stretches.settle()
            timing.mark("stretches settled")
        }
        guard !Task.isCancelled, round == self.round else { return nil }
        if sending {
            let later = askTidy().flatMap { asking in read.map { owed(asking, sent: $0()) } }
            stopped()
            timing.mark("handed to send")
            return later
        }
        await tidy()
        // Send took the tidy over and a new dictation may have started since: that one isn't this one's to stop.
        if round == self.round, phase == .tidying || phase == .finishing || phase == .rechecking { stopped() }
        return nil
    }

    /// Has the stretches read over and the Mac tidy the dictated words, if they can still be replaced and it's worth it.
    /// The answer is nil when neither gave anything that reads like what was said.
    private func askTidy() -> (said: String, answer: Task<String?, Never>)? {
        guard let read, draft.canRevise(read()) else { return nil }
        let said = draft.dictated
        // A word or two has nothing to tidy, and waiting on the Mac for it would only slow Send.
        let tidier = Self.tidies && DictationRevision.words(said).count >= 4 ? api : nil
        let reread = engine == .apple ? nil : stretches.reread()
        let before = before, carried = draft.carried
        guard tidier != nil || reread != nil || before != nil else { return nil }
        let answer = Task<String?, Never> {
            // What was said since the words carried over, if any, and those as they were tidied.
            let since = String(said.dropFirst(carried.count)).trimmingCharacters(in: .whitespaces)
            let now = await reread?.text() ?? since
            let earlier = await before?.value ?? carried
            let heard = [earlier, now].filter { !$0.isEmpty }.joined(separator: " ")
            guard let tidier else { return heard }
            let asked = Date.now
            do {
                let answer = try await tidier.tidyDictation(heard)
                VoiceLog.note("dictation: tidied in \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s, \(answer == heard ? "same" : "changed")")
                return DictationRevision.isFaithful(answer, to: heard) ? answer : heard
            } catch {
                VoiceLog.note("dictation: not tidied after \(String(format: "%.2f", Date.now.timeIntervalSince(asked))) s: \(error)")
                return heard
            }
        }
        return (said, answer)
    }

    /// The tidy a sent message carries: `sent` is the composer's text as it went, with the dictated words in it
    /// replaced by the tidied ones.
    private func owed(_ asking: (said: String, answer: Task<String?, Never>), sent: String) -> TidyLater {
        let draft = draft
        return {
            var draft = draft
            guard let answer = await asking.answer.value, answer != asking.said else { return nil }
            return draft.revise(answer, in: sent)
        }
    }

    private static var tidies: Bool { Integrations.isOn(Integrations.dictationTidy, default: true) }

    private func tidy() async {
        guard let asking = askTidy(), let read else { return }
        phase = .tidying
        self.asking = asking
        let answer = await asking.answer.value
        // Send took it over meanwhile.
        guard self.asking?.answer == asking.answer, phase == .tidying else { return }
        self.asking = nil
        let said = asking.said
        let before = read()
        guard let answer, answer != said, let shown = draft.revise(answer, in: before), let write else { return }
        write(shown)
        guard Self.tidies else { return }
        tidied = Tidied(before: before, after: shown, dictated: said)
        tidiedClear = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.tidied = nil
        }
    }

    private func cancelTidiedUndo() {
        tidiedClear?.cancel()
        tidied = nil
    }

    private func stopped() {
        meter?.cancel()
        phase = .idle
        startedAt = nil
    }

    private func apply(_ transcript: String) {
        guard let read, let write else { return }
        write(draft.apply(draft.whole(transcript), to: read()))
    }

    private func revise(_ transcript: String) -> Bool {
        guard let read, let write, let shown = draft.revise(transcript, in: read()) else { return false }
        write(shown)
        return true
    }

    /// The waveform, the "can't hear you" note, and an engine that stopped by itself.
    private func watch() {
        meter?.cancel()
        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(66))
                guard let self, self.phase == .listening else { return }
                let recording = self.engine == .apple ? self.apple.isListening : self.stretches.isListening
                // The Mac couldn't be reached, Whisper failed or the microphone went away: it says why.
                guard recording else {
                    Haptics.warning()
                    return self.stopped()
                }
                let level = self.engine == .apple ? self.apple.level : self.stretches.level
                self.peak = max(self.peak, level)
                self.cantHear = self.peak < Self.hearsSomething && Date.now.timeIntervalSince(self.startedAt ?? .now) > 5
                self.levels.removeFirst()
                self.levels.append(Self.bar(for: level))
            }
        }
    }

    /// Loudness as a bar's height. The room sits near the bottom and soft speech still shows.
    nonisolated static func bar(for level: Double) -> Double {
        min(1, (max(0, level - 0.004) / 0.05).squareRoot())
    }
}
