import SwiftUI
import Testing
@testable import Hermit

@MainActor
struct PressAndBadgeTests {
    private func size(_ view: some View) -> CGSize {
        UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 300, height: 300))
    }

    @Test func aButtonSinksOnlyWhileHeldAndNeverWithReduceMotion() {
        #expect(PressFeel.scale(pressed: true, to: 0.9, reduceMotion: false) == 0.9)
        #expect(PressFeel.scale(pressed: false, to: 0.9, reduceMotion: false) == 1)
        #expect(PressFeel.scale(pressed: true, to: 0.9, reduceMotion: true) == 1)
    }

    @Test func aBadgeTakesNoRoomAtZeroAndGrowsWithItsNumber() {
        #expect(size(CountBadge(count: 0)) == .zero)
        #expect(size(CountBadge(count: 3)).width >= 20)
        #expect(size(CountBadge(count: 128)).width > size(CountBadge(count: 3)).width)
    }

    @Test func aPressableButtonKeepsItsLabelsSize() {
        let label = Color.red.frame(width: 46, height: 46)
        #expect(size(Button {} label: { label }.buttonStyle(.pressable(0.9))) == CGSize(width: 46, height: 46))
    }
}
