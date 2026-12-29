import CoreGraphics
import Testing
@testable import Hermit

struct MacScreenTests {
    private let view = CGSize(width: 400, height: 600)
    private let picture = CGSize(width: 1920, height: 1080)

    @Test func thePictureIsAsWideAsTheViewTimesTheZoom() {
        #expect(MacScreen.shown(picture: picture, in: view, zoom: 1) == CGSize(width: 400, height: 225))
        #expect(MacScreen.shown(picture: picture, in: view, zoom: 3) == CGSize(width: 1200, height: 675))
        #expect(MacScreen.shown(picture: .zero, in: view, zoom: 1) == .zero)
    }

    @Test func atNoZoomThePictureStaysPut() {
        let shown = MacScreen.shown(picture: picture, in: view, zoom: 1)
        #expect(MacScreen.origin(cursor: CGPoint(x: 0.9, y: 0.9), shown: shown, in: view) == .zero)
    }

    @Test func zoomedThePictureSlidesToKeepThePointerInSight() {
        let shown = MacScreen.shown(picture: picture, in: view, zoom: 3)
        // In the middle, the pointer is in the middle of the view.
        #expect(MacScreen.origin(cursor: CGPoint(x: 0.5, y: 0.5), shown: shown, in: view) == CGPoint(x: -400, y: -37.5))
        // At an edge, the picture stops at its own edge and never shows black beside it.
        #expect(MacScreen.origin(cursor: CGPoint(x: 0, y: 0), shown: shown, in: view) == .zero)
        #expect(MacScreen.origin(cursor: CGPoint(x: 1, y: 1), shown: shown, in: view) == CGPoint(x: -800, y: -75))
    }

    @Test func aTouchIsPlacedOnTheScreenThroughTheZoom() throws {
        let shown = MacScreen.shown(picture: picture, in: view, zoom: 2)
        let origin = CGPoint(x: -200, y: 0)
        let spot = try #require(MacScreen.fraction(of: CGPoint(x: 200, y: 225), origin: origin, shown: shown))
        #expect(spot == CGPoint(x: 0.5, y: 0.5))
        // Below the picture is not on the screen.
        #expect(MacScreen.fraction(of: CGPoint(x: 200, y: 500), origin: origin, shown: shown) == nil)
    }

    @Test func thePointerStaysOnTheScreen() {
        let shown = MacScreen.shown(picture: picture, in: view, zoom: 1)
        let far = MacScreen.moved(CGPoint(x: 0.9, y: 0.1), by: CGSize(width: 500, height: -500), shown: shown, zoom: 1)
        #expect(far == CGPoint(x: 1, y: 0))
        let near = MacScreen.moved(CGPoint(x: 0.5, y: 0.5), by: CGSize(width: 25, height: 0), shown: shown, zoom: 1)
        #expect(abs(near.x - 0.6) < 0.0001)
    }
}
