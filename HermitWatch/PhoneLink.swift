import LocalAuthentication
import WatchConnectivity
import WatchKit
import WidgetKit

/// What the watch knows, and how it asks the iPhone. A bot's words live only here, in memory, while the app is open.
@MainActor
@Observable
final class PhoneLink {
    static let shared = PhoneLink()

    private(set) var summary: WristSummary?
    private(set) var asking = false
    private(set) var problem: WristProblem?
    private(set) var faces: [UUID: WristFace] = [:]
    /// An answer that didn't go through, or may not have, after its request had left the screen.
    var unsaid: String?
    /// Allow or Deny was tapped on the request on screen, which stays until it's known how that went.
    var answering = false
    @ObservationIgnored private var facesAsked: Set<UUID> = []
    @ObservationIgnored private let line = PhoneLine()

    func start() {
        // Newer than what the iPhone last left here, when the watch itself was the last to ask.
        summary = WristGlance.saved()
        line.start()
    }

    /// Takes a newer summary. The iPhone locking or disconnecting clears everything at once.
    func take(_ new: WristSummary, now: Date = .now) {
        guard new.replaces(summary, now: now) else { return }
        summary = new.keepingWords(of: summary)
        if new.state != .ready {
            faces = [:]
            facesAsked = []
            unsaid = nil
        }
        WristGlance.save(new)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func takeWaiting() async { await line.takeWaiting() }

    /// What the iPhone last left here. It may be from before this launch, so it never clears a problem.
    func takeKept(_ kept: WristSummary) { take(kept) }

    func refresh() async {
        #if DEBUG
        if WatchPreview.isOn { return }
        #endif
        guard !asking else { return }
        asking = true
        defer { asking = false }
        do {
            guard case .now(let new) = try await line.ask(.now, within: 20) else { throw PhoneLine.Silent() }
            if let new {
                take(new)
                problem = nil
            } else {
                fail(.hermes)
            }
        } catch {
            fail(line.hasApp ? .phone : .noApp)
        }
    }

    private func fail(_ why: WristProblem) {
        problem = why
        WristGlance.saveFailure()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The whole request, asked for each time it's opened. Nil when the iPhone didn't answer.
    func request(bot: UUID, prompt: String) async -> WristRequest? {
        guard case .request(let request, let closed)? = try? await line.ask(.request(bot: bot, prompt: prompt), within: 20) else { return nil }
        if let closed { take(closed) }
        return request
    }

    enum Check { case passed, cancelled, unavailable }

    /// Asked for every answer: the watch is unlocked and on a wrist, or its passcode is entered.
    static func check() async -> Check {
        #if DEBUG && targetEnvironment(simulator)
        // A simulated watch has no passcode and no wrist, so nothing after this could be tried there.
        if ProcessInfo.processInfo.environment["HERMES_WATCH_UNLOCKED"] == "1" { return .passed }
        #endif
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithWristDetection, error: nil) else { return .unavailable }
        let passed = try? await context.evaluatePolicy(.deviceOwnerAuthenticationWithWristDetection, localizedReason: "Answer your bot")
        return passed == true ? .passed : .cancelled
    }

    /// Sent once. Without the iPhone in reach nothing leaves the watch, and once it has, only the iPhone's own word
    /// says how it went.
    func answer(_ approval: WristApproval, allow: Bool) async -> WristOutcome {
        guard line.reaches else { return .notSent }
        let answer = WristAnswer(approval: approval, allow: allow, sent: .now)
        guard case .outcome(let outcome)? = try? await line.ask(.answer(answer), within: 45) else { return .unsure }
        return outcome
    }

    // MARK: Chat

    /// The bot you last opened, by its id alone, for the watch face.
    var lastBot: UUID? {
        get { UserDefaults.standard.string(forKey: "lastBot").flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "lastBot") }
    }
    var askable: WristSummary.Bot? {
        guard let summary, summary.chats else { return nil }
        return summary.bots?.first { $0.id == lastBot }
    }

    /// Asked for each time, and never kept here. Nil when the iPhone didn't answer.
    func chat(_ bot: UUID) async -> WristChatReply? {
        #if DEBUG
        if WatchPreview.isOn { return WatchPreview.chat }
        #endif
        guard case .chat(let reply)? = try? await line.ask(.chat(bot: bot), within: 25) else { return nil }
        if case .closed(let summary) = reply { take(summary) }
        return reply
    }

    /// Sent once. Nil when it left the watch and no word came back.
    func say(_ message: WristMessage) async -> WristSaid? {
        guard line.reaches else { return .notSent }
        guard case .said(let said)? = try? await line.ask(.say(message), within: 45) else { return nil }
        return said
    }

    func suggestion(bot: UUID, chat: String) async -> String? {
        #if DEBUG
        if WatchPreview.isOn { return WatchPreview.suggestion }
        #endif
        guard case .suggestion(let words)? = try? await line.ask(.suggestion(bot: bot, chat: chat), within: 30) else { return nil }
        return words
    }

    func loadFace(_ bot: UUID) async {
        guard facesAsked.insert(bot).inserted else { return }
        do {
            if case .face(let face) = try await line.ask(.face(bot: bot), within: 20), summary?.state == .ready { faces[bot] = face }
        } catch {
            facesAsked.remove(bot)
        }
    }

    #if DEBUG
    /// For looking at each screen on a simulator with no iPhone.
    func show(_ summary: WristSummary?, asking: Bool = false, problem: WristProblem? = nil) {
        self.summary = summary
        self.asking = asking
        self.problem = problem
    }
    #endif
}

/// The watch's end of WatchConnectivity.
final class PhoneLine: NSObject, WCSessionDelegate, Sendable {
    /// No answer came, whatever the reason. Something already sent may still have arrived.
    struct Silent: Error {}

    private var session: WCSession { .default }
    var reaches: Bool { session.activationState == .activated && session.isReachable }
    /// True until it's known, since only an active session knows.
    var hasApp: Bool { session.activationState != .activated || session.isCompanionAppInstalled }

    /// The watch woke the app for something from the iPhone, and puts it back to sleep once this returns.
    func takeWaiting() async {
        for _ in 0..<20 where session.activationState != .activated || session.hasContentPending {
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    func start() {
        session.delegate = self
        session.activate()
    }

    /// Only ever a message that waits for its reply, which fails at once without the iPhone. The transfers that queue
    /// for later aren't used.
    @MainActor
    func ask(_ ask: WristAsk, within seconds: Double) async throws -> WristReply {
        // A watch that has just woken takes a moment to find the iPhone.
        for _ in 0..<12 where !reaches { try await Task.sleep(for: .milliseconds(250)) }
        guard reaches else { throw Silent() }
        let once = Once()
        return try await withCheckedThrowingContinuation { continuation in
            once.set(continuation)
            // Sendable, or Swift takes them for the main actor's, and the watch calls them from a thread of its own.
            session.sendMessage(WristWire.pack(ask), replyHandler: { @Sendable reply in
                once.finish(WristWire.read(WristReply.self, from: reply))
            }, errorHandler: { @Sendable _ in once.finish(nil) })
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                once.finish(nil)
            }
        }
    }

    /// The first of the reply, the error and the time limit.
    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<WristReply, any Error>?

        func set(_ continuation: CheckedContinuation<WristReply, any Error>) { lock.withLock { self.continuation = continuation } }

        func finish(_ reply: WristReply?) {
            let waiting = lock.withLock { defer { continuation = nil }; return continuation }
            if let reply { waiting?.resume(returning: reply) } else { waiting?.resume(throwing: Silent()) }
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        keep(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { keep(context) }

    /// The iPhone came back in reach, so a screen saying it isn't is put right without waiting for the next look.
    func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in if PhoneLink.shared.problem != nil { await PhoneLink.shared.refresh() } }
    }

    private func keep(_ context: [String: Any]) {
        guard let summary = WristWire.read(WristSummary.self, from: context) else { return }
        Task { @MainActor in PhoneLink.shared.takeKept(summary) }
    }
}
