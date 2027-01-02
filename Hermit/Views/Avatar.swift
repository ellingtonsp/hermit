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
