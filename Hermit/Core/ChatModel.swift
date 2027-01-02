import Foundation
import SwiftUI
import UIKit
import Observation

struct SentFile: Equatable, Hashable, Sendable {
    let name: String
    let path: String

    var isImage: Bool {
        ["jpg", "jpeg", "png", "heic", "gif", "webp"].contains((name as NSString).pathExtension.lowercased())
    }
}

struct BotHandoff: Equatable, Sendable {
    let handle: String
    let text: String
    let incoming: Bool
    var count = 1
}

/// What a message does when the bot is already working.
enum BusySend: String, CaseIterable, Identifiable, Sendable {
    case queue, steer, interrupt

    var id: String { rawValue }
    var title: String {
        switch self {
        case .queue: "Queue"
        case .steer: "Steer"
        case .interrupt: "Interrupt"
        }
    }
    var detail: String {
        switch self {
        case .queue: "Waits for the current reply, then sends"
        case .steer: "Works what you said into the current reply"
        case .interrupt: "Stops the current reply and starts yours"
        }
    }
    var icon: String {
        switch self {
        case .queue: "text.append"
        case .steer: "arrow.triangle.turn.up.right.diamond"
        case .interrupt: "bolt.fill"
        }
    }
}

extension BusySend {
    /// What a spoken request does when the bot is already busy. Steer by default: in a call you can't
    /// long-press to change it, and what people say next is usually about the task in hand.
    static let voiceKey = "voiceBusySendMode"
    /// What a typed message does, by Settings.
    static let typedKey = "busySendMode"
    static var forTyping: BusySend {
        UserDefaults.standard.string(forKey: typedKey).flatMap(BusySend.init(rawValue:)) ?? .queue
    }
    static var forVoice: BusySend {
        UserDefaults.standard.string(forKey: voiceKey).flatMap(BusySend.init(rawValue:)) ?? .steer
    }
    var voiceDetail: String {
        switch self {
        case .queue: "It waits for the current task, then starts yours"
        case .steer: "It works what you said into the current task"
        case .interrupt: "It drops the current task and starts yours"
        }
    }
}

struct QueuedMessage: Equatable, Sendable {
    let id: String
    let input: String
}

struct ChatLine: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case user(String)
        case assistant(String)
        case card(RichCard)
        /// A quiet row with the teammate's face. Never a bubble, so it can't crowd the chat.
        case handoff(BotHandoff)
        case attachments([SentFile])
        case time(Date)
        /// Above your answer to a card: which card it answered.
        case answered(String)
        /// A quiet note when the bot used, learned or improved a skill, or saved to memory.
        case growth(Growth)
        /// Where the bot sent a helper. Tapping it opens the helper's timeline.
        case helper(id: String, goal: String)
        /// A phone call with this bot, with what was said.
        case call(CallRecord)
    }
    let id: String
    let kind: Kind

    init(id: String, kind: Kind) {
        if case .card(let card) = kind, let decision = card.decision {
            self.id = decision.token
        } else {
            self.id = id
        }
        self.kind = kind
    }
}

@MainActor
@Observable
final class ChatModel {
    private(set) var bot: Bot
    private(set) var lines: [ChatLine] = [] {
        didSet {
            MarkdownDocument.prepare(lines.compactMap {
                if case .assistant(let text) = $0.kind { text } else { nil }
            })
            Pins.follow(profile: bot.profile, lines: lines)
        }
    }
    private(set) var streamingText = "" { didSet { noteLive() } }
    /// Plain-language activity, never a tool name.
    private(set) var liveStatus = "Handling it"
    /// An SF Symbol for what the bot is doing right now, beside `liveStatus`.
    private(set) var liveIcon = ActivityIcon.thinking { didSet { liveApp = nil } }
    /// The site of the connector the current step calls, whose icon stands in for the step's symbol.
    private(set) var liveApp: String?
    @ObservationIgnored private var browsedSite: String?
    /// The teammate being asked right now, shown as a second face while waiting.
    private(set) var liveTeammate: String?
    var isUploading: Bool { uploads > 0 }
    /// Counted, since Return can send a second message while the first one's files go up.
    private var uploads = 0
    private(set) var modelName: String?
    private(set) var contextPercent: Int?
    /// Messages typed during a turn, sent in order when it finishes.
    private(set) var queued: [QueuedMessage] = []
    /// On screen and not in the Mac's transcript yet, oldest first. Every reload puts them back.
    private(set) var unsaved: [UnsavedLine] = []
    /// This session's box. The chat screen reads it, and nothing the messages watch does.
    private(set) var composer = Composer()
    /// The box and the unsent messages of sessions left for another one.
    @ObservationIgnored private var parked: [String: (composer: Composer, unsaved: [UnsavedLine])] = [:]
    /// The turn is over and its finished reply is on its way to take the streamed one's place.
    private var isFinishing = false
    /// How many of the last lines are drawn under the live row: messages the bot hasn't read yet. Above the
    /// reply it's writing they'd change places with it when it finished.
    var linesBelowLive: Int { isRunning || isFinishing ? tail : 0 }
    /// The newest reply, once the turn is over and nothing waits on you: when a next message may be suggested.
    var replyToFollow: String? {
        guard !isRunning, !isFinishing, queued.isEmpty, unsaved.isEmpty, pendingControl == nil else { return nil }
        for line in lines.reversed() {
            switch line.kind {
            case .assistant, .card: return waitingCards.isEmpty ? line.id : nil
            case .growth, .helper, .time: continue
            default: return nil
            }
        }
        return nil
    }
    private var tail: Int { unsaved.reduce(0) { $0 + ($1.isBelow ? $1.lines.count : 0) } }
    /// Being handed to the running turn, so the queue can't also send them.
    @ObservationIgnored private var correcting = Set<String>()
    /// Dictated messages on screen and waiting a moment for the Mac's tidy before they go to the bot.
    private var tidying = Set<String>()
    /// The first message that didn't go, for Retry.
    var lastFailedInput: String? { unsaved.first { $0.place == .failed }?.input }
    /// Messages that didn't go, which say so on a long press and don't count as having answered a card.
    var notSent: Set<String> { Set(unsaved.filter { $0.place == .failed }.map(\.id)) }
    /// Haptics only make sense while this chat is on screen.
    /// The chat is the open screen. It stays true while the app is in the background.
    @ObservationIgnored var isOpen = false
    /// Open and actually on screen. A reply that lands while the phone is locked hasn't been seen.
    var isVisible: Bool { isOpen && UIApplication.shared.applicationState == .active }
    private(set) var pendingControl: PendingControl? { didSet { noteLive() } }
    /// By approval, the numbers of the jobs taken off its list.
    private var leftOut: [String: Set<Int>] = [:]
    private var macChoosesJobs = false
    private(set) var isRunning = false {
        didSet {
            noteLive()
            if oldValue, !isRunning { BrowserPiP.shared.botFinished(profile: bot.profile) }
        }
    }
    /// True when the row under the messages has nothing in it: no streamed reply, no working line and
    /// nothing to approve. Kept beside the values it's made from and not watched, so the transcript can
    /// read it while placing rows without being redrawn for every revealed word.
    @ObservationIgnored private(set) var liveIsBare = true

    /// True when it holds no reply and nothing to approve, though it may say what the bot is doing.
    @ObservationIgnored private(set) var liveIsShort = true

    private func noteLive() {
        liveIsShort = streamingText.isEmpty && pendingControl == nil
        liveIsBare = liveIsShort && !isRunning
    }
    /// The line this bot keeps under the header, and the mini apps it offers.
    private(set) var pinnedStatus: PinnedStatus?
    private(set) var miniApps: [MiniApp] = []
    /// Hermes's slash commands, fetched the first time one is typed.
    private(set) var slashCommands: [SlashCommand] = []
    /// A command's printed result, waiting to be shown.
    var commandResult: CommandResult?
    /// The thinking effort chosen for this chat here, if any. Hermes doesn't report it back.
    private(set) var thinkingEffort: String?
    @ObservationIgnored private var loadingCommands = false
    /// What a bot is doing in a turn this phone didn't start, such as one from Telegram or a routine.
    var awayActivity: String? {
        guard !isRunning, let session = bot.sessionId, let state = store?.inbox[session], state.working else { return nil }
        return store?.rowLines.activity[session] ?? "Working on it"
    }
    private(set) var isLoading = false
    /// Card id to the action taken, so a card can't be answered twice.
    private(set) var answeredCards: [String: String] = [:]
    /// Why cards changed or closed, by card id.
    private(set) var cardHistory: [String: CardHistory] = [:]
    /// The final version of drafts edited on their card, so a card keeps showing what was sent.
    private(set) var editedCards: [String: RichCard] = [:]
    /// Card id to the run of its solo button, which works on the Mac apart from this chat.
    private(set) var soloJobs: [String: SoloJob] = [:]
    /// Cards whose solo result you took, with Got it or Talk about this. They fold to one line.
    private(set) var soloTaken: Set<String> = []
    @ObservationIgnored private var soloWatching = false
    var errorText: String?
    /// The error a failed load left, so the next one that works can take it away, and only it.
    @ObservationIgnored private var loadProblem: String?
    /// Fires with the final text of each completed turn, for voice mode.
    @ObservationIgnored var onReply: ((String) -> Void)?

    @ObservationIgnored private weak var store: AppStore?
    @ObservationIgnored private var runId: String?
    /// A steer Hermes couldn't fit into the turn, handed back when the turn ended.
    @ObservationIgnored private var lateSteer: String?
    /// A tool is running and no words have come since. A steer sent now is read when it's done.
    @ObservationIgnored private var isInStep = false
    /// Who waits to hear how a message from the watch went, by its id, and the chat it's for. Nil means the Mac has it.
    @ObservationIgnored private var listeners: [String: (session: String, hear: (Delivery?) -> Void)] = [:]
    /// The rows from before this turn.
    @ObservationIgnored private var rowsBefore: Set<String> = []
    /// The reply still in the live row after its turn ended, until the reload brings it as a row.
    @ObservationIgnored private var landing: ChatLine?
    @ObservationIgnored private var loaded = false
    /// Loads under way, so the regular look for news doesn't start another beside a slow one.
    @ObservationIgnored private var loading = 0
    @ObservationIgnored private var seenIds = Set<String>()
    @ObservationIgnored private var narrator = ActivityNarrator()
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var recentSteps: [String] = []
    @ObservationIgnored private var currentRequest = ""
    /// True while the bridge is delivering this turn, which takes over from transcript polling.
    @ObservationIgnored private var liveConnected = false
    /// Tokens received but not yet on screen. The pacer reveals them steadily, because the
    /// network delivers them in bursts.
    @ObservationIgnored private var streamBacklog = ""
    @ObservationIgnored private var pacer: Task<Void, Never>?
    @ObservationIgnored private var paceGeneration = 0
    /// The turn is over, so what's left to reveal is all there will be.
    @ObservationIgnored private var streamEnding = false
    /// The next reload brings the finished reply, so it clears the streamed one as it lands.
    @ObservationIgnored private var endsStream = false
    /// Identifies the current turn, so late events from a finished one are dropped.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var runTask: Task<Void, Never>?
    /// The Mac has this turn, so leaving for another session no longer loses it.
    private(set) var turnSubmitted = false

    init(bot: Bot, store: AppStore) {
        self.bot = bot
        self.store = store
        if store.isDemo {
            let linksOnly = ProcessInfo.processInfo.environment["HERMES_DEMO"] == "links"
            lines = linksOnly ? Array(DemoData.lines.prefix(4)) : DemoData.lines(for: bot.profile)
            pendingControl = linksOnly ? nil : DemoData.control(for: bot)
            loaded = true
        }
    }

    private var api: HermesAPI? { store?.api(for: bot.profile) }

    func applyBot(_ updated: Bot) { bot = updated }

    /// Fills in the saved transcript before the chat is opened, so it never appears empty.
    func preload() async {
        guard !loaded, rowsSession == nil, let session = bot.sessionId,
              let cached = await ChatCache.snapshot(session: session),
              !loaded, rowsSession == nil, bot.sessionId == session else { return }
        // Keep the source rows too. Restoring only the visible lines forced the first refresh to
        // download all 500 rows again, even with a complete transcript already on disk.
        rows = cached.rows
        rowsSession = session
        callRecords = cached.calls
        seenIds = Set(cached.rows.map(\.id))
        publish(cached.lines)
    }

    /// Shows the chat built from `rows`, with what the Mac doesn't have yet still in it.
    private func publish(_ built: [ChatLine]) {
        let merged = UnsavedLine.merge(unsaved, into: built, rows: rows)
        // Assigning equal lines would still wake every view watching them.
        if merged.lines != lines { lines = merged.lines }
        guard merged.unsaved != unsaved else { return }
        // One that seemed to fail and had arrived after all has nothing to retry.
        let left = Set(merged.unsaved.map(\.id))
        for line in unsaved where line.place == .failed && !left.contains(line.id) {
            if errorText == line.problem { errorText = nil }
            settle(line.card)
        }
        unsaved = merged.unsaved
    }

    /// Adds a line the Mac has or will have, above the messages still waiting for the bot.
    private func add(_ line: ChatLine) { lines.insert(line, at: max(0, lines.count - tail)) }

    /// Shows a message at once, before the Mac has it.
    private func show(_ input: String, id: String, lines shown: [ChatLine]? = nil, card: UnsavedLine.Card? = nil) {
        let shown = shown ?? Self.userLines(input, id: id)
        withAnimation(.spring(duration: 0.35, bounce: 0.3)) { lines += shown }
        unsaved.append(UnsavedLine(id: id, input: input, lines: shown, card: card))
    }

    /// Takes a message that never went off the screen.
    private func takeAway(_ id: String) {
        guard let line = unsaved.first(where: { $0.id == id }) else { return }
        let shown = Set(line.lines.map(\.id))
        unsaved.removeAll { $0.id == id }
        lines.removeAll { shown.contains($0.id) }
    }

    private func change(_ id: String, _ edit: (inout UnsavedLine) -> Void) {
        guard let index = unsaved.firstIndex(where: { $0.id == id }) else { return }
        edit(&unsaved[index])
    }

    /// Moves messages the bot is now reading from under the live row to the end of the chat above it.
    private func raise(_ which: (UnsavedLine) -> Bool) {
        let rising = unsaved.filter { $0.isBelow && which($0) }
        guard !rising.isEmpty else { return }
        let ids = Set(rising.map(\.id)), shown = Set(rising.flatMap { $0.lines.map(\.id) })
        var rest = lines.filter { !shown.contains($0.id) }
        rest.insert(contentsOf: rising.flatMap(\.lines), at: max(0, rest.count - (tail - shown.count)))
        for index in unsaved.indices where ids.contains(unsaved[index].id) { unsaved[index].isBelow = false }
        if rest != lines { lines = rest }
    }

    /// Hermes gives a steer to the bot after the step that was running, so it moves up once that step is over.
    private func raiseSteers(step: Bool) {
        isInStep = step
        guard unsaved.contains(where: { $0.isBelow && $0.place == .given }) else { return }
        raise { $0.place == .given && $0.sawStep }
        if step { for index in unsaved.indices where unsaved[index].place == .given { unsaved[index].sawStep = true } }
    }

    /// Keeps what a reply had said so far, for when the Mac hasn't saved it yet. `before` is the message that
    /// cut it off.
    private func keepReply(_ text: String, kind: UnsavedLine.Kind, before: String? = nil) -> ChatLine {
        let id = UUID().uuidString
        let line = ChatLine(id: id, kind: .assistant(text))
        var kept = UnsavedLine(id: id, kind: kind, input: text, lines: [line], isBelow: false)
        kept.give(rows: rows)
        unsaved.insert(kept, at: before.flatMap { id in unsaved.firstIndex { $0.id == id } } ?? unsaved.count)
        return line
    }

    /// The rows the lines were last built from, and their chat, so a reload can ask for only the newest.
    @ObservationIgnored private var rows: [TranscriptMessage] = []
    @ObservationIgnored private var rowsSession: String?
    /// The calls the lines were last built with, so lines rebuilt from more rows keep them.
    @ObservationIgnored private var callRecords: [CallRecord] = []
    /// How many of the newest rows a reload asks for. A turn with more steps than this falls back to the
    /// whole transcript.
    nonisolated static let tailSize = 60
    /// The most the Mac sends when asked for the whole transcript.
    nonisolated static let transcriptLimit = 500

    /// The saved rows with the newest ones in place of their end, or nil when the two don't meet, such as
    /// after more rows arrived than were asked for. Fewer rows than asked for is the whole chat.
    nonisolated static func merge(_ known: [TranscriptMessage], tail: [TranscriptMessage], asked: Int) -> [TranscriptMessage]? {
        if tail.count < asked { return tail }
        guard let first = tail.first, let start = known.firstIndex(where: { $0.id == first.id }) else { return nil }
        // Older rows fetched for a search result stay, rather than being trimmed off at the next reply.
        return Array((known[..<start] + tail).suffix(max(transcriptLimit, known.count)))
    }

    /// How far back a search result is fetched: ten of the Mac's pages, about ten megabytes.
    nonisolated static let revealLimit = 5_000

    /// Fetches older rows until `message` is loaded, so a search result older than the transcript opens where
    /// it is. `newer`, from the Mac, says how far back it is. Without it, pages are fetched until it turns up.
    /// The rows stay one unbroken run from the newest, so later replies merge as usual.
    func reveal(message: String, newer: Int?) async -> Bool {
        guard store?.isDemo != true else { return false }
        await load(force: true)
        guard let api, let session = bot.sessionId, rowsSession == session else { return false }
        if rows.contains(where: { $0.id == message }) { return true }
        let reach = min((newer ?? Self.revealLimit) + 30, Self.revealLimit)
        var older: [TranscriptMessage] = []
        var offset = rows.count
        while offset < reach, !older.contains(where: { $0.id == message }) {
            guard let page = try? await api.olderMessages(session: session, offset: offset, limit: Self.transcriptLimit),
                  !page.isEmpty else { break }
            older = page + older
            offset += page.count
            if page.count < Self.transcriptLimit { break }
        }
        guard older.contains(where: { $0.id == message }), rowsSession == session else { return false }
        let known = Set(rows.map(\.id))
        let merged = older.filter { !known.contains($0.id) } + rows
        rows = merged
        seenIds = Set(merged.map(\.id))
        let calls = callRecords
        let built = await Task.detached(priority: .userInitiated) { Self.mergedLines(merged, calls: calls) }.value
        guard rowsSession == session else { return false }
        publish(built)
        return true
    }

    /// `full` downloads the whole transcript again. Otherwise a chat already loaded asks for its newest
    /// rows and keeps the rest: a long chat's transcript is close to a megabyte, and its newest sixty rows
    /// are about seventy kilobytes.
    func load(force: Bool = false, full: Bool = false) async {
        // A demo's chat is made up here. Its made-up Mac has no transcript to load over it.
        guard store?.isDemo != true else { return }
        guard force || !loaded, let api else { return }
        let timing = PerformanceTrace("chat load")
        loading += 1
        defer {
            loading -= 1
            timing.mark("finished")
        }
        await preload()
        timing.mark("cache ready", count: lines.count)
        if bot.followsBotChat {
            do {
                let chat = try await api.botChat()
                // Another session was opened while this asked, and loads itself.
                guard bot.followsBotChat else { return }
                store?.botChatIds[bot.profile] = chat.id
                if chat.id != bot.sessionId { adopt(sessionId: chat.id) }
            } catch {
                if bot.followsBotChat { loadFailed(error) }
                return
            }
        }
        guard let session = bot.sessionId else {
            loaded = true
            return
        }
        timing.mark("session ready")
        isLoading = lines.isEmpty
        defer { isLoading = false }
        do {
            // Asked for together. One after the other, a finished reply waited on a second round trip
            // before it could take the streamed one's place.
            async let callRecords = try? api.calls(session: session)
            var merged: [TranscriptMessage]?
            if !full, rowsSession == session, !self.rows.isEmpty,
               let tail = try? await api.recentMessages(session: session, limit: Self.tailSize) {
                let known = self.rows
                merged = await Task.detached(priority: .userInitiated) { () -> [TranscriptMessage]? in
                    guard let merged = Self.merge(known, tail: tail, asked: Self.tailSize) else { return nil }
                    ChatCache.save(merged, session: session)
                    return merged
                }.value
            }
            guard bot.sessionId == session else { return }
            var rows: [TranscriptMessage]
            if let merged { rows = merged } else { rows = try await api.messages(session: session) }
            guard bot.sessionId == session else { return }
            timing.mark(merged == nil ? "full response" : "tail response", count: rows.count)
            // Older rows fetched for a search result while this was loading stay in front of the newest 500.
            if merged == nil, rowsSession == session, let first = rows.first,
               let start = self.rows.firstIndex(where: { $0.id == first.id }), start > 0 {
                rows = Array(self.rows[..<start]) + rows
            }
            let calls = await callRecords ?? []
            guard bot.sessionId == session else { return }
            self.rows = rows
            rowsSession = session
            seenIds = Set(rows.map(\.id))
            timing.mark("call history ready", count: calls.count)
            self.callRecords = calls
            // Off the main thread, so it can't stall the push into the chat.
            // The newest rows are parsed and laid out there too, so the transcript has nothing to work out
            // in the frame they arrive.
            let screen = MessageRendering.screen
            let owner = bot.profile
            let justReplied = endsStream
            let built = await Task.detached(priority: .userInitiated) {
                ChatCache.saveCalls(calls, session: session)
                let lines = Self.mergedLines(rows, calls: calls)
                func pictures(_ lines: ArraySlice<ChatLine>) -> [MediaRef] {
                    lines.flatMap { line -> [MediaRef] in
                        guard case .assistant(let text) = line.kind, text.contains("MEDIA:") || text.contains("![") || text.contains(".") else { return [] }
                        return MarkdownDocument.cached(text).blocks.flatMap { block in
                            if case .media(let items) = block { items.map { MediaRef(item: $0, owner: owner) } } else { [MediaRef]() }
                        }
                    }
                }
                // Pictures in the newest replies start arriving now, so their rows know their shape early.
                MediaStore.shared.prepare(pictures(lines.suffix(25)))
                // A reply that has just finished waits a moment for its pictures, so it's drawn once at
                // its real size and not at a guessed one that changes a few frames later.
                if justReplied { await MediaStore.shared.settle(pictures(lines.suffix(2)), within: .milliseconds(400)) }
                if let screen {
                    MessageRendering.warm(lines.compactMap { line in
                        switch line.kind {
                        case .user(let text): .init(text: text, isUser: true)
                        case .assistant(let text): .init(text: text, isUser: false, owner: owner)
                        default: nil
                        }
                    }, for: screen)
                }
                return lines
            }.value
            timing.mark("layout ready", count: built.count)
            // Another session was opened meanwhile, and these lines aren't its own.
            guard bot.sessionId == session else { return }
            publish(built)
            timing.mark("published")
            // The finished reply takes the streamed one's place in the same step. A moment apart, the list
            // held both, jumped to fit them, then lost one and had to settle again.
            if endsStream {
                endsStream = false
                isFinishing = false
                landing = nil
                streamingText = ""
            }
            if let problem = loadProblem {
                if errorText == problem { errorText = nil }
                loadProblem = nil
            }
            // A message that still hasn't gone keeps its reason and its Retry.
            if errorText == nil, !isRunning { errorText = unsaved.first { $0.place == .failed }?.problem }
            // Only when you're looking at it. A chat also reloads when its bot finishes a turn, and
            // marking it read then wiped out the unread badge for a reply you hadn't seen.
            if isVisible { store?.markRead(bot) }
            answeredCards = UserDefaults.standard.dictionary(forKey: "answeredCards.\(session)") as? [String: String] ?? [:]
            soloTaken = Set(UserDefaults.standard.stringArray(forKey: "soloTaken.\(session)") ?? [])
            catchUpSolo()
            catchUpAnswers(session)
            if let saved = UserDefaults.standard.data(forKey: "editedCards.\(session)") {
                editedCards = (try? JSONDecoder().decode([String: RichCard].self, from: saved)) ?? [:]
            }
            loaded = true
            // Held back by a reload that failed at the end of the turn.
            if !justReplied, lateSteer != nil {
                sendLateSteer()
                sendNextQueued(api: api)
            }
        } catch {
            if bot.sessionId == session { loadFailed(error) }
        }
    }

    /// Never in place of another error: that one may be about a message that didn't go.
    private func loadFailed(_ error: Error) {
        guard errorText == nil || errorText == loadProblem else { return }
        loadProblem = AppStore.friendly(error)
        errorText = loadProblem
    }

    /// Picks up anything added from Desktop, Telegram or a routine while this chat is open.
    func syncTail() async {
        // A turn from this phone watches its own controls and transcript every couple of seconds, so
        // asking again here only doubled the requests to a Mac that's busy with the turn.
        guard !isRunning, loading == 0 else { return }
        await refreshControls()
        guard !isRunning, loading == 0, let session = bot.sessionId, let api,
              let rows = try? await api.recentMessages(session: session), bot.sessionId == session else { return }
        if rows.contains(where: { !seenIds.contains($0.id) }) { await load(force: true) }
    }

    // MARK: Hermes's own controls

    func loadSlashCommands() async {
        guard slashCommands.isEmpty, !loadingCommands, let session = bot.sessionId, let api else { return }
        loadingCommands = true
        defer { loadingCommands = false }
        if let list: SlashCommand.List = try? await api.sessionControl("commands", session: session) {
            slashCommands = list.commands
        }
    }

    /// Runs a slash command in Hermes. Its printed result opens in a sheet. A command that stands for a
    /// message, such as a skill, is sent to the bot as that message.
    func runCommand(_ command: String) async {
        guard let session = bot.sessionId, let api else {
            // Hermes runs a command inside a session, and a new chat has none until its first message.
            composer.giveBack(command)
            errorText = "Commands work once a chat has started. Send a message first."
            return
        }
        let box = composer
        errorText = nil
        do {
            let reply: SlashReply = try await api.sessionControl("slash", session: session, fields: ["command": command], timeout: 120)
            if reply.type == "send", let message = reply.message, !message.isEmpty {
                send(message)
                return
            }
            let text = [reply.output, reply.notice, reply.warning].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
            commandResult = CommandResult(title: command.split(separator: " ").first.map(String.init) ?? command,
                                          text: text.isEmpty ? "Done." : text)
            // A command such as /compress can change rows anywhere in the chat.
            await load(force: true, full: true)
            await refreshControls()
        } catch {
            box.giveBack(command)
            errorText = AppStore.friendly(error)
        }
    }

    func setThinking(_ effort: String?) async {
        guard let session = bot.sessionId, let api else { return }
        do {
            let _: SessionEdit = try await api.sessionControl("reasoning", session: session,
                                                              fields: effort.map { ["effort": $0] } ?? [:])
            thinkingEffort = effort
            Haptics.step()
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    func contextBreakdown() async throws -> ContextBreakdown {
        guard let session = bot.sessionId, let api else { throw APIError(status: 0, message: "This chat hasn't started yet.") }
        return try await api.sessionControl("context", session: session)
    }

    /// The last message you sent, if Hermes can take it back: it has to be saved, and the bot has to be idle.
    var lastSentMessage: (id: Int, text: String)? {
        guard !isRunning, let line = lines.last(where: { if case .user = $0.kind { true } else { false } }),
              case .user(let text) = line.kind, let id = Int(line.id), id > 0 else { return nil }
        return (id, Self.split(text).text)
    }

    /// Takes your last message and everything after it out of the chat, in Hermes as well as here.
    func undo(through message: Int) async throws {
        guard let session = bot.sessionId, let api else { return }
        let _: SessionEdit = try await api.sessionControl("undo", session: session, fields: ["message": message])
        await load(force: true)
    }

    /// Stops a helper that's still working. True if one was found and stopped.
    func stopHelper(_ job: String) async -> Bool {
        guard let session = bot.sessionId, let api,
              let live: LiveHelpers = try? await api.sessionControl("helpers", session: session) else { return false }
        var stopped = false
        for helper in live.helpers where helper.delegation_id == job {
            guard let id = helper.subagent_id else { continue }
            if let result: HelperStopped = try? await api.sessionControl("stop_helper", session: session, fields: ["helper": id]), result.found {
                stopped = true
            }
        }
        return stopped
    }

    func retry() {
        errorText = nil
        // In the order they were sent. The rest queue behind the first.
        for line in unsaved where line.place == .failed {
            takeAway(line.id)
            mark(line.card)
            let (words, call) = Self.takingCall(line.input)
            send(words, card: line.card, call: call)
        }
    }

    /// Sends your last message again in new words: the old turn comes out of the chat first. If it can't, the
    /// words go back in the box they came from, whether or not the chat is still open.
    func replace(message: Int, with text: String, mode: BusySend, tidy: TidyLater?) async -> Bool {
        let box = composer, session = bot.sessionId
        do {
            try await undo(through: message)
            guard bot.sessionId == session else {
                box.giveBack(text)
                return false
            }
            send(text, attachments: [], mode: mode, tidy: tidy)
            return true
        } catch {
            // Nothing was changed. Typed over meanwhile, it's only words: sending must not take the old turn out.
            if box.draft.isEmpty { box.replacing = message }
            box.giveBack(text)
            if bot.sessionId == session { errorText = "Couldn't replace the old message. " + AppStore.friendly(error) }
            return false
        }
    }

    /// A blank chat. Its session is made with the first message. A main bot leaves its Bot Chat for it.
    func startNewConversation() {
        guard canSwitch else { return }
        if isRunning { leaveTurn() }
        switchTo(session: nil, picked: bot.usesBotChat ? true : nil)
    }

    /// Another session can open: nothing is running, or the Mac has the turn and nothing waits behind it. A call
    /// waiting on this turn's reply keeps the chat here too, or it would hear that the job failed.
    /// So does a message still uploading or queued, which belongs to this session.
    var canSwitch: Bool {
        tidying.isEmpty && !isUploading && queued.isEmpty && (!isRunning || (turnSubmitted && onReply == nil))
    }

    /// Opens another of this profile's sessions here, or the Bot Chat again with nil.
    func open(session: String?) {
        // The Bot Chat by its id is the same as asking for it back.
        let session = bot.usesBotChat && session != nil && session == store?.botChatIds[bot.profile] ? nil : session
        guard canSwitch, session != bot.sessionId || (session == nil && !bot.followsBotChat) else { return }
        if isRunning { leaveTurn() }
        switchTo(session: session, picked: session != nil && bot.usesBotChat ? true : nil)
        Task {
            await load(force: true)
            await refreshControls()
        }
    }

    private func switchTo(session: String?, picked: Bool?) {
        parked[bot.sessionId ?? ""] = (composer, unsaved)
        let back = parked.removeValue(forKey: session ?? "")
        composer = back?.composer ?? Composer()
        unsaved = back?.unsaved ?? []
        // A turn still tidying up after itself must not touch the session that opens now.
        turn += 1
        endsStream = false
        isFinishing = false
        landing = nil
        streamingText = ""
        lateSteer = nil
        loadProblem = nil
        var updated = bot
        updated.sessionId = session
        updated.pickedSession = picked
        bot = updated
        store?.upsert(updated)
        lines = unsaved.flatMap(\.lines)
        rows = []
        rowsSession = nil
        callRecords = []
        seenIds = []
        answeredCards = [:]
        cardHistory = [:]
        editedCards = [:]
        errorText = unsaved.first { $0.place == .failed }?.problem
        pinnedStatus = nil
        miniApps = []
        modelName = nil
        contextPercent = nil
        loaded = false
    }

    /// `call` is for a button that runs a connector, once you've said yes to it. Nothing else may carry such a call.
    func send(_ text: String, mode: BusySend = .queue, card: UnsavedLine.Card? = nil, call: String? = nil, id: String = UUID().uuidString) {
        let input = Self.withoutCalls(text.trimmingCharacters(in: .whitespacesAndNewlines)) + (call.map { "\n" + $0 } ?? "")
        guard !input.isEmpty else { return }
        // A dictated message just before this one is still waiting on its tidy, and goes first.
        if isRunning || !tidying.isEmpty {
            show(input, id: id, card: card)
            hold(id: id, input: input, mode: isRunning ? mode : .queue)
            return
        }
        if store?.isDemo == true {
            demoReply(to: input)
            return
        }
        guard let api else {
            errorText = Self.noKey
            unmark(card)
            return
        }
        errorText = nil
        isRunning = true
        show(input, id: id, card: card)
        store?.updateSummary(bot, preview: Self.split(input).text, date: .now, read: isVisible)
        ShareSuggestions.donate(bot: bot)
        begin(id, input, api: api)
    }

    /// Sends a message from the Apple Watch the way one typed here goes, and waits to hear whether the Mac took it: nil
    /// when it did. Nothing awaits before it's on its way, so what was checked just before the call still holds.
    /// `isRepeat` is for one that may have arrived before: it goes under the same `id`, where Hermes knows it again, and
    /// never into a turn, where it wouldn't. `mayGoOn` is asked before a second way of sending is tried.
    func deliver(_ text: String, id: String = UUID().uuidString, to session: String, card: UnsavedLine.Card? = nil, steers: Bool = false,
                 isRepeat: Bool = false, mayGoOn: () -> Bool = { true }) async -> Delivery? {
        let input = Self.withoutCalls(text.trimmingCharacters(in: .whitespacesAndNewlines))
        if store?.isDemo == true {
            mark(card)
            send(input, card: card)
            settle(card)
            return nil
        }
        guard api != nil, bot.sessionId == session, !input.isEmpty else { return .notSent }
        // The same words, sent again by the person after they didn't go. Retry here mustn't send them once more.
        for line in unsaved where line.place == .failed && line.input == input { removePending(line.id) }
        mark(card)
        if isRunning || !tidying.isEmpty {
            return await give(input, id: id, to: session, card: card, mode: isRepeat ? .queue : steers ? .steer : card == nil ? BusySend.forTyping : .queue,
                              mayGoOn: mayGoOn)
        }
        return await withCheckedContinuation { heard in
            listeners[id] = (session, { heard.resume(returning: $0) })
            send(input, card: card, id: id)
        }
    }

    /// From the watch while the bot works. iOS can suspend this app long before the turn ends, and a message waiting here
    /// would go hours later or be lost, so Hermes gets it now: into the turn, or next in its own line, as a reply typed
    /// on a notification does.
    private func give(_ input: String, id: String, to session: String, card: UnsavedLine.Card?, mode: BusySend, mayGoOn: () -> Bool) async -> Delivery? {
        guard let api else { return .notSent }
        let thisTurn = turn
        show(input, id: id, card: card)
        // Listed as being handed over, which keeps this chat on its session and the queue from sending it too.
        queued.append(QueuedMessage(id: id, input: input))
        correcting.insert(id)
        change(id) {
            $0.give(rows: rows)
            $0.sawStep = isInStep
        }
        store?.updateSummary(bot, preview: Self.split(input).text, date: .now, read: isVisible)
        var lost: Delivery?
        do {
            var runs = true
            if mode != .queue, isRunning, canCorrect {
                let answer = try await api.correct(session: session, verb: mode == .steer ? "steer" : "redirect", text: input)
                if answer.isTaken, mode == .interrupt, thisTurn == turn, isRunning { cutOff(by: id) }
                // Anything else may have reached the bot, and would be said twice.
                guard answer.isTaken || answer.neverArrived else { throw URLError(.badServerResponse) }
                runs = !answer.isTaken
                // The lock, the switch or the chat can have changed while Hermes answered.
                if runs, bot.sessionId != session || !mayGoOn() {
                    lost = .notSent
                    runs = false
                    takeAway(id)
                }
            }
            if runs { _ = try await api.startRun(input: input, session: session, key: id) }
        } catch {
            // Its row has already come back, so only the answer was lost.
            if unsaved.contains(where: { $0.id == id }) {
                let problem = AppStore.friendly(error)
                lost = Delivery(error)
                change(id) {
                    $0.place = .failed
                    $0.problem = problem
                }
                if errorText == nil { errorText = problem }
            }
        }
        correcting.remove(id)
        queued.removeAll { $0.id == id }
        if lost == nil { settle(card) } else { unmark(card) }
        sendNextQueued(api: api)
        return lost
    }

    /// A plain choice on a card, tapped on the watch: the same answer `perform` sends, for the same card.
    func answer(_ action: RichCard.Action, on card: RichCard, id: String, as message: String, to session: String, isRepeat: Bool,
                mayGoOn: () -> Bool) async -> Delivery? {
        guard let words = action.message, action.call == nil else { return .notSent }
        let text = Self.withoutDecisions(words) + "\n" + Self.cardAnswerNote(title: card.title ?? card.app, choice: action.label)
            + Self.decisionNote(token: card.decision?.token ?? id, choice: action.label)
        return await deliver(text, id: message, to: session, card: .init(id: id, label: action.label),
                             steers: isRunning && canCorrect && isFromRunningTurn(id), isRepeat: isRepeat, mayGoOn: mayGoOn)
    }

    private nonisolated static let noKey = "This bot has no API key. Pair it again in Settings."

    /// Cards still waiting on you in this chat, newest first. The Mac decides when it can, since it also
    /// knows about cards dismissed on other devices. Without it, the shared rule decides alone.
    /// Cards the Mac says wait on you that this chat can't show: compacting hid their rows, or they're further back
    /// than the chat loads. The Mac sends each card whole, so it can still be shown and answered.
    var cardsFromMac: [ChatLine] {
        guard let session = bot.sessionId, let state = store?.inbox[session] else { return [] }
        // One put off too, so it opens from Upcoming. `waitingCards` leaves those out.
        let needs = state.needs + (state.upcoming ?? [])
        let shown = Set(lines.map(\.id))
        return needs.compactMap { need in
            guard let id = need.card, let full = need.full, !shown.contains(id) else { return nil }
            return ChatLine(id: id, kind: .card(full))
        }
    }

    /// Search and old notifications name transcript rows; rendering names durable revisions. This mapping
    /// is for navigation only, never for accepting an action from an obsolete revision.
    func renderedMessageID(_ source: String) -> String {
        Self.renderedMessageID(source, rows: rows, lines: lines)
    }

    nonisolated static func renderedMessageID(_ source: String, rows: [TranscriptMessage], lines: [ChatLine]) -> String {
        if lines.contains(where: { $0.id == source }) { return source }
        guard let row = rows.first(where: { $0.id == source }), row.role == "tool",
              let card = RichCard.parse(toolResult: row.content), let stable = card.id,
              let shown = lines.first(where: { line in
                  if case .card(let current) = line.kind { return current.id == stable }
                  return false
              }) else { return source }
        return shown.id
    }

    /// A card by its message ID: in the chat, or else from the Mac's waiting list.
    func card(withID id: String) -> RichCard? {
        let line = lines.first { $0.id == id } ?? cardsFromMac.first { $0.id == id }
        if case .card(let card) = line?.kind { return card }
        return nil
    }

    var waitingCards: [ChatLine] {
        let fromMac = bot.sessionId.flatMap { store?.inbox[$0] }.map { Set($0.needs.compactMap(\.card)) }
        let answered = Decisions.answered(in: sentLines)
        return (lines.reversed() + cardsFromMac).filter { line in
            guard case .card(let card) = line.kind, Decisions.asksSomething(card), answeredCards[line.id] == nil,
                  !answered.contains(line.id) else { return false }
            // Handed to a helper: it's being done, so it isn't waiting on you. One that failed waits again.
            if let job = soloJobs[line.id], !job.isFailed { return false }
            return fromMac?.contains(line.id) ?? true
        }
    }

    /// The chat without messages that never went, which haven't answered anything.
    var sentLines: [ChatLine] {
        let notSent = notSent
        return notSent.isEmpty ? lines : lines.filter { !notSent.contains($0.id) }
    }

    /// Shows a card as answered the moment it's tapped. The Mac is told once the answer has reached the bot:
    /// told before, a card whose answer never went stayed dealt with on every device.
    private func mark(_ card: UnsavedLine.Card?) {
        guard let card, let label = card.label else { return }
        answeredCards[card.id] = label
        saveAnswers()
        if card.closes, let session = bot.sessionId { store?.closeNeed(session: session, card: card.id) }
    }

    /// The answer never went, so the card waits on you again.
    private func unmark(_ card: UnsavedLine.Card?) {
        guard let card, let label = card.label, answeredCards[card.id] == label else { return }
        answeredCards[card.id] = nil
        saveAnswers()
    }

    /// The bot has the answer.
    private func settle(_ card: UnsavedLine.Card?) {
        guard let card, let label = card.label else { return }
        if answeredCards[card.id] == nil {
            answeredCards[card.id] = label
            saveAnswers()
        }
        if card.closes { close(card: card.id, dismissed: false) }
    }

    private func saveAnswers() {
        guard let session = bot.sessionId else { return }
        UserDefaults.standard.set(answeredCards, forKey: "answeredCards.\(session)")
    }

    /// Answered or dismissed: it stops waiting here, on Home and on the Mac. `session` is the chat the card lives
    /// in, when it was answered from a project page rather than this chat. `why` is your reason for dismissing it.
    func close(card id: String, dismissed: Bool, session other: String? = nil, why: String? = nil) {
        if dismissed { answeredCards[id] = "Not needed" }
        guard let session = other ?? bot.sessionId else { return }
        // Kept until the Mac has it, so a dismissal sent again later still carries its reason.
        let whyKey = "dismissedWhy.\(session)"
        var whys = UserDefaults.standard.dictionary(forKey: whyKey) as? [String: String] ?? [:]
        if dismissed, let why {
            whys[id] = why
            UserDefaults.standard.set(whys, forKey: whyKey)
            cardHistory[id, default: CardHistory()].closed = .init(how: "dismissed", why: why, at: Date.now.timeIntervalSince1970)
        }
        let reason = dismissed ? whys[id] : nil
        let label = answeredCards[id]
        if session == bot.sessionId {
            UserDefaults.standard.set(answeredCards, forKey: "answeredCards.\(session)")
        } else if let label {
            var there = UserDefaults.standard.dictionary(forKey: "answeredCards.\(session)") as? [String: String] ?? [:]
            there[id] = label
            UserDefaults.standard.set(there, forKey: "answeredCards.\(session)")
        }
        store?.closeNeed(session: session, card: id)
        Task {
            guard let api, (try? await api.closeCard(session: session, card: id, dismissed: dismissed, label: label, why: reason)) != nil,
                  reason != nil else { return }
            var left = UserDefaults.standard.dictionary(forKey: whyKey) as? [String: String] ?? [:]
            left[id] = nil
            UserDefaults.standard.set(left.isEmpty ? nil : left, forKey: whyKey)
        }
    }

    /// Cards answered elsewhere, from a project page or another device, show what was chosen here too.
    private func catchUpAnswers(_ session: String) {
        guard let api, store?.isDemo != true else { return }
        Task {
            guard let found = try? await api.cardAnswers(session: session), bot.sessionId == session else { return }
            if let history = found.history, history != cardHistory { cardHistory = history }
            for (card, label) in found.answers where answeredCards[card] != label { answeredCards[card] = label }
        }
    }

    func perform(_ action: RichCard.Action, onCard id: String, final: RichCard? = nil) {
        if action.call != nil {
            runCardCall(action, onCard: id)
            return
        }
        // Not held back while the bot is busy: it runs apart from this chat.
        if action.solo == true, final == nil, store?.isDemo != true, api != nil, bot.sessionId != nil {
            runSolo(action, onCard: id)
            return
        }
        guard var message = action.message else { return }
        // A tap never waits on the bot: it lands now and goes where it belongs (Triage).
        if isRunning, final == nil {
            let card = card(withID: id)
            let route = card.map {
                Triage.route(action, on: $0, running: true, fresh: isFromRunningTurn(id),
                             helpers: Integrations.isOn(Integrations.cardHelpers, default: true)
                                && store?.isDemo != true && api != nil && bot.sessionId != nil,
                             canSteer: canCorrect)
            } ?? .queue
            if route == .helper {
                runSolo(action, onCard: id, helper: true)
                return
            }
            sendAnswer(message, action: action, onCard: id, mode: route == .steer ? .steer : .queue)
            return
        }
        let answer = UnsavedLine.Card(id: id, label: action.label)
        mark(answer)
        // The card may be far back in the chat, so say which one this answers.
        let title = card(withID: id).flatMap { $0.title ?? $0.app }
        message = Self.withoutDecisions(message) + "\n" + Self.cardAnswerNote(title: title, choice: action.label)
        message += decisionAnswerNote(onCard: id, choice: action.label)
        if let final {
            editedCards[id] = final
            message += "\n" + Self.finalDraftMarker + "\n" + Self.withoutDecisions(Self.describe(final))
        }
        if let session = bot.sessionId {
            UserDefaults.standard.set(try? JSONEncoder().encode(editedCards), forKey: "editedCards.\(session)")
        }
        // An edited card's own button, while the bot works: it waits its turn like any other answer.
        send(message, card: answer)
    }

    /// Whether a card came from the turn running now: nothing you said since it, so that turn is waiting on it.
    private func isFromRunningTurn(_ id: String) -> Bool {
        guard let index = lines.firstIndex(where: { $0.id == id }) else { return false }
        return !lines[index...].contains { if case .user = $0.kind { return true } else { return false } }
    }

    /// A card's answer sent while the bot works: settled on the card now, and steering or queued in the chat.
    private func sendAnswer(_ message: String, action: RichCard.Action, onCard id: String, mode: BusySend) {
        let answer = UnsavedLine.Card(id: id, label: action.label)
        mark(answer)
        let title = card(withID: id).flatMap { $0.title ?? $0.app }
        Haptics.tap()
        send(Self.withoutDecisions(message) + "\n" + Self.cardAnswerNote(title: title, choice: action.label)
             + decisionAnswerNote(onCard: id, choice: action.label), mode: mode, card: answer)
    }

    /// A solo button: the Mac runs the message the bot put on the card in a short session of its own, so you can
    /// tap the next card at once. The phone says only which button on which card, and what was typed on it.
    private func runSolo(_ action: RichCard.Action, onCard id: String, helper: Bool = false) {
        guard let api, let session = bot.sessionId, soloJobs[id]?.isRunning != true else { return }
        soloJobs[id] = .pending(card: id, label: action.label)
        soloTaken.remove(id)
        let inputs = (action.inputs ?? [:]).mapValues(\.summary)
        Task {
            do {
                if let job = try await api.startSolo(session: session, card: id, label: action.label, inputs: inputs,
                                                     helper: helper) {
                    soloJobs[id] = job
                    watchSolo()
                    return
                }
            } catch {
                soloJobs[id] = .failed(card: id, label: action.label, problem: AppStore.friendly(error))
                return
            }
            // This Mac can't run it on its own, so it goes to the chat as it always did.
            // Pinned to the chat for this tap, so it doesn't come back here.
            soloJobs[id] = nil
            var plain = action
            plain.solo = false
            perform(plain, onCard: id)
        }
    }

    /// Follows the Mac's runs until none is left working.
    private func watchSolo() {
        guard !soloWatching, let api, let session = bot.sessionId else { return }
        soloWatching = true
        Task {
            defer { soloWatching = false }
            for _ in 0..<400 {
                try? await Task.sleep(for: .seconds(1.5))
                guard bot.sessionId == session else { return }
                if let jobs = try? await api.soloJobs(session: session) {
                    soloJobs = SoloJob.merge(jobs, into: soloJobs)
                }
                if !soloJobs.values.contains(where: \.isRunning) { return }
            }
        }
    }

    /// After the chat loads: runs started earlier, perhaps from another device, still show on their cards.
    private func catchUpSolo() {
        guard let api, let session = bot.sessionId, store?.isDemo != true else { return }
        Task {
            guard let jobs = try? await api.soloJobs(session: session), !jobs.isEmpty else { return }
            soloJobs = SoloJob.merge(jobs, into: soloJobs)
            if soloJobs.values.contains(where: \.isRunning) { watchSolo() }
        }
    }

    /// Got it folds the card to its result. Talk about this does too, and brings the result into this chat.
    func takeSolo(onCard id: String, talk: Bool) {
        guard let job = soloJobs[id], !job.isRunning else { return }
        soloTaken.insert(id)
        answeredCards[id] = job.result ?? job.label
        if let session = bot.sessionId {
            UserDefaults.standard.set(Array(soloTaken), forKey: "soloTaken.\(session)")
            UserDefaults.standard.set(answeredCards, forKey: "answeredCards.\(session)")
        }
        close(card: id, dismissed: false)
        if !job.id.isEmpty, let api { Task { try? await api.takeSolo(job: job.id, talk: talk) } }
        guard talk else { return }
        let title = card(withID: id).flatMap { $0.title ?? $0.app }
        var said = job.worked ? "From my card, you did this: \(job.result ?? job.label)." : "This didn't work: \(job.problem ?? job.label)."
        if let link = job.link, !link.isEmpty { said += " \(link)" }
        if let needs = job.needsYou { said += " Still needs me: \(needs)." }
        send("Let's talk about this. " + Self.withoutDecisions(said) + "\n" + Self.cardAnswerNote(title: title, choice: "Talk about this"))
    }

    /// A button that runs a connector tool. The turn carries only which button on which card; the Mac's plugin
    /// finds that card in this chat and runs exactly what the bot put on it, with no model turn, and its reply
    /// says how it went. While the bot works it's queued, never steered: the plugin only runs a call that
    /// starts a turn.
    private func runCardCall(_ action: RichCard.Action, onCard id: String) {
        // Already tapped and on its way.
        guard !unsaved.contains(where: { $0.card?.id == id && $0.place != .failed && !$0.isAnswered }) else { return }
        let card = card(withID: id)
        let title = card?.title ?? ""
        // Durable calls are acknowledged by the registry after execution; a rejected stale tap must not
        // leave an optimistic success stuck on the phone.
        let answer = UnsavedLine.Card(id: id, label: card?.decision == nil ? action.done ?? action.label : nil, closes: false)
        if let label = answer.label {
            answeredCards[id] = label
            saveAnswers()
        }
        struct Tap: Encodable { let title: String; let label: String; let inputs: [String: CardValue]?; let decision: String? }
        let tap = (try? JSONEncoder().encode(Tap(title: title, label: action.label, inputs: action.inputs, decision: card?.decision?.token ?? (card == nil ? nil : id))))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        send(action.label, card: answer, call: Self.cardCallPrefix + " " + tap + "]")
    }

    nonisolated static let cardCallPrefix = "[Card call:"

    /// A message with any connector call in it made plain words. A bot writes what its buttons and suggestions send, and
    /// a call in there would run with nobody asked.
    nonisolated static func withoutCalls(_ text: String) -> String {
        text.replacingOccurrences(of: cardCallPrefix, with: "(Card call:")
    }

    nonisolated static let cardDecisionPrefix = "[Card decision:"

    /// A card's own words with any decision line in them made plain. The plugin takes the first one it finds as the
    /// answer, so one that a bot wrote into a button would answer another card than the one tapped.
    nonisolated static func withoutDecisions(_ text: String) -> String {
        text.replacingOccurrences(of: cardDecisionPrefix, with: "(Card decision:")
    }

    /// A message that's being sent again, with the call you said yes to when it's a calling button's. That's its last
    /// line, and only such a button's message has one.
    nonisolated static func takingCall(_ input: String) -> (words: String, call: String?) {
        guard let start = input.range(of: "\n" + cardCallPrefix, options: .backwards),
              !input[start.upperBound...].contains("\n") else { return (input, nil) }
        return (String(input[..<start.lowerBound]), String(input[start.lowerBound...].dropFirst()))
    }

    /// What Hermes keeps in place of a turn a plugin answered itself, such as a card call. Never shown.
    nonisolated static let withheldPrompt = "[Message withheld: a pre_llm_call policy hook blocked it.]"

    /// Throws when the Mac can't be asked, so a card can tell that from a Mac with no Gmail account.
    /// `auto` is for a page that asks only by being on screen, which the Mac refuses while Mail is off in Watching.
    func mailAccounts(auto: Bool = false) async throws -> [MailAccount] {
        guard let api else { throw APIError(status: 0, message: "Pair Hermes first.") }
        return try await api.mailAccounts(auto: auto)
    }

    /// Sends the email directly from the Mac. The agent only hears about it afterwards, so a turn
    /// can't change the text or send it twice. Throws with a message for the card if it didn't go out.
    func sendMail(_ final: RichCard, from: String, onCard id: String, session other: String? = nil) async throws {
        guard let api else { throw APIError(status: 0, message: "Pair Hermes first.") }
        let fields = Dictionary((final.fields ?? []).map { ($0.label.lowercased(), $0.value) }) { first, _ in first }
        var draft = ["id": "\(other ?? bot.sessionId ?? bot.profile):\(id)", "from": from, "to": fields["to"] ?? "",
                     "cc": fields["cc"] ?? "", "subject": fields["subject"] ?? final.title ?? "", "body": final.body ?? ""]
        if let token = final.decision?.token {
            draft["decision"] = token
            draft["profile"] = bot.profile
            draft["session"] = other ?? bot.sessionId
        }
        if let reply = final.mail?.replyToMessageId { draft["reply_to_message_id"] = reply }
        let message = try await api.sendMail(draft)
        answeredCards[id] = "Sent"
        editedCards[id] = final
        if let session = bot.sessionId {
            UserDefaults.standard.set(answeredCards, forKey: "answeredCards.\(session)")
            UserDefaults.standard.set(try? JSONEncoder().encode(editedCards), forKey: "editedCards.\(session)")
        }
        Haptics.success()
        close(card: id, dismissed: false, session: other)
        send("Sent the email\n" + Self.alreadySentMarker + "\nGmail message: \(message)\n" + Self.describe(final))
    }

    /// Throws when the Mac can't be asked, so a card can tell that from a Mac with no Google account.
    func calendarAccounts() async throws -> [String] {
        guard let api else { throw APIError(status: 0, message: "Pair Hermes first.") }
        return try await api.calendarAccounts()
    }

    /// What came of the invitation on a card, once it has gone out.
    func invite(onCard id: String) -> InviteReceipt? {
        UserDefaults.standard.data(forKey: "invite.\(bot.sessionId ?? bot.profile):\(id)")
            .flatMap { try? JSONDecoder().decode(InviteReceipt.self, from: $0) }
    }

    /// Makes the meeting in Google Calendar from the Mac, which emails the guests. As with mail, the bot
    /// only hears afterwards, so a turn can't change it or send it twice.
    func sendInvite(_ fields: [String: Any], summary: String, onCard id: String) async throws -> InviteReceipt {
        guard let api else { throw APIError(status: 0, message: "Pair Hermes first.") }
        let key = "\(bot.sessionId ?? bot.profile):\(id)"
        var identity: [String: Any] = ["id": key]
        if let token = card(withID: id)?.decision?.token, let session = bot.sessionId {
            identity.merge(["decision": token, "profile": bot.profile, "session": session]) { _, new in new }
        }
        let body = try JSONSerialization.data(withJSONObject: fields.merging(identity) { _, new in new })
        let receipt = try await api.sendInvite(body)
        UserDefaults.standard.set(try? JSONEncoder().encode(receipt), forKey: "invite.\(key)")
        answeredCards[id] = "Invited"
        if let session = bot.sessionId { UserDefaults.standard.set(answeredCards, forKey: "answeredCards.\(session)") }
        Haptics.success()
        close(card: id, dismissed: false)
        let links = [receipt.link.map { "Event: \($0)" }, receipt.meet.map { "Meet: \($0)" }].compactMap { $0 }
        send((["Sent the invitation", Self.inviteSentMarker] + links + [summary]).joined(separator: "\n"))
        return receipt
    }

    nonisolated static let inviteSentMarker = "[Already sent: the app created this event in Google Calendar when the user tapped Send invites, and Google emailed the guests. Do not create it or invite anyone again. Acknowledge in a few words.]"

    /// Records a text sent from Apple's compose sheet, so the card locks and the bot knows it went out.
    func messageSent(_ final: RichCard, onCard id: String) {
        answeredCards[id] = "Sent"
        editedCards[id] = final
        if let session = bot.sessionId {
            UserDefaults.standard.set(answeredCards, forKey: "answeredCards.\(session)")
            UserDefaults.standard.set(try? JSONEncoder().encode(editedCards), forKey: "editedCards.\(session)")
        }
        Haptics.success()
        close(card: id, dismissed: false)
        let text = final.message.map { "To: \($0.to.joined(separator: ", "))\n\n\($0.body)" } ?? ""
        send("Sent the message\n" + Self.messageSentMarker + "\n" + text)
    }

    /// The owner typed a card's entry into the bot browser. The bot hears that it's done, never what it was.
    func browserEntered(onCard id: String, outcome: BrowserEntryOutcome) {
        let label: String, message: String
        switch outcome {
        case .entered:
            (label, message) = ("Entered", "Entered it in the browser\n" + Self.browserEnteredMarker)
        case .done:
            (label, message) = ("Done", "Done in the browser\n" + Self.browserDoneMarker)
        case .couldNot(let why):
            // The bot was waiting on this card; now it hears why it didn't happen, and looks again.
            (label, message) = ("Couldn't enter it", "Couldn't enter it in the browser: \(why)\n" + Self.browserCouldNotMarker)
        }
        answeredCards[id] = label
        if let session = bot.sessionId {
            UserDefaults.standard.set(answeredCards, forKey: "answeredCards.\(session)")
        }
        Haptics.success()
        close(card: id, dismissed: false)
        send(message)
    }

    nonisolated static let browserCouldNotMarker = "[The user couldn't enter it from their phone. Look at the page again: if it still needs them, call hermit_browser_help again rather than asking in chat.]"

    nonisolated static let browserDoneMarker = "[The user did that step on the page themselves. Look at the page again and carry on.]"

    nonisolated static let browserEnteredMarker = "[Entered by the user straight into the bot browser. You never see what it was. Carry on with the page.]"

    nonisolated static let messageSentMarker = "[Already sent: the user sent this text from their iPhone. Do not send it again. Acknowledge in a few words.]"

    #if DEBUG
    /// A card no bot sent, for trying one out. Its ID is a number, as a real card's is.
    func show(_ card: RichCard) {
        lines.append(ChatLine(id: "999999", kind: .card(card)))
    }

    /// A reply no bot sent, for trying out how one is drawn: its pictures, say.
    func show(reply text: String) {
        lines.append(ChatLine(id: "999998", kind: .assistant(text)))
    }

    /// Photos nobody sent, drawn here so no Mac is asked for them, for trying out the stack they sit in.
    func show(photos count: Int) {
        let shapes = [CGSize(width: 1200, height: 900), CGSize(width: 900, height: 1600), CGSize(width: 1000, height: 1000)]
        let files = (0..<max(count, 1)).map { index -> SentFile in
            let size = shapes[index % shapes.count], path = "debug/photo-\(index + 1).png"
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            PhotoCache.images[path] = UIGraphicsImageRenderer(size: size, format: format).image { context in
                UIColor(hue: CGFloat(index) * 0.23 + 0.05, saturation: 0.55, brightness: 0.85, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                let text = "\(index + 1)" as NSString
                text.draw(at: CGPoint(x: size.width / 2 - 80, y: size.height / 2 - 150),
                          withAttributes: [.font: UIFont.systemFont(ofSize: 260, weight: .bold), .foregroundColor: UIColor.white])
            }
            return SentFile(name: "photo-\(index + 1).png", path: path)
        }
        lines.append(ChatLine(id: "999997-files", kind: .attachments(files)))
    }
    #endif

    /// A call that just ended, shown at once without waiting for the next reload.
    func addCall(_ record: CallRecord) {
        guard !lines.contains(where: { $0.id == "call-\(Int(record.started))" }) else { return }
        add(ChatLine(id: "call-\(Int(record.started))", kind: .call(record)))
    }

    /// Hidden after a card's answer. Without it, "Yes" reads as a reply to the bot's latest message.
    nonisolated static func cardAnswerNote(title: String?, choice: String) -> String {
        let card = title.map { "your card \"\($0)\"" } ?? "your card"
        return withoutDecisions("\(cardAnswerPrefix) this answers \(card), choosing \"\(choice)\". It may be from earlier in the chat. Answer that card, not your latest message.]")
    }

    private func decisionAnswerNote(onCard id: String, choice: String) -> String {
        card(withID: id).map { Self.decisionNote(token: $0.decision?.token ?? id, choice: choice) } ?? ""
    }

    private nonisolated static func decisionNote(token: String, choice: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: ["token": token, "label": choice]),
              let json = String(data: data, encoding: .utf8) else { return "" }
        return "\n" + cardDecisionPrefix + " " + json + "]"
    }

    nonisolated static let cardAnswerPrefix = "[Card answer:"

    /// The Mac's note of what solo taps did. Only its reply, the summary, shows in the chat.
    nonisolated static let soloResultsPrefix = "[Card results:"

    /// Hidden after a swipe-to-reply message, quoting what it answers.
    nonisolated static func replyNote(quoting message: String) -> String {
        let flat = message.split(whereSeparator: \.isNewline).joined(separator: " ")
            .replacingOccurrences(of: "\"", with: "'")
        let quote = flat.count > 400 ? flat.prefix(400) + "…" : flat
        if message.hasPrefix(tidingQuotePrefix) {
            return "\(replyPrefix) \"\(quote)\". This is a card from the user's Tidings feed in Hermit, written from their recent chats, calendar and reminders. It is not a message in this chat. The user wants to talk about it.]"
        }
        return "\(replyPrefix) \"\(quote)\". The user is replying to this message, which may be from earlier in the chat. Answer with it in mind.]"
    }

    /// How a quoted Tidings card starts, which is how a reply to one is told from a reply to a message.
    nonisolated static let tidingQuotePrefix = "Tidings card: "

    nonisolated static let replyPrefix = "[Replying to:"

    /// The start of the quoted message in a reply's hidden note, for the small line above it.
    nonisolated static func repliedQuote(_ text: String) -> String? {
        guard let note = text.split(separator: "\n").first(where: { $0.hasPrefix(replyPrefix) }),
              let match = note.firstMatch(of: /^\[Replying to: "(.*)"\. (?:The user is replying|This is a card)/) else { return nil }
        let quote = String(match.1)
        return quote.count > 60 ? String(quote.prefix(60)).trimmingCharacters(in: .whitespaces) + "…" : quote
    }

    /// The card title in a message's hidden answer note, if it has one.
    nonisolated static func answeredCardTitle(_ text: String) -> String? {
        guard let note = text.split(separator: "\n").first(where: { $0.hasPrefix(cardAnswerPrefix) }),
              let match = note.firstMatch(of: /your card "(.+?)", choosing/) else { return nil }
        return String(match.1)
    }

    /// Hides what follows, like `finalDraftMarker`.
    nonisolated static let alreadySentMarker = "[Already sent: the app sent this email itself when the user tapped Send. Do not send it again. Acknowledge in a few words.]"

    /// Everything after this line is for the agent, so the chat shows only the short message above it.
    nonisolated static let finalDraftMarker = "[Final draft: the user reviewed and edited this on the card. Use exactly this text, word for word, and change nothing.]"

    private static func describe(_ card: RichCard) -> String {
        let fields = (card.fields ?? []).filter { !$0.value.isEmpty }.map { "\($0.label): \($0.value)" }
        return (fields + ["", card.body ?? ""]).joined(separator: "\n")
    }

    /// Files go to the Mac first, then the message tells the agent where they are. Bot Chat itself
    /// refuses uploads, and this way the agent opens them with its normal tools.
    /// `quote` is what the message replies to, only so it can go back in the box if the files don't arrive.
    func send(_ text: String, attachments: [PendingAttachment], mode: BusySend = .queue, tidy: TidyLater? = nil,
              quote: String? = nil) {
        let text = Self.withoutCalls(text)
        if store?.isDemo != true, api == nil {
            composer.giveBack(Self.split(text).text, attachments: attachments, quote: quote)
            errorText = Self.noKey
            return
        }
        if let tidy, attachments.isEmpty, store?.isDemo != true, api != nil { return stage(text, mode: mode, tidy: tidy) }
        guard !attachments.isEmpty else { return send(text, mode: mode) }
        if store?.isDemo == true {
            // A demo has nowhere to upload to, so the photo is shown and the made-up bot replies to the words.
            let shown = attachments.map { SentFile(name: $0.name, path: "local:\($0.id)") }
            for (file, attachment) in zip(shown, attachments) { PhotoCache.images[file.path] = attachment.thumbnail }
            add(ChatLine(id: "\(UUID().uuidString)-files", kind: .attachments(shown)))
            return send(text.isEmpty ? "Here's a file" : text, mode: mode)
        }
        guard let api else { return send(text, mode: mode) }
        // Shown straight away from the phone's own copy, so sending never looks like nothing happened.
        let id = UUID().uuidString
        let local = attachments.map { SentFile(name: $0.name, path: "local:\($0.id)") }
        for (file, attachment) in zip(local, attachments) { PhotoCache.images[file.path] = attachment.thumbnail }
        show(text, id: id, lines: [ChatLine(id: "\(id)-files", kind: .attachments(local))] + Self.userLines(text, id: id))
        uploads += 1
        let box = composer
        // The tidy, if one is owed, comes back while the files go up.
        let tidied = tidy.map { tidy in Task { await Self.tidied(tidy) } }
        Task {
            defer { uploads -= 1 }
            var text = text
            do {
                var notes: [String] = []
                for attachment in attachments {
                    let path = try await api.upload(attachment.data, name: attachment.name)
                    PhotoCache.images[path] = attachment.thumbnail
                    notes.append("[Attached: \(attachment.name) | \(path)]")
                }
                if let better = await tidied?.value {
                    text = better
                    retext(id, to: better)
                }
                let words = Self.split(text).text
                change(id) { $0.input = Self.compose(text, notes: notes) }
                submit(Self.compose(text, notes: notes), preview: words.isEmpty ? "Sent a photo" : words, id: id, mode: mode)
            } catch {
                // Nothing reached the bot, so the bubbles come back off and everything returns to the box it
                // came from, open or not.
                takeAway(id)
                box.giveBack(Self.split(text).text, attachments: attachments, quote: quote)
                errorText = "Couldn't send \(attachments.count == 1 ? "that file" : "those files"). " + AppStore.friendly(error)
            }
        }
    }

    /// Dictated words sent before the Mac's tidy of them came back. They show at once, as said, and wait as a
    /// queued message no one sees as waiting; the tidied words replace them on screen and go to the bot when the
    /// answer comes, or the words as said after `tidyWait`. A message sent meanwhile goes after this one.
    private func stage(_ text: String, mode: BusySend, tidy: @escaping TidyLater) {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        let id = UUID().uuidString
        errorText = nil
        show(input, id: id)
        queued.append(QueuedMessage(id: id, input: input))
        tidying.insert(id)
        store?.updateSummary(bot, preview: Self.split(input).text, date: .now, read: isVisible)
        ShareSuggestions.donate(bot: bot)
        let staged = Date.now
        Task {
            let better = await Self.tidied(tidy)?.trimmingCharacters(in: .whitespacesAndNewlines)
            tidying.remove(id)
            VoiceLog.note("dictation: shown at once, sent \(better == nil ? "as said" : "tidied") after \(String(format: "%.2f", Date.now.timeIntervalSince(staged))) s")
            // Removed while it waited, such as by leaving the chat.
            guard let index = queued.firstIndex(where: { $0.id == id }) else { return }
            if let better, !better.isEmpty, better != input {
                queued[index] = QueuedMessage(id: id, input: better)
                change(id) { $0.input = better }
                retext(id, to: better)
                store?.updateSummary(bot, preview: Self.split(better).text, date: .now, read: isVisible)
            }
            if isRunning, mode != .queue { correct(id, mode) }
            if let api { sendNextQueued(api: api) }
        }
    }

    /// Long enough for reading the stretches over and then the Mac's tidy, which took up to 6 s when its model had
    /// to load, and no longer: past this the words go as said.
    nonisolated static let tidyWait = Duration.seconds(8)

    /// The tidy, or nil if it has nothing or takes longer than `wait`.
    nonisolated static func tidied(_ tidy: @escaping TidyLater, wait: Duration = tidyWait) async -> String? {
        // A task group waits for all its children on exit, even after cancelAll. The production tidy
        // awaits an independent request's value, which doesn't inherit its waiter's cancellation.
        // A one-result stream lets the deadline (or caller cancellation) release Send immediately.
        let (results, continuation) = AsyncStream<String?>.makeStream(bufferingPolicy: .bufferingOldest(1))
        let work = Task {
            continuation.yield(await tidy())
            continuation.finish()
        }
        let timer = Task {
            do { try await Task.sleep(for: wait) } catch { return }
            continuation.yield(nil)
            continuation.finish()
        }
        defer {
            work.cancel()
            timer.cancel()
            continuation.finish()
        }
        var iterator = results.makeAsyncIterator()
        return await iterator.next() ?? nil
    }

    /// A message on screen shows the words it went with.
    private func retext(_ id: String, to text: String) {
        let words = Self.split(text).text
        guard let index = lines.firstIndex(where: { $0.id == id }), case .user = lines[index].kind, !words.isEmpty else { return }
        lines[index] = ChatLine(id: id, kind: .user(words))
        change(id) { line in
            if let place = line.lines.firstIndex(where: { $0.id == id }) { line.lines[place] = lines[index] }
        }
    }

    /// Sends a message whose chat lines are already on screen.
    private func submit(_ input: String, preview: String, id: String, mode: BusySend) {
        guard let api else { return }
        if isRunning || !tidying.isEmpty {
            hold(id: id, input: input, mode: isRunning ? mode : .queue)
            return
        }
        store?.updateSummary(bot, preview: preview, date: .now, read: isVisible)
        ShareSuggestions.donate(bot: bot)
        begin(id, input, api: api)
    }

    // MARK: Sending while a turn is running

    /// Only the bot chat's live session can take a message mid-turn.
    var canCorrect: Bool { bot.usesBotChat && bot.sessionId != nil }
    /// Waiting messages, shown as waiting. One waiting only on its tidy, with the bot free, isn't: it goes in a
    /// moment.
    var pendingMessages: Set<String> { Set(queued.map(\.id)).subtracting(isRunning ? [] : tidying) }
    /// A dictated message is about to go: the chat shows the bot as starting on it.
    var isStaging: Bool { !isRunning && !tidying.isEmpty }

    private func hold(id: String, input: String, mode: BusySend) {
        queued.append(QueuedMessage(id: id, input: input))
        if mode != .queue { correct(id, mode) }
    }

    /// Long press on a waiting message.
    func changePending(_ id: String, to mode: BusySend) {
        guard mode != .queue, let entry = queued.first(where: { $0.id == id }) else { return }
        // A card's connector call only runs as a turn of its own.
        if entry.input.contains(Self.cardCallPrefix) {
            if mode == .interrupt { interruptAndSendNext(id) }
            return
        }
        correct(id, mode)
    }

    func removePending(_ id: String) {
        guard !correcting.contains(id) else { return }
        guard let line = unsaved.first(where: { $0.id == id }), line.place != .given else { return }
        queued.removeAll { $0.id == id }
        takeAway(id)
        unmark(line.card)
        if line.place == .failed, notSent.isEmpty, errorText == line.problem { errorText = nil }
    }

    /// A message stays queued until Hermes accepts it, so a refusal can never lose it.
    private func correct(_ id: String, _ mode: BusySend) {
        guard let entry = queued.first(where: { $0.id == id }), let api, !correcting.contains(id) else { return }
        guard canCorrect, let session = bot.sessionId else {
            if mode == .interrupt { interruptAndSendNext(id) }
            return
        }
        correcting.insert(id)
        // From now on, since a reload could bring its row before Hermes answers here.
        change(id) {
            $0.give(rows: rows)
            $0.sawStep = isInStep
        }
        let thisTurn = turn, card = unsaved.first { $0.id == id }?.card
        Task {
            let accepted = (try? await api.correct(session: session, verb: mode == .steer ? "steer" : "redirect", text: entry.input))?.isTaken == true
            if accepted, mode == .interrupt {
                // The last words of the reply it cut off are still arriving.
                if liveConnected { try? await Task.sleep(for: .milliseconds(250)) }
                if thisTurn == turn, isRunning { cutOff(by: id) }
            }
            correcting.remove(id)
            if accepted {
                queued.removeAll { $0.id == id }
                settle(card)
            } else if !unsaved.contains(where: { $0.id == id }) {
                // Only Hermes's answer was lost: its row has already come back. Sent again, it'd be said twice.
                queued.removeAll { $0.id == id }
                settle(card)
            } else {
                change(id) { $0.place = .waiting }
                if mode == .interrupt { interruptAndSendNext(id) }
            }
            sendNextQueued(api: api)
        }
    }

    /// An accepted interrupt: Hermes saves what the reply had said, then your message, then answers it. The
    /// half reply used to stay in the live row under your message, with the new reply run on after it.
    private func cutOff(by id: String) {
        flushBacklog()
        let said = streamingText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !said.isEmpty {
            let place = lines.firstIndex { $0.id == id || $0.id.hasPrefix(id + "-") } ?? lines.count
            lines.insert(keepReply(said, kind: .partial, before: id), at: min(place, max(0, lines.count - tail)))
        }
        streamingText = ""
        raise { $0.id == id }
        startThinkingTicker()
    }

    private func interruptAndSendNext(_ id: String) {
        guard let index = queued.firstIndex(where: { $0.id == id }) else { return }
        queued.insert(queued.remove(at: index), at: 0)
        stop()
    }

    private func sendNextQueued(api: HermesAPI) {
        // A message still waiting on its tidy holds the ones behind it, so they keep their order.
        guard !isRunning, let index = queued.firstIndex(where: { !correcting.contains($0.id) }),
              !tidying.contains(queued[index].id) else { return }
        let next = queued.remove(at: index)
        begin(next.id, next.input, api: api)
    }

    private func begin(_ id: String, _ input: String, api: HermesAPI) {
        // Sent while the last reply was still being reloaded.
        if isFinishing { land() }
        change(id) { $0.give(rows: rows) }
        raise { $0.place == .given }
        rowsBefore = Set(rows.map(\.id))
        isInStep = false
        errorText = nil
        isRunning = true
        streamingText = ""
        liveTeammate = nil
        currentRequest = input
        recentSteps = []
        narrator.prepare()
        startThinkingTicker()
        LiveActivities.start(bot: bot, api: api)
        runTask = Task { await run(id, input: input, api: api) }
    }

    /// Lets go of a turn the Mac already has, so another session can open while it works. Its reply lands in
    /// its own session, which shows it working until then. A message still waiting to go keeps the chat here.
    private func leaveTurn() {
        runTask?.cancel()
        runTask = nil
        ticker?.cancel()
        pacer?.cancel()
        pacer = nil
        streamBacklog = ""
        streamingText = ""
        // Drops the Bot Chat's live feed.
        turn += 1
        runId = nil
        turnSubmitted = false
        pendingControl = nil
        liveTeammate = nil
        isRunning = false
    }

    /// Rotates through varied phrases until the agent picks its first step.
    private func startThinkingTicker() {
        ticker?.cancel()
        var phrases = ActivityNarrator.thinkingPhrases.shuffled()
        liveStatus = phrases.removeFirst()
        liveIcon = ActivityIcon.thinking
        browsedSite = nil
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.8))
                guard !Task.isCancelled, let self else { return }
                if phrases.isEmpty { phrases = ActivityNarrator.thinkingPhrases.shuffled() }
                self.liveStatus = phrases.removeFirst()
            }
        }
    }

    /// Shows a plain phrase at once, then upgrades it when the on-device model has a better one.
    private func narrate(tool: String?, detail: String?) {
        ticker?.cancel()
        // A bot on a page in the bot browser: its page comes up small beside the chat.
        if let tool, tool.hasPrefix("browser_"), isVisible { BrowserPiP.shared.botBrowsing(profile: bot.profile, hint: detail) }
        // A bot using the computer itself: its screen comes up small instead.
        if tool == "computer_use", isVisible { BrowserPiP.shared.botOnScreen(profile: bot.profile) }
        if tool == "hermit_phone", isVisible { BrowserPiP.shared.botOnPhone(profile: bot.profile) }
        if tool == "message_agent", let target = detail?.firstMatch(of: /['"]target['"]\s*:\s*['"]([^'"]+)/)?.1 {
            let handle = AppStore.profile(handle: String(target))
            liveTeammate = handle
            liveIcon = ActivityIcon.teammate
            liveStatus = "Asking \(store?.displayName(handle: handle) ?? handle)"
            if isVisible { Haptics.step() }
            return
        }
        liveTeammate = nil
        liveIcon = ActivityIcon.symbol(forTool: tool)
        liveApp = store?.site(forTool: tool, profile: bot.profile)
        if liveApp == nil, ActivityIcon.isPageTool(tool) {
            // A click or a scroll names no address, so it keeps the page the bot last opened.
            browsedSite = ActivityIcon.pageSite(forTool: tool, detail: detail) ?? browsedSite
            liveApp = browsedSite
        }
        liveStatus = ActivityNarrator.fallback(forTool: tool)
        if isVisible { Haptics.step() }
        let previous = recentSteps
        if let tool { recentSteps.append(tool) }
        let step = recentSteps.count
        let request = currentRequest
        Task { [weak self] in
            guard let self, let phrase = await self.narrator.describe(
                request: request, tool: tool ?? "", detail: detail, previous: previous),
                  self.isRunning, self.recentSteps.count == step else { return }
            self.liveStatus = phrase
        }
    }

    func stop() {
        guard let api else { return }
        if bot.usesBotChat, let session = bot.sessionId {
            liveStatus = "Stopping"
            liveIcon = ActivityIcon.stopping
            Task {
                do {
                    try await api.stopTurn(session: session)
                } catch {
                    errorText = AppStore.friendly(error)
                }
            }
        } else if let runId {
            Task { try? await api.stop(run: runId) }
        }
    }

    private func demoReply(to input: String) {
        withAnimation(.spring(duration: 0.35, bounce: 0.3)) { Self.userLines(input, id: UUID().uuidString).forEach(add) }
        let reply = DemoData.reply(for: bot, to: Self.split(input).text)
        // The made-up bot answers the way a real one does: a thought, a step, then words that stream in.
        isRunning = true
        streamingText = ""
        liveStatus = "Thinking"
        liveIcon = ActivityIcon.thinking
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            self?.liveStatus = reply.step
            #if DEBUG
            // `HERMES_STEP=mcp__notion__search` holds the demo's step on that tool, to check its icon.
            if let tool = ProcessInfo.processInfo.environment["HERMES_STEP"] {
                self?.narrate(tool: tool, detail: ProcessInfo.processInfo.environment["HERMES_STEP_DETAIL"])
                try? await Task.sleep(for: .seconds(6))
            }
            #endif
            try? await Task.sleep(for: .milliseconds(1100))
            guard let self else { return }
            self.reveal(reply.text)
            await self.finishPacing()
            self.add(ChatLine(id: UUID().uuidString, kind: .assistant(reply.text)))
            self.streamingText = ""
            self.isRunning = false
            if self.isVisible { Haptics.success() }
            // One sent while it was replying is answered next.
            if !self.queued.isEmpty {
                let next = self.queued.removeFirst()
                self.takeAway(next.id)
                self.demoReply(to: next.input)
            }
        }
    }

    /// Answers the approval that was on the card, never one that took its place as it was tapped.
    func respond(choice: String, to control: PendingControl) {
        guard pendingControl?.promptId == control.promptId else { return }
        answerControl(choice: choice, answer: nil)
    }
    func respond(answer: String) { answerControl(choice: nil, answer: answer) }

    /// The jobs left out of the approval on screen. Kept here so a failed answer brings the card back as it was.
    var jobsLeftOut: Set<Int> { pendingControl.flatMap { leftOut[$0.promptId] } ?? [] }

    /// On the approval the row was drawn for, never one that took its place as it was tapped.
    func toggleJob(_ index: Int, of control: PendingControl) {
        leftOut[control.promptId, default: []].formSymmetricDifference([index])
    }

    /// Why an approval that lists jobs can't be allowed here. Nil when it can, or when it lists none.
    var jobsProblem: String? {
        guard let control = pendingControl, control.choosesJobs else { return nil }
        if control.jobsUnreadable { return "Hermit can't read this list of jobs. Update Hermit to choose from it." }
        // Hermes takes a choice of jobs only from someone attached to the chat, which the Mac does for Bot Chats.
        if !bot.usesBotChat { return "You can't choose between jobs in a side chat. Deny these, then ask in \(bot.name)'s main chat." }
        if !macChoosesJobs { return "Update Hermit's setup on your \(Host.name) to choose which jobs to schedule." }
        return nil
    }

    private func answerControl(choice: String?, answer: String?) {
        guard let control = pendingControl, let api else { return }
        let include = control.kept(choice: choice, leavingOut: jobsLeftOut)
        if include != nil, jobsProblem != nil || include?.isEmpty == true { return }
        pendingControl = nil
        let session = bot.usesBotChat ? bot.sessionId : nil
        let run = runId, chat = bot.sessionId
        Task {
            do {
                if let session {
                    try await api.respond(session: session, control: control, choice: choice, answer: answer, include: include)
                } else if let run, let choice {
                    try await api.approve(run: run, control: control, choice: choice)
                } else if let run, let answer {
                    try await api.clarify(run: run, control: control, answer: answer)
                }
            } catch {
                // This chat moved to another session meanwhile. The one it was for shows it again when it's opened.
                guard bot.sessionId == chat else { return }
                errorText = AppStore.friendly(error)
                if (error as? APIError)?.isAlreadyAnswered == true {
                    if pendingControl?.promptId == control.promptId { pendingControl = nil }
                } else if pendingControl == nil, session != nil || runId == run {
                    pendingControl = control
                }
            }
        }
    }

    /// Also runs while idle, so a prompt from a turn started earlier shows when the chat opens.
    func refreshControls() async {
        guard bot.usesBotChat, let session = bot.sessionId, let api,
              let state = try? await api.controls(session: session), bot.sessionId == session else { return }
        modelName = state.model
        if let percent = state.context?.percent { contextPercent = percent }
        // Assigned only on a change, so a status that sits still redraws nothing.
        if state.status != pinnedStatus { pinnedStatus = state.status }
        if (state.apps ?? []) != miniApps { miniApps = state.apps ?? [] }
        macChoosesJobs = state.choosesJobs == true
        let next = state.pending.first
        if next != pendingControl {
            if next != nil, isVisible { Haptics.card() }
            pendingControl = next
        }
    }

    private func adopt(sessionId: String) {
        var updated = bot
        updated.sessionId = sessionId
        bot = updated
        store?.upsert(updated)
    }

    /// Hermes refuses a title another session already has, so a new session is named after its first
    /// message, and gets the time added if that's taken too. Named after the bot, every one after the first
    /// was refused.
    private func newSession(for input: String, api: HermesAPI) async throws -> String {
        let title = Self.sessionTitle(for: Self.split(input).text)
        do {
            return try await api.createSession(title: title).id
        } catch where error.localizedDescription.localizedCaseInsensitiveContains("already in use") {
            return try await api.createSession(title: "\(title) · \(Date.now.formatted(date: .abbreviated, time: .shortened))").id
        }
    }

    /// A session's title from its first message: the first line, cut at a word near forty characters.
    nonisolated static func sessionTitle(for text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        guard !line.isEmpty else { return "New chat" }
        guard line.count > 40 else { return line }
        let cut = line.prefix(40)
        let word = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return word.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) + "…"
    }

    private func run(_ message: String, input: String, api: HermesAPI) async {
        var finalText: String?
        // Its own from here. The same message sent again can be waiting under this id while this turn winds down.
        let listener = listeners.removeValue(forKey: message)
        var hear = listener?.hear
        defer { hear?(.unsure) }
        turn += 1
        let thisTurn = turn, card = unsaved.first { $0.id == message }?.card
        var live: Task<Void, Never>?
        do {
            let session: String
            if let existing = bot.sessionId {
                // Judged and sent for one chat, so it never starts in another.
                if let listener, listener.session != existing { throw APIError(status: 409, message: "This bot moved to another chat.") }
                session = existing
            } else {
                session = try await newSession(for: input, api: api)
                adopt(sessionId: session)
            }
            // Subscribe before submitting so the first tokens aren't missed.
            liveConnected = false
            // Only the Bot Chat needs the live feed. Any other session streams through the run itself, and
            // with both, a picked session showed every word twice, interleaved.
            live = bot.followsBotChat ? Task { await followLive(api: api, session: session, turn: thisTurn) } : nil
            let id = try await api.startRun(input: input, session: session, key: listener == nil ? UUID().uuidString : message)
            runId = id
            turnSubmitted = true
            settle(card)
            hear?(nil)
            hear = nil
            // Clarify prompts only surface through run status, so poll alongside the stream.
            let watcher = Task { await watchControls(api: api, run: id, session: session) }
            defer { watcher.cancel() }
            // Bot Chat turns send no live events, so read progress from the transcript.
            let follower = bot.followsBotChat ? Task { await followTranscript(api: api, session: session) } : nil
            defer { follower?.cancel() }
            do {
                finalText = try await consume(api.events(run: id))
            } catch {
                // Backgrounding drops the socket, but the run keeps going on the Mac.
            }
            if finalText == nil { finalText = try await waitForEnd(api: api, run: id) }
        } catch where !Task.isCancelled {
            let problem = AppStore.friendly(error)
            errorText = problem
            // Only one that never started can be sent again.
            if !turnSubmitted {
                change(message) {
                    $0.place = .failed
                    $0.problem = problem
                }
                unmark(card)
                hear?(Delivery(error))
                hear = nil
            }
        } catch {}
        // Left for another session. The turn goes on on the Mac, and this chat already shows something else.
        if Task.isCancelled {
            live?.cancel()
            return
        }
        // From here the turn is finishing in this chat, so it can't be left: a switch now would let the rest of
        // this tail run against the next session's turn.
        turnSubmitted = false
        ticker?.cancel()
        // The run can report done just ahead of its last tokens, so give them a moment to land.
        if liveConnected { try? await Task.sleep(for: .milliseconds(250)) }
        live?.cancel()
        await finishPacing()
        turn += 1
        let ended = turn
        runId = nil
        runTask = nil
        pendingControl = nil
        liveTeammate = nil
        // What was on screen when the turn ended stays there until the Mac has it. After Stop, Hermes may save
        // the half reply only after the reload below.
        let shown = streamingText.trimmingCharacters(in: .whitespacesAndNewlines)
        landing = shown.isEmpty || Self.isSilentReply(shown, kind: nil) ? nil
            : keepReply(shown, kind: finalText?.isEmpty == false ? .reply : .partial)
        if finalText?.isEmpty == false { change(message) { $0.isAnswered = true } }
        isFinishing = true
        isRunning = false
        // In the same breath as the turn ending. A call watches for a turn that stopped with no reply, and told
        // while the reload below was still fetching, it said the work had failed just before saying the result.
        // A picture comes back written into the run's text as data, megabytes of it, which is nothing to
        // read out or preview. The reload below shows the reply as it was stored. A reply the bot kept silent
        // still ends the turn for a call, but it isn't previewed.
        let reply = finalText.flatMap { Self.isSilentReply($0, kind: nil) ? nil : $0 }
        let said = finalText.map { MessageMedia.plain($0) }
        if let said, !said.isEmpty { onReply?(said) }
        if isVisible { LiveActivities.chatSeen(session: bot.sessionId) }
        endsStream = true
        await load(force: true)
        // Another session was opened, or another message sent, during the reload.
        guard ended == turn else { return }
        // Normally done inside the reload, with the finished reply. This is for a reload that failed.
        let reloaded = !endsStream
        land()
        if let reply, !reply.isEmpty {
            // A reply that was a picture and nothing else still gets a few words in the inbox.
            store?.updateSummary(bot, preview: MessageMedia.preview(reply), date: .now, read: isVisible, fromBot: true)
            if isVisible { Haptics.success() }
        }
        if reloaded { sendLateSteer() }
        sendNextQueued(api: api)
    }

    /// Ends the streamed reply without a reload: it stays in the chat as it was streamed.
    private func land() {
        if let landing { add(landing) }
        landing = nil
        endsStream = false
        isFinishing = false
        streamingText = ""
    }

    /// A steer that came too late for the turn goes as the next one. In a Bot Chat Hermes does that itself, in
    /// the same run, and then the transcript already holds it.
    private func sendLateSteer() {
        guard !isRunning, let text = lateSteer?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        lateSteer = nil
        let words = UnsavedLine.plain(text)
        let open = unsaved.filter { $0.kind == .message && $0.place == .given && !$0.isAnswered }
        for start in open.indices {
            guard UnsavedLine.joined(open[start...].map { UnsavedLine.plain($0.input) }, in: words) != nil else { continue }
            queued.insert(QueuedMessage(id: open[start].id, input: text), at: 0)
            return
        }
        // Steered from another device. This one started the turn, so it alone hears that the steer was too late.
        guard !rows.contains(where: { $0.role == "user" && !rowsBefore.contains($0.id) && UnsavedLine.plain($0.content) == words }) else { return }
        let id = UUID().uuidString
        show(text, id: id)
        queued.insert(QueuedMessage(id: id, input: text), at: 0)
    }

    private func followLive(api: HermesAPI, session: String, turn current: Int) async {
        do {
            for try await event in api.liveEvents(session: session) {
                guard current == turn else { return }
                liveConnected = true
                switch event.type {
                case "delta":
                    ticker?.cancel()
                    raiseSteers(step: false)
                    reveal(event.text ?? "")
                case "stream_end":
                    // A turn can stream in segments, and they need a paragraph break between them.
                    if !streamingText.isEmpty || !streamBacklog.isEmpty { reveal("\n\n") }
                case "tool":
                    commitStreamedNote()
                    raiseSteers(step: true)
                    narrate(tool: event.tool, detail: event.detail)
                default:
                    break
                }
            }
        } catch {
            liveConnected = false
        }
    }

    private func reveal(_ text: String) {
        streamBacklog += text
        // No animation debt while a chat is hidden, or when motion is unwanted.
        guard isVisible, !UIAccessibility.isReduceMotionEnabled else {
            flushBacklog()
            return
        }
        guard pacer == nil else { return }
        let generation = paceGeneration
        pacer = Task { [weak self] in
            // Characters a second, and how many are owed. The speed eases towards what would clear the
            // backlog in a couple of seconds, between a pace that reads as typing and one the eye can
            // still follow. It used to be a fourteenth of the backlog every tick, which poured a burst
            // from the network onto the screen at fifty words a second, then crawled.
            var speed = StreamPace.slowest, owed = 0.0
            while !Task.isCancelled {
                guard let self, !self.streamBacklog.isEmpty else { break }
                guard generation == self.paceGeneration else { return }
                guard self.isVisible, !UIAccessibility.isReduceMotionEnabled else {
                    self.flushBacklog()
                    return
                }
                speed += (StreamPace.speed(backlog: self.streamBacklog.count, ending: self.streamEnding) - speed) * StreamPace.easing
                owed += speed * StreamPace.tick
                guard owed >= 1 else {
                    try? await Task.sleep(for: .seconds(StreamPace.tick))
                    continue
                }
                let count = StreamPace.wordEnd(in: self.streamBacklog, atLeast: Int(owed))
                // Finishing a word can run ahead of what's owed, which the next ticks wait out. That
                // small wait after each longer word is what gives the text a rhythm.
                owed -= Double(count)
                let chunk = self.streamBacklog.prefix(count)
                if self.isVisible {
                    if self.streamingText.isEmpty {
                        Haptics.replyStarted()
                    } else if chunk.contains(where: \.isWhitespace) {
                        Haptics.typing()
                    }
                }
                self.streamingText += chunk
                self.streamBacklog.removeFirst(count)
                if self.streamingText.first?.isNewline == true {
                    self.streamingText = String(self.streamingText.drop(while: \.isNewline))
                }
                try? await Task.sleep(for: .seconds(StreamPace.tick))
            }
            if self?.paceGeneration == generation { self?.pacer = nil }
        }
    }

    /// Lets the pacer finish, within reason, then shows anything left.
    private func finishPacing() async {
        let timing = PerformanceTrace("stream finish")
        timing.mark("remaining", count: streamBacklog.count)
        streamEnding = true
        let deadline = ContinuousClock.now + .seconds(1)
        while pacer != nil, isVisible, !Task.isCancelled, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(30))
        }
        flushBacklog()
        streamEnding = false
        timing.mark("revealed")
    }

    private func flushBacklog() {
        paceGeneration += 1
        pacer?.cancel()
        pacer = nil
        streamingText += streamBacklog
        streamBacklog = ""
    }

    /// Text ahead of a step is the agent's "I'm checking..." note, so it stays as a bubble.
    private func commitStreamedNote() {
        flushBacklog()
        let note = streamingText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { add(ChatLine(id: UUID().uuidString, kind: .assistant(note))) }
        streamingText = ""
    }

    private func followTranscript(api: HermesAPI, session: String) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.2))
            guard let rows = try? await api.recentMessages(session: session), !Task.isCancelled else { continue }
            guard bot.sessionId == session else { return }
            for row in rows where seenIds.insert(row.id).inserted && row.role != "user" {
                if row.role == "tool", let card = RichCard.parse(toolResult: row.content), !Self.update(card, in: &lines, sourceID: row.id) {
                    add(ChatLine(id: row.id, kind: .card(card)))
                    if isVisible { Haptics.card() }
                }
                guard row.role == "assistant", !liveConnected else { continue }
                let text = Self.clean(row.content)
                if !text.isEmpty { add(ChatLine(id: row.id, kind: .assistant(text))) }
                if let call = row.toolCalls.last?.function {
                    narrate(tool: call.name, detail: call.arguments)
                }
            }
        }
    }

    private func consume(_ events: AsyncThrowingStream<RunEvent, Error>) async throws -> String? {
        for try await event in events {
            if let late = event.pendingSteer { lateSteer = late }
            switch event.event {
            case "message.delta":
                raiseSteers(step: false)
                streamingText += event.delta ?? ""
                if streamingText.first?.isNewline == true {
                    streamingText = String(streamingText.drop(while: \.isNewline))
                }
            case "message.interim":
                if event.alreadyStreamed != true, let text = event.text { streamingText += text + "\n\n" }
            case "tool.started":
                commitStreamedNote()
                raiseSteers(step: true)
                narrate(tool: event.tool, detail: event.preview)
            case "run.completed":
                return event.output ?? streamingText
            case "run.failed":
                errorText = Self.plainRunError(event.errorText, bot: bot.name)
                return ""
            case "run.cancelled", "run.interrupted":
                return ""
            default:
                break
            }
        }
        return nil
    }

    private func watchControls(api: HermesAPI, run: String, session: String) async {
        while !Task.isCancelled {
            if bot.usesBotChat {
                await refreshControls()
            } else if let status = try? await api.run(run) {
                let next = status.pendingControls?.first
                if next != pendingControl { pendingControl = next }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// A failed reply's reason in words. Model providers answer in their own library's terms, which only
    /// make sense to whoever wrote the library.
    nonisolated static func plainRunError(_ raw: String?, bot: String) -> String {
        guard let raw, !raw.isEmpty else { return "\(bot) couldn't finish that reply." }
        let text = raw.lowercased()
        let signIn = ["authentication method", "api_key", "api key", "x-api-key", "unauthorized", "invalid_api_key", "401",
                      "credentials", "auth_token", "not authenticated"]
        if signIn.contains(where: text.contains) {
            return "\(bot) couldn't sign in to its model. Choose another model in its profile, or sign in to that provider on your \(Host.name)."
        }
        if ["rate limit", "rate_limit", "429", "quota", "overloaded", "529"].contains(where: text.contains) {
            return "\(bot)'s model is busy or over its limit. Try again in a moment, or choose another model in its profile."
        }
        if ["model_not_found", "model not found", "does not exist", "404"].contains(where: text.contains) {
            return "\(bot)'s model isn't available from that provider. Choose another model in its profile."
        }
        return raw
    }

    /// True when a run can't be found any more, or Hermes has gone quiet for about half a minute.
    nonisolated static func runIsGone(_ error: Error, misses: Int) -> Bool {
        if let api = error as? APIError, [401, 403, 404, 410].contains(api.status) { return true }
        return misses >= 15
    }

    private func waitForEnd(api: HermesAPI, run: String) async throws -> String {
        var misses = 0
        while true {
            try Task.checkCancellation()
            do {
                let status = try await api.run(run)
                misses = 0
                if status.isTerminal {
                    if let late = status.pendingSteer { lateSteer = late }
                    if status.status == "failed" { errorText = "\(bot.name) couldn't finish that reply." }
                    return status.output ?? ""
                }
            } catch {
                // A restart forgets its runs. Waiting on one that's gone would leave the chat busy for good.
                misses += 1
                if Self.runIsGone(error, misses: misses) { return "" }
            }
            try await Task.sleep(for: .seconds(2))
        }
    }

    nonisolated static func clean(_ text: String) -> String {
        // A call's spoken line is for the voice agent, and the chat keeps the full reply.
        text.replacingOccurrences(of: HermesAPI.appMarker, with: "")
            .replacing(/\n*\[Spoken summary\][\s\S]*$/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Hides raw tool payloads and inserts a time separator after an hour's gap.
    nonisolated static func mergedLines(_ rows: [TranscriptMessage], calls: [CallRecord]) -> [ChatLine] {
        let times = Dictionary(rows.compactMap { row in row.timestamp.map { (row.id, $0) } }) { first, _ in first }
        return CallRecord.merge(calls, into: buildLines(rows), times: times)
    }

    nonisolated static func buildLines(_ messages: [TranscriptMessage]) -> [ChatLine] {
        var lines: [ChatLine] = []
        var lastDate: Date?
        for message in messages {
            let text = message.role == "user" ? SteerText.words(clean(message.content)) : clean(message.content)
            let kind: ChatLine.Kind?
            switch message.role {
            case "user":
                if let handoff = handoff(from: text) {
                    append(handoff, id: message.id, to: &lines)
                    continue
                }
                if text.isEmpty || isSystemNoise(text, kind: message.displayKind) { continue }
                lines += timeLine(message, after: &lastDate)
                lines += userLines(text, id: message.id)
                continue
            case "assistant":
                // The agent's note comes first, so it reads "I'm asking Family", then the handoff.
                // A reply the bot kept silent is stored only to keep the turns in order: Hermes never
                // delivers it, and the Mac marks it hidden. It showed as "[SILENT]" in the chat and the inbox.
                if !text.isEmpty && !isSilentReply(text, kind: message.displayKind) {
                    lines += timeLine(message, after: &lastDate)
                    lines.append(ChatLine(id: message.id, kind: .assistant(text)))
                }
                for call in message.toolCalls where call.function?.name == "message_agent" {
                    if let handoff = handoff(fromCall: call.function?.arguments) {
                        append(handoff, id: "\(message.id)-handoff", to: &lines)
                    }
                }
                continue
            case "tool":
                if let card = RichCard.parse(toolResult: message.content) {
                    // A newer version of a card with the same id takes the older one's place.
                    if update(card, in: &lines, sourceID: message.id) { continue }
                    kind = .card(card)
                } else if message.toolName == "delegate_task", let helper = HelperJobs.dispatched(message.content) {
                    kind = .helper(id: helper.id, goal: helper.goal)
                } else {
                    for note in Growth.notes(tool: message.toolName, result: message.content) {
                        Growth.append(note, id: message.id, to: &lines)
                    }
                    continue
                }
            default: kind = nil
            }
            guard let kind else { continue }
            lines += timeLine(message, after: &lastDate)
            lines.append(ChatLine(id: message.id, kind: kind))
        }
        return lines
    }

    /// A card that carries an id replaces the earlier card with that id where it sits, so a deploy card can go
    /// from Running to Passed in place. True when it did, and nothing new should be added.
    nonisolated static func update(_ card: RichCard, in lines: inout [ChatLine], sourceID: String? = nil) -> Bool {
        guard let id = card.id, !id.isEmpty,
              let index = lines.lastIndex(where: { if case .card(let old) = $0.kind { old.id == id } else { false } }) else { return false }
        if case .card(let old) = lines[index].kind, let previous = old.decision?.revision {
            guard let incoming = card.decision?.revision, incoming >= previous else {
                return true // A compacted older or legacy copy cannot replace a durable revision.
            }
        }
        lines[index] = ChatLine(id: sourceID ?? lines[index].id, kind: .card(card))
        return true
    }

    private nonisolated static func timeLine(_ message: TranscriptMessage, after lastDate: inout Date?) -> [ChatLine] {
        guard let stamp = message.timestamp else { return [] }
        let date = Date(timeIntervalSince1970: stamp)
        defer { lastDate = date }
        return lastDate.map({ date.timeIntervalSince($0) > 3600 }) ?? true
            ? [ChatLine(id: "time-\(message.id)", kind: .time(date))] : []
    }

    /// Several exchanges with one teammate read as a single quiet row.
    private nonisolated static func append(_ handoff: BotHandoff, id: String, to lines: inout [ChatLine]) {
        if case .handoff(var last)? = lines.last?.kind, last.handle == handoff.handle {
            last.count += 1
            lines[lines.count - 1] = ChatLine(id: lines[lines.count - 1].id, kind: .handoff(last))
        } else {
            lines.append(ChatLine(id: id, kind: .handoff(handoff)))
        }
    }

    private nonisolated static func handoff(from text: String) -> BotHandoff? {
        guard let match = text.firstMatch(of: /^Message from [^(]*\(@([A-Za-z0-9_-]+)\):\s*(?:\[no reply needed\]\s*)?/) else { return nil }
        return BotHandoff(handle: String(match.1), text: String(text[match.range.upperBound...]), incoming: true)
    }

    private struct AgentMessage: Decodable {
        let target: String?
        let message: String?
    }

    private nonisolated static func handoff(fromCall arguments: String?) -> BotHandoff? {
        guard let data = arguments?.data(using: .utf8),
              let call = try? JSONDecoder().decode(AgentMessage.self, from: data), let target = call.target else { return nil }
        return BotHandoff(handle: target, text: call.message ?? "", incoming: false)
    }

    /// The tokens a bot answers with to stay quiet, as Hermes and the Mac bridge list them.
    nonisolated static let silenceTokens: Set<String> = ["[SILENT]", "NO_REPLY", "NO_REPLY.", "[NO_REPLY]"]

    nonisolated static func isSilentReply(_ text: String, kind: String?) -> Bool {
        kind == "hidden" || silenceTokens.contains(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Routine output and system prompts are for the agent. The person sees the agent's reply.
    private nonisolated static func isSystemNoise(_ text: String, kind: String?) -> Bool {
        if ["hidden", "process_complete", "async_delegation_complete"].contains(kind ?? "") { return true }
        return ["[Cronjob", "[IMPORTANT", "[CONTEXT COMPACTION", "[ASYNC DELEGATION", "[System", "[Note", soloResultsPrefix]
            .contains { text.hasPrefix($0) }
    }

    /// Written as an instruction because a bare bracketed line reads to the agent as a system notice.
    private nonisolated static let attachmentIntro = "I attached the files below from my iPhone. Open them with your tools before you reply."
    private nonisolated static let defaultRequest = "Please take a look at this."

    nonisolated static func compose(_ text: String, notes: [String]) -> String {
        ([text.isEmpty ? defaultRequest : text, attachmentIntro] + notes).joined(separator: "\n")
    }

    /// Separates a message's words from its `[Attached: name | path]` notes.
    nonisolated static func split(_ text: String) -> (text: String, files: [SentFile]) {
        var words: [Substring] = []
        var files: [SentFile] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line == finalDraftMarker || line == alreadySentMarker || line == messageSentMarker || line == browserEnteredMarker || line == browserDoneMarker || line == browserCouldNotMarker || line == inviteSentMarker
                || line.hasPrefix(cardAnswerPrefix) || line.hasPrefix(cardDecisionPrefix) || line.hasPrefix(cardCallPrefix) { break }
            if line.hasPrefix(replyPrefix) || line.hasPrefix(BrowserTile.pageNotePrefix) { continue }
            if let match = line.firstMatch(of: /^\[Attached: (.+) \| (.+)\]$/) {
                files.append(SentFile(name: String(match.1), path: String(match.2)))
            } else if line != attachmentIntro {
                words.append(line)
            }
        }
        let body = words.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (files.isEmpty || body != defaultRequest ? body : "", files)
    }

    nonisolated static func userLines(_ text: String, id: String) -> [ChatLine] {
        // A card call's turn is kept by Hermes as this placeholder. The reply under it says what ran.
        if text.trimmingCharacters(in: .whitespacesAndNewlines) == withheldPrompt { return [] }
        let parts = split(text)
        var lines: [ChatLine] = []
        if !parts.files.isEmpty { lines.append(ChatLine(id: "\(id)-files", kind: .attachments(parts.files))) }
        if !parts.text.isEmpty, let title = answeredCardTitle(text) ?? repliedQuote(text) ?? BrowserTile.notedSite(text) {
            lines.append(ChatLine(id: "\(id)-answered", kind: .answered(title)))
        }
        if !parts.text.isEmpty { lines.append(ChatLine(id: id, kind: .user(parts.text))) }
        return lines
    }
}
