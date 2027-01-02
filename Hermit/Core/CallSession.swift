import AVFoundation
import CallKit
import Foundation
import Observation

/// A phone call with a bot. A voice talks to you, hands jobs to the real bot in its Bot Chat, keeps you
/// posted while it works, and speaks back a short summary. The voice is GPT-Live, the Mac's, or this
/// device's (see `CallVoice`); everything else here is shared. See docs/VOICE.md.
@MainActor
@Observable
final class CallSession: NSObject {
    static let shared = CallSession()

    enum Phase: Equatable {
        case idle, connecting, listening, working, ended
    }

    private(set) var phase = Phase.idle
    private(set) var bot: Bot?
    private(set) var isMuted = false
    private(set) var isSpeakerOn = false
    private(set) var isAgentSpeaking = false
    private(set) var errorText: String?
    /// Recent loudness, newest last, which the call bar draws as a moving waveform.
    private(set) var waveform = [Double](repeating: 0, count: 16)
    private(set) var isUserSpeaking = false
    /// True while a tap on the call bar would stop the voice and listen. Only local voices offer it.
    private(set) var canInterrupt = false
    /// True while a local voice works out what to say.
    private(set) var isThinking = false

    var isActive: Bool { phase != .idle && phase != .ended }
    /// The bot whose chat is on screen. Its chat shows the full call bar, so the strip that follows you
    /// around the app stays out of it.
    var shownChat: Bot.ID?
    var started: Date { callStarted }

    @ObservationIgnored private var voice: CallVoice?
    @ObservationIgnored private var chat: ChatModel?
    @ObservationIgnored private var service = CallService.api
    @ObservationIgnored private let typing = TypingSound()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var meter: Task<Void, Never>?
    @ObservationIgnored private var callID = UUID()
    /// How far connecting has got, so a call that never connects can say where it stopped.
    @ObservationIgnored private var step = ConnectStep.phone { didSet { stepStarted = .now } }
    @ObservationIgnored private var stepStarted = Date.now
    @ObservationIgnored private var patience: Task<Void, Never>?
    @ObservationIgnored private let controller = CXCallController()
    @ObservationIgnored private lazy var provider: CXProvider = {
        let configuration = CXProviderConfiguration()
        configuration.supportsVideo = false
        configuration.maximumCallGroups = 1
        configuration.maximumCallsPerCallGroup = 1
        configuration.supportedHandleTypes = [.generic]
        let provider = CXProvider(configuration: configuration)
        provider.setDelegate(self, queue: nil)
        return provider
    }()

    // Conversation state
    @ObservationIgnored private var heard = ""
    /// What was said on the call, saved to the chat when it ends.
    @ObservationIgnored private var transcript: [CallRecord.Line] = []
    @ObservationIgnored private var lastAgentSpeech = Date.distantPast
    @ObservationIgnored private var lastUserSpeech = Date.distantPast
    @ObservationIgnored private var callStarted = Date.now

    // Job state
    @ObservationIgnored private var jobStarted: Date?
    @ObservationIgnored private var nextUpdate = Date.distantFuture
    @ObservationIgnored private var updatesSent = 0
    @ObservationIgnored private var lastUpdate = ""
    @ObservationIgnored private var typingOn = false
    @ObservationIgnored private var promptSpoken: String?
    @ObservationIgnored private var hasContext = false
    /// A short picture of the chat, handed over when the call opens, since GPT-Live weighs its instructions below
    /// its own persona and a call opened knowing neither its name nor the chat.
    @ObservationIgnored private var openingContext: String?

    // A call a bot started: ringing until you answer, then why it called, for its first words.
    @ObservationIgnored private var ringing: IncomingCalls.Call?
    @ObservationIgnored private var callReason: String?
    /// What the bot wrote before it rang, said as the call opens.
    @ObservationIgnored private var callSaid: String?
    /// The routine that rang, named in the greeting.
    @ObservationIgnored private var callRoutine: String?
    @ObservationIgnored private var isIncoming = false
    /// Each step of this call and when, sent to the Mac when it ends so a call that stalls shows where.
    /// Steps and timings only, never words.
    @ObservationIgnored private var trace: [String] = []
    @ObservationIgnored private var heardOnce = false
    @ObservationIgnored private var saidOnce = false
    /// How long a bot's call rings before it counts as missed.
    private static let ringFor: Duration = .seconds(45)

    private static let maxCall: TimeInterval = 30 * 60
    enum ConnectStep {
        /// Waiting for you to allow the microphone (on a Mac), for the phone's call system, then for the
        /// Mac's answer, then for sound to flow.
        case permission, phone, mac, service

        /// How long each may take before the call gives up. The Mac's answer has its own 40 second limit.
        var limit: TimeInterval {
            switch self {
            case .permission: 120
            case .phone: 10
            case .mac: 45
            case .service: 20
            }
        }

        var problem: String {
            switch self {
            case .permission: "Hermit needs the microphone for calls. Allow it in System Settings, under Privacy & Security."
            case .phone: "This device didn't start the call. Restart Hermit and try again."
            case .mac: "Your \(Host.name) didn't answer the call in time."
            case .service: "The call was set up but couldn't connect from this network. Try another Wi-Fi or mobile data."
            }
        }
    }
    private nonisolated static let summaryLimit = 700

    /// Calls the chat's bot, or with `answering`, takes the call that bot started, already on the call screen.
    func start(chat: ChatModel, answering: IncomingCalls.Call? = nil) {
        guard !isActive else { return }
        guard AppStore.shared.voicePrefs(for: chat.bot.profile).calls else {
            errorText = "Voice calls are off for this bot."
            return
        }
        let chosen = CallService.chosen ?? CallService(rawValue: VoiceCatalog.defaultBilling) ?? .api
        // Apple's service runs only where Apple Intelligence does. It never falls back to plain dictation.
        if chosen == .apple, let problem = AppleCallSupport.problem {
            errorText = problem
            return
        }
        self.chat = chat
        bot = chat.bot
        #if DEBUG
        // HERMES_CALL=fake holds a call open with no voice, to check the call's bar and strip for free.
        if ProcessInfo.processInfo.environment["HERMES_CALL"] == "fake" {
            callStarted = .now
            phase = .listening
            return
        }
        #endif
        service = chosen
        voice = makeVoice(chosen)
        phase = .connecting
        errorText = nil
        isMuted = false
        isSpeakerOn = false
        heard = ""
        transcript = []
        jobStarted = nil
        callStarted = .now
        trace = []
        heardOnce = false
        saidOnce = false
        callID = answering?.id ?? UUID()
        isIncoming = answering != nil
        callReason = answering.map { $0.reason.isEmpty ? "you wanted to talk" : $0.reason }
        callSaid = answering.flatMap { $0.said.isEmpty ? nil : $0.said }
        callRoutine = answering.flatMap { $0.routine.isEmpty ? nil : $0.routine }
        mark(answering == nil ? "calling, \(chosen.rawValue)" : "answered, \(chosen.rawValue)")
        step = .phone
        patience?.cancel()
        patience = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, self.phase == .connecting else { return }
                if Date.now.timeIntervalSince(self.stepStarted) > self.step.limit { return self.fail(self.step.problem) }
            }
        }
        guard Self.usesCallKit else {
            // The first call asks for the microphone, and that question can sit unanswered for a while.
            step = .permission
            Task {
                var allowed = await AVAudioApplication.requestRecordPermission()
                #if DEBUG
                // HERMES_CALL=nomic connects without a microphone, on a Mac that has none.
                if ProcessInfo.processInfo.environment["HERMES_CALL"] == "nomic" { allowed = true }
                #endif
                guard allowed else { return fail(ConnectStep.permission.problem) }
                step = .phone
                await connect()
            }
            return
        }
        if chosen.isLive { LiveVoice.prepareForCallKit() } else { VoiceLink.releaseCallKitAudio() }
        if answering != nil {
            // Already on the call screen: CallKit hands over the audio once the answer is fulfilled. The voice
            // connects at once; waiting for the chat to load first could outlast the call's patience.
            Task { await connect() }
            Task { await chat.load() }
            return
        }
        let handle = CXHandle(type: .generic, value: chat.bot.name)
        let action = CXStartCallAction(call: callID, handle: handle)
        action.isVideo = false
        _ = provider
        controller.request(CXTransaction(action: action)) { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in self?.fail("The call couldn't start") }
        }
    }

    /// The system's call screen and audio handling. A Mac and the simulator have neither, so a call there
    /// is plain audio that the app starts and stops itself.
    private static var usesCallKit: Bool {
        #if targetEnvironment(simulator) || targetEnvironment(macCatalyst)
        false
        #else
        true
        #endif
    }

    private func makeVoice(_ service: CallService) -> CallVoice {
        switch service {
        case .api, .subscription: LiveVoice()
        case .mac: LocalVoice(brain: MacCallBrain(), usesCallKit: Self.usesCallKit)
        case .apple: LocalVoice(brain: AppleCallSupport.brain(), usesCallKit: Self.usesCallKit)
        }
    }

    func hangUp() {
        guard isActive else { return }
        guard Self.usesCallKit else { return finish() }
        controller.request(CXTransaction(action: CXEndCallAction(call: callID))) { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in self?.finish() }
        }
    }

    func toggleMute() {
        isMuted.toggle()
        voice?.setMuted(isMuted)
    }

    func toggleSpeaker() {
        guard let voice else { return }
        isSpeakerOn = voice.setSpeaker(!isSpeakerOn)
    }

    /// A tap on the call bar: the voice stops mid-sentence and listens. GPT-Live hears interruptions itself.
    func interrupt() {
        guard let voice, voice.canInterrupt else { return }
        voice.interrupt()
        lastAgentSpeech = .distantPast
        Haptics.tap()
    }

    private func connect() async {
        guard let chat, let bot, voice != nil else { return }
        do {
            guard let api = AppStore.shared.api(for: bot.profile) else { throw APIError(status: 0, message: "This bot isn't paired") }
            step = .mac
            mark("asking the \(Host.name)")
            let briefing = "You're on a phone call as \(bot.name), speaking for the Hermes bot of that name. Keep every reply to a sentence or two."
            let shares = AppStore.shared.voicePrefs(for: bot.profile).shareContext
            let context = shares ? callContext(chat) : nil
            let waiting = chat.bot.sessionId.flatMap { AppStore.shared.inbox[$0] }?.needs.map(\.label) ?? []
            let status = shares ? CallContext.status(needs: waiting, working: chat.isRunning ? chat.liveStatus : nil) : nil
            hasContext = context != nil
            openingContext = shares ? CallContext.brief(lines: chat.lines, needs: waiting, working: chat.isRunning ? chat.liveStatus : nil,
                                                        budget: Self.contextLimit) : nil
            // Until someone picks a service, use one that's actually set up, then remember it.
            if CallService.chosen == nil, let found = try? await api.voiceStatus() {
                let first = VoiceCatalog.firstChoice(apiKey: found.api.available, subscription: found.subscription.available)
                UserDefaults.standard.set(first, forKey: "voiceBilling")
                if let picked = CallService(rawValue: first), picked != service {
                    service = picked
                    voice = makeVoice(picked)
                }
            }
            guard let voice else { return }
            // Only this call's own voice: one still closing can't end the call after it.
            voice.onEvent = { [weak self, weak voice] event in
                guard let self, let voice, self.voice === voice else { return }
                self.handle(event)
            }
            try await voice.connect(CallSetup(api: api, bot: bot, service: service, briefing: briefing, context: context,
                                              session: shares ? chat.bot.sessionId : nil, status: status))
            mark("voice set up")
            if phase == .connecting { step = .service }
        } catch {
            fail(AppStore.friendly(error))
        }
    }

    /// Built from what the chat already has loaded, so it adds no wait to the call.
    private func callContext(_ chat: ChatModel) -> String? {
        let session = chat.bot.sessionId.flatMap { AppStore.shared.inbox[$0] }
        return CallContext.brief(lines: chat.lines, needs: session?.needs.map(\.label) ?? [],
                                 working: chat.isRunning ? chat.liveStatus : nil)
    }

    private func opened() {
        mark("connected")
        guard phase == .connecting else { return }
        patience?.cancel()
        phase = .listening
        // Again here, because WebRTC can reset the route while it connects.
        isSpeakerOn = voice?.startOnSpeakerIfNeeded() ?? false
        if Self.usesCallKit, !isIncoming { provider.reportOutgoingCall(with: callID, connectedAt: .now) }
        startTicker()
        startMeter()
        // The model doesn't speak first, so give it a line to open with.
        if let callSaid {
            // The bot rang with something already written, such as the morning brief. It's handed over here,
            // as text to say, because GPT-Live weighs its own prompt above the call's instructions.
            for piece in Self.opening(saying: callSaid, name: bot?.name ?? "Hermes", routine: callRoutine) { speak(piece) }
        } else if let callReason {
            // The bot rang them, so it speaks first and says why.
            speak("You called them, and they just answered. You called because: \(callReason). Greet them in a few words and say why you called in a sentence or two, using your chat for the details.")
        } else {
            speak(Self.answering(name: bot?.name ?? "Hermes", context: openingContext))
        }
        Haptics.success()
    }

    /// GPT-Live takes at most 500 tokens in each piece of text sent during a call. About four characters make a
    /// token in English, so pieces stay near 350 tokens, with room for the words around them.
    nonisolated static let pieceLimit = 1400

    /// The first things said on a call the bot started with something already written, in order. A short
    /// greeting goes first on its own, so the caller hears a voice at once while the rest is taken in; a whole
    /// brief before the first word kept them waiting about thirteen seconds. It's ready, so nothing is looked up
    /// and nothing is added that isn't in it. A long one goes in parts.
    nonisolated static func opening(saying text: String, name: String, routine: String?) -> [String] {
        let parts = pieces(text, limit: pieceLimit)
        let greeting = routine.map { "Hi, this is \(name) calling with your \(lowered($0))." } ?? "Hi, this is \(name)."
        let whole = parts.count == 1 ? "" : " It comes in \(parts.count) parts: tell them every part, in order, as one."
        var said = ["You called them, and they just answered. Say exactly this, and nothing more yet: \(greeting)",
                    "Straight after your greeting, without waiting for them, tell them what you called about, which you "
            + "already prepared.\(whole) Tell all of it in your own spoken words, keeping every name, time and number "
            + "exact. Don't greet them again, don't look anything up and don't add anything that isn't in it. Then ask "
            + "if they need anything else.\n\n" + parts[0]]
        for (index, part) in parts.enumerated().dropFirst() {
            said.append("Part \(index + 1) of \(parts.count) of what you called to tell them. Carry straight on:\n\n" + part)
        }
        return said
    }

    /// What the chat may add to the opening of a call the owner made, so the whole opening fits in one piece.
    nonisolated static let contextLimit = 1000

    /// The opening of a call the owner made. Their name and the chat go here as well as in the instructions,
    /// because GPT-Live follows text sent during the call and answered as ChatGPT, knowing nothing of the chat,
    /// with both only in its instructions. It's one piece, so the greeting isn't held up and nothing in the
    /// background gets read out as a reply of its own.
    nonisolated static func answering(name: String, context: String?) -> String {
        var said = "You are \(name), the caller's own assistant, not ChatGPT: whenever you name yourself on this call, "
            + "you're \(name). The caller just connected. Say exactly this, and nothing more, then wait for them: "
            + "\"Hi, it's \(name).\""
        if let context, !context.isEmpty {
            said += " Don't mention any of what follows unless they bring it up; it's what you two were last doing, "
                + "so you're caught up.\n\n" + String(context.prefix(contextLimit + 200))
        }
        return said
    }

    /// "Morning brief" reads as "your morning brief", but a name such as "PR digest" keeps its capitals.
    nonisolated static func lowered(_ title: String) -> String {
        guard let first = title.first, first.isUppercase else { return title }
        let second = title.dropFirst().first
        return second.map { $0.isUppercase } == true ? title : first.lowercased() + title.dropFirst()
    }

    /// Splits text into pieces of at most `limit` characters, between sentences where it can, then between words.
    nonisolated static func pieces(_ text: String, limit: Int) -> [String] {
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { sentence, _, _, _ in
            if let sentence { sentences.append(sentence) }
        }
        if sentences.isEmpty { sentences = [text] }
        var pieces: [String] = []
        var current = ""
        func add(_ chunk: String) {
            if current.count + chunk.count > limit, !current.isEmpty {
                pieces.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current = ""
            }
            current += chunk
        }
        for sentence in sentences {
            if sentence.count <= limit {
                add(sentence)
            } else {
                for word in sentence.split(separator: " ", omittingEmptySubsequences: false) {
                    add(String(word.prefix(limit - 1)) + " ")
                }
            }
        }
        let last = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !last.isEmpty || pieces.isEmpty { pieces.append(last) }
        return pieces
    }

    private func handle(_ event: CallVoiceEvent) {
        switch event {
        case .opened:
            opened()
        case .heard(let text):
            if !heardOnce { heardOnce = true; mark("heard you") }
            lastUserSpeech = .now
            heard += text
            note(text, who: "you")
        case .said(let text):
            if !saidOnce { saidOnce = true; mark("spoke") }
            lastAgentSpeech = .now
            note(text, who: "bot")
        case .delegate(_, let request):
            startJob(request: request)
        case .closed:
            // The voice service hung up. The phone has to be told, or its call screen stays up with the
            // microphone on and nobody there.
            if isActive, Self.usesCallKit { provider.reportCall(with: callID, endedAt: .now, reason: .remoteEnded) }
            finish()
        case .lost(let problem):
            VoiceLog.note("call: lost: \(problem)")
            fail(problem)
        }
    }

    /// The voice hands a job over with its own wording, or nil for "what the caller just said".
    private func startJob(request given: String?) {
        let request = (given ?? heard).trimmingCharacters(in: .whitespacesAndNewlines)
        heard = ""
        guard !request.isEmpty, let chat else { return }
        phase = .working
        jobStarted = .now
        updatesSent = 0
        lastUpdate = ""
        promptSpoken = nil
        nextUpdate = Date(timeIntervalSinceNow: 12)
        chat.onReply = { [weak self] reply in self?.jobFinished(reply) }
        // If the bot is already on something, the owner's choice for calls decides what this does to it.
        chat.send(request + HermesAPI.appMarker, mode: BusySend.forVoice)
    }

    private func jobFinished(_ reply: String) {
        stopTyping()
        jobStarted = nil
        phase = .listening
        speak("The job is done. Tell the caller this in your own words, briefly: \(Self.summary(of: reply))", endsJob: true)
    }

    /// Prefers the line the bot wrote for speech. The full reply stays in the chat.
    nonisolated static func summary(of reply: String) -> String {
        if let match = reply.firstMatch(of: /\[Spoken summary\]\s*(.+)/.dotMatchesNewlines()) {
            return String(String(match.1).prefix(summaryLimit))
        }
        return String(ChatModel.clean(reply).replacing(/[*_#`]/, with: "").prefix(summaryLimit))
    }

    /// Runs once a second: keeps updates, the typing sound and call limits in step.
    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                // AirPods or Control Center can move the audio without this button.
                self?.isSpeakerOn = self?.voice?.isOnSpeaker ?? false
                self?.tick()
            }
        }
    }

    private func startMeter() {
        meter?.cancel()
        meter = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(90))
                await self?.sampleAudio()
            }
        }
    }

    private func sampleAudio() async {
        guard let voice else { return }
        let levels = await voice.levels()
        if canInterrupt != voice.canInterrupt { canInterrupt = voice.canInterrupt }
        if isThinking != voice.isThinking { isThinking = voice.isThinking }
        // Audio levels are linear, so the square root makes quiet speech visible.
        var input = isMuted ? 0 : (levels.input ?? 0).squareRoot()
        let output = (levels.output ?? 0).squareRoot()
        // If WebRTC reports no mic level, words arriving still prove you're talking.
        if levels.input == nil || input < 0.02, !isMuted, Date.now.timeIntervalSince(lastUserSpeech) < 0.5 {
            input = Double.random(in: 0.3...0.7)
        }
        isUserSpeaking = input > 0.08 && input >= output
        if output > 0.05 { lastAgentSpeech = .now }
        waveform.removeFirst()
        waveform.append(min(1, max(input, output) * 1.6))
    }

    private func tick() {
        let now = Date.now
        isAgentSpeaking = now.timeIntervalSince(lastAgentSpeech) < 1.2
        if now.timeIntervalSince(callStarted) > Self.maxCall { return hangUp() }
        guard let started = jobStarted, let chat else { return }

        // A stopped or failed turn sends no reply.
        if !chat.isRunning, now.timeIntervalSince(started) > 3 {
            jobStarted = nil
            phase = .listening
            stopTyping()
            speak("The job ended without a result. Tell the caller briefly.", endsJob: true)
            return
        }

        let userTalking = now.timeIntervalSince(lastUserSpeech) < 4
        if !typingOn, now.timeIntervalSince(started) > 1.5, UserDefaults.standard.object(forKey: "typingSound") as? Bool ?? true {
            typingOn = true
            typing.start()
        }
        if typingOn { typing.duck(isAgentSpeaking || userTalking) }

        if let control = chat.pendingControl, promptSpoken != control.promptId {
            promptSpoken = control.promptId
            speak("Tell the caller you need their OK on the phone screen for this: \(control.choosesJobs ? "the jobs it wants to schedule" : control.description ?? control.question ?? "the next step").")
            return
        }

        guard now >= nextUpdate, !isAgentSpeaking, !userTalking, chat.pendingControl == nil else { return }
        let status = chat.liveStatus
        updatesSent += 1
        // Real progress only. With nothing new, it just says it's still going.
        let line = status == lastUpdate || ActivityNarrator.thinkingPhrases.contains(status) ? "still working on it" : status
        lastUpdate = status
        speak("Progress update, not finished yet: \(line). Say so in a few casual words, and don't repeat yourself.")
        nextUpdate = now.addingTimeInterval(updatesSent < 3 ? 22 : 40)
    }

    /// Hands text to the voice to say in its own words.
    private func speak(_ text: String, endsJob: Bool = false) {
        voice?.say(text, endsJob: endsJob)
    }

    private func stopTyping() {
        if typingOn { typing.stop() }
        typingOn = false
    }

    private func fail(_ message: String) {
        mark("failed at \(step): \(message)")
        VoiceLog.note("call: failed while \(phase), step \(step): \(message)")
        guard isActive else { return }
        errorText = message
        hangUp()
        finish()
    }

    /// Pieces of one turn arrive separately, so consecutive ones from the same speaker join up.
    private func note(_ text: String, who: String) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let last = transcript.last, last.who == who {
            transcript[transcript.count - 1].text = (last.text + (last.text.hasSuffix(" ") ? "" : " ") + text)
                .trimmingCharacters(in: .whitespaces)
        } else {
            transcript.append(.init(who: who, text: text.trimmingCharacters(in: .whitespaces)))
        }
    }

    private func saveTranscript() {
        guard !transcript.isEmpty, let chat, let session = chat.bot.sessionId,
              let api = AppStore.shared.api(for: chat.bot.profile) else { return }
        let record = CallRecord(session: session, started: callStarted.timeIntervalSince1970,
                                seconds: Int(Date.now.timeIntervalSince(callStarted)), lines: transcript)
        transcript = []
        Task {
            try? await api.saveCall(record)
            chat.addCall(record)
        }
    }

    private func mark(_ what: String) {
        let seconds = String(format: "%.1f", Date.now.timeIntervalSince(callStarted))
        trace.append("\(what) \(seconds)s")
        VoiceLog.note("call: \(what) at \(seconds) s")
    }

    private func sendTrace() {
        guard !trace.isEmpty, let bot, let api = AppStore.shared.api(for: bot.profile) else { return }
        let lines = trace
        trace = []
        Task { try? await api.sendCallTrace(lines) }
    }

    /// A bot's call, put on the call screen. Every push must become a call, so one that can't be taken here
    /// (another call, a bot that isn't paired, calls turned off) still rings for an instant and ends as failed.
    func reportIncoming(_ call: IncomingCalls.Call, completion: @escaping () -> Void) {
        _ = provider
        let update = CXCallUpdate()
        let shown = call.shown(locked: AppLock.isOn)
        update.remoteHandle = CXHandle(type: .generic, value: shown.handle)
        update.localizedCallerName = shown.name
        update.hasVideo = false
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        let store = AppStore.shared
        let takeable = !isActive && ringing == nil
            && store.bots.contains { $0.profile == call.profile && $0.usesBotChat }
            && store.voicePrefs(for: call.profile).calls
        // PushKit's handler, called once on the main thread.
        nonisolated(unsafe) let completion = completion
        provider.reportNewIncomingCall(with: call.id, update: update) { [weak self] error in
            Task { @MainActor in
                defer { completion() }
                guard let self, error == nil else { return }
                guard takeable else {
                    return self.provider.reportCall(with: call.id, endedAt: .now, reason: .failed)
                }
                self.ringing = call
                Task {
                    try? await Task.sleep(for: Self.ringFor)
                    guard self.ringing?.id == call.id else { return }
                    self.ringing = nil
                    self.provider.reportCall(with: call.id, endedAt: .now, reason: .unanswered)
                }
            }
        }
    }

    /// Answered on the call screen: the bot's chat opens behind it, and the call connects.
    private func answer(_ id: UUID) -> Bool {
        guard let call = ringing, call.id == id,
              let bot = AppStore.shared.bots.first(where: { $0.profile == call.profile && $0.usesBotChat }) else { return false }
        ringing = nil
        let store = AppStore.shared
        // Another call that started while this one rang keeps the line, and this one fails rather than
        // connecting with nothing behind it.
        guard !isActive else { return false }
        start(chat: store.chat(for: bot), answering: call)
        guard isActive, callID == id else { return false }
        store.pendingOpen = ChatOpening(profile: call.profile, session: call.session)
        return true
    }

    private func finish() {
        guard phase != .idle else { return }
        mark("ended")
        sendTrace()
        saveTranscript()
        patience?.cancel()
        ticker?.cancel()
        meter?.cancel()
        waveform = [Double](repeating: 0, count: 16)
        isUserSpeaking = false
        canInterrupt = false
        isThinking = false
        stopTyping()
        voice?.close()
        voice = nil
        chat?.onReply = nil
        jobStarted = nil
        callReason = nil
        callSaid = nil
        openingContext = nil
        callRoutine = nil
        isIncoming = false
        phase = .idle
        isAgentSpeaking = false
    }
}

extension CallSession: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor in
            self.ringing = nil
            self.finish()
        }
    }

    /// The provider calls back on the main queue, and the answer must be set up before it returns, since
    /// CallKit activates the audio right after.
    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat,
                                                         options: [.allowBluetoothHFP])
        let id = action.callUUID
        let answered = MainActor.assumeIsolated { self.answer(id) }
        if answered { action.fulfill() } else { action.fail() }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        // Audio must be set up here, and CallKit activates it in didActivate.
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .voiceChat,
                                                         options: [.allowBluetoothHFP])
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: .now)
        action.fulfill()
        Task { @MainActor in await self.connect() }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        action.fulfill()
        let id = action.callUUID
        Task { @MainActor in
            // Declining a bot's call that's still ringing.
            if self.ringing?.id == id { self.ringing = nil }
            // Only this call's own end. Declining one that rang during it leaves it going.
            guard id == self.callID else { return }
            self.finish()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        let muted = action.isMuted
        action.fulfill()
        Task { @MainActor in
            if self.isMuted != muted { self.toggleMute() }
        }
    }

    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        let box = AVAudioSessionBox(value: audioSession)
        // WebRTC must be handed the audio right here, as before, so only a local voice waits for the main actor.
        VoiceLink.setAudioIfLive(active: true, session: box)
        Task { @MainActor in self.activated(true, box) }
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        let box = AVAudioSessionBox(value: audioSession)
        VoiceLink.setAudioIfLive(active: false, session: box)
        Task { @MainActor in self.activated(false, box) }
    }

    private func activated(_ active: Bool, _ session: AVAudioSessionBox) {
        mark(active ? "audio on" : "audio off")
        voice?.audio(active: active, session: session)
    }
}
