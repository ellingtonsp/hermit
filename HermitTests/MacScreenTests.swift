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

    @Test func onItsSideThePhoneShowsTheWholeScreenInTheMiddle() {
        let wide = CGSize(width: 800, height: 360)
        let shown = MacScreen.shown(picture: picture, in: wide, zoom: 1)
        #expect(shown == CGSize(width: 640, height: 360))
        #expect(MacScreen.origin(cursor: CGPoint(x: 1, y: 1), shown: shown, in: wide) == CGPoint(x: 80, y: 0))
    }

    @Test func aMouseReachesEveryEdgeOfAZoomedScreen() {
        let shown = MacScreen.shown(picture: picture, in: view, zoom: 4)
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 600), CGPoint(x: 200, y: 300)] {
            let origin = MacScreen.origin(under: corner, shown: shown, in: view)
            #expect(MacScreen.nearest(to: corner, origin: origin, shown: shown) == CGPoint(x: corner.x / 400, y: corner.y / 600))
        }
        // Off the picture is its nearest edge, so a drag that leaves it goes on.
        #expect(MacScreen.nearest(to: CGPoint(x: -50, y: 9999), origin: .zero, shown: shown) == CGPoint(x: 0, y: 1))
    }

    @Test func theZoomButtonGoesOnFromAPinch() {
        #expect(MacScreen.next(after: 1) == 2)
        #expect(MacScreen.next(after: 2.4) == 3)
        #expect(MacScreen.next(after: 4.7) == 1)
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
