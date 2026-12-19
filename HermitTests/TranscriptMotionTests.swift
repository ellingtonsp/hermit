import Testing
import UIKit
@testable import Hermit

struct TranscriptMotionTests {
    @Test func theSameTimeTravelsTheSameDistanceAt60And120Hz() {
        var slow = TranscriptSpring(position: 0, target: 400)
        var fast = slow
        for _ in 0..<30 { slow.advance(1.0 / 60) }
        for _ in 0..<60 { fast.advance(1.0 / 120) }
        #expect(abs(slow.position - fast.position) < 0.001)
        #expect(abs(slow.velocity - fast.velocity) < 0.001)
        #expect(slow.settled)
    }

    @Test func anArrivingCardSettlesWithoutOvershooting() {
        var motion = TranscriptSpring(position: 80, target: 680)
        var previous = motion.position
        for _ in 0..<120 {
            motion.advance(1.0 / 120)
            #expect(motion.position >= previous)
            #expect(motion.position <= motion.target)
            previous = motion.position
        }
        #expect(motion.settled)
    }

    @Test func anotherStreamingLinePreservesMomentum() {
        var motion = TranscriptSpring(position: 0, target: 24)
        motion.advance(0.06)
        let position = motion.position, velocity = motion.velocity
        motion.target = 48
        #expect(motion.position == position)
        #expect(motion.velocity == velocity)
        motion.advance(1.0 / 120)
        #expect(motion.position > position)
        for _ in 0..<120 { motion.advance(1.0 / 120) }
        #expect(motion.settled)
    }

    @MainActor @Test func aLargeRowNeverDisablesAnimationsElsewhere() {
        let list = PinnedCollectionView(frame: .zero, collectionViewLayout: TranscriptLayout())
        let enabled = UIView.areAnimationsEnabled
        list.land()
        #expect(UIView.areAnimationsEnabled == enabled)
        list.layoutSubviews()
        #expect(UIView.areAnimationsEnabled == enabled)
    }

    @MainActor @Test func draggingCanCancelAnArrivalWithoutJumping() async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        let scroll = UIScrollView(frame: window.bounds)
        scroll.contentSize = CGSize(width: 390, height: 1400)
        window.addSubview(scroll)
        window.isHidden = false
        defer { window.isHidden = true }
        let motion = TranscriptMotion(view: scroll)
        motion.follow(to: 500)
        motion.stop()
        scroll.contentOffset.y = 123
        try await Task.sleep(for: .milliseconds(80))
        #expect(scroll.contentOffset.y == 123)
    }
}
