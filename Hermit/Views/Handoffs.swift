import SwiftUI

/// A teammate's face at any size, for bots paired or not.
struct TeammateFace: View {
    let handle: String
    var size: CGFloat = 18
    @State private var avatars = AvatarStore.shared

    var body: some View {
        if let image = avatars.image(for: AppStore.profile(handle: handle)) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Circle().fill(Theme.fill).frame(width: size, height: size)
        }
    }
}

/// One quiet line for a bot-to-bot exchange. Tap to read what was said.
struct HandoffRow: View {
    let handoff: BotHandoff
    @Environment(AppStore.self) private var store
    @State private var expanded = false

    private var name: String { store.displayName(handle: handoff.handle) }

    private var label: String {
        if handoff.count > 1 { return "\(handoff.count) messages with" }
        return handoff.incoming ? "Heard from" : "Handed off to"
    }

    var body: some View {
        VStack(spacing: 6) {
            Button {
                Haptics.step()
                withAnimation(.snappy(duration: 0.22)) { expanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Text(label)
                    TeammateFace(handle: handoff.handle, size: 17)
                    Text(name)
                }
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.tertiary)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded, !handoff.text.isEmpty {
                Text(handoff.text)
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 28)
                    .multilineTextAlignment(.center)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// While a teammate works: both faces, a dot traveling between them, and a few small words.
struct TeammateActivity: View {
    let bot: Bot
    let handle: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            BotFace(bot: bot, size: 22)
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                let progress = time.truncatingRemainder(dividingBy: 1.4) / 1.4
                let hop = sin(progress * .pi)
                Canvas { canvas, size in
                    let x = size.width * progress
                    let y = size.height / 2 - hop * 5
                    canvas.fill(Path(ellipseIn: CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)),
                                with: .color(bot.color.value.opacity(0.9)))
                }
                .frame(width: 30, height: 18)
            }
            TeammateFace(handle: handle, size: 22)
            Text(text)
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
        .padding(.leading, 6)
        .transition(.opacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Overlapping faces for a group row.
struct GroupFaces: View {
    let members: [String]
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            ForEach(Array(members.prefix(3).enumerated()), id: \.offset) { index, member in
                TeammateFace(handle: member, size: size)
                    .offset(x: CGFloat(index) * 13 - 13, y: index == 1 ? -8 : 7)
            }
        }
        .frame(width: 52, height: 52)
    }
}

