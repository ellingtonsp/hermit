import CoreGraphics

/// Where the computer's screen sits in its view. A desktop is wide and a phone is tall, so the picture can be
/// made larger than the view, and it slides to keep the pointer in sight. See docs/MAC-SCREEN.md.
enum MacScreen {
    static let zooms: [CGFloat] = [1, 2, 3]
    static let closest: CGFloat = 5

    /// The zoom button's next stop, from wherever a pinch left it.
    static func next(after zoom: CGFloat) -> CGFloat { zooms.first { $0 > zoom + 0.05 } ?? zooms[0] }

    /// The picture's size: the whole screen fitted into the view, times the zoom, at the screen's own shape.
    static func shown(picture: CGSize, in view: CGSize, zoom: CGFloat) -> CGSize {
        guard picture.width > 0, picture.height > 0, view.width > 0, view.height > 0 else { return .zero }
        let width = min(view.width, view.height * picture.width / picture.height) * zoom
        return CGSize(width: width, height: width * picture.height / picture.width)
    }

    /// Where the picture's top left corner goes so the pointer, at `cursor` as fractions of the screen, is as
    /// near the middle as the picture's edges allow. A picture shorter than the view sits at the top, and a
    /// narrower one in the middle.
    static func origin(cursor: CGPoint, shown: CGSize, in view: CGSize) -> CGPoint {
        func along(_ at: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat {
            length <= room ? 0 : min(0, max(room - length, room / 2 - at * length))
        }
        return CGPoint(x: shown.width < view.width ? (view.width - shown.width) / 2 : along(cursor.x, shown.width, view.width),
                       y: along(cursor.y, shown.height, view.height))
    }

    /// The same for a mouse, which is somewhere in the view already: the picture slides the other way as the
    /// pointer crosses the view, so each edge of the screen is reached at the view's own edge.
    static func origin(under pointer: CGPoint, shown: CGSize, in view: CGSize) -> CGPoint {
        func along(_ at: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat {
            length <= room ? 0 : (room - length) * min(1, max(0, at / room))
        }
        return CGPoint(x: shown.width < view.width ? (view.width - shown.width) / 2 : along(pointer.x, shown.width, view.width),
                       y: along(pointer.y, shown.height, view.height))
    }

    /// A spot in the view as fractions of the screen, held to its edges: a drag can leave the picture.
    static func nearest(to point: CGPoint, origin: CGPoint, shown: CGSize) -> CGPoint {
        guard shown.width > 0, shown.height > 0 else { return .zero }
        return CGPoint(x: min(1, max(0, (point.x - origin.x) / shown.width)), y: min(1, max(0, (point.y - origin.y) / shown.height)))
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
