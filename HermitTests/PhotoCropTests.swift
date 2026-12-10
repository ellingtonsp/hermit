import Testing
import UIKit
@testable import Hermit

/// The fitted photo is saved as exactly the square shown while fitting it.
@MainActor
@Suite struct PhotoCropTests {
    /// 200 by 100: red on the left half, blue on the right.
    private let photo: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
        }
    }()

    private func color(_ data: Data?, x: Int, y: Int) -> (red: UInt8, blue: UInt8) {
        guard let data, let image = UIImage(data: data)?.cgImage,
              let pixels = image.dataProvider?.data, let bytes = CFDataGetBytePtr(pixels) else { return (0, 0) }
        #expect(image.width == 512 && image.height == 512)
        let at = y * image.bytesPerRow + x * image.bitsPerPixel / 8
        return (bytes[at], bytes[at + 2])
    }

    @Test func centeredShowsTheMiddle() {
        let data = PhotoCropView.render(photo, zoom: 1, offset: .zero)
        #expect(color(data, x: 100, y: 256).red > 200)
        #expect(color(data, x: 400, y: 256).blue > 200)
    }

    @Test func draggedRightShowsTheLeftEdge() {
        // Shown 600 by 300 in a 300 square, so the photo can move 150 each way.
        let data = PhotoCropView.render(photo, zoom: 1, offset: CGSize(width: 150, height: 0))
        #expect(color(data, x: 10, y: 256).red > 200)
        #expect(color(data, x: 500, y: 256).red > 200)
    }

    @Test func zoomedInStaysOnTheCenter() {
        // At 4x the square covers 25 by 25 photo points around the middle line.
        let data = PhotoCropView.render(photo, zoom: 4, offset: .zero)
        #expect(color(data, x: 200, y: 256).red > 200)
        #expect(color(data, x: 312, y: 256).blue > 200)
    }
}
