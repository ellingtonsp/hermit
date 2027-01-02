import Foundation

/// What the iPhone and its Apple Watch say to each other. Both apps are built from this file. The watch holds no key
/// and no address: it asks the iPhone, which asks Hermes as the app does.

// MARK: - What the watch shows

struct WristSummary: Codable, Equatable, Sendable {
    enum State: String, Codable, Sendable {
        case ready
        /// Hermit on the iPhone isn't connected to Hermes.
        case unpaired
        /// Hermit's own lock is on, so nothing about a bot goes to the watch.
        case locked
        /// Hermes refused the iPhone's key.
        case signedOut
    }

    struct Bot: Codable, Equatable, Hashable, Sendable {
        var id: UUID
        var name: String
        var shape: AvatarShape
        var colorHex: String
    }

    struct Need: Codable, Equatable, Hashable, Identifiable, Sendable {
        var id: String
        /// Nil for a bot that's hidden in Hermit, which counts and isn't named.
        var bot: Bot?
        var kind: String
        /// What it's about. Empty when it's about a private project, and in the copy the watch keeps.
        var title = ""
        var isPrivate = false
        /// Set for an approval one tap can answer, to ask the iPhone for the whole request.
        var prompt: String?
    }

    var state: State
    var needs: [Need] = []
    /// Waiting too, past the most a message to the watch should carry.
    var more = 0
    var working: [Bot] = []
    /// How many bots that check couldn't cover.
    var missed = 0
    /// When Hermes was asked. Nil when it hasn't been since the watch was last cleared.
    var checked: Date?
    /// When the iPhone wrote this, so an older one never replaces a newer one.
    var made: Date
    /// Whether "Approve from Apple Watch" is on.
    var approves = false
    var isDemo = false
    /// Every bot that isn't hidden, in Home's order. Nil with "Chat from Apple Watch" off, and from an older iPhone app.
    var bots: [Bot]?

    var chats: Bool { state == .ready && bots != nil }

    /// Those with nothing waiting and nothing under way, which have rows of their own.
    var others: [Bot] {
        let shown = Set(needs.compactMap(\.bot?.id) + working.map(\.id))
        return (bots ?? []).filter { !shown.contains($0.id) }
    }

    /// Whether a bot's chat may be open: chatting is on, and the bot isn't hidden or gone.
    func offersChat(with bot: UUID) -> Bool { chats && bots?.contains { $0.id == bot } == true }

    var count: Int { needs.count + more }

    /// The copy the watch keeps when its app is closed: who and what kind, and never what a bot asked.
    var kept: WristSummary {
        var copy = self
        for index in copy.needs.indices { copy.needs[index].title = "" }
        return copy
    }

    /// A kept copy arriving over a live one leaves the words on screen for what's still there and still not private.
    func keepingWords(of old: WristSummary?) -> WristSummary {
        guard let old, state == .ready, old.state == .ready else { return self }
        let words = Dictionary(old.needs.map { ($0.id, $0) }) { first, _ in first }
        var copy = self
        for index in copy.needs.indices where copy.needs[index].title.isEmpty && !copy.needs[index].isPrivate {
            guard let was = words[copy.needs[index].id], was.bot?.id == copy.needs[index].bot?.id else { continue }
            copy.needs[index].title = was.title
        }
        return copy
    }

    /// Whether a need opened earlier may stay on screen: still waiting, and not hidden or made private since.
    func stillShows(_ need: Need) -> Bool {
        guard state == .ready, let now = needs.first(where: { $0.id == need.id }) else { return false }
        return now.bot?.id == need.bot?.id && now.isPrivate == need.isPrivate
    }

    /// Whether this should take the place of `old`. A date ahead of now came from a clock that has since been set back.
    func replaces(_ old: WristSummary?, now: Date) -> Bool {
        guard let old, old.made <= now.addingTimeInterval(60) else { return true }
        return made >= old.made
    }
}

extension WristSummary.Need {
    var name: String { bot?.name ?? "A bot you've hidden" }

    /// The line under the name. The title only comes from the iPhone while the watch is asking.
    var line: String {
        switch kind {
        case "approval":
            if isPrivate { return "Needs your OK on something private" }
            return title.isEmpty ? "Needs your OK" : "Needs your OK: \(title)"
        case _ where isPrivate: return "Something private for you"
        case "question": return title.isEmpty ? "Has a question" : title
        case "draft": return title.isEmpty ? "Draft ready" : "Draft ready: \(title)"
        default: return title.isEmpty ? "Waiting on you" : title
        }
    }

    /// Why it can't be answered here, for what the watch has no buttons for.
    var elsewhere: String {
        if bot == nil { return WristRequest.Elsewhere.hidden.words }
        if isPrivate { return WristRequest.Elsewhere.privateProject.words }
        return kind == "approval" ? WristRequest.Elsewhere.choose.words : "Answer this in Hermit on your iPhone."
    }
}

/// The one thing at the top of the watch's screen. Caught up is only ever said after a check that worked, covered
/// every bot and is recent.
enum WristHeadline: Equatable, Sendable {
    case checking, caughtUp, locked, unpaired, signedOut
    case waiting(Int)
    /// Nothing from the bots it could check, and this many it couldn't.
    case partly(Int)
    /// Nothing was waiting then, which says nothing about now.
    case nothingThen
    /// Nothing to show at all.
    case unknown(WristProblem)

    /// How long a check speaks for now.
    static let fresh: TimeInterval = 120

    static func isFresh(_ checked: Date?, now: Date) -> Bool {
        checked.map { (-60...fresh).contains(now.timeIntervalSince($0)) } ?? false
    }

    init(_ summary: WristSummary?, asking: Bool, problem: WristProblem?, now: Date) {
        let nothingYet: WristHeadline = if let problem, !asking { .unknown(problem) } else { .checking }
        guard let summary else { self = nothingYet; return }
        switch summary.state {
        case .locked: self = .locked
        case .unpaired: self = .unpaired
        case .signedOut: self = .signedOut
        case .ready:
            if summary.count > 0 { self = .waiting(summary.count); return }
            guard let checked = summary.checked else { self = nothingYet; return }
            if problem != nil || !Self.isFresh(checked, now: now) {
                self = asking ? .checking : .nothingThen
            } else {
                self = summary.missed > 0 ? .partly(summary.missed) : .caughtUp
            }
        }
    }
}

/// Why the last check didn't work.
enum WristProblem: String, Codable, Equatable, Sendable {
    /// The iPhone is out of reach, or didn't answer.
    case phone
    /// The iPhone answered, and couldn't reach Hermes.
    case hermes
    /// Hermit isn't on the iPhone.
    case noApp

    var words: String {
        switch self {
        case .phone: "iPhone not reachable"
        case .hermes: "Your iPhone couldn't reach Hermes"
        case .noApp: "Install Hermit on your iPhone"
        }
    }
}

enum WristWords {
    /// "Checked 12 min ago". Always shown, so an old list never looks like a new one.
    static func checked(_ date: Date?, now: Date) -> String {
        guard let date else { return "Not checked yet" }
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "Checked just now" }
        if seconds < 3600 { return "Checked \(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "Checked \(Int(seconds / 3600)) hr ago" }
        let days = Int(seconds / 86_400)
        return "Checked \(days) \(days == 1 ? "day" : "days") ago"
    }

    static func missed(_ count: Int) -> String { "Couldn't check \(count == 1 ? "1 bot" : "\(count) bots")" }
}

// MARK: - Asking the iPhone

enum WristAsk: Codable, Equatable, Sendable {
    case now
    /// The whole request behind an approval.
    case request(bot: UUID, prompt: String)
    case answer(WristAnswer)
    case face(bot: UUID)
    /// A bot's last few messages.
    case chat(bot: UUID)
    case say(WristMessage)
    /// The message Hermit suggests next.
    case suggestion(bot: UUID, chat: String)
}

/// An approval as the watch shows it, in full. Held in memory while it's on screen and never saved.
struct WristApproval: Codable, Equatable, Hashable, Sendable {
    var bot: UUID
    var prompt: String
    var generation: Int
    /// What the bot says it's for, and the command itself, as on the chat's own card.
    var about: String
    var command: String

    /// The most the watch shows. Anything longer is for a bigger screen: cutting it short would hide what Allow allows.
    static let limit = 4000
}

struct WristAnswer: Codable, Equatable, Sendable {
    /// What was on screen, sent back whole, so the iPhone can tell it's still what's being asked.
    var approval: WristApproval
    var allow: Bool
    var sent: Date

    /// An answer that took longer than this to reach the iPhone isn't used: nothing may wait and run later.
    static let limit: TimeInterval = 20

    func isLate(now: Date) -> Bool { abs(now.timeIntervalSince(sent)) > Self.limit }
}

enum WristRequest: Codable, Equatable, Sendable {
    enum Elsewhere: String, Codable, Sendable {
        case choose, privateProject, hidden, long

        var words: String {
            switch self {
            case .choose: "This one has choices to make. Answer it in Hermit on your iPhone."
            case .privateProject: "This is about a private project. Answer it in Hermit on your iPhone."
            case .hidden: "This is from a bot you've hidden. Answer it in Hermit on your iPhone."
            case .long: "This request can't be shown in full here. Answer it in Hermit on your iPhone."
            }
        }
    }

    case ready(WristApproval)
    case elsewhere(Elsewhere)
    /// Answered, or its turn is over.
    case gone
    /// The iPhone couldn't reach Hermes.
    case unreachable
    /// Locked, or not connected: the summary that comes with it says which.
    case closed
}

/// How Allow or Deny went. Only `allowed` and `denied` say that Hermes took it.
enum WristOutcome: String, Codable, Equatable, CaseIterable, Sendable {
    case allowed, denied
    /// It may have arrived. Never counted as either, and never sent again by itself.
    case unsure
    case notSent, refused, gone, changed, choose, switchedOff, locked, late

    var settled: Bool { self == .allowed || self == .denied }

    /// Whether looking at the request again can help.
    var canLookAgain: Bool { [.unsure, .notSent, .refused, .changed, .late].contains(self) }

    func words(allow: Bool) -> String {
        let answer = allow ? "Allow" : "Deny"
        return switch self {
        case .allowed: "Allowed"
        case .denied: "Denied"
        case .unsure: "No answer came back, so \(answer) may not have gone through. Check before you answer again."
        case .notSent: "Nothing was sent. Your iPhone has to be nearby and connected to Hermes."
        case .refused: "Hermes didn't take that. Check the request, or answer it on your iPhone."
        case .gone: "That's no longer waiting."
        case .changed: "The request changed, so nothing was sent. Read it again."
        case .choose: WristRequest.Elsewhere.choose.words
        case .switchedOff: WristOutcome.turnOn
        case .locked: "Hermit is locked, so nothing was sent."
        case .late: "That took too long to reach your iPhone, so nothing was sent."
        }
    }

    static let turnOn = "To answer here, open Hermit's settings on your iPhone and turn on Approve from Apple Watch."
}

struct WristFace: Codable, Equatable, Sendable {
    var png: Data
    /// A photo is cropped to a tile. A drawn face already has its own outline.
    var isPhoto: Bool
}

enum WristReply: Codable, Equatable, Sendable {
    /// Nil when Hermes couldn't be reached. The watch keeps what it has, with its age.
    case now(WristSummary?)
    case request(WristRequest, WristSummary?)
    case outcome(WristOutcome)
    case face(WristFace?)
    case chat(WristChatReply)
    case said(WristSaid)
    case suggestion(String?)
}

/// Property lists are all a message can hold, so each goes as JSON under one key.
enum WristWire {
    private static let key = "hermit"

    static func pack(_ value: some Encodable) -> [String: Any] {
        (try? JSONEncoder().encode(value)).map { [key: $0] } ?? [:]
    }

    static func read<T: Decodable>(_ type: T.Type, from message: [String: Any]) -> T? {
        (message[key] as? Data).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
