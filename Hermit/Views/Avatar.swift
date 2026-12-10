import SwiftUI

enum BotColor: String, Codable, CaseIterable, Sendable {
    case white, brown, red, orange, amber, green, teal, blue, purple, pink, gray

    var value: Color {
        switch self {
        case .white: Theme.pill
        case .brown: Color(red: 0.55, green: 0.39, blue: 0.26)
        case .red: Color(red: 0.93, green: 0.25, blue: 0.27)
        case .orange: Color(red: 0.94, green: 0.44, blue: 0.17)
        case .amber: Color(red: 0.95, green: 0.62, blue: 0.2)
        case .green: Color(red: 0.3, green: 0.76, blue: 0.45)
        case .teal: Color(red: 0.3, green: 0.72, blue: 0.64)
        case .blue: Color(red: 0.23, green: 0.5, blue: 0.96)
        case .purple: Color(red: 0.52, green: 0.36, blue: 0.96)
        case .pink: Color(red: 0.92, green: 0.25, blue: 0.6)
        case .gray: Color(white: 0.45)
        }
    }
}

enum AvatarShape: String, Codable, CaseIterable, Sendable {
    case circle, pebble, squircle, diamond, clover, heart, flower, drop, capsule, triangle, shield, star, hexagon
}

/// Hermes's own avatar outlines, drawn in a unit square.
struct AvatarOutline: Shape {
    let kind: AvatarShape

    func path(in rect: CGRect) -> Path {
        let unit = rect.width
        let center = CGPoint(x: rect.midX, y: rect.midY)

        func polygon(_ points: Int, radius: CGFloat, rotation: CGFloat = -.pi / 2, inner: CGFloat? = nil) -> [CGPoint] {
            let total = inner == nil ? points : points * 2
            return (0..<total).map { index in
                let angle = rotation + CGFloat(index) * 2 * .pi / CGFloat(total)
                let length = (inner != nil && index % 2 == 1) ? inner! : radius
                return CGPoint(x: center.x + cos(angle) * length * unit, y: center.y + sin(angle) * length * unit)
            }
        }

        /// Rounds corners by running each edge through its midpoint.
        func rounded(_ points: [CGPoint]) -> Path {
            var path = Path()
            func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
            path.move(to: middle(points[points.count - 1], points[0]))
            for index in points.indices {
                let next = points[(index + 1) % points.count]
                path.addArc(tangent1End: points[index], tangent2End: middle(points[index], next), radius: unit * 0.12)
            }
            path.closeSubpath()
            return path
        }

        func lobes(_ count: Int, distance: CGFloat, radius: CGFloat) -> Path {
            var path = Path()
            path.addEllipse(in: CGRect(x: center.x - distance * unit, y: center.y - distance * unit,
                                       width: distance * 2 * unit, height: distance * 2 * unit))
            for point in polygon(count, radius: distance) {
                path.addEllipse(in: CGRect(x: point.x - radius * unit, y: point.y - radius * unit,
                                           width: radius * 2 * unit, height: radius * 2 * unit))
            }
            return path
        }

        switch kind {
        case .circle:
            return Path(ellipseIn: rect.insetBy(dx: unit * 0.04, dy: unit * 0.04))
        case .pebble:
            return Path(ellipseIn: rect.insetBy(dx: unit * 0.02, dy: unit * 0.14))
                .applying(rotationTransform(-0.2, around: center))
        case .squircle:
            return Path(roundedRect: rect.insetBy(dx: unit * 0.1, dy: unit * 0.1), cornerRadius: unit * 0.24, style: .continuous)
                .applying(rotationTransform(0.14, around: center))
        case .diamond:
            return rounded(polygon(4, radius: 0.52))
        case .clover:
            return lobes(4, distance: 0.22, radius: 0.24)
        case .heart:
            var path = Path()
            path.move(to: CGPoint(x: center.x, y: rect.maxY - unit * 0.06))
            path.addCurve(to: CGPoint(x: center.x, y: rect.minY + unit * 0.24),
                          control1: CGPoint(x: rect.minX - unit * 0.1, y: rect.midY + unit * 0.06),
                          control2: CGPoint(x: rect.minX + unit * 0.24, y: rect.minY - unit * 0.1))
            path.addCurve(to: CGPoint(x: center.x, y: rect.maxY - unit * 0.06),
                          control1: CGPoint(x: rect.maxX - unit * 0.24, y: rect.minY - unit * 0.1),
                          control2: CGPoint(x: rect.maxX + unit * 0.1, y: rect.midY + unit * 0.06))
            return path
        case .flower:
            return lobes(6, distance: 0.26, radius: 0.2)
        case .drop:
            var path = Path()
            path.move(to: CGPoint(x: center.x, y: rect.minY + unit * 0.02))
            path.addCurve(to: CGPoint(x: center.x, y: rect.maxY - unit * 0.03),
                          control1: CGPoint(x: rect.maxX + unit * 0.1, y: rect.midY - unit * 0.04),
                          control2: CGPoint(x: rect.maxX - unit * 0.04, y: rect.maxY - unit * 0.03))
            path.addCurve(to: CGPoint(x: center.x, y: rect.minY + unit * 0.02),
                          control1: CGPoint(x: rect.minX + unit * 0.04, y: rect.maxY - unit * 0.03),
                          control2: CGPoint(x: rect.minX - unit * 0.1, y: rect.midY - unit * 0.04))
            return path
        case .capsule:
            return Path(roundedRect: rect.insetBy(dx: 0, dy: unit * 0.2), cornerRadius: unit * 0.3, style: .continuous)
                .applying(rotationTransform(-0.14, around: center))
        case .triangle:
            return rounded(polygon(3, radius: 0.58, rotation: -.pi / 2 + 0.3))
        case .shield:
            return rounded([CGPoint(x: rect.minX + unit * 0.1, y: rect.minY + unit * 0.08),
                            CGPoint(x: rect.maxX - unit * 0.1, y: rect.minY + unit * 0.08),
                            CGPoint(x: rect.maxX - unit * 0.1, y: rect.midY + unit * 0.1),
                            CGPoint(x: center.x, y: rect.maxY),
                            CGPoint(x: rect.minX + unit * 0.1, y: rect.midY + unit * 0.1)])
        case .star:
            return rounded(polygon(5, radius: 0.62, inner: 0.34))
        case .hexagon:
            return rounded(polygon(6, radius: 0.54, rotation: 0.26))
        }
    }

    private func rotationTransform(_ angle: CGFloat, around point: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: point.x, y: point.y).rotated(by: angle).translatedBy(x: -point.x, y: -point.y)
    }
}

/// Three feathers: Hermes's winged-sandal mark, in place of a face.
struct WingMark: View {
    let size: CGFloat
    var body: some View {
        VStack(alignment: .trailing, spacing: size * 0.075) {
            ForEach([0.46, 0.34, 0.22], id: \.self) { width in
                Capsule().frame(width: size * width, height: size * 0.085)
            }
        }
        .rotationEffect(.degrees(-16))
    }
}

struct BotAvatar: View {
    let shape: AvatarShape
    let color: BotColor
    var size: CGFloat = 52

    var body: some View {
        ZStack {
            AvatarOutline(kind: shape).fill(color.value)
            WingMark(size: size).foregroundStyle(Theme.background)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A bot's real Hermes face when one exists, otherwise its in-app shape.
/// What sits behind every bot's face: nothing, a circle, or a square with rounded corners. Settings → Appearance.
enum FaceFrame: String, CaseIterable {
    case none, round, square

    static let key = "faceFrame"

    var title: String {
        switch self {
        case .none: "None"
        case .round: "Round"
        case .square: "Square"
        }
    }
}

struct BotFace: View {
    let bot: Bot
    var size: CGFloat = 52
    @State private var avatars = AvatarStore.shared
    @AppStorage(FaceFrame.key) private var frame = FaceFrame.none

    /// Still soft at the corners, like an app icon.
    private var square: RoundedRectangle { RoundedRectangle(cornerRadius: size * 0.26, style: .continuous) }

    var body: some View {
        if let photo {
            // A photo fills the whole tile, cropped as it was chosen, so Round and Square show the same framing.
            switch frame {
            case .none: photoTile(photo, in: square, edge: false)
            case .round: photoTile(photo, in: Circle(), edge: true)
            case .square: photoTile(photo, in: square, edge: true)
            }
        } else {
            switch frame {
            case .none: face(size: size)
            case .round: framed(Circle())
            case .square: framed(square)
            }
        }
    }

    /// The bot's own photo, when it has one instead of a drawn face.
    private var photo: UIImage? {
        guard bot.usesBotChat, avatars.isPhoto(bot.profile) else { return nil }
        return avatars.image(for: bot.profile)
    }

    private func photoTile<S: InsettableShape>(_ image: UIImage, in shape: S, edge: Bool) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay { if edge { shape.strokeBorder(Theme.primary.opacity(0.15), lineWidth: max(1, size / 40)) } }
            .accessibilityHidden(true)
    }

    /// The face a little smaller, on a tile of its own color with a fine edge.
    private func framed<S: InsettableShape>(_ shape: S) -> some View {
        let accent = avatars.accent(for: bot).fill
        return face(size: size * 0.72)
            .frame(width: size, height: size)
            .background(accent.opacity(0.16), in: shape)
            .overlay(shape.strokeBorder(accent.opacity(0.4), lineWidth: max(1, size / 40)))
    }

    @ViewBuilder
    private func face(size: CGFloat) -> some View {
        if bot.usesBotChat, let image = avatars.image(for: bot.profile) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            BotAvatar(shape: bot.shape, color: bot.color, size: size)
        }
    }
}
