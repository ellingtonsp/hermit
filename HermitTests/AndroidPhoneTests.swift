import CoreGraphics
import Foundation
import Testing
@testable import Hermit

struct AndroidPhoneTests {
    @Test func aFingersPathIsASwipeAsLongAsItTook() throws {
        let swipe = AndroidSwipe(from: CGPoint(x: 0.5, y: 0.8), to: CGPoint(x: 0.5, y: 0.2), seconds: 0.3)
        let fields = try #require(swipe.fields)
        #expect(fields["kind"] as? String == "swipe")
        #expect(fields["y"] as? Double == 0.8)
        #expect(fields["y2"] as? Double == 0.2)
        #expect(fields["ms"] as? Int == 300)
        // A slow drag is held to what Android takes well, and a flick still counts as one.
        #expect(AndroidSwipe(from: swipe.from, to: swipe.to, seconds: 9).fields?["ms"] as? Int == 1500)
        #expect(AndroidSwipe(from: swipe.from, to: swipe.to, seconds: 0).fields?["ms"] as? Int == 60)
    }

    @Test func aFingerThatHardlyMovedIsNoSwipe() {
        #expect(AndroidSwipe(from: CGPoint(x: 0.5, y: 0.5), to: CGPoint(x: 0.503, y: 0.5), seconds: 0.2).fields == nil)
    }

    @Test func aTallPhoneFitsWholeInItsView() {
        let shown = BrowserTile.fitted(CGSize(width: 1080, height: 2400), in: CGSize(width: 393, height: 600))
        #expect(shown == CGSize(width: 270, height: 600))
        #expect(BrowserTile.fitted(.zero, in: CGSize(width: 393, height: 600)) == .zero)
    }

    @Test func theSmallPictureOfAPhoneIsntCropped() {
        let tile = BrowserTile.size(picture: CGSize(width: 864, height: 1920), in: CGSize(width: 393, height: 852))
        #expect(abs(tile.height / tile.width - 1920.0 / 864) < 0.02)
        #expect(tile.height < 852 * 0.4)
    }

    @Test func whatTheComputerSaysIsRead() throws {
        let said = #"{"on": true, "supported": true, "reason": null, "tools": false, "made": false, "running": false, "starting": false, "bots": ["sales"], "room": 9000000000, "needs": 15000000000, "terms": "https://example.com", "job": {"step": "Unpacking the phone", "fraction": null}}"#
        var state = try JSONDecoder().decode(AndroidState.self, from: Data(said.utf8))
        #expect(!state.ready && state.working && !state.hasRoom)
        #expect(state.bots == ["sales"])
        state.job?.error = "It stopped"
        #expect(!state.working)
    }
}
