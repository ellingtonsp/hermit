import Foundation

/// How dictated words come into the composer: letter by letter behind a soft edge, rather than a chunk at once.
/// The composer always holds the whole text; this only says how much of it is shown yet. Lengths are UTF-16
/// units, as the text view counts them.
struct WordFlow: Equatable {
    /// How many units are fully shown. The few after it are the soft edge.
    private(set) var shown = 0.0
    private(set) var length = 0
    private(set) var isFlowing = false

    /// Letters fading in at the front.
    static let edge = 4
    /// The slowest it writes, in letters a second: about as fast as quick speech.
    static let pace = 45.0
    /// A longer wait is caught up in about this long, so a whole stretch doesn't trail far behind the voice.
    static let catchUp = 0.3
    /// A change this far back from the end is a second look at the words, not new ones.
    static let rewrite = 48

    enum Change: Equatable {
        /// New words at the end: they flow in from where the texts part.
        case flow
        /// Words changed further back, by a second pass or the tidy: what's showing fades over, and anything
        /// after it still flows in.
        case fade
        /// Nothing to bring in, such as words taken away.
        case show
    }

    /// The composer's text went from `old` to `new` without the person typing.
    mutating func change(from old: String, to new: String) -> Change {
        let before = old as NSString, after = new as NSString
        let common = Self.commonPrefix(before, after)
        let visible = isFlowing ? min(Int(shown), before.length) : before.length
        length = after.length
        guard after.length > common else {
            finish()
            return .show
        }
        guard before.length - common <= Self.rewrite else {
            // What was showing fades over to its new wording, and anything not yet shown keeps flowing in.
            shown = Double(min(visible, after.length))
            isFlowing = shown < Double(after.length)
            return .fade
        }
        shown = Double(min(visible, common))
        isFlowing = true
        return .flow
    }

    /// Moves on by `seconds`. False once everything is shown.
    mutating func advance(_ seconds: Double) -> Bool {
        guard isFlowing else { return false }
        let behind = Double(length) - shown
        shown += max(Self.pace, behind / Self.catchUp) * seconds
        if shown >= Double(length) { finish() }
        return isFlowing
    }

    mutating func finish() {
        shown = Double(length)
        isFlowing = false
    }

    /// How solid the unit at `index` is, 0 to 1.
    func opacity(at index: Int) -> Double {
        guard isFlowing else { return 1 }
        return min(1, max(0, (shown + Double(Self.edge) - Double(index)) / Double(Self.edge)))
    }

    /// Units worth laying out for: what's shown and its edge.
    var laidOut: Int { isFlowing ? min(length, Int(shown) + Self.edge) : length }

    static func commonPrefix(_ a: NSString, _ b: NSString) -> Int {
        let most = min(a.length, b.length)
        var index = 0
        while index < most, a.character(at: index) == b.character(at: index) { index += 1 }
        return index
    }
}
