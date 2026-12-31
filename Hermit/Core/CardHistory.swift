import Foundation

/// Why a card changed since you may have read it, and why it closed. The Mac keeps it beside the card.
struct CardHistory: Codable, Equatable, Sendable {
    struct Change: Codable, Equatable, Sendable {
        let at: Double
        let why: String
    }

    struct Closed: Codable, Equatable, Sendable {
        /// "dismissed" by you, "closed" by its bot, or "replaced" with another card.
        let how: String
        let why: String
        let at: Double
        /// The card that took its place.
        var next: String?
    }

    /// Latest first.
    var changes: [Change] = []
    var closed: Closed?

    /// "Not needed: we went another way", or "Replaced yesterday: the date moved".
    func closing(now: Date = .now, calendar: Calendar = .current) -> String? {
        guard let closed else { return nil }
        let day = Self.day(closed.at, now: now, calendar: calendar)
        return switch closed.how {
        case "dismissed": "Not needed: \(closed.why)"
        case "replaced": "Replaced \(day): \(closed.why)"
        default: "Closed \(day): \(closed.why)"
        }
    }

    /// "Changed today: Dana moved the date".
    static func line(_ change: Change, now: Date = .now, calendar: Calendar = .current) -> String {
        "Changed \(day(change.at, now: now, calendar: calendar)): \(change.why)"
    }

    private static func day(_ at: Double, now: Date, calendar: Calendar) -> String {
        let name = CardDay.name(CardDay.string(Date(timeIntervalSince1970: at), calendar: calendar), now: now, calendar: calendar)
        return ["Today", "Yesterday"].contains(name) ? name.lowercased() : name
    }
}
