import Foundation

/// The one rule for whether a card is still waiting on you, matching the bridge's: it waits until you
/// answer it, dismiss it, or it's a week old. Other messages after it don't count as answers.
enum Decisions {
    static let confirmDismissalKey = "confirmDecisionDismissal"

    /// What the app sends after a card is used from its own button, such as a mail sent from the card.
    static let results: Set<String> = ["Sent the email", "Sent the message", "Sent the invitation", "Entered it in the browser", "Done in the browser"]

    static func asksSomething(_ card: RichCard) -> Bool {
        // An information card's buttons are offers. A text to send or a page to type into waits regardless.
        (card.info != true && card.actions?.contains { $0.message != nil } == true) || card.message != nil
            || card.browser != nil
    }

    static func answers(_ card: RichCard) -> Set<String> {
        Set((card.actions ?? []).compactMap { $0.message?.trimmingCharacters(in: .whitespaces) }).union(results)
    }

    /// Card IDs whose answer appears in something you said after them.
    static func answered(in lines: [ChatLine]) -> Set<String> {
        var result: Set<String> = []
        var said: Set<String> = []
        for line in lines.reversed() {
            switch line.kind {
            case .user(let text):
                said.insert(String(text.split(separator: "\n", omittingEmptySubsequences: false).first ?? "")
                    .trimmingCharacters(in: .whitespaces))
            case .card(let card):
                if card.decision != nil { continue } // Explicit registry state, never a generic “Yes” elsewhere.
                if !answers(card).isDisjoint(with: said) { result.insert(line.id) }
            default: break
            }
        }
        return result
    }
}
