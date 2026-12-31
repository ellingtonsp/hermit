import SwiftUI

/// What's waiting on you in this chat, just above the composer, wherever the card is in the conversation.
/// Choices answer right here. Drafts need their full card, so Review jumps to it.
struct DecisionTray: View {
    let cards: [ChatLine]
    let chat: ChatModel
    let jump: (String) -> Void
    @State private var index = 0
    @State private var collapsed = false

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
                        .accessibilityHidden(true)
                    Button { jump(current.id) } label: {
                        Text(card.title ?? card.app ?? "Waiting on you")
                            .font(.system(size: scaled(15), weight: .semibold))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    if cards.count > 1 {
                        Button {
                            Haptics.step()
                            withAnimation(.snappy) { index = (index + 1) % cards.count }
                        } label: {
                            Text("\(min(index, cards.count - 1) + 1) of \(cards.count)")
                                .font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .frame(minWidth: 44, minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Next waiting card")
                    }
                    Button {
                        Haptics.step()
                        withAnimation(.snappy) { collapsed.toggle() }
                    } label: {
                        Image(systemName: "chevron.down")
                            .rotationEffect(.degrees(collapsed ? 180 : 0))
                            .font(.system(size: scaled(14), weight: .semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(collapsed ? "Expand choices" : "Collapse choices")
                    RequestDismissButton { why in
                        withAnimation(.snappy) { chat.close(card: current.id, dismissed: true, why: why) }
                    }
                }
                if !collapsed {
                    if card.isMailDraft || card.message != nil {
                        DecisionChoiceButton(title: "Review", primary: true) { jump(current.id) }
                    } else {
                        CardChoices(title: card.title ?? "Waiting on you", actions: (card.actions ?? []).filter { $0.message != nil },
                                    primary: card.primaryAction) { action in
                            chat.perform(action, onCard: current.id)
                        }
                    }
                }
            }
            .onChange(of: current.id) { collapsed = false }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .disabled(chat.isRunning)
            .opacity(chat.isRunning ? 0.6 : 1)
        }
    }

}
