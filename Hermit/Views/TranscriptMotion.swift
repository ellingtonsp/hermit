import UIKit

/// A critically damped scroll follows a moving destination without restarting its easing curve.
/// Keeping velocity between updates matters when several streamed lines arrive close together.
struct TranscriptSpring {
    var position: CGFloat
    var velocity: CGFloat = 0
    var target: CGFloat

    mutating func advance(_ seconds: TimeInterval) {
        let time = CGFloat(max(0, seconds))
        let rate: CGFloat = 24
        let offset = position - target
        let momentum = velocity + rate * offset
        let decay = exp(-rate * time)
        position = target + (offset + momentum * time) * decay
        velocity = (velocity - rate * momentum * time) * decay
    }

    var settled: Bool { abs(position - target) < 0.25 && abs(velocity) < 3 }
}

@MainActor
final class TranscriptMotion: NSObject {
    private weak var view: UIScrollView?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var spring = TranscriptSpring(position: 0, target: 0)

    init(view: UIScrollView) { self.view = view }

    func stop() {
        link?.invalidate()
        link = nil
        last = 0
    }

    func follow(to target: CGFloat) {
        guard let view, !view.isTracking, !view.isDecelerating else { stop(); return }
        guard !UIAccessibility.isReduceMotionEnabled else {
            stop()
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: target), animated: false)
            return
        }
        if link != nil { spring.target = target; return }
        guard abs(view.contentOffset.y - target) > 0.5 else { return }
        spring = TranscriptSpring(position: view.contentOffset.y, target: target)
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let view, view.window != nil, !view.isTracking, !view.isDecelerating else { stop(); return }
        if UIAccessibility.isReduceMotionEnabled {
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: spring.target), animated: false)
            stop()
            return
        }
        let elapsed = last == 0 ? link.targetTimestamp - link.timestamp : link.timestamp - last
        last = link.timestamp
        spring.advance(min(elapsed, 0.1))
        let finished = spring.settled
        let end = max(-view.contentInset.top, view.contentSize.height + view.contentInset.bottom - view.bounds.height)
        let y = min(end, max(-view.contentInset.top, finished ? spring.target : spring.position))
        view.setContentOffset(CGPoint(x: view.contentOffset.x, y: y), animated: false)
        if finished { stop() }
    }
}
