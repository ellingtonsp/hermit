import SwiftUI

/// A card's own look: its corner icon, its color and a cover across the top. A bot names them and the app draws
/// them, from flat shapes with a fixed height, so a card costs about the same to scroll past with one or without.
enum CardLook {
    /// Settings → Cards → Card covers and colors, on this device.
    static let key = "cards.look"
    static let coverHeight: CGFloat = 112

    /// A symbol the system has, or nil. Bots guess at names, and one that doesn't exist would draw nothing.
    @MainActor static func symbol(_ name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        if let known = symbols[name] { return known ? name : nil }
        let exists = UIImage(systemName: name) != nil
        symbols[name] = exists
        return exists ? name : nil
    }
    @MainActor private static var symbols: [String: Bool] = [:]

    /// The colors a chart's parts take when the bot named none, starting from the card's own.
    static func colors(_ count: Int, tints: [String?], base: Color?) -> [Color] {
        let wheel: [Color] = [.blue, .orange, .teal, .purple, .pink, .green, .yellow, .indigo]
        let rest = wheel.filter { $0 != base }
        let line = (base.map { [$0] } ?? []) + rest
        return (0..<count).map { index in
            (index < tints.count ? CardTint.color(tints[index]) : nil) ?? line[index % line.count]
        }
    }
}

extension EnvironmentValues {
    /// The color of the card a block is on, for whatever on it has no tint of its own.
    @Entry var cardTint: Color?
}

/// The tile at the top of a card: the icon the bot chose, or else the app's.
struct CardIconTile: View {
    let card: RichCard
    var decorated = true
    var size: CGFloat = 32

    var body: some View {
        let icon = decorated ? card.icon : nil
        let tint = decorated ? CardTint.color(icon?.tint ?? card.tint) : nil
        if let emoji = icon?.emoji {
            Text(emoji).font(.system(size: size * 0.58)).modifier(Tile(size: size, tint: tint))
        } else if let bot = icon?.bot {
            CardBotFace(profile: bot, symbol: CardLook.symbol(icon?.symbol), size: size)
        } else if let site = icon?.site, let url = URL(string: "https://\(site)/"), !PictureGate.holds(url) {
            AppTile(app: card.app, url: url.absoluteString, size: size)
        } else if let symbol = CardLook.symbol(icon?.symbol) ?? (tint == nil ? nil : AppIconCache.symbol(for: card.app)) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(tint ?? Theme.primary)
                .modifier(Tile(size: size, tint: tint))
        } else {
            AppTile(app: card.app, url: card.url, size: size)
        }
    }

    private struct Tile: ViewModifier {
        let size: CGFloat
        let tint: Color?
        func body(content: Content) -> some View {
            content
                .frame(width: size, height: size)
                .background(tint.map { AnyShapeStyle($0.opacity(0.16)) } ?? AnyShapeStyle(Theme.fill),
                            in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
                .accessibilityHidden(true)
        }
    }
}

/// The picture across the top of a card: a drawn pattern in the card's color, or one from the web.
struct CardCoverView: View {
    let cover: RichCard.Cover
    let tint: Color

    var body: some View {
        ZStack {
            if let url = cover.url.flatMap(URL.init(string:)), url.scheme == "https" {
                CardWebPicture(url: url) { CoverPattern(style: cover.style ?? "glow", tint: tint) } picture: { image in
                    // In an overlay, so a wide picture can't push the card wider than its column.
                    Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped()
                }
            } else {
                CoverPattern(style: cover.style ?? "glow", tint: tint)
                emblem
            }
        }
        .frame(height: CardLook.coverHeight)
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cover.alt ?? "")
        .accessibilityHidden(cover.alt == nil)
    }

    @ViewBuilder private var emblem: some View {
        if let emoji = cover.emoji {
            Text(emoji).font(.system(size: 50))
        } else if let symbol = CardLook.symbol(cover.symbol) {
            Image(systemName: symbol).font(.system(size: 42, weight: .semibold)).foregroundStyle(.white)
        }
    }
}

/// The drawn covers. One pass of flat fills into the card's own layer: no blur, no blending, nothing that moves.
struct CoverPattern: View, Equatable {
    let style: String
    let tint: Color

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let all = CGRect(origin: .zero, size: size)
            // Yellow is too light for the white drawn on it, so it's taken toward amber.
            context.fill(Path(all), with: .color(tint == .yellow ? Color(red: 0.87, green: 0.62, blue: 0.05) : tint))
            context.fill(Path(all), with: .linearGradient(Gradient(colors: [.white.opacity(0.22), .black.opacity(0.2)]),
                                                          startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            switch style {
            case "waves":
                for layer in 0..<3 {
                    let base = size.height * (0.5 + 0.17 * CGFloat(layer)), swing = 13 - CGFloat(layer) * 2
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for step in 0...32 {
                        let along = CGFloat(step) / 32
                        path.addLine(to: CGPoint(x: size.width * along, y: base + swing * sin(along * .pi * 2.4 + CGFloat(layer) * 1.7)))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    context.fill(path, with: .color(.white.opacity(0.13)))
                }
            case "rings":
                for ring in 1...6 {
                    let radius = CGFloat(ring) * 30
                    context.stroke(Path(ellipseIn: CGRect(x: size.width * 0.82 - radius, y: size.height * 0.2 - radius,
                                                          width: radius * 2, height: radius * 2)),
                                   with: .color(.white.opacity(0.3 - Double(ring) * 0.035)), lineWidth: 9)
                }
            case "dots":
                var path = Path()
                let gap: CGFloat = 18
                for row in 0...Int(size.height / gap) {
                    for column in 0...Int(size.width / gap) {
                        let radius = 1.2 + 3 * CGFloat(column) / max(1, size.width / gap)
                        path.addEllipse(in: CGRect(x: CGFloat(column) * gap + (row % 2 == 0 ? 0 : gap / 2) - radius,
                                                   y: CGFloat(row) * gap + 6 - radius, width: radius * 2, height: radius * 2))
                    }
                }
                context.fill(path, with: .color(.white.opacity(0.24)))
            case "grid":
                var path = Path()
                for x in stride(from: CGFloat(0), through: size.width, by: 22) { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)) }
                for y in stride(from: CGFloat(12), through: size.height, by: 22) { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)) }
                context.stroke(path, with: .color(.white.opacity(0.2)), lineWidth: 1)
            case "peaks":
                for (heights, strength) in [([0.62, 0.3, 0.55, 0.22, 0.5, 0.36], 0.14), ([0.85, 0.6, 0.78, 0.52, 0.8, 0.6], 0.2)] {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for (index, height) in heights.enumerated() {
                        path.addLine(to: CGPoint(x: size.width * CGFloat(index) / CGFloat(heights.count - 1), y: size.height * height))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    context.fill(path, with: .color(.white.opacity(strength)))
                }
            default:
                context.fill(Path(all), with: .radialGradient(Gradient(colors: [.white.opacity(0.45), .white.opacity(0)]),
                                                              center: CGPoint(x: size.width * 0.78, y: 0),
                                                              startRadius: 0, endRadius: size.width * 0.6))
            }
        }
    }
}

extension MediaRef {
    static func card(_ url: URL) -> MediaRef { MediaRef(item: .init(source: .remote(url), alt: ""), owner: "") }
}

/// A picture from the web on a card. It comes from the same store as pictures in messages: decoded small and off
/// the main thread, kept in memory and on disk, and there at once when the card scrolls back.
struct CardWebPicture<Standin: View, Picture: View>: View {
    let url: URL
    @ViewBuilder let standin: () -> Standin
    @ViewBuilder let picture: (UIImage) -> Picture
    @State private var loaded: UIImage?
    /// Bumped when a tap lets a site's pictures load, here or in a message.
    @State private var allowed = 0

    var body: some View {
        let _ = allowed
        let held = PictureGate.holds(url)
        Group {
            if !held, let image = loaded ?? MediaStore.shared.cached(.card(url))?.image { picture(image) } else { standin() }
        }
        .task(id: "\(url)\(held)") {
            guard !held, loaded == nil else { return }
            loaded = await MediaStore.shared.picture(for: .card(url))?.image
        }
        .onReceive(NotificationCenter.default.publisher(for: PictureGate.allowed)) { _ in allowed += 1 }
    }
}
