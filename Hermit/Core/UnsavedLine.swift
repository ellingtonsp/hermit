import Foundation

/// Something on screen that the Mac's transcript doesn't hold yet: a message waiting its turn, one the bot has
/// but hasn't saved, one that failed to send, or the half of a reply that was cut short. A reload builds the
/// chat from the Mac's rows alone, so these are put back into it until their own rows arrive.
struct UnsavedLine: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case message
        /// A reply that was interrupted or stopped. Hermes saves what had been said, a moment later.
        case partial
        /// A whole reply whose reload failed.
        case reply
    }

    enum Place: Equatable, Sendable {
        /// Queued, waiting on its tidy or uploading. The Mac has never had it, so no row can be its own.
        case waiting
        /// The Mac took it, or is being asked to.
        case given
        /// Its turn never started. It may still have arrived, if only the answer was lost.
        case failed
    }

    /// The card a message answers, so a message that never went can take its mark off again.
    struct Card: Equatable, Sendable {
        let id: String
        let label: String?
        /// Whether the Mac is told the card is dealt with. A card that runs a connector says so itself.
        var closes = true
    }

    let id: String
    var kind = Kind.message
    /// What goes to the bot, hidden notes included. For a reply, its text.
    var input: String
    /// As shown until its row arrives.
    var lines: [ChatLine]
    var place = Place.waiting
    /// Drawn under the reply that's streaming, because that's where the bot will read it.
    var isBelow = true
    /// A steer is read after the step that was running when it arrived.
    var sawStep = false
    /// The turn it started ended with a reply, so the Mac certainly has it.
    var isAnswered = false
    var card: Card?
    /// Why it wasn't sent.
    var problem: String?
    /// Rows that can't be this one's: they were there before it was sent, or belong to another message.
    var known: Set<String> = []
    /// The last of your messages in the transcript above this one.
    var after: String?

    /// Hands it to the Mac: from here on, a new row can be its own.
    mutating func give(rows: [TranscriptMessage]) {
        place = .given
        problem = nil
        known = Set(rows.map(\.id))
        after = rows.last { $0.role == "user" }?.id
    }
}

extension UnsavedLine {
    struct Merged: Equatable, Sendable {
        var lines: [ChatLine]
        var unsaved: [UnsavedLine]
    }

    /// The chat as the Mac has it, with what it doesn't have yet put back where it belongs. A line goes for
    /// good once its own row is there, so nothing shows twice.
    static func merge(_ unsaved: [UnsavedLine], into built: [ChatLine], rows: [TranscriptMessage]) -> Merged {
        guard !unsaved.isEmpty else { return Merged(lines: built, unsaved: []) }
        // Which row each one turned out to be, by its place in `rows`.
        let claimed = claims(unsaved, rows: rows)
        let taken = Set(claimed.values.map { rows[$0].id })
        let newUserRow = { (line: UnsavedLine) in
            rows.contains { $0.role == "user" && !line.known.contains($0.id) && !taken.contains($0.id) }
        }

        let first = firstLines(of: built)
        let shownUsers = rows.indices.filter { rows[$0].role == "user" && first[rows[$0].id] != nil }
        let index = Dictionary(rows.indices.map { (rows[$0].id, $0) }) { first, _ in first }
        var kept: [UnsavedLine] = []
        var inserts: [Int: [ChatLine]] = [:]
        var last: [ChatLine] = []
        var below: [ChatLine] = []
        // Never above a message that was sent before it.
        var floor = 0
        for (number, line) in unsaved.enumerated() {
            if let row = claimed[number] {
                floor = max(floor, row + 1)
                continue
            }
            // Hermes kept other words for it than the ones sent. The turn was answered, so one of the new rows is it.
            if line.kind == .message, line.isAnswered, newUserRow(line) { continue }
            var line = line
            line.known.formUnion(taken)
            if line.isBelow || line.place == .waiting {
                below += line.lines
            } else {
                let start = max(floor, line.after.map { index[$0].map { $0 + 1 } ?? rows.count } ?? 0)
                let next = shownUsers.first { $0 >= start }
                line.after = rows[..<(next ?? rows.count)].last { $0.role == "user" }?.id
                if let next, let place = first[rows[next].id] {
                    inserts[place, default: []] += line.lines
                } else {
                    last += line.lines
                }
            }
            kept.append(line)
        }
        guard !kept.isEmpty else { return Merged(lines: built, unsaved: []) }
        var lines: [ChatLine] = []
        lines.reserveCapacity(built.count + last.count + below.count)
        for (place, line) in built.enumerated() {
            if let here = inserts[place] { lines += here }
            lines.append(line)
        }
        return Merged(lines: lines + last + below, unsaved: kept)
    }

    /// Matches rows to what was sent, oldest first, so the same words sent twice each get a row of their own.
    private static func claims(_ unsaved: [UnsavedLine], rows: [TranscriptMessage]) -> [Int: Int] {
        var claimed: [Int: Int] = [:]
        // One that failed comes last: the same words sent again since are likelier to be the row.
        let messages = unsaved.indices.filter { unsaved[$0].kind == .message && unsaved[$0].place == .given }
            + unsaved.indices.filter { unsaved[$0].kind == .message && unsaved[$0].place == .failed }
        let replies = unsaved.indices.filter { unsaved[$0].kind != .message }
        let words = Dictionary(uniqueKeysWithValues: (messages + replies).map { ($0, plain(unsaved[$0].input)) })
        for (place, row) in rows.enumerated() {
            if row.role == "user" {
                let open = messages.filter { claimed[$0] == nil && !unsaved[$0].known.contains(row.id) }
                guard !open.isEmpty else { continue }
                let text = plain(row.content)
                if text == plain(ChatModel.withheldPrompt) {
                    // What Hermes keeps in place of a card's connector call.
                    if let call = open.first(where: { unsaved[$0].input.contains(ChatModel.cardCallPrefix) }) { claimed[call] = place }
                    continue
                }
                for start in open.indices {
                    // Several steers sent during one step are saved as one row.
                    guard let count = joined(open[start...].map { words[$0] ?? "" }, in: text) else { continue }
                    for number in open[start..<(start + count)] { claimed[number] = place }
                    break
                }
            } else if row.role == "assistant" {
                let open = replies.filter { claimed[$0] == nil && !unsaved[$0].known.contains(row.id) }
                guard !open.isEmpty else { continue }
                let text = plain(row.content)
                guard !text.isEmpty else { continue }
                if let match = open.first(where: { number in
                    let shown = words[number] ?? ""
                    // The phone may have shown a few words more or fewer than Hermes had when it was cut off.
                    if shown.hasPrefix(text) || text.hasPrefix(shown) || shown.hasSuffix(text) { return true }
                    return unsaved[number].kind == .reply && row.toolCalls.isEmpty
                }) { claimed[match] = place }
            }
        }
        return claimed
    }

    /// How many of `parts`, from the first, make up the whole of `text`, or nil if they don't.
    static func joined(_ parts: [String], in text: String) -> Int? {
        var rest = Substring(text)
        for (count, part) in parts.enumerated() where !part.isEmpty {
            if rest == part { return count + 1 }
            guard rest.hasPrefix(part + " ") else { return nil }
            rest = rest.dropFirst(part.count + 1)
        }
        return nil
    }

    /// Words alone, to compare what was sent with what was saved: without the app's invisible marker, Hermes's
    /// wrapper around a steer, or differences in spacing.
    static func plain(_ text: String) -> String {
        SteerText.words(ChatModel.clean(text)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Where each row's first line is, counting the time, files and card name drawn above a message.
    private static func firstLines(of lines: [ChatLine]) -> [String: Int] {
        var first: [String: Int] = [:]
        for (place, line) in lines.enumerated() {
            var id = Substring(line.id)
            if id.hasPrefix("time-") { id = id.dropFirst(5) }
            for suffix in ["-files", "-answered"] where id.hasSuffix(suffix) { id = id.dropLast(suffix.count) }
            if first[String(id)] == nil { first[String(id)] = place }
        }
        return first
    }
}

/// A message sent while the bot works reaches it inside a wrapper that says it's really from the person, and
/// Hermes saves it that way. Only the person's words are shown.
enum SteerText {
    private static let open = "[OUT-OF-BAND USER MESSAGE"
    private static let close = "[/OUT-OF-BAND USER MESSAGE]"
    /// Between two corrections Hermes took as one.
    private static let another = "[Additional user correction]"

    /// `text` without the wrappers. The opening line's wording has changed before, so it's known by its start
    /// and skipped to its end, as Hermes does.
    static func words(_ text: String) -> String {
        let text = text.contains(another) ? text.replacing(another, with: "").replacing(/\n{3,}/, with: "\n\n") : text
        // Only a message that is a wrapper, not one that talks about it.
        guard text.drop(while: \.isWhitespace).hasPrefix(open) else { return text }
        var words: [String] = []
        var rest = Substring(text)
        while let start = rest.range(of: open) {
            add(rest[..<start.lowerBound])
            let after = rest[start.upperBound...]
            let line = after.prefix { !$0.isNewline }
            let body = line.endIndex < after.endIndex ? after[line.endIndex...]
                : after[(after.firstIndex(of: "]").map(after.index(after:)) ?? after.endIndex)...]
            guard let end = body.range(of: close) else {
                add(body)
                rest = ""
                break
            }
            add(body[..<end.lowerBound])
            rest = body[end.upperBound...]
        }
        add(rest)
        return words.joined(separator: "\n\n")

        func add(_ part: Substring) {
            let part = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if !part.isEmpty { words.append(part) }
        }
    }
}

/// What's in a chat's box: the words, files and quote not sent yet. Kept in memory for each session, so going
/// back to the list or to another session loses nothing. Only the chat screen reads it, never the messages, so
/// typing doesn't redraw them.
@MainActor
@Observable
final class Composer {
    var draft = "" {
        // Written over, so it's gone until the next reply.
        didSet { if !draft.isEmpty, suggestion != nil { suggestion = nil } }
    }
    var attachments: [PendingAttachment] = []
    /// The message you swiped to reply to, quoted above the box until you send.
    var replyingTo: String?
    /// The saved ID of your last message, while you're rewriting it.
    var replacing: Int?
    /// What you might send next, in gray while the box is empty, and the reply it was written for.
    var suggestion: String?
    @ObservationIgnored var suggestedFor: String?

    /// Nothing in the box, and nothing going with it.
    var isBlank: Bool { draft.isEmpty && attachments.isEmpty && replyingTo == nil && replacing == nil }

    /// Makes the suggestion your own words, to change or send.
    func takeSuggestion() {
        if let suggestion { draft = suggestion }
    }

    /// Puts something that didn't go back in the box, ahead of anything typed since.
    func giveBack(_ text: String, attachments: [PendingAttachment] = [], quote: String? = nil) {
        draft = Self.joined(text, draft)
        self.attachments = attachments + self.attachments
        if replyingTo == nil { replyingTo = quote }
    }

    /// Adds words from somewhere else after what's already typed.
    func add(_ text: String) { draft = Self.joined(draft, text) }

    nonisolated static func joined(_ first: String, _ second: String) -> String {
        let blank = { (text: String) in text.allSatisfy(\.isWhitespace) }
        if blank(first) { return second }
        return blank(second) ? first : first.trimmingCharacters(in: .whitespacesAndNewlines) + "\n" + second
    }
}
