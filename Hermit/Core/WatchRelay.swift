import CryptoKit
import Observation
import SwiftUI
import UIKit
#if !targetEnvironment(macCatalyst)
import WatchConnectivity
#endif

/// What the Apple Watch is told while nobody asks: the last check, without a word of what a bot asked. The watch
/// keeps one such copy, and each new one takes its place.
@MainActor
@Observable
final class WatchRelay {
    /// "Approve from Apple Watch" in Settings. Off until it's turned on, and off again for another server.
    nonisolated static let approvesKey = "watchApprovals"
    nonisolated static var approves: Bool { UserDefaults.standard.bool(forKey: approvesKey) }

    /// "Chat from Apple Watch" in Settings. On unless it's turned off, and on again for another server.
    nonisolated static let chatsKey = "watchChat"
    nonisolated static var chats: Bool { UserDefaults.standard.object(forKey: chatsKey) as? Bool ?? true }

    nonisolated static func forgetChoices() {
        UserDefaults.standard.removeObject(forKey: approvesKey)
        UserDefaults.standard.removeObject(forKey: chatsKey)
    }

    /// Messages from the watch and how each went, so one that arrives twice is sent once. The latest few.
    @ObservationIgnored var said: [(id: UUID, sent: Date, outcome: Task<WristSaid, Never>)] = []

    /// A paired watch has Hermit on it.
    var hasWatch = false

    /// Hands a copy to the watch. False when it couldn't be, so the next one isn't taken for a repeat.
    @ObservationIgnored var send: (WristSummary) -> Bool = { _ in false }
    /// The last check, while it may be shared.
    @ObservationIgnored private var last: WristSummary?
    /// What the watch was last given.
    @ObservationIgnored var sent: WristSummary?

    /// An answer from Hermes, at every poll. An older one than the last is left out.
    func note(_ states: [InboxState], checked: Date, store: AppStore) {
        // Every poll of Home's comes through here, mostly with no watch to tell, and never one on a Mac.
        guard hasWatch else { return }
        guard store.wristState == .ready else { return share(store) }
        if let last, let before = last.checked, before > checked, before <= .now { return }
        last = WristSummary(states: states, bots: store.sortedBots, checked: checked, store: store)
        share(store)
    }

    /// Everything shared before is replaced with nothing: another server, a refused key, or disconnected.
    func forget(_ store: AppStore) {
        last = nil
        share(store, clearing: true)
    }

    func lockChanged(_ store: AppStore) {
        if store.wristState != .ready { last = nil }
        share(store)
    }

    /// Sent when something changed, and otherwise once a minute, for its time.
    func share(_ store: AppStore, clearing: Bool = false) {
        let state = store.wristState
        // Just launched, with nothing checked yet: what the watch has is better than nothing, unless it says locked.
        if state == .ready, last == nil, !clearing, let sent, sent.state == .ready, sent.approves == Self.approves,
           sent.chats == Self.chats { return }
        var next = (state == .ready ? last : nil) ?? WristSummary(state: state, made: .now)
        if state == .ready, last == nil, !clearing, let sent, sent.state == .ready { next = sent }
        next = next.kept
        next.made = .now
        next.approves = Self.approves
        // Turned back on, the names come with the next check.
        if !Self.chats { next.bots = nil }
        next.isDemo = store.isDemo
        if let sent {
            var same = next
            same.made = sent.made
            same.checked = sent.checked
            let newer = (next.checked ?? .distantPast).timeIntervalSince(sent.checked ?? .distantPast)
            if same == sent, abs(newer) < 60 { return }
        }
        sent = send(next) ? next : nil
    }
}

extension WristSummary {
    /// By the rules of `WaitingList`: a private project keeps no words, and a hidden bot
    /// counts and isn't named.
    @MainActor
    init(states: [InboxState], bots: [Hermit.Bot], checked: Date, store: AppStore) {
        let latest = Dictionary(states.map { ($0.session, $0) }) { first, _ in first }
        var needs: [Need] = [], working: [Bot] = [], missed = 0
        for bot in bots {
            guard let state = bot.sessionId.flatMap({ latest[$0] }) else { missed += 1; continue }
            let isHidden = bot.hidden == true, isPrivate = state.private == true
            let shown = isHidden ? nil : Bot(bot)
            for (index, need) in state.needs.enumerated() {
                let mark = need.prompt ?? need.card ?? "\(need.kind)-\(index)"
                needs.append(Need(id: Self.opaque("\(bot.id)/\(mark)"), bot: shown, kind: need.kind, title: isPrivate || isHidden ? "" : Self.short(need.title, to: 200),
                                  isPrivate: isPrivate, prompt: isHidden ? nil : bot.oneTap(need, in: state)?.prompt))
            }
            if state.working, state.needs.isEmpty, let shown { working.append(shown) }
        }
        // What can be answered from the wrist comes first, and the rest keeps its order.
        needs = needs.filter { $0.prompt != nil } + needs.filter { $0.prompt == nil }
        self.init(state: .ready, needs: Array(needs.prefix(Self.most)), more: max(0, needs.count - Self.most), working: Array(working.prefix(Self.mostBots)),
                  missed: missed, checked: checked, made: .now, approves: WatchRelay.approves, isDemo: store.isDemo,
                  bots: WatchRelay.chats ? bots.filter { $0.hidden != true }.prefix(Self.mostBots).map { Bot($0) } : nil)
    }

    /// The same for the same need at every check, and unreadable: a card's mark can hold words of its own, and the watch
    /// saves this.
    static func opaque(_ mark: String) -> String {
        SHA256.hash(data: Data(mark.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// A message to the watch holds 64 KB, and nobody reads this many on a wrist.
    static let most = 40
    static let mostBots = 60

    /// A name or title on one line and no longer than that leaves room for, since a side chat's name can be any length.
    static func short(_ text: String, to limit: Int = 60) -> String {
        guard text.utf8.count > limit else { return text }
        return WristText.cut(text.split(whereSeparator: \.isWhitespace).joined(separator: " "), to: limit).text
    }
}

extension WristSummary.Bot {
    @MainActor
    init(_ bot: Hermit.Bot) {
        // The watch is always dark, where a white bot is white.
        let dark = UIColor(AvatarStore.shared.accent(for: bot).fill).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        self.init(id: bot.id, name: WristSummary.short(bot.name), shape: bot.shape, colorHex: AppStore.hex(Color(uiColor: dark)))
    }
}

private extension Bot {
    /// The approval one tap can answer, by the widget's own rule.
    func oneTap(_ need: InboxState.Need, in state: InboxState) -> InboxSnapshot.Approval? {
        InboxEntry(item: .bot(self), needs: [need], isPrivate: state.private == true).approval(session: sessionId)
    }
}

// MARK: - Answering the watch

extension AppStore {
    /// How long Hermes gets to answer a look. Someone is holding up their wrist.
    static let wristPatience: Duration = .seconds(6)

    var wristState: WristSummary.State {
        if !isPaired { return .unpaired }
        if AppLock.isOn { return .locked }
        return isDemo || readsSaved ? .ready : .signedOut
    }

    /// Locked or not connected, when nothing at all may be said. Asked before Hermes is and again after.
    var wristClosed: WristSummary? {
        let state = wristState
        return state == .locked || state == .unpaired ? WristSummary(state: state, made: .now, isDemo: isDemo) : nil
    }

    /// Which Hermes this is, to notice it changing while an answer is on its way.
    var wristServer: String { isDemo ? "demo" : serverURL }

    func answer(_ ask: WristAsk) async -> WristReply {
        switch ask {
        case .now: .now(await wristNow())
        case .request(let bot, let prompt): await wristRequest(bot: bot, prompt: prompt)
        case .answer(let answer): .outcome(await wristAnswer(answer))
        case .face(let id): .face(wristFace(id))
        case .chat(let bot): .chat(await wristChat(bot))
        case .say(let message): .said(await wristSay(message))
        case .suggestion(let bot, let chat): .suggestion(await wristSuggestion(bot: bot, chat: chat))
        }
    }

    private func wristNow() async -> WristSummary? {
        if let closed = wristClosed { return closed }
        guard let api = bridgeAPI else { return WristSummary(state: .signedOut, made: .now) }
        let asked = Date.now
        do {
            let states = try await wristInbox(api)
            if let closed = wristClosed { return closed }
            guard let states else { return nil }
            let summary = WristSummary(states: states, bots: sortedBots, checked: asked, store: self)
            wrist.note(states, checked: asked, store: self)
            return summary
        } catch {
            if let closed = wristClosed { return closed }
            return SiriAnswers.isRefusal(error) ? WristSummary(state: .signedOut, made: .now) : nil
        }
    }

    /// Every chat, as the app itself asks, since the computer counts the badge from the chats last asked for.
    /// Nil when this iPhone was connected to another Hermes meanwhile.
    func wristInbox(_ api: HermesAPI) async throws -> [InboxState]? {
        let server = wristServer, sessions = inboxSessions, asked = Date.now
        do {
            let states = try await SiriAnswers.within(Self.wristPatience) { try await api.inbox(sessions) }
            guard server == wristServer else { return nil }
            if !isDemo {
                noteAnswered(api.profile)
                if !AppLock.isOn { keepWaiting(WaitingList(states: states, bots: sortedBots, checked: asked)) }
            }
            return states
        } catch {
            if server == wristServer, !isDemo, SiriAnswers.isRefusal(error) { noteRefused(api.profile) }
            throw error
        }
    }

    private func wristRequest(bot id: UUID, prompt: String) async -> WristReply {
        let found = await wristLook(bot: id, prompt: prompt)
        if let closed = wristClosed { return .request(.closed, closed) }
        return .request(found.request, nil)
    }

    /// The approval as it stands now, read from Hermes: what one tap can answer, with all its words.
    private func wristLook(bot id: UUID, prompt: String) async -> (request: WristRequest, session: String, api: HermesAPI?) {
        guard wristClosed == nil else { return (.closed, "", nil) }
        guard let bot = bots.first(where: { $0.id == id }), let session = bot.sessionId else { return (.gone, "", nil) }
        if bot.hidden == true { return (.elsewhere(.hidden), session, nil) }
        guard let bridge = bridgeAPI, let api = api(for: bot.profile) else { return (.unreachable, session, nil) }
        async let inbox = wristInbox(bridge)
        async let controls = SiriAnswers.within(Self.wristPatience) { try await api.controls(session: session) }
        guard let states = try? await inbox, let pending = try? await controls.pending,
              let state = states.first(where: { $0.session == session }) else { return (.unreachable, session, nil) }
        // The bot can be hidden, removed or moved to another chat while Hermes is asked. Nothing waits after this.
        guard let bot = bots.first(where: { $0.id == id }), bot.sessionId == session else { return (.gone, session, nil) }
        if bot.hidden == true { return (.elsewhere(.hidden), session, nil) }
        guard let control = pending.first(where: { $0.promptId == prompt }) else { return (.gone, session, nil) }
        let need = state.needs.first { $0.prompt == prompt }
        if state.private == true { return (.elsewhere(.privateProject), session, nil) }
        if control.isIncomplete { return (.elsewhere(.long), session, nil) }
        guard control.kind == "approval", !control.choosesJobs, let need, let oneTap = bot.oneTap(need, in: state),
              oneTap.generation == control.executionGeneration else { return (.elsewhere(.choose), session, nil) }
        let approval = WristApproval(bot: id, prompt: prompt, generation: oneTap.generation,
                                     about: control.description ?? "", command: control.command ?? "")
        let length = approval.about.count + approval.command.count
        if length > WristApproval.limit { return (.elsewhere(.long), session, nil) }
        if (approval.about + approval.command).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return (.elsewhere(.choose), session, nil) }
        return (.ready(approval), session, api)
    }

    /// Allow or Deny from the watch. The watch has checked that it's unlocked on a wrist, and everything else is
    /// checked here, against what Hermes says now and not what the watch remembers.
    private func wristAnswer(_ answer: WristAnswer) async -> WristOutcome {
        func refusal() -> WristOutcome? {
            if answer.isLate(now: .now) { return .late }
            if wristClosed != nil { return .locked }
            return WatchRelay.approves ? nil : .switchedOff
        }
        if let refusal = refusal() { return refusal }
        let server = wristServer
        let found = await wristLook(bot: answer.approval.bot, prompt: answer.approval.prompt)
        // The lock can go on, the switch off and the pairing change while Hermes is asked.
        if let refusal = refusal() { return refusal }
        guard server == wristServer else { return .gone }
        switch found.request {
        case .closed: return .locked
        case .gone: return .gone
        case .unreachable: return .notSent
        case .elsewhere: return .choose
        case .ready(let now):
            guard now == answer.approval else { return .changed }
            guard let api = found.api else { return .notSent }
            return WristOutcome(await ApprovalAnswer.send(allow: answer.allow, session: found.session, prompt: now.prompt,
                                                          generation: now.generation, api: api), allow: answer.allow)
        }
    }

    private func wristFace(_ id: UUID) -> WristFace? {
        guard wristState == .ready, let bot = bots.first(where: { $0.id == id }), bot.hidden != true, bot.usesBotChat,
              let image = AvatarStore.shared.image(for: bot.profile) else { return nil }
        let size = CGSize(width: 96, height: 96), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let png = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return WristFace(png: png, isPhoto: AvatarStore.shared.isPhoto(bot.profile))
    }
}

extension WristOutcome {
    init(_ answer: ApprovalAnswer, allow: Bool) {
        self = switch answer {
        case .answered: allow ? .allowed : .denied
        case .failed(.notSent): .notSent
        case .failed(.refused): .refused
        case .failed(.unsure): .unsure
        case .expired: .gone
        case .choose: .choose
        }
    }
}

// MARK: - The connection

/// One message's reply and background time, each used once, whether the work finishes or iOS calls time first.
@MainActor
final class WristTurn {
    private var reply: (([String: Any]) -> Void)?
    var ending: (() -> Void)?

    init(reply: @escaping ([String: Any]) -> Void) { self.reply = reply }

    func say(_ message: [String: Any]) {
        reply?(message)
        reply = nil
    }

    /// With nothing said yet, an empty reply, which the watch takes as no word of how it went.
    func end() {
        say([:])
        ending?()
        ending = nil
    }
}

#if !targetEnvironment(macCatalyst)
/// The iPhone's end of WatchConnectivity. Only messages that wait for a reply are taken, so nothing can be queued.
final class WatchLine: NSObject, WCSessionDelegate, Sendable {
    static let shared = WatchLine()

    @MainActor
    func start() {
        guard WCSession.isSupported() else { return }
        AppStore.shared.wrist.send = { summary in
            let session = WCSession.default
            guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return false }
            return (try? session.updateApplicationContext(WristWire.pack(summary))) != nil
        }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) { look(session) }

    /// The person put on another of their watches. The session ends with the old one, and starts again with the new.
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    /// Paired, unpaired, or Hermit installed on the watch or taken off it.
    func sessionWatchStateDidChange(_ session: WCSession) { look(session) }

    private func look(_ session: WCSession) {
        let active = session.activationState == .activated
        let hasWatch = active && session.isPaired && session.isWatchAppInstalled
        let sent = active ? WristWire.read(WristSummary.self, from: session.applicationContext) : nil
        Task { @MainActor in
            let store = AppStore.shared
            store.wrist.hasWatch = hasWatch
            store.wrist.sent = sent
            if hasWatch { store.wrist.share(store) }
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let ask = WristWire.read(WristAsk.self, from: message) else { return replyHandler([:]) }
        // Safe: it's only ever called once.
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            // The message may have woken the app, which iOS would put back to sleep in the middle of asking Hermes.
            let turn = WristTurn(reply: reply)
            let task = UIApplication.shared.beginBackgroundTask(withName: "Apple Watch") { turn.end() }
            turn.ending = { if task != .invalid { UIApplication.shared.endBackgroundTask(task) } }
            let answer = await AppStore.shared.answer(ask)
            turn.say(WristWire.pack(answer))
            await AppStore.shared.followUp(ask, answer)
            turn.end()
        }
    }
}
#endif
