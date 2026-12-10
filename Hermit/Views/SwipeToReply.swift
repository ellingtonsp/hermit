import SwiftUI

extension EnvironmentValues {
    /// Set by the chat, so any message can start a reply to itself.
    @Entry var replyToMessage: ReplyAction? = nil
}

/// Always equal, so handing this down doesn't redraw every message each time the chat view updates.
/// A plain closure compares as changed every time, which caused a hitch when the scroll arrow appeared.
struct ReplyAction: Equatable {
    let perform: (String) -> Void
    func callAsFunction(_ text: String) { perform(text) }
    static func == (lhs: ReplyAction, rhs: ReplyAction) -> Bool { true }
}

extension View {
    /// Drag a message to the left to reply to it. Left, because a rightward drag goes back to the inbox.
    func swipeToReply(_ text: String) -> some View { modifier(SwipeToReply(text: text)) }
}

private struct SwipeToReply: ViewModifier {
    let text: String
    @Environment(\.replyToMessage) private var reply
    @State private var offset: CGFloat = 0
    @State private var armed = false
    @State private var tracking: Bool?

    private static let reach: CGFloat = 72
    private static let trigger: CGFloat = 52

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                Image(systemName: "arrowshape.turn.up.left.fill")
                    .font(.system(size: scaled(15), weight: .semibold))
                    .foregroundStyle(armed ? Theme.primary : Theme.secondary)
                    .frame(width: 32, height: 32)
                    .background(Theme.fill, in: Circle())
                    .scaleEffect(armed ? 1.1 : 0.75)
                    .opacity(Double(min(-offset / Self.trigger, 1)))
                    .padding(.trailing, 4)
                    .accessibilityHidden(true)
            }
            .simultaneousGesture(reply == nil ? nil : drag)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 18)
            .onChanged { value in
                // Decide once per drag, so a mostly vertical scroll never nudges the bubble.
                if tracking == nil {
                    tracking = value.translation.width < 0 && abs(value.translation.width) > abs(value.translation.height) * 1.6
                }
                guard tracking == true else { return }
                offset = max(min(value.translation.width, 0) * 0.65, -Self.reach)
                let nowArmed = -offset >= Self.trigger
                if nowArmed != armed {
                    armed = nowArmed
                    if nowArmed { Haptics.tap() }
                }
            }
            .onEnded { _ in
                if armed { reply?(text) }
                tracking = nil
                withAnimation(.spring(duration: 0.3, bounce: 0.25)) {
                    offset = 0
                    armed = false
                }
            }
    }
}

/// Above the composer while replying: what you're answering, and a way to cancel.
struct ReplyingStrip: View {
    let quote: String
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .font(.system(size: scaled(13), weight: .semibold))
                .foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 1) {
                let card = quote.hasPrefix(ChatModel.tidingQuotePrefix)
                Text(card ? "About this from Tidings" : "Replying to").font(.system(size: scaled(12), weight: .medium)).foregroundStyle(Theme.tertiary)
                Text(Self.preview(card ? String(quote.dropFirst(ChatModel.tidingQuotePrefix.count)) : quote)).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action: cancel) {
                Image(systemName: "xmark")
                    .font(.system(size: scaled(12), weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 26, height: 26)
                    .background(Theme.fill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel reply")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    /// One line of plain words: no markdown symbols or code fences.
    static func preview(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("```") }
            .joined(separator: " ")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
    }
}
