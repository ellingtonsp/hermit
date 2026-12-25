import CoreGraphics
import Foundation

/// Where the bot browser's small floating picture sits and which tab it shows. Only sums, so it can be tested
/// without a screen: `BrowserPiP` and `BrowserTileController` do the showing.
enum BrowserTile {
    enum Corner: String, CaseIterable, Sendable {
        case topLeading, topTrailing, bottomLeading, bottomTrailing

        var isTop: Bool { self == .topLeading || self == .topTrailing }
        var isLeading: Bool { self == .topLeading || self == .bottomLeading }
    }

    /// The tile's size for a page's picture: its shape, kept between a wide page and a phone-shaped one, at a
    /// width that leaves the chat readable beside it.
    static func size(picture: CGSize, in bounds: CGSize) -> CGSize {
        let shape = picture.width > 0 && picture.height > 0 ? picture.height / picture.width : 0.7
        let aspect = min(1.5, max(0.56, shape))
        var width = bounds.width < 500 ? min(190, bounds.width * 0.46) : 280
        // A tall page at full width would cover half a phone.
        if aspect > 1 { width *= 0.8 }
        return CGSize(width: width.rounded(), height: (width * aspect).rounded())
    }

    static func origin(_ corner: Corner, size: CGSize, in area: CGRect) -> CGPoint {
        CGPoint(x: corner.isLeading ? area.minX : max(area.minX, area.maxX - size.width),
                y: corner.isTop ? area.minY : max(area.minY, area.maxY - size.height))
    }

    /// The corner a let-go tile settles in: the one nearest where a flick would carry it.
    static func corner(from center: CGPoint, velocity: CGPoint, in area: CGRect) -> Corner {
        // How far a flick coasts, as a scroll does.
        let coast: CGFloat = 0.18
        let landing = CGPoint(x: center.x + velocity.x * coast, y: center.y + velocity.y * coast)
        switch (landing.x < area.midX, landing.y < area.midY) {
        case (true, true): return .topLeading
        case (false, true): return .topTrailing
        case (true, false): return .bottomLeading
        case (false, false): return .bottomTrailing
        }
    }

    /// The tab a bot is most likely on, from what its step said and how the tabs changed since `before`: the
    /// tab on the address it named, else a tab that's new, else one that has moved. Nil when nothing says.
    static func pick(tabs: [BrowserTab], before: [BrowserTab], hint: String?) -> String? {
        if let hint, let named = hint.firstMatch(of: /https?:\/\/[^\s"'<>)\\]+/).flatMap({ URL(string: String($0.output)) }),
           let host = named.host()?.lowercased() {
            let onHost = tabs.filter { URL(string: $0.url)?.host()?.lowercased() == host }
            if let exact = onHost.first(where: { $0.url.hasPrefix(named.absoluteString) }) ?? onHost.first { return exact.id }
        }
        let earlier = Dictionary(before.map { ($0.id, $0.url) }, uniquingKeysWith: { first, _ in first })
        if !before.isEmpty, let new = tabs.last(where: { earlier[$0.id] == nil }) { return new.id }
        return tabs.first { earlier[$0.id] != nil && earlier[$0.id] != $0.url }?.id
    }

    /// The site shown under the picture: the page's host without "www.".
    static func label(for url: String) -> String {
        guard let host = URL(string: url)?.host(), !host.isEmpty else { return "Bot browser" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
