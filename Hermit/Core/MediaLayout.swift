import CoreGraphics

/// Where a message's pictures go, worked out from their sizes alone. The finished message, the streaming one
/// and the height the transcript reserves all use this, so a row is as tall as what's drawn in it.
enum MediaLayout {
    enum State: Equatable, Sendable {
        /// Its size in pixels.
        case sized(CGSize)
        /// Not fetched yet, so its shape is a guess.
        case unknown
        /// The Mac wouldn't hand it over, or it isn't a picture.
        case unavailable
        /// Its address looks like it carries something, so it waits for a tap (`PictureGate`).
        case held
    }

    struct Frames: Equatable, Sendable {
        let tiles: [CGRect]
        let size: CGSize
        /// Pictures past the last tile, shown as "+3" on it.
        let hidden: Int

        static let none = Frames(tiles: [], size: .zero, hidden: 0)
    }

    static let spacing: CGFloat = 4
    /// The tallest one picture gets. A tall one narrows to keep its shape.
    static let tallest: CGFloat = 320
    static let tallestTile: CGFloat = 200
    /// A picture that can't be shown is one line with its name.
    static let unavailableHeight: CGFloat = 44
    static let most = 6
    /// A guess for a picture not seen before: most are screenshots and charts, wider than tall.
    static let guess = CGSize(width: 4, height: 3)
    /// A panorama or a very long page is cropped to this, not shrunk to a sliver.
    private static let widestShape: CGFloat = 4, tallestShape: CGFloat = 0.5
    private static let smallest: CGFloat = 44

    static func frames(_ states: [State], width: CGFloat) -> Frames {
        guard !states.isEmpty, width > 0 else { return .none }
        if states.count == 1 { return one(states[0], width: width) }
        let shown = min(states.count, most)
        let columns = shown == 2 ? 2 : (width >= 520 ? 3 : 2)
        let column = (width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        let height = min(column, tallestTile)
        // Whatever doesn't fill a row goes first and shares the width, so the grid ends on a full row.
        let leading = shown % columns
        var tiles: [CGRect] = []
        var y: CGFloat = 0
        if leading > 0 {
            let wide = (width - CGFloat(leading - 1) * spacing) / CGFloat(leading)
            for index in 0..<leading {
                tiles.append(CGRect(x: CGFloat(index) * (wide + spacing), y: y, width: wide, height: height).integral)
            }
            y += height + spacing
        }
        for index in 0..<(shown - leading) {
            if index > 0, index % columns == 0 { y += height + spacing }
            tiles.append(CGRect(x: CGFloat(index % columns) * (column + spacing), y: y, width: column, height: height).integral)
        }
        return Frames(tiles: tiles, size: CGSize(width: width, height: ceil(y + height)), hidden: states.count - shown)
    }

    private static func one(_ state: State, width: CGFloat) -> Frames {
        let size: CGSize
        switch state {
        case .unavailable, .held:
            size = CGSize(width: width, height: unavailableHeight)
        case .unknown:
            size = CGSize(width: width, height: min(tallest, ceil(width * guess.height / guess.width)))
        case .sized(let pixels):
            guard pixels.width > 0, pixels.height > 0 else { return one(.unavailable, width: width) }
            let shape = min(max(pixels.width / pixels.height, tallestShape), widestShape)
            // Never larger than the picture itself, so a small icon stays small.
            var fitted = CGSize(width: min(width, max(pixels.width, smallest * shape)), height: 0)
            fitted.height = fitted.width / shape
            if fitted.height > tallest { fitted = CGSize(width: tallest * shape, height: tallest) }
            if fitted.height < smallest { fitted = CGSize(width: min(width, smallest * shape), height: smallest) }
            size = CGSize(width: ceil(fitted.width), height: ceil(fitted.height))
        }
        return Frames(tiles: [CGRect(origin: .zero, size: size)], size: size, hidden: 0)
    }
}
