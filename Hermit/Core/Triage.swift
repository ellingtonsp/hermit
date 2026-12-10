import Foundation

/// Where a tap on a card goes, so a stack of cards can be cleared without waiting on the bot. A tap never waits:
/// it lands at once and goes where it belongs.
enum Triage {
    enum Route: Equatable {
        /// To the bot's chat now: it's free, or the card is the question its running turn is waiting on.
        case chat
        /// Into the running turn, which is waiting on this answer.
        case steer
        /// A simple choice the bot only needs to hear: queued for when its turn ends.
        case queue
        /// Work done apart, in a short session of its own, reported back to the bot when done.
        case helper
    }

    /// Labels that only say yes, no or which one. Anything else on a button asks for work.
    private static let choices: Set<String> = [
        "yes", "no", "ok", "okay", "approve", "approved", "accept", "decline", "deny", "reject", "skip", "later",
        "not now", "dismiss", "ignore", "keep", "done", "got it", "confirm", "cancel", "agree", "disagree",
        "looks good", "lgtm", "good", "fine", "sure", "nope", "pass", "remind me later", "snooze",
    ]

    static func isChoice(_ action: RichCard.Action, on card: RichCard) -> Bool {
        if action.style == "option" || card.app == "Question" { return true }
        return choices.contains(action.label.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// - Parameters:
    ///   - running: the bot is in a turn.
    ///   - fresh: the card came from the turn that's running, so that turn is waiting on it.
    ///   - helpers: Settings → Cards → Card helpers is on, and this chat can run them.
    static func route(_ action: RichCard.Action, on card: RichCard, running: Bool, fresh: Bool,
                      helpers: Bool, canSteer: Bool) -> Route {
        guard running else { return .chat }
        if fresh { return canSteer ? .steer : .queue }
        // A bot can keep a button to its own chat; otherwise work goes to a helper while it's busy.
        if action.solo == false || isChoice(action, on: card) || !helpers { return .queue }
        return .helper
    }
}
