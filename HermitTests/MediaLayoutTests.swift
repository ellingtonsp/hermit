import CoreGraphics
import Testing
@testable import Hermit

struct MediaLayoutTests {
    private func sized(_ width: CGFloat, _ height: CGFloat) -> MediaLayout.State { .sized(CGSize(width: width, height: height)) }

    @Test func onePictureKeepsItsShapeAtTheBubblesWidth() {
        let frames = MediaLayout.frames([sized(1600, 900)], width: 300)
        #expect(frames.size == CGSize(width: 300, height: 169))
        #expect(frames.tiles == [CGRect(x: 0, y: 0, width: 300, height: 169)])
    }

    @Test func aTallPictureNarrowsAndASmallOneStaysSmall() {
        let tall = MediaLayout.frames([sized(900, 1800)], width: 300)
        #expect(tall.size == CGSize(width: 160, height: 320))
        let small = MediaLayout.frames([sized(64, 64)], width: 300)
        #expect(small.size == CGSize(width: 64, height: 64))
    }

    @Test func extremeShapesAreCroppedNotShrunkAway() {
        let banner = MediaLayout.frames([sized(4000, 100)], width: 300)
        #expect(banner.size == CGSize(width: 300, height: 75))
        let page = MediaLayout.frames([sized(400, 9000)], width: 300)
        #expect(page.size == CGSize(width: 160, height: 320))
    }

    @Test func anUnseenPictureHoldsAFixedShapeAndAMissingOneALine() {
        #expect(MediaLayout.frames([.unknown], width: 300).size == CGSize(width: 300, height: 225))
        #expect(MediaLayout.frames([.unknown], width: 680).size == CGSize(width: 680, height: 320))
        #expect(MediaLayout.frames([.unavailable], width: 300).size == CGSize(width: 300, height: 44))
        #expect(MediaLayout.frames([sized(0, 0)], width: 300).size.height == 44)
    }

    @Test func twoPicturesSitSideBySide() {
        let frames = MediaLayout.frames([sized(800, 600), .unknown], width: 300)
        #expect(frames.tiles == [CGRect(x: 0, y: 0, width: 148, height: 148), CGRect(x: 152, y: 0, width: 148, height: 148)])
        #expect(frames.size == CGSize(width: 300, height: 148))
    }

    @Test(arguments: [(3, 300.0, 2), (4, 300.0, 2), (5, 300.0, 3), (5, 680.0, 2), (6, 680.0, 2), (9, 300.0, 3)])
    func severalMakeAGridThatEndsOnAFullRow(count: Int, width: Double, rows: Int) {
        let frames = MediaLayout.frames(Array(repeating: .unknown, count: count), width: width)
        let shown = min(count, MediaLayout.most)
        #expect(frames.tiles.count == shown)
        #expect(frames.hidden == count - shown)
        #expect(Set(frames.tiles.map(\.minY)).count == rows)
        // Nothing overlaps, and nothing runs off the bubble.
        for (index, tile) in frames.tiles.enumerated() {
            #expect(tile.maxX <= width + 0.5 && tile.maxY <= frames.size.height + 0.5)
            for other in frames.tiles[(index + 1)...] { #expect(!tile.insetBy(dx: 1, dy: 1).intersects(other)) }
        }
        let last = frames.tiles.filter { $0.minY == frames.tiles.last?.minY }
        #expect(last.count == (width >= 520 ? 3 : 2))
    }

    @Test func aGridNeverChangesHeightWhenItsPicturesArrive() {
        let before = MediaLayout.frames([.unknown, .unknown, .unknown], width: 300)
        let after = MediaLayout.frames([sized(100, 900), sized(900, 100), .unavailable], width: 300)
        #expect(before == after)
    }

    @Test func noPicturesTakeNoRoom() {
        #expect(MediaLayout.frames([], width: 300) == .none)
    }
}
