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
    /// Sent again after one that may have arrived.
    var isRepeat: Bool?

    /// In bytes of UTF-8, as a message's own 64 KB is: longer than anyone dictates, and inside it however it's written.
    static let limit = 8000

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

/// What's being said from a bot's screen on the watch: words that haven't gone, or may not have, and a card that was
/// tapped. The two never touch each other.
struct WristOutbox: Equatable, Sendable {
    struct Unsent: Equatable, Sendable {
        /// The same each time these words are sent to one chat, so Hermes knows them again.
        var id = UUID()
        let words: String
        /// The chat they were written in, until the person sends them to another.
        var chat: String
        var note: String?
        var canSendAgain = false
        /// No word came back, so they may be there already.
        var isDoubtful = false
    }

    private(set) var unsent: Unsent?
    /// How a card's answer went, when it didn't.
    private(set) var cardNote: String?
    private(set) var isSending = false
    /// The chat the person knows they're in. The system's text input can cover the screen while the bot moves to another.
    private var chat: String?
    /// The other chat they've been told of.
    private var toldOf: String?
    /// A card's answer that may have arrived, to send as the same one if it's tapped again.
    private var doubtful: WristMessage?

    /// A chat came on screen.
    mutating func shows(_ mark: String) {
        if chat == nil { chat = mark }
        if let unsent, unsent.canSendAgain, unsent.chat != mark, !isSending { tell(of: mark) }
    }

    private mutating func tell(of mark: String) {
        toldOf = mark
        unsent?.note = WristSaid.moved.words
        unsent?.canSendAgain = true
    }

    /// The message to send, or nil when the words stay here with a note of why.
    mutating func say(_ text: String, in mark: String, bot: UUID, now: Date = .now) -> WristMessage? {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isSending, !words.isEmpty else { return nil }
        unsent = Unsent(words: words, chat: chat ?? mark)
        if words.utf8.count > WristMessage.limit {
            unsent?.note = WristSaid.tooLong.words
            return nil
        }
        if let chat, chat != mark {
            tell(of: mark)
            return nil
        }
        return send(bot: bot, now: now)
    }

    /// Only ever by the person's own tap. To another chat than before, only once they've been told.
    mutating func sendAgain(in mark: String, bot: UUID, now: Date = .now) -> WristMessage? {
        guard !isSending, let waiting = unsent, waiting.canSendAgain else { return nil }
        if waiting.chat != mark {
            guard toldOf == mark else { tell(of: mark); return nil }
            unsent = Unsent(words: waiting.words, chat: mark)
        }
        chat = mark
        return send(bot: bot, now: now)
    }

    private mutating func send(bot: UUID, now: Date) -> WristMessage? {
        guard let unsent else { return nil }
        isSending = true
        self.unsent?.note = nil
        self.unsent?.canSendAgain = false
        return WristMessage(id: unsent.id, bot: bot, chat: unsent.chat, body: .words(unsent.words), sent: now, isRepeat: unsent.isDoubtful ? true : nil)
    }

    mutating func choose(card: String, mark: String, label: String, in chat: String, bot: UUID, now: Date = .now) -> WristMessage? {
        guard !isSending else { return nil }
        isSending = true
        cardNote = nil
        var message = WristMessage(bot: bot, chat: chat, body: .choice(card: card, mark: mark, label: label), sent: now)
        if let doubtful, doubtful.chat == chat, doubtful.body == message.body {
            message.id = doubtful.id
            message.isRepeat = true
        }
        return message
    }

    /// How it went, or nil when no word came back.
    mutating func heard(_ said: WristSaid?, of message: WristMessage) {
        let said = said ?? .unsure
        switch message.body {
        case .choice:
            cardNote = said == .sent ? nil : said.words
            if said == .unsure { doubtful = message } else if said == .sent { doubtful = nil }
        case .words:
            guard said != .sent else { return }
            unsent?.note = said.words
            unsent?.canSendAgain = said.canSendAgain
            if said == .unsure { unsent?.isDoubtful = true }
        }
    }

    /// After the chat was read again, so that what was sent holds its place until it's there. `mark` is the chat on screen.
    mutating func finish(_ message: WristMessage, _ said: WristSaid?, in mark: String?) {
        isSending = false
        if case .words = message.body, said == .sent { unsent = nil }
        if let mark { shows(mark) }
    }

    /// Lets the words go. The chat on screen is the one they're in from here.
    mutating func discard(in mark: String?) {
        unsent = nil
        chat = mark
    }

    /// No words outlast the lock, the switch or the bot.
    mutating func clear() {
        guard !isSending else { return }
        self = WristOutbox()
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
