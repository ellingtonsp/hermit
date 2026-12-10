import Foundation

/// Spots a reply that mostly repeats the card just above it, so the chat can fold it away. Models often
/// restate a card even when asked not to, so this doesn't rely on them.
enum CardEcho {
    /// The share of a reply's words that must come from the card for it to count as repeating it.
    static let threshold = 0.45
    static let minimumWords = 8

    static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count >= 3 })
    }

    static func cardText(_ card: RichCard) -> String {
        var parts = [card.title, card.subtitle, card.body].compactMap { $0 }
        parts += (card.fields ?? []).map(\.value)
        if let thread = card.thread { parts += [thread.with] + thread.messages.map(\.text) + (thread.handles ?? []) }
        if let message = card.message { parts += message.to + [message.body] }
        if let event = card.event { parts += [event.title, event.location, event.notes].compactMap { $0 } }
        parts += (card.reminders ?? []).flatMap { [$0.title, $0.notes].compactMap { $0 } }
        return parts.joined(separator: " ")
    }

    static func isEcho(_ reply: String, of card: RichCard) -> Bool {
        let said = words(reply)
        guard said.count >= minimumWords else { return false }
        let shown = words(cardText(card))
        return Double(said.intersection(shown).count) / Double(said.count) >= threshold
    }

    /// The reply's first sentence, which is usually what's worth reading next to the card.
    static func lead(_ reply: String) -> String {
        let firstLine = reply.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? reply
        let sentence = firstLine.firstMatch(of: /^.+?[.!?](?:\s|$)/).map { String($0.output) } ?? firstLine
        return sentence.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ":,;"))
    }
}
