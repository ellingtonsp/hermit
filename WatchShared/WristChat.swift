import Foundation

/// A bot's chat as the watch shows it: the last few messages in plain words. Held in memory while it's open and
/// never saved.
struct WristChat: Codable, Equatable, Sendable {
    struct Line: Codable, Equatable, Hashable, Identifiable, Sendable {
        enum Kind: String, Codable, Sendable { case bot, you, card }

        var id: String
        var kind: Kind
        /// For a card, its title.
        var text: String
        /// Under a card's title.
        var detail = ""
        /// There's more of it on the iPhone.
        var isCut = false
        /// Set on a card that's waiting on you.
        var asks: Asks?
    }

    struct Asks: Codable, Equatable, Hashable, Sendable {
        /// Stands for the card's words and choices, so one that changed since isn't answered unseen.
        var mark: String
        /// Empty for a card that's answered on the iPhone.
        var choices: [String]
    }

    var bot: WristSummary.Bot
    /// Stands for this chat on this Hermes, so a message never lands in another one.
    var chat: String
    var lines: [Line]
    /// There are older messages on the iPhone.
    var hasEarlier = false
    /// What the bot is doing. Nil when it isn't working.
    var step: String?
    /// An approval waits in this chat.
    var needsOK = false

    /// A message holds 64 KB, and this leaves room for the rest of it.
    static let limit = 40_000

    /// Without its oldest messages, until it fits.
    func fitted(to limit: Int = limit) -> WristChat {
        var copy = self
        while copy.lines.count > 1, ((try? JSONEncoder().encode(copy))?.count ?? 0) > limit {
            copy.lines.removeFirst()
            copy.hasEarlier = true
        }
        return copy
    }

    /// The reply that the bot finished with, when there's nothing else to answer first.
    var finished: Line? {
        guard step == nil, !needsOK, !lines.contains(where: { $0.asks != nil }), let last = lines.last, last.kind == .bot else { return nil }
        return last
    }
}

enum WristChatReply: Codable, Equatable, Sendable {
    case open(WristChat)
    /// Something in it is about a private project.
    case privateChat
    /// The bridge couldn't say whether anything in it is private, so nothing of it may show.
    case unchecked
    /// The bridge is too old to say.
    case outdated
    /// The bot is hidden or gone, or has no chat yet.
    case gone
    case unreachable
    case switchedOff
    case closed(WristSummary)
}

/// Something said from the watch. Sent once, as a message that waits for its reply.
struct WristMessage: Codable, Equatable, Sendable {
    enum Body: Codable, Equatable, Sendable {
        case words(String)
        case choice(card: String, mark: String, label: String)
    }

    /// One for each tap on Send, so the same one arriving twice is sent once.
    var id = UUID()
    var bot: UUID
    /// The chat that was on screen.
    var chat: String
    var body: Body
    var sent: Date

    /// Longer than anyone dictates, and well inside what a message can hold.
    static let limit = 4000

    func isLate(now: Date) -> Bool { abs(now.timeIntervalSince(sent)) > WristAnswer.limit }
}

/// How a message went. Only `sent` says that Hermes took it.
enum WristSaid: String, Codable, Equatable, CaseIterable, Sendable {
    case sent
    /// It may have arrived. Never sent again by itself.
    case unsure
    case notSent, refused, late, moved, changed, elsewhere, privateChat, switchedOff, locked, tooLong

    /// Whether the same words may be sent again, once the person says so.
    var canSendAgain: Bool { [.unsure, .notSent, .refused, .late, .moved].contains(self) }

    var words: String {
        switch self {
        case .sent: "Sent"
        case .unsure: "No answer came back, so this may not have gone through. Check the chat before you send it again."
        case .notSent: "Nothing was sent. Your iPhone has to be nearby and connected to Hermes."
        case .refused: "Hermes didn't take that, so nothing was sent."
        case .late: "That took too long to reach your iPhone, so nothing was sent."
        case .moved: "This bot is in another chat now, so nothing was sent. Check the chat, then send it again."
        case .changed: "That card changed or was answered, so nothing was sent."
        case .elsewhere: "Answer this one in Hermit on your iPhone. Nothing was sent."
        case .privateChat: "Something private is in this chat, so nothing was sent. Open it in Hermit on your iPhone."
        case .switchedOff: "Nothing was sent. Chat from Apple Watch is off in Hermit's settings on your iPhone."
        case .locked: "Hermit is locked, so nothing was sent."
        case .tooLong: "That's too long to send from here. Nothing was sent."
        }
    }
}

extension WristWords {
    /// Yes and No, when the reply ends by asking something they answer. Nothing otherwise: "Yes" to "Which one?" or to
    /// "This or that?" reads wrong.
    static func replies(to text: String) -> [String] {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasSuffix("?") else { return [] }
        let question = text.dropLast().split(whereSeparator: { ".!?\n:".contains($0) }).last ?? ""
        let words = question.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }).map(String.init)
        let openers: Set<String> = ["should", "shall", "do", "does", "did", "is", "are", "can", "could", "would", "will", "want", "has", "have"]
        guard let first = words.first, openers.contains(first), !words.contains("or") else { return [] }
        return ["Yes", "No"]
    }
}
