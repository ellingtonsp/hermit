import UIKit

/// A card's copy button: the bot's exact words on the clipboard, and nothing sent to anyone.
enum CardCopy {
    /// What this app tells the bridge it can do, so a bot never offers a button an older app would ignore.
    static let appCan = ["copy"]
    static let shownFor: Duration = .seconds(2)

    /// True when the button copies, and then that's all it does.
    @MainActor
    static func run(_ action: RichCard.Action, to board: UIPasteboard = .general) -> Bool {
        guard let text = action.copy else { return false }
        board.string = text
        UIAccessibility.post(notification: .announcement, argument: "Copied")
        return true
    }
}
