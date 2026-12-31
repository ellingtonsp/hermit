import SwiftUI

/// Everything waiting on you, from every bot, in one place. A choice is answered right here, and the bot
/// carries on in its own chat. Tapping a card opens that chat at the card, for the full story.
struct WaitingView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.inColumn) private var inColumn
    /// Opens a bot's chat, at a card when there is one.
    let open: (Bot, String?) -> Void
    /// Something was waiting while this was open, so an empty page means you cleared it.
    @State private var hadSome = false

    private var waiting: [(bot: Bot, needs: [InboxState.Need])] {
        store.entries().compactMap { entry in
            guard case .bot(let bot) = entry.item, !entry.needs.isEmpty else { return nil }
            return (bot, entry.needs)
        }
    }

    /// Cards put off until their day, soonest first, from every bot that isn't hidden from the inbox.
    private var upcoming: [UpcomingCard] {
        store.sortedBots.flatMap { bot in
            (bot.sessionId.flatMap { store.inbox[$0]?.upcoming } ?? []).map { UpcomingCard(bot: bot, need: $0) }
        }
        .sorted { ($0.need.due ?? "", $0.need.title) < ($1.need.due ?? "", $1.need.title) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    if !inColumn { GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() } }
                    PlaceTitle(title: "Waiting on You")
                }
                if waiting.isEmpty {
                    Group {
                        if Whimsy.isOn {
                            CaughtUpHermit(lines: [hadSome ? "That's everything" : "Nothing is waiting on you"], size: 64, cheers: hadSome)
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "checkmark.circle").font(.system(size: scaled(34))).foregroundStyle(Theme.tertiary)
                                Text("Nothing is waiting on you").foregroundStyle(Theme.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, upcoming.isEmpty ? 80 : 30)
                    .padding(.bottom, upcoming.isEmpty ? 0 : 20)
                }
                ForEach(waiting, id: \.bot.id) { item in
                    WaitingSection(bot: item.bot, needs: item.needs, chat: store.chat(for: item.bot), open: open)
                }
                if let problem = store.moveProblem {
                    Text("That card didn't move. \(problem)").font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                }
                if !upcoming.isEmpty { UpcomingSection(cards: upcoming, open: open) }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(inColumn ? Theme.background : Theme.surface)
        .presentationCornerRadius(40)
        .onChange(of: waiting.isEmpty, initial: true) { _, empty in if !empty { hadSome = true } }
    }
}

private struct UpcomingCard: Identifiable {
    let bot: Bot
    let need: InboxState.Need
    var id: String { "\(bot.id)/\(need.card ?? need.title)" }
}

/// Cards that wait for their day: a line each, out of the way of what needs you now.
private struct UpcomingSection: View {
    let cards: [UpcomingCard]
    let open: (Bot, String?) -> Void
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Upcoming").font(.system(size: scaled(16), weight: .semibold))
                Text("Each one moves up on the morning of its day").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(cards) { card in
                    if card.id != cards.first?.id { Divider().overlay(Theme.hairline).padding(.leading, 52) }
                    row(card)
                }
            }
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func row(_ card: UpcomingCard) -> some View {
        HStack(spacing: 4) {
            Button { open(card.bot, card.need.card) } label: {
                HStack(spacing: 10) {
                    BotFace(bot: card.bot, size: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.need.title.isEmpty ? "A card" : card.need.title)
                            .font(.system(size: scaled(15), weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                        Text([card.need.due.map { CardDay.name($0) }, card.bot.name].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the chat at this card")
            if let id = card.need.card, let session = card.bot.sessionId {
                MoveCardButton(upcoming: card.need.due) { store.moveCard(id, session: session, profile: card.bot.profile, to: $0) }
            }
        }
        .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 8)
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
                    WaitingCard(id: line.id, card: card, due: needs.first { $0.card == line.id }?.due, chat: chat) { open(bot, line.id) }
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
                        RequestDismissButton { why in
                            withAnimation(.snappy) { chat.close(card: card, dismissed: true, why: why) }
                        }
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
    var due: String?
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
                        if let due { CardDayLabel(text: CardDay.due(due), late: CardDay.isPast(due)) }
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
                if let session = chat.bot.sessionId {
                    MoveCardButton { store.moveCard(id, session: session, profile: chat.bot.profile, to: $0) }
                        .padding(.trailing, -12)
                }
                RequestDismissButton { why in
                    withAnimation(.snappy) { chat.close(card: id, dismissed: true, why: why) }
                }
            }
            if let changes = chat.cardHistory[id]?.changes { CardChangesView(changes: changes) }
            // Drafts still open in full for review before anything is sent.
            if card.isMailDraft || card.message != nil {
                DecisionChoiceButton(title: "Review", primary: true, action: openInChat)
            } else {
                CardChoices(title: card.title ?? "Waiting on you", actions: (card.actions ?? []).filter { $0.message != nil },
                            primary: card.primaryAction, choose: { action in
                    withAnimation(.snappy) { chat.perform(action, onCard: id) }
                }, alternative: {
                    store.pendingQuote = PendingAsk(profile: chat.bot.profile, text: card.title ?? card.app ?? "This card")
                    openInChat()
                })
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

}
