import Foundation
import Testing
@testable import Hermit

/// Writes out each stretch as the text it was made from, after a delay, or fails on the one it's told to.
private actor FakeTranscriber: StretchTranscriber {
    var delays: [String: Double] = [:]
    var failOn: String?
    private(set) var asked: [String] = []

    init(delays: [String: Double] = [:], failOn: String? = nil) {
        self.delays = delays
        self.failOn = failOn
    }

    nonisolated func prepare() async {}

    func transcribe(_ wav: Data) async throws -> String {
        let said = String(decoding: wav, as: UTF8.self)
        asked.append(said)
        try await Task.sleep(for: .milliseconds(Int((delays[said] ?? 0) * 1000)))
        if said == failOn { throw DictationFailure(message: "Can't reach your Mac, so dictation stopped.") }
        return said
    }
}

@MainActor
@Suite struct StretchDictationTests {
    @Test func stretchesLandInTheOrderTheyWereSaid() async {
        let dictation = StretchDictation()
        // The first takes longest, and still comes first.
        let fake = FakeTranscriber(delays: ["Book a table": 0.2, "for two": 0.0, "at seven.": 0.05])
        var shown: [String] = []
        let session = dictation.attach(fake) { shown.append($0) }
        for said in ["Book a table", "for two", "at seven."] { dictation.heard(Data(said.utf8), session: session) }
        #expect(dictation.pending == 3)
        await dictation.settle()
        #expect(dictation.transcript == "Book a table for two at seven.")
        #expect(shown == ["Book a table", "Book a table for two", "Book a table for two at seven."])
        #expect(dictation.pending == 0)
    }

    @Test func wordsShowAsTheyAreSaidAndTheFinishedStretchTakesTheirPlace() async {
        let dictation = StretchDictation()
        var shown: [String] = []
        let session = dictation.attach(FakeTranscriber()) { shown.append($0) }
        dictation.heard(Data("First one.".utf8), range: 0..<100, session: session)
        await dictation.settle()
        // Still talking: the last word may be cut short, so it waits.
        await dictation.look(Data("and then we went".utf8), range: 100..<200, settled: false, session: session)
        #expect(shown.last == "First one. and then we")
        // A pause: the last word is whole.
        await dictation.look(Data("and then we went home".utf8), range: 100..<300, settled: true, session: session)
        #expect(shown.last == "First one. and then we went home")
        dictation.heard(Data("And then we went home.".utf8), range: 100..<320, session: session)
        await dictation.settle()
        #expect(shown.last == "First one. And then we went home.")
        // A look that comes back after its stretch finished changes nothing.
        await dictation.look(Data("and then we".utf8), range: 100..<180, settled: false, session: session)
        #expect(shown.last == "First one. And then we went home.")
        #expect(dictation.saying.isEmpty)
    }

    @Test func aFailureStopsAndKeepsWhatWasWritten() async {
        let dictation = StretchDictation()
        let fake = FakeTranscriber(failOn: "for two")
        var shown: [String] = []
        let session = dictation.attach(fake) { shown.append($0) }
        for said in ["Book a table", "for two", "at seven."] { dictation.heard(Data(said.utf8), session: session) }
        await dictation.settle()
        #expect(dictation.transcript == "Book a table")
        #expect(shown == ["Book a table"])
        #expect(dictation.errorText == "Can't reach your Mac, so dictation stopped. What was written out is kept.")
        // What came after the failure is dropped, not sent to a Mac that can't be reached.
        #expect(await fake.asked == ["Book a table", "for two"])
        #expect(!dictation.isBusy)
    }

    @Test func aNewSessionDropsTheOldOnesStretches() async {
        let dictation = StretchDictation()
        let fake = FakeTranscriber(delays: ["old": 0.1])
        var shown: [String] = []
        let old = dictation.attach(fake) { shown.append($0) }
        dictation.heard(Data("old".utf8), session: old)
        let new = dictation.attach(fake) { shown.append($0) }
        dictation.heard(Data("new".utf8), session: old)
        dictation.heard(Data("fresh".utf8), session: new)
        await dictation.settle()
        #expect(shown == ["fresh"])
    }

    @Test func dictatedStretchesFollowTypingInTheComposer() async {
        let dictation = StretchDictation()
        var draft = "Hi"
        var place = DictationDraft(base: draft)
        let session = dictation.attach(FakeTranscriber()) { draft = place.apply($0, to: draft) }
        dictation.heard(Data("book a table".utf8), session: session)
        await dictation.settle()
        #expect(draft == "Hi book a table")
        draft += " for two."
        dictation.heard(Data("at seven".utf8), session: session)
        await dictation.settle()
        #expect(draft == "Hi book a table for two. at seven")
    }
}

@MainActor
@Suite struct DictationSecondPassTests {
    /// A recording where each stretch is its words, a second each, so writing a span out again gives what the test
    /// says it does.
    private func dictation(_ said: [String], seconds: Int = 1, again: String) async -> (StretchDictation, FakeTranscriber) {
        let dictation = StretchDictation()
        let fake = FakeTranscriber()
        let session = dictation.attach(fake, onText: { _ in }, recording: { _ in Data(again.utf8) })
        for (index, words) in said.enumerated() {
            let start = index * seconds * 16_000
            dictation.heard(Data(words.utf8), range: start..<(start + seconds * 16_000), session: session)
        }
        await dictation.settle()
        return (dictation, fake)
    }

    @Test func stretchesReadAsAWholeReplaceTheParts() async {
        let (dictation, _) = await dictation(["Can you move the", "meeting to two", "too late."],
                                             again: "Can you move the meeting to 2? Too late.")
        #expect(await dictation.reread()?.text() == "Can you move the meeting to 2? Too late.")
    }

    /// Reading over in a pause held up the words said after it.
    @Test func nothingIsReadOverWhileListening() async throws {
        let said = ["Can you move the", "meeting to two"]
        let (dictation, fake) = await dictation(said, again: "Can you move the meeting to 2?")
        try await Task.sleep(for: .seconds(2))
        #expect(await fake.asked == said)
        #expect(dictation.transcript == "Can you move the meeting to two")
    }

    @Test func aMadeUpSentenceIsSetAside() async {
        let (dictation, _) = await dictation(["Can you move the", "meeting to two"], again: "Thanks for watching, please subscribe.")
        #expect(await dictation.reread()?.text() == "Can you move the meeting to two")
    }

    @Test func oneStretchIsntReadAgain() async {
        let (dictation, _) = await dictation(["Can you move the meeting"], again: "Something else entirely here")
        #expect(dictation.reread() == nil)
    }

    @Test func aLongDictationIsReadInPartsThatFit() async {
        // Four stretches of 10 s, with 28 s heard at a time: two and two.
        let (dictation, fake) = await dictation(["one two", "three four", "one two", "three four"], seconds: 10,
                                                again: "One two three four.")
        #expect(dictation.reread()?.groups.map(\.count) == [2, 2])
        #expect(await dictation.reread()?.text() == "One two three four. One two three four.")
        #expect(await fake.asked.count == 6)
    }

    @Test func aNewDictationDoesntWaitForTheOldOnesReread() async {
        let (dictation, fake) = await dictation(["Can you move the", "meeting to two"], again: "Can you move the meeting to 2?")
        let reread = dictation.reread()
        dictation.attach(fake, onText: { _ in })
        #expect(await reread?.text() == "Can you move the meeting to two")
        #expect(await fake.asked.count == 2)
    }

    @Test func faithfulMeansMostlyTheSameWords() {
        #expect(DictationRevision.isFaithful("Book a table for Wednesday at 7:30 PM.", to: "book a table for tuesday no wednesday at seven thirty pm"))
        #expect(!DictationRevision.isFaithful("Sure, I booked it.", to: "book a table for tuesday no wednesday at seven thirty pm"))
        #expect(!DictationRevision.isFaithful("", to: "book a table"))
        #expect(DictationRevision.isFaithful("Hello.", to: ""))
    }

    @Test func aDraftWithTypingIsntRevised() {
        var place = DictationDraft(base: "Hi")
        var draft = place.apply("book a table", to: "Hi")
        #expect(place.canRevise(draft))
        #expect(place.revise("Book a table.", in: draft) == "Hi Book a table.")
        draft = "Hi Book a table. Thanks"
        #expect(place.revise("Book a table!", in: draft) == nil)
    }

    @Test func goingOnWhileTidyingKeepsBothAsOnePiece() {
        var first = DictationDraft(base: "Hi")
        let draft = first.apply("book a table", to: "Hi")
        guard var next = first.continued(in: draft) else { Issue.record("not continued"); return }
        // Nothing more was said: the words carried over are still there to tidy.
        #expect(next.dictated == "book a table")
        let more = next.apply(next.whole("for two"), to: draft)
        #expect(more == "Hi book a table for two")
        #expect(next.revise("Book a table for two.", in: more) == "Hi Book a table for two.")
        // Typed after, so the new words start afresh.
        #expect(first.continued(in: draft + " please") == nil)
        #expect(DictationDraft(base: "Hi").continued(in: "Hi") == nil)
    }

    @Test func barsShowSoftSpeechAndKeepTheRoomLow() {
        #expect(DictationController.bar(for: 0) == 0)
        #expect(DictationController.bar(for: 0.005) < 0.2)
        #expect(DictationController.bar(for: 0.012) > 0.35)
        #expect(DictationController.bar(for: 0.5) == 1)
    }
}

/// The recorder dictation uses keeps every sample, and its stretches meet end to end.
@Suite struct WholeSessionListenerTests {
    /// 16 kHz WAV: quiet and tone, in that order. `peak` is the tone's height, out of 32,768.
    private func recording(_ parts: [(seconds: Double, loud: Bool)], peak: Double = 2_400, room: Int16 = 60) throws -> URL {
        var samples: [Int16] = []
        for part in parts {
            for i in 0..<Int(part.seconds * 16_000) {
                let hum = Int16.random(in: -room...room)
                samples.append(part.loud ? Int16(sin(Double(i) * 0.12) * peak) + hum : hum)
            }
        }
        let url = FileManager.default.temporaryDirectory.appending(path: "hermit-dictation-\(UUID().uuidString).wav")
        try UtteranceDetector.wav(samples).write(to: url)
        return url
    }

    @Test(.timeLimit(.minutes(1))) func stretchesMeetEndToEndAndAShortWordIsKept() async throws {
        // A sentence, a pause, then "yes" a quarter of a second long, which a call would drop as a cough.
        let file = try recording([(0.6, false), (1.4, true), (1.2, false), (0.25, true), (1.1, false)])
        defer { try? FileManager.default.removeItem(at: file) }
        let listener = CallListener(detector: StretchDictation.detector(), keepsListening: true, keepsWholeSession: true)
        let got = Got()
        listener.onStretch = { _, range in got.add(range) }
        listener.resume()
        try listener.play(file)
        try await Task.sleep(for: .seconds(5))
        if let last = listener.finishStretch() { got.add(last.1) }
        let ranges = got.ranges
        #expect(ranges.count == 2)
        guard ranges.count == 2 else { return }
        // Each starts a moment before its speech and the second picks up where the trimmed quiet left off.
        #expect(ranges[0].lowerBound <= Int(0.6 * 16_000))
        #expect(ranges[0].upperBound >= Int(2.0 * 16_000))
        #expect(ranges[1].lowerBound <= Int(3.2 * 16_000))
        #expect(ranges[1].upperBound >= Int(3.45 * 16_000))
        // Any span can be had again, for reading it over.
        #expect(listener.audio(ranges[0].lowerBound..<ranges[1].upperBound) != nil)
    }

    /// Measured on an iPhone: a quiet room of 0.0003 to 0.002 and soft speech peaking at 0.006 to 0.012 wrote out
    /// nothing at all, since a call's bar is 0.008.
    @Test(.timeLimit(.minutes(1))) func softSpeechIsWrittenOut() async throws {
        // About 0.006 loud, in a room of about 0.0008.
        let file = try recording([(0.5, false), (1.5, true), (1.2, false)], peak: 280, room: 45)
        defer { try? FileManager.default.removeItem(at: file) }
        let listener = CallListener(detector: StretchDictation.detector(), keepsListening: true, keepsWholeSession: true)
        let got = Got()
        listener.onStretch = { _, range in got.add(range) }
        listener.resume()
        try listener.play(file)
        try await Task.sleep(for: .seconds(3.4))
        if let last = listener.finishStretch() { got.add(last.1) }
        #expect(got.ranges.count == 1)
    }

    /// Speech that comes in bursts too short to set the pause finder off still reaches the transcriber at Stop.
    @Test(.timeLimit(.minutes(1))) func soundThatNeverStartedIsWrittenOutAtStop() async throws {
        var parts: [(seconds: Double, loud: Bool)] = [(0.3, false)]
        for _ in 0..<8 { parts += [(0.1, true), (0.1, false)] }
        let file = try recording(parts + [(0.4, false)], peak: 400, room: 30)
        defer { try? FileManager.default.removeItem(at: file) }
        let listener = CallListener(detector: StretchDictation.detector(), keepsListening: true, keepsWholeSession: true)
        let got = Got()
        listener.onStretch = { _, range in got.add(range) }
        listener.resume()
        try listener.play(file)
        try await Task.sleep(for: .seconds(2.6))
        #expect(got.ranges.isEmpty)
        let last = listener.finishStretch()
        #expect(last != nil)
        #expect((last?.1.count ?? 0) >= Int(1.6 * 16_000))
    }

    /// Most of a sentence is far below its loudest moment. Soft words before and after the loud part aren't quiet,
    /// and used to be trimmed as if they were.
    @Test(.timeLimit(.minutes(1))) func softWordsAroundLouderOnesAreKept() async throws {
        let soft = try recording([(0.5, false), (1.5, true)], peak: 95, room: 12)
        let loud = try recording([(0.8, true)], peak: 400, room: 12)
        let tail = try recording([(1.2, true), (1.0, false)], peak: 95, room: 12)
        let whole = FileManager.default.temporaryDirectory.appending(path: "hermit-dictation-\(UUID().uuidString).wav")
        defer { for file in [soft, loud, tail, whole] { try? FileManager.default.removeItem(at: file) } }
        var samples: [Int16] = []
        for file in [soft, loud, tail] {
            samples += try Data(contentsOf: file).dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        }
        try UtteranceDetector.wav(samples).write(to: whole)
        let listener = CallListener(detector: StretchDictation.detector(), keepsListening: true, keepsWholeSession: true)
        let got = Got()
        listener.onStretch = { _, range in got.add(range) }
        listener.resume()
        try listener.play(whole)
        try await Task.sleep(for: .seconds(5.6))
        if let last = listener.finishStretch() { got.add(last.1) }
        #expect((got.ranges.first?.lowerBound ?? .max) <= Int(0.5 * 16_000))
        #expect((got.ranges.last?.upperBound ?? 0) >= Int(4.0 * 16_000))
    }

    @Test func aSilentRecordingStillGivesNothing() throws {
        let listener = CallListener(detector: StretchDictation.detector(), keepsListening: true, keepsWholeSession: true)
        listener.resume()
        #expect(listener.finishStretch() == nil)
    }

    private final class Got: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [Range<Int>] = []
        func add(_ range: Range<Int>) { lock.withLock { list.append(range) } }
        var ranges: [Range<Int>] { lock.withLock { list } }
    }
}

@Suite struct DictationPiecesTests {
    @Test func whispersNotesAboutSoundsAreDropped() {
        #expect(DictationPieces.clean(" [BLANK_AUDIO] ") == "")
        #expect(DictationPieces.clean("(wind blowing)") == "")
        #expect(DictationPieces.clean("♪ ♪") == "")
        #expect(DictationPieces.clean("<|startoftranscript|> Hello  there.") == "Hello there.")
        // Words in brackets mid-sentence stay; only a piece that's nothing but a note goes.
        #expect(DictationPieces.clean("Call Sam (the plumber) tomorrow") == "Call Sam (the plumber) tomorrow")
    }

    @Test func piecesJoinWithOneSpace() {
        var pieces = DictationPieces()
        pieces.add("Remind me")
        pieces.add("[BLANK_AUDIO]")
        pieces.add("  to call mom. ")
        #expect(pieces.text == "Remind me to call mom.")
    }
}

@Suite struct DictationListenerTests {
    @Test func stoppingMidSentenceKeepsWhatWasSaid() {
        var detector = StretchDictation.detector()
        for _ in 0..<50 { _ = detector.feed(level: 0.06, seconds: 0.02) }
        #expect(detector.inSpeech)
        let words = detector.finish()
        #expect(words)
        #expect(!detector.inSpeech)
        // A bump isn't words.
        for _ in 0..<8 { _ = detector.feed(level: 0.06, seconds: 0.02) }
        let bump = detector.finish()
        #expect(!bump)
    }

    @Test func aRoomWithAHumStillHasPauses() {
        // A hum well over the lowest bar, with speech over it, then only the hum.
        var detector = StretchDictation.detector()
        var outcomes: [UtteranceDetector.Outcome] = []
        for _ in 0..<40 { outcomes.append(detector.feed(level: 0.003, seconds: 0.1)) }
        for _ in 0..<20 { outcomes.append(detector.feed(level: 0.012, seconds: 0.1)) }
        #expect(detector.inSpeech)
        for _ in 0..<10 { outcomes.append(detector.feed(level: 0.003, seconds: 0.1)) }
        #expect(!detector.inSpeech)
        #expect(outcomes.contains(.ended))
        #expect(detector.noiseFloor > 0.0025)
    }

    @Test func softSpeechStartsAStretchFromTheFirstWord() {
        var detector = StretchDictation.detector()
        #expect(detector.feed(level: 0.0025, seconds: 0.1) == .none)
        #expect(detector.feed(level: 0.0025, seconds: 0.1) == .started)
    }

    @Test func looksSpreadOutAsASentenceGrows() {
        #expect(StretchDictation.liveStep(at: 16_000 * 2) == StretchDictation.liveStep)
        #expect(StretchDictation.liveStep(at: 16_000 * 20) == 16_000 * 2)
    }

    @Test func aStretchIsCutBeforeWhispersWindow() {
        #expect(StretchDictation.detector().maxLength < 30)
    }

    @Test func wavBecomesSamples() {
        let samples = WhisperEngine.samples(fromWAV: UtteranceDetector.wav([0, 16_384, -32_768]))
        #expect(samples == [0, 0.5, -1])
        #expect(WhisperEngine.samples(fromWAV: Data()) == [])
    }

    @Test func theDefaultIsApple() {
        let saved = UserDefaults.standard.string(forKey: DictationEngine.key)
        defer { UserDefaults.standard.set(saved, forKey: DictationEngine.key) }
        UserDefaults.standard.removeObject(forKey: DictationEngine.key)
        #expect(DictationEngine.chosen == .apple)
        UserDefaults.standard.set("nonsense", forKey: DictationEngine.key)
        #expect(DictationEngine.chosen == .apple)
        UserDefaults.standard.set("whisper", forKey: DictationEngine.key)
        #expect(DictationEngine.chosen == .whisper)
    }

    @Test func modelsAreOfferedWithTheirSizes() {
        #expect(WhisperModel.offered.map(\.size) == ["147 MB", "486 MB", "627 MB"])
        let folder = WhisperLibrary.folder(for: "openai_whisper-base")
        #expect(folder.path.hasSuffix("Whisper/models/argmaxinc/whisperkit-coreml/openai_whisper-base"))
    }
}

/// Downloads a real model, writes out real speech and deletes the model. Off unless HERMIT_WHISPER_AUDIO names a
/// folder of 16 kHz WAV files with a .txt of what each says (run with TEST_RUNNER_HERMIT_WHISPER_AUDIO=...), since
/// it downloads 147 MB and more.
@MainActor
@Suite struct WhisperLiveTests {
    nonisolated static let audio = ProcessInfo.processInfo.environment["HERMIT_WHISPER_AUDIO"]
    nonisolated static let models = (ProcessInfo.processInfo.environment["HERMIT_WHISPER_MODELS"] ?? "openai_whisper-base")
        .split(separator: ",").map(String.init)

    @Test(.enabled(if: audio != nil), .timeLimit(.minutes(30)))
    func downloadWriteOutAndDelete() async throws {
        let library = WhisperLibrary.shared
        let folder = URL(filePath: Self.audio ?? "")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }.sorted { $0.path < $1.path }
        for id in Self.models {
            let model = try #require(WhisperModel.named(id))
            var clock = ContinuousClock.now
            library.download(model)
            while library.states[id] != .installed {
                if case .failed(let reason) = library.states[id] { Issue.record("\(id): \(reason)"); return }
                try await Task.sleep(for: .milliseconds(200))
            }
            print("whisper \(id): downloaded and prepared in \(ContinuousClock.now - clock)")
            let backedUp = try WhisperLibrary.root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
            #expect(backedUp == true)
            #expect(library.chosen != nil)

            let transcriber = WhisperTranscriber(model: model)
            clock = .now
            await transcriber.prepare()
            print("whisper \(id): loaded in \(ContinuousClock.now - clock)")
            for file in files {
                let wav = try Data(contentsOf: file)
                let expected = (try? String(contentsOf: file.deletingPathExtension().appendingPathExtension("txt"), encoding: .utf8)) ?? ""
                for attempt in 0..<2 {
                    clock = .now
                    let text = try await transcriber.transcribe(wav)
                    let seconds = Double(wav.count - 44) / 32_000
                    print("whisper \(id) \(file.lastPathComponent) #\(attempt) (\(String(format: "%.1f", seconds)) s of speech): " +
                          "\(ContinuousClock.now - clock) -> \(DictationPieces.clean(text))")
                    let words = { (s: String) in s.lowercased().split { !$0.isLetter && !$0.isNumber } }
                    let missed = Set(words(expected)).subtracting(words(text))
                    #expect(missed.count <= 2, "\(id) missed \(missed) in \(file.lastPathComponent)")
                }
            }
            library.delete(model)
            #expect(!WhisperLibrary.isInstalled(id))
            #expect(library.states[id] == .absent)
        }
        #expect(!FileManager.default.fileExists(atPath: WhisperLibrary.root.path))
    }
}

/// Send never waits on the Mac's tidy: the message goes at once and takes the tidy along, for as long as it's
/// worth waiting. Timings are loose: CI runs these beside other suites on a busy Mac.
@MainActor
struct StagedTidyTests {
    @Test func aQuickTidyIsUsed() async {
        let tidied = await ChatModel.tidied({
            try? await Task.sleep(for: .milliseconds(50))
            return "Book the room for Tuesday."
        }, wait: .seconds(20))
        #expect(tidied == "Book the room for Tuesday.")
    }

    @Test nonisolated func aSlowTidyIsLeftBehind() async {
        let clock = ContinuousClock.now
        let tidied = await ChatModel.tidied({
            try? await Task.sleep(for: .seconds(120))
            return "Too late."
        }, wait: .milliseconds(200))
        #expect(tidied == nil)
        #expect(ContinuousClock.now - clock < .seconds(60))
    }

    @Test nonisolated func noTidyMeansTheWordsAsSaid() async {
        let clock = ContinuousClock.now
        #expect(await ChatModel.tidied({ nil }, wait: .seconds(120)) == nil)
        #expect(ContinuousClock.now - clock < .seconds(60))
    }

    // Measure on the generic executor: unrelated voice suites can block the main actor while the
    // headless simulator initializes audio. That delay is not time spent waiting for the tidy request.
    @Test nonisolated func deadlineDoesNotWaitForAnIndependentRequest() async {
        // A request far longer than the limit tells the two apart, however slow the machine is.
        // The production closure awaits an already-running request. Cancelling the waiter does not
        // cancel that request, unlike the sleep directly inside a task-group child in the test above.
        let request = Task<String?, Never> {
            try? await Task.sleep(for: .seconds(120))
            return "Too late."
        }
        defer { request.cancel() }
        let clock = ContinuousClock.now
        let result = await ChatModel.tidied({ await request.value }, wait: .milliseconds(50))
        #expect(result == nil)
        #expect(ContinuousClock.now - clock < .seconds(60))
    }

    @Test nonisolated func cancellingTheWaitDoesNotWaitForTheRequest() async {
        let request = Task<String?, Never> {
            try? await Task.sleep(for: .seconds(120))
            return "Too late."
        }
        defer { request.cancel() }
        let waiter = Task { await ChatModel.tidied({ await request.value }, wait: .seconds(60)) }
        try? await Task.sleep(for: .milliseconds(50))
        let clock = ContinuousClock.now
        waiter.cancel()
        let result = await waiter.value
        #expect(result == nil)
        #expect(ContinuousClock.now - clock < .seconds(60))
    }

    @Test func sendWithNothingDictatedGoesAtOnce() {
        let dictation = DictationController()
        var called = false
        dictation.send { later in
            called = true
            #expect(later == nil)
        }
        #expect(called)
        #expect(!dictation.holdsSend)
    }
}
