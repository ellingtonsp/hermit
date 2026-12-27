import Foundation

/// What a tap on one of a message's pictures opens, and how a picture sits in the viewer. Kept apart
/// from the screens, so it can be checked without one.
enum MediaViewing {
    enum Opening: Equatable {
        /// The viewer, on these pictures, starting at one of them.
        case viewer([MediaRef], start: Int)
        /// A picture that can't be shown opens as a file, which says why.
        case file(MessageMedia.Item)
        /// A web picture waiting for a tap. This was the tap, so its site's pictures load.
        case load(URL)
    }

    /// The viewer pages through the pictures that can be shown, in the order the bot sent them. One that
    /// can't be shown is left out of the swipe, and a tap on it opens it as a file.
    static func opening(_ refs: [MediaRef], tapped: Int, state: (MediaRef) -> MediaLayout.State) -> Opening? {
        guard refs.indices.contains(tapped) else { return nil }
        if state(refs[tapped]) == .unavailable { return .file(refs[tapped].item) }
        if state(refs[tapped]) == .held, case .remote(let url) = refs[tapped].item.source { return .load(url) }
        let shown = refs.indices.filter { ![.unavailable, .held].contains(state(refs[$0])) }
        return .viewer(shown.map { refs[$0] }, start: shown.firstIndex(of: tapped) ?? 0)
    }

    struct Fit: Equatable {
        /// The picture's size in points when all of it shows, which is zoom 1.
        let whole: CGSize
        /// The zoom it opens at. Above 1 for a long page, which opens as wide as the screen and scrolls.
        let start: CGFloat
        /// As far in as it zooms.
        let most: CGFloat
    }

    /// A long screenshot fitted whole into a phone is a sliver nobody can read, so it opens at the
    /// screen's width, from its top. It never opens blown up past twice its own pixels.
    static func fit(pixels: CGSize, in bounds: CGSize, screenScale: CGFloat) -> Fit {
        guard pixels.width > 0, pixels.height > 0, bounds.width > 0, bounds.height > 0 else {
            return Fit(whole: bounds, start: 1, most: 4)
        }
        let shrink = min(bounds.width / pixels.width, bounds.height / pixels.height)
        let whole = CGSize(width: pixels.width * shrink, height: pixels.height * shrink)
        // The zoom at which one of the picture's pixels is one of the screen's.
        let native = pixels.width / max(screenScale, 1) / whole.width
        var start: CGFloat = 1
        if whole.width < bounds.width * 0.8 {
            start = max(1, min(bounds.width / whole.width, native * 2))
        }
        return Fit(whole: whole, start: start, most: max(4, start * 3, native * 2))
    }

    /// Where a picture sits when it has just opened: centred, or under the status bar if it's taller than
    /// the screen. The picture flies here from its tile, so this has to be where the page then draws it.
    static func rest(_ fit: Fit, in bounds: CGSize, top: CGFloat) -> CGRect {
        let size = CGSize(width: fit.whole.width * fit.start, height: fit.whole.height * fit.start)
        let x = (bounds.width - size.width) / 2
        let y = size.height < bounds.height ? (bounds.height - size.height) / 2 : top
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}
