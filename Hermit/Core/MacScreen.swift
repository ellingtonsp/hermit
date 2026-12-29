import CoreGraphics

/// Where the computer's screen sits in its view. A desktop is wide and a phone is tall, so the picture can be
/// made larger than the view, and it slides to keep the pointer in sight. See docs/MAC-SCREEN.md.
enum MacScreen {
    static let zooms: [CGFloat] = [1, 2, 3]

    /// The picture's size: as wide as the view times the zoom, at the screen's own shape.
    static func shown(picture: CGSize, in view: CGSize, zoom: CGFloat) -> CGSize {
        guard picture.width > 0, picture.height > 0, view.width > 0 else { return .zero }
        let width = view.width * zoom
        return CGSize(width: width, height: width * picture.height / picture.width)
    }

    /// Where the picture's top left corner goes so the pointer, at `cursor` as fractions of the screen, is as
    /// near the middle as the picture's edges allow. A picture shorter than the view sits at the top.
    static func origin(cursor: CGPoint, shown: CGSize, in view: CGSize) -> CGPoint {
        func along(_ at: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat {
            length <= room ? 0 : min(0, max(room - length, room / 2 - at * length))
        }
        return CGPoint(x: along(cursor.x, shown.width, view.width), y: along(cursor.y, shown.height, view.height))
    }

    /// A touch in the view as fractions of the screen, or nil when it's off the picture.
    static func fraction(of point: CGPoint, origin: CGPoint, shown: CGSize) -> CGPoint? {
        guard shown.width > 0, shown.height > 0 else { return nil }
        let at = CGPoint(x: (point.x - origin.x) / shown.width, y: (point.y - origin.y) / shown.height)
        return (0...1).contains(at.x) && (0...1).contains(at.y) ? at : nil
    }

    /// The pointer after a finger moved by `delta`: the same travel on the screen whatever the zoom, a little
    /// faster than the finger at no zoom so the whole desktop is in reach.
    static func moved(_ cursor: CGPoint, by delta: CGSize, shown: CGSize, zoom: CGFloat) -> CGPoint {
        guard shown.width > 0, shown.height > 0 else { return cursor }
        let speed: CGFloat = zoom <= 1 ? 1.6 : 1.2
        return CGPoint(x: min(1, max(0, cursor.x + delta.width * speed / shown.width)),
                       y: min(1, max(0, cursor.y + delta.height * speed / shown.height)))
    }
}
