import SwiftUI

/// Everything waiting on you, from every bot, in one place. A choice is answered right here, and the bot
/// carries on in its own chat. Tapping a card opens that chat at the card, for the full story.
struct WaitingView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.inColumn) private var inColumn
    /// Opens a bot's chat, at a card when there is one.
    let open: (Bot, String?) -> Void

    private var waiting: [(bot: Bot, needs: [InboxState.Need])] {
        store.entries().compactMap { entry in
            guard case .bot(let bot) = entry.item, !entry.needs.isEmpty else { return nil }
            return (bot, entry.needs)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    if !inColumn { GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() } }
                    PlaceTitle(title: "Waiting on You")
                }
                if waiting.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle").font(.system(size: scaled(34))).foregroundStyle(Theme.tertiary)
                        Text("Nothing is waiting on you").foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                }
                ForEach(waiting, id: \.bot.id) { item in
                    WaitingSection(bot: item.bot, needs: item.needs, chat: store.chat(for: item.bot), open: open)
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(inColumn ? Theme.background : Theme.surface)
        .presentationCornerRadius(40)
    }
}

/// One bot's waiting cards. The inbox says which cards wait, and the chat has what they say, so the chat
/// is loaded here if it hasn't been opened yet.
private struct WaitingSection: View {
    let bot: Bot
    let needs: [InboxState.Need]
    let chat: ChatModel
    let open: (Bot, String?) -> Void

    var body: some View {
        let cards = chat.waitingCards
        let shown = Set(cards.map(\.id))
        // An approval has no card, and a card the chat hasn't loaded yet shows as its title alone.
        let plain = needs.filter { need in need.card.map { !shown.contains($0) } ?? true }
        VStack(alignment: .leading, spacing: 10) {
            Button { open(bot, nil) } label: {
                HStack(spacing: 10) {
                    BotFace(bot: bot, size: 28)
                    Text(bot.name).font(.system(size: scaled(16), weight: .semibold))
                    Image(systemName: "chevron.right").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(bot.name)")
            ForEach(cards) { line in
                if case .card(let card) = line.kind {
                    WaitingCard(id: line.id, card: card, chat: chat) { open(bot, line.id) }
                }
            }
            ForEach(plain, id: \.self) { need in
                HStack(spacing: 4) {
                    Button { open(bot, need.card) } label: {
                        HStack {
                            Text(need.label).font(.system(size: scaled(15))).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text("Open").font(.system(size: scaled(15), weight: .semibold))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    // A card the chat can't show here, because it's far back or was already answered on this
                    // device, can still be cleared. An approval has to be answered in its chat.
                    if let card = need.card {
                        Button {
                            Haptics.tap()
                            withAnimation(.snappy) { chat.close(card: card, dismissed: true) }
                        } label: {
                            Image(systemName: "xmark").font(.system(size: scaled(12), weight: .bold)).foregroundStyle(Theme.tertiary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                                .padding(-7)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss")
                    }
                }
                .padding(14)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .task {
            await chat.load()
            // Answered or dismissed on this device while the Mac wasn't listening: tell it again.
            for card in needs.compactMap(\.card) where chat.answeredCards[card] != nil {
                chat.close(card: card, dismissed: chat.answeredCards[card] == "Not needed")
            }
        }
    }
}

private struct WaitingCard: View {
    let id: String
    let card: RichCard
    let chat: ChatModel
    let openInChat: () -> Void
    @Environment(AppStore.self) private var store

    private var detail: String? {
        [card.subtitle, card.body].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Button(action: openInChat) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.title ?? card.app ?? "Waiting on you").font(.system(size: scaled(16), weight: .semibold))
                        if let detail {
                            Text(detail).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(4)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the chat at this card")
                Button {
                    Haptics.tap()
                    withAnimation(.snappy) { chat.close(card: id, dismissed: true) }
                } label: {
                    // Drawn at 26 points, and tappable over 44 without moving anything.
                    Image(systemName: "xmark").font(.system(size: scaled(12), weight: .bold)).foregroundStyle(Theme.tertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .padding(-9)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // A draft needs its full card to check before it goes, so it's reviewed in the chat.
                    if card.isMailDraft || card.message != nil {
                        choice("Review", primary: true, action: openInChat)
                    } else {
                        ForEach((card.actions ?? []).filter { $0.message != nil }, id: \.self) { action in
                            choice(action.label, primary: action == card.primaryAction || action.style == "option") {
                                withAnimation(.snappy) { chat.perform(action, onCard: id) }
                            }
                        }
                        // None of them: its chat opens with the card quoted, to say what you'd rather.
                        choice("Something else", primary: false) {
                            store.pendingQuote = PendingAsk(profile: chat.bot.profile, text: card.title ?? card.app ?? "This card")
                            openInChat()
                        }
                    }
                }
            }
            if chat.isRunning {
                // Taps don't wait: a choice reaches the bot when its turn ends, and work goes to a helper.
                Text("\(chat.bot.name) is working. Your answer goes in as soon as it can.")
                    .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(14)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
