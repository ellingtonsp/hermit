import UIKit

enum SwipeBack {
    /// True while a finger is dragging a screen back, so the chat can hold off on layout work.
    @MainActor static var isTracking = false
    /// A swipe landed while the screen was still sliding in, and will go back when it arrives.
    @MainActor static var popQueued = false

    /// Judged on how far the finger has travelled. Speed at a single instant is too noisy to rely on,
    /// and one bad reading used to kill the whole swipe.
    nonisolated static func isBackSwipe(_ travel: CGPoint) -> Bool {
        travel.x > 0 && travel.x > abs(travel.y) * 1.2
    }
}

/// Hiding the navigation bar also disables the swipe back. This turns it back on for every pushed
/// screen, from the edge and from anywhere on the screen, and stays out of the way on the root
/// screen so the gesture can't freeze it.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    private static let fullWidthPop = "hermit.fullWidthPop"

    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
        #if !targetEnvironment(macCatalyst)
        // A plain pan that drives the same back animation as the edge swipe, so a rightward swipe
        // anywhere in a chat goes back. iOS's own full-screen version loses to the chat's scrolling.
        if let edge = interactivePopGestureRecognizer, let targets = edge.value(forKey: "targets") {
            let pan = UIPanGestureRecognizer()
            pan.name = Self.fullWidthPop
            pan.setValue(targets, forKey: "targets")
            pan.addTarget(self, action: #selector(fullWidthPopMoved(_:)))
            pan.delegate = self
            edge.view?.addGestureRecognizer(pan)
        }
        #endif
    }

    @objc private func fullWidthPopMoved(_ pan: UIPanGestureRecognizer) {
        SwipeBack.isTracking = pan.state == .began || pan.state == .changed
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer.name == Self.fullWidthPop, let pan = gestureRecognizer as? UIPanGestureRecognizer,
           SwipeBack.isBackSwipe(pan.translation(in: pan.view)) { popAfterPush() }
        guard viewControllers.count > 1, transitionCoordinator == nil else { return false }
        if gestureRecognizer.name == Self.fullWidthPop, let pan = gestureRecognizer as? UIPanGestureRecognizer {
            // Only a clearly rightward swipe, so scrolling and swipe-left-to-reply keep working.
            guard SwipeBack.isBackSwipe(pan.translation(in: pan.view)) else { return false }
            return !isOverScrolledContent(pan)
        }
        return true
    }

    /// Vertical scrolling waits for the swipe back to decide, so the two never race for one touch.
    /// The wait is about 10 points of finger travel, the same distance scrolling needs to start.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer.name == Self.fullWidthPop,
              let scroll = other.view as? UIScrollView,
              other === scroll.panGestureRecognizer else { return false }
        return !Self.scrollsSideways(scroll)
    }

    /// A fast flick travels far enough in one finger movement for a message's reply drag to claim the
    /// touch first, which used to cancel the swipe back. Only vertical scrolling may exclude it.
    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer.name == Self.fullWidthPop && !(other.view is UIScrollView)
    }

    /// A screen still sliding in can't be dragged back, so a swipe during that moment goes back as
    /// soon as it lands, rather than being ignored.
    private func popAfterPush() {
        guard viewControllers.count > 1, !SwipeBack.popQueued, let coordinator = transitionCoordinator,
              !coordinator.isInteractive, let from = coordinator.viewController(forKey: .from),
              viewControllers.contains(from) else { return }
        SwipeBack.popQueued = true
        coordinator.animate(alongsideTransition: nil) { [weak self] context in
            SwipeBack.popQueued = false
            if !context.isCancelled { self?.popViewController(animated: true) }
        }
    }

    /// A code block scrolled to the right should scroll back before the swipe leaves the chat.
    private func isOverScrolledContent(_ pan: UIPanGestureRecognizer) -> Bool {
        var view = pan.view?.hitTest(pan.location(in: pan.view), with: nil)
        while let current = view {
            if let scroll = current as? UIScrollView, Self.scrollsSideways(scroll), scroll.contentOffset.x > 0 {
                return true
            }
            view = current.superview
        }
        return false
    }

    private static func scrollsSideways(_ scroll: UIScrollView) -> Bool {
        scroll.contentSize.width > scroll.bounds.width + 1
    }
}
