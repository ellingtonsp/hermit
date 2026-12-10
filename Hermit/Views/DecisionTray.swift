import SwiftUI

/// What's waiting on you in this chat, just above the composer, wherever the card is in the conversation.
/// Choices answer right here. Drafts need their full card, so Review jumps to it.
struct DecisionTray: View {
    let cards: [ChatLine]
    let chat: ChatModel
    let jump: (String) -> Void
    @State private var index = 0

    private var current: (id: String, card: RichCard)? {
        guard !cards.isEmpty else { return nil }
        let line = cards[min(index, cards.count - 1)]
        if case .card(let card) = line.kind { return (line.id, card) }
        return nil
    }

    var body: some View {
        if let current {
            let card = current.card
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.secondary)
                    Button { jump(current.id) } label: {
                        Text(card.title ?? card.app ?? "Waiting on you")
                            .font(.system(size: scaled(15), weight: .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    if cards.count > 1 {
                        Button {
                            Haptics.step()
                            withAnimation(.snappy) { index = (index + 1) % cards.count }
                        } label: {
                            Text("\(min(index, cards.count - 1) + 1) of \(cards.count)")
                                .font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Next waiting card")
                    }
                    Button {
                        Haptics.tap()
                        withAnimation(.snappy) { chat.close(card: current.id, dismissed: true) }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: scaled(12), weight: .bold)).foregroundStyle(Theme.tertiary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Not needed")
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if card.isMailDraft || card.message != nil {
                            choice("Review", primary: true) { jump(current.id) }
                        } else {
                            ForEach((card.actions ?? []).filter { $0.message != nil }, id: \.self) { action in
                                choice(action.label, primary: action == card.primaryAction || action.style == "option") {
                                    chat.perform(action, onCard: current.id)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .disabled(chat.isRunning)
            .opacity(chat.isRunning ? 0.6 : 1)
        }
    }

    private func choice(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Text(title)
                .font(.system(size: scaled(15), weight: .semibold))
                .foregroundStyle(primary ? Theme.pillText : Theme.primary)
                .padding(.horizontal, 14)
                .frame(height: scaledHeight(34))
                .background(primary ? Theme.pill : Theme.fill, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
