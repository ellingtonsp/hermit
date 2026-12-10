import CoreGraphics
import Testing
import UIKit
@testable import Hermit

struct MediaViewingTests {
    private func ref(_ name: String) -> MediaRef {
        MediaRef(item: .init(source: .path("out/\(name).png"), alt: ""), owner: "family")
    }

    @Test func aTapOpensEveryPictureAtTheOneTapped() {
        let refs = ["a", "b", "c"].map(ref)
        let opening = MediaViewing.opening(refs, tapped: 2) { _ in .sized(CGSize(width: 10, height: 10)) }
        #expect(opening == .viewer(refs, start: 2))
    }

    @Test func aPictureNotYetFetchedIsStillSwipedTo() {
        let refs = ["a", "b"].map(ref)
        #expect(MediaViewing.opening(refs, tapped: 0) { _ in .unknown } == .viewer(refs, start: 0))
    }

    @Test func oneThatCantBeShownIsLeftOutOfTheSwipe() {
        let refs = ["a", "gone", "c"].map(ref)
        let opening = MediaViewing.opening(refs, tapped: 2) { $0 == refs[1] ? .unavailable : .unknown }
        #expect(opening == .viewer([refs[0], refs[2]], start: 1))
    }

    @Test func aTapOnOneThatCantBeShownOpensItAsAFile() {
        let refs = ["a", "gone"].map(ref)
        let opening = MediaViewing.opening(refs, tapped: 1) { $0 == refs[1] ? .unavailable : .unknown }
        #expect(opening == .file(refs[1].item))
    }

    @Test func aTapOutsideThePicturesOpensNothing() {
        #expect(MediaViewing.opening([ref("a")], tapped: 3) { _ in .unknown } == nil)
        #expect(MediaViewing.opening([], tapped: 0) { _ in .unknown } == nil)
    }

    private let phone = CGSize(width: 440, height: 956)

    @Test func aPhotoOpensWholeAndCentred() {
        let fit = MediaViewing.fit(pixels: CGSize(width: 3000, height: 2000), in: phone, screenScale: 3)
        #expect(fit.whole.width == 440)
        #expect(abs(fit.whole.height - 293.33) < 0.1)
        #expect(fit.start == 1)
        #expect(fit.most >= 4)
    }

    @Test func aLongScreenshotOpensAsWideAsTheScreen() {
        // A page three and a half times as tall as it is wide: fitted whole it would be 273 points across.
        let fit = MediaViewing.fit(pixels: CGSize(width: 1300, height: 4550), in: phone, screenScale: 3)
        #expect(abs(fit.whole.width - 273.14) < 0.1)
        #expect(abs(fit.whole.width * fit.start - 440) < 0.5)
        #expect(fit.most >= fit.start * 3)
    }

    @Test func aPictureNearTheScreensShapeIsLeftWhole() {
        let fit = MediaViewing.fit(pixels: CGSize(width: 921, height: 2000), in: phone, screenScale: 3)
        #expect(fit.start == 1)
    }

    @Test func aSmallTallPictureIsNotBlownUpPastTwiceItsPixels() {
        // 100 pixels across is 33 points; fitted to the screen's height it's already five times that.
        let fit = MediaViewing.fit(pixels: CGSize(width: 100, height: 600), in: phone, screenScale: 3)
        #expect(fit.start == 1)
    }

    @Test func aPictureRestsCentredAndALongOneUnderTheStatusBar() {
        let photo = MediaViewing.fit(pixels: CGSize(width: 3000, height: 2000), in: phone, screenScale: 3)
        let centred = MediaViewing.rest(photo, in: phone, top: 62)
        #expect(centred.minX == 0)
        #expect(abs(centred.midY - phone.height / 2) < 0.01)
        let page = MediaViewing.fit(pixels: CGSize(width: 1300, height: 4550), in: phone, screenScale: 3)
        let long = MediaViewing.rest(page, in: phone, top: 62)
        #expect(long.minY == 62)
        #expect(abs(long.width - 440) < 0.5)
        #expect(long.height > phone.height)
    }

    @Test func aPhotoInHandIsNamedAsItWasSent() {
        #expect(ViewedPicture.photo(UIImage(), name: "beach.jpg").name == "beach.jpg")
        let chart = MediaRef(item: .init(source: .path("out/chart.png"), alt: "Sales by month"), owner: "family")
        #expect(ViewedPicture.media(chart).name == "Sales by month")
        #expect(ViewedPicture.media(ref("a")).name == "a.png")
    }

    @Test func nothingToMeasureStillGivesAZoom() {
        let fit = MediaViewing.fit(pixels: .zero, in: phone, screenScale: 3)
        #expect(fit.start == 1)
        #expect(fit.whole == phone)
    }
}
