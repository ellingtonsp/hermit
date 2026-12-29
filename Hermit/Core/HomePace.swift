import SwiftUI
import UIKit

/// How often Home asks the Mac for news: every three seconds while something is happening, slower once a minute
/// has gone by with nothing new, and back to three on any change, touch or return. A plain class, so counting a
/// quiet round doesn't redraw Home.
@MainActor
final class HomePace {
    static let quick = 3.0, slow = 12.0
    /// Beside a chat on an iPad or a Mac, which leaves the asking to Home, as slow as a quiet chat gets by itself.
    static let slowBesideChat = 5.0
    /// Quiet rounds before slowing down, a minute's worth.
    static let patience = 20
    /// How often every row is reloaded, for what the status can't show.
    static let fullQuick = 30.0, fullSlow = 120.0

    private(set) var quiet = 0

    var isSlow: Bool { quiet >= Self.patience }
    var fullWait: Double { isSlow ? Self.fullSlow : Self.fullQuick }

    func wait(besideChat: Bool) -> Double {
        isSlow ? (besideChat ? Self.slowBesideChat : Self.slow) : Self.quick
    }

    /// A bot at work counts as something happening, since its line changes with every step.
    func round(changed: Bool, busy: Bool) { quiet = changed || busy ? 0 : quiet + 1 }
    func wake() { quiet = 0 }

    private var lastFull = Date.now

    /// True when every row is due a reload, which it then counts as done.
    func wantsFull(at now: Date = .now) -> Bool {
        guard now.timeIntervalSince(lastFull) >= fullWait else { return false }
        lastFull = now
        return true
    }
}

/// Says when the window is touched, without taking the touch from anything.
struct TouchNotice: UIViewRepresentable {
    let touched: () -> Void

    func makeUIView(context: Context) -> Holder { Holder() }
    func updateUIView(_ view: Holder, context: Context) { view.recognizer.touched = touched }

    final class Holder: UIView {
        let recognizer = Recognizer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            recognizer.view?.removeGestureRecognizer(recognizer)
            newWindow?.addGestureRecognizer(recognizer)
        }
    }

    /// Fails as soon as it has seen the touch, so scrolling, swipes and taps carry on as if it weren't there.
    final class Recognizer: UIGestureRecognizer {
        var touched: (() -> Void)?

        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            touched?()
            state = .failed
        }
    }
}
