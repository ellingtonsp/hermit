import Foundation

/// How fast a streaming reply is revealed. The network delivers text in bursts, so it's held back and let
/// out at a steady pace, a word at a time.
enum StreamPace {
    /// Seconds between reveals.
    static let tick = 0.03
    /// Characters a second: about eight words when keeping up, about thirty when far behind.
    static let slowest = 50.0
    static let fastest = 190.0
    /// How much of the way to the wanted speed each tick moves, so the pace never lurches.
    static let easing = 0.12

    /// Small replies keep their rhythm; a burst can exceed the usual pace to keep received words from
    /// sitting unseen for seconds. Completion catches up faster, with a separate one-second deadline.
    static func speed(backlog: Int, ending: Bool) -> Double {
        if ending { return max(fastest, Double(backlog) / 0.25) }
        return max(slowest, Double(backlog) / 0.75)
    }

    /// How many characters to reveal: at least `count`, and on to the end of the word that lands in, so a
    /// word arrives whole. A very long word, a link say, is cut after a few more characters.
    static func wordEnd(in text: String, atLeast count: Int) -> Int {
        var taken = 0
        for character in text {
            if taken >= count, character.isWhitespace || taken >= count + 12 { break }
            taken += 1
        }
        return max(taken, 1)
    }
}
