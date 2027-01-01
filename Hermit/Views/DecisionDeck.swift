import SwiftUI

/// A card waiting on the owner, wherever it lives: which bot, chat and message, and the project it's about.
struct DeckCard: Hashable, Identifiable {
    let profile: String
    let session: String?
    let message: String
    let title: String
    var project: String?
    /// The whole card, from the Mac, for a card in a chat the app hasn't loaded.
    var card: RichCard? = nil

    var id: String { "\(profile)/\(session ?? "")/\(message)" }
    static func == (a: DeckCard, b: DeckCard) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The cards waiting on you in a project or an area, full size, one at a time, swiped sideways. Each is the
/// real card: its draft can be edited and sent, its choices answered, right here, as in the chat. An answered
/// card leaves and the next slides in. A card from a chat that isn't loaded shows its title, to open there.
struct DecisionDeck: View {
    let title: String
    var tint: Color = Theme.secondary
    let cards: [DeckCard]
    /// Opens a card's chat at that card.
    let open: (DeckCard) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var shown: String?
    /// Cards answered from here through the Mac, with what was chosen.
    @State private var handled: [String: String] = [:]
    @State private var problem: String?
    /// Each page's height, so the deck is as tall as the card showing, not the tallest of them.
    @State private var heights: [String: CGFloat] = [:]
    @State private var tray = DeckTray.shared

    private func bot(_ card: DeckCard) -> Bot? { store.bots.first { $0.profile == card.profile } }

    /// Still waiting: not answered on this device since the page loaded. One whose run didn't work comes back,
    /// to try again.
    private var live: [DeckCard] {
        cards.filter { card in
            guard let bot = bot(card) else { return false }
            let failed = tray.items.first { $0.id == card.id }?.job?.isFailed == true
            guard handled[card.id] == nil || failed else { return false }
            return store.chat(for: bot).answeredCards[card.message] == nil || failed
        }
    }

    /// The card showing: the one scrolled to while it's still here, else the first. A card that left kept its
    /// height for the deck, and cut off the one after it.
    private func current(_ live: [DeckCard]) -> String? {
        live.contains { $0.id == shown } ? shown : live.first?.id
    }

    var body: some View {
        let live = live
        if !live.isEmpty || !tray.recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionLabel(text: title, tint: tint, symbol: "hand.tap", help: Help.deck).padding(.leading, -6)
                    Spacer()
                    if live.count > 1 {
                        let index = (live.firstIndex { $0.id == current(live) } ?? 0) + 1
                        Text("\(index) of \(live.count)").font(.system(size: scaled(13), weight: .medium))
                            .monospacedDigit().foregroundStyle(Theme.tertiary)
                            .contentTransition(.numericText())
                    }
                }
                .padding(.horizontal, 6)
                // On its own line, since beside the title it was cut off after a few words.
                if let problem {
                    Text(problem).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
                }
                if live.count > 1 {
                    // Where you are in the stack, as dots, a few at most.
                    HStack(spacing: 5) {
                        ForEach(live.prefix(9)) { card in
                            Capsule().fill(card.id == current(live) ? tint : Theme.fill)
                                .frame(width: card.id == current(live) ? 16 : 6, height: 6)
                        }
                    }
                    .padding(.leading, 6)
                    .animation(.snappy, value: shown)
                    .accessibilityHidden(true)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    // Not lazy: every page is measured, so the deck grows when one does (a mail preview arriving).
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(live) { card in
                            page(card)
                                .environment(\.cardInset, 0)
                                .fixedSize(horizontal: false, vertical: true)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[card.id] = $0 }
                                .containerRelativeFrame(.horizontal)
                                .id(card.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $shown)
                .animation(.snappy, value: shown)
                .scrollClipDisabled()
                // As tall as its tallest page, then cut to the one showing, from the top: a scroll view given a
                // smaller height centred its pages, and they drew up over the header.
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: current(live).flatMap { heights[$0] }, alignment: .top)
                .clipShape(SideOpen())
                .contentShape(SideOpen())
                // What you started from here, running or done, and what's left for you: under the cards, so
                // they stay put as you go through them.
                if !tray.recent.isEmpty { trayView.padding(.top, 4) }
            }
            .animation(.snappy, value: live.map(\.id))
            #if DEBUG
            // HERMES_TRAY=1 fills the tray with one run in each state, to look at without tapping real cards.
            .onAppear {
                guard ProcessInfo.processInfo.environment["HERMES_TRAY"] == "1", tray.items.isEmpty, cards.count >= 4 else { return }
                tray.add(cards[3], label: "Not needed", job: SoloJob(id: "d4", card: cards[3].message, label: "Not needed", status: "done", result: "Stopped reporting it"))
                tray.add(cards[2], label: "Draft reply", job: SoloJob(id: "d3", card: cards[2].message, label: "Draft reply", status: "done", needs_you: "Pick a time for the call"))
                tray.add(cards[1], label: "Send", note: "Sent")
                tray.add(cards[0], label: "Add", job: SoloJob(id: "d1", card: cards[0].message, label: "Add", status: "working"))
            }
            #endif
            .task(id: Set(cards.map(\.profile))) {
                // Each bot's chat holds what its cards say; load the ones not opened yet.
                for profile in Set(cards.map(\.profile)) {
                    if let bot = store.bots.first(where: { $0.profile == profile }) { await store.chat(for: bot).load() }
                }
            }
        }
    }

    private func page(_ card: DeckCard) -> some View {
        pageContent(card)
            // Something else, or Chat about this, on a card here: its chat opens with the card quoted.
            .environment(\.replyToMessage, ReplyAction { quote in
                if let bot = bot(card) { store.pendingQuote = PendingAsk(profile: bot.profile, text: quote) }
                open(card)
            })
    }

    @ViewBuilder private func pageContent(_ card: DeckCard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let bot = bot(card) { BotFace(bot: bot, size: 20).clipShape(Circle()) }
                Text([card.project, bot(card)?.name].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary).lineLimit(1)
                Spacer()
                Button { open(card) } label: {
                    HStack(spacing: 3) {
                        Text("In \(bot(card)?.name ?? "chat")")
                        Image(systemName: "chevron.right").font(.system(size: scaled(9), weight: .bold))
                    }
                    .font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(tint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open in \(bot(card)?.name ?? "its chat")")
                MoveCardButton { day in put(off: card, until: day) }.padding(.trailing, -12)
                // Any card can go: not relevant, nothing to do.
                RequestDismissButton { why in dismiss(card, why: why) }
            }
            if let bot = bot(card), let shown = fullCard(card, in: store.chat(for: bot)) ?? card.card, MailNote.about(shown) != nil {
                // A notice that someone wrote: the email itself, and the reply ready to send.
                let chat = store.chat(for: bot)
                MailNoticeView(notice: shown, tint: tint, chat: chat, cardID: card.message, session: card.session,
                               onSent: { tray.add(card, label: "Send", note: "Sent") }, asksHere: fullCard(card, in: chat) != nil) { action in
                    if fullCard(card, in: chat) != nil {
                        inChat(action, final: nil, on: card, chat: chat)
                    } else {
                        act(action, final: nil, on: card, bot: bot)
                    }
                }
            } else if let bot = bot(card), let chat = Optional(store.chat(for: bot)), let full = fullCard(card, in: chat) {
                RichCardView(card: chat.editedCards[card.message] ?? full,
                             answered: chat.answeredCards[card.message],
                             perform: { action, final in inChat(action, final: final, on: card, chat: chat) },
                             mail: chat, mailCard: card.message,
                             solo: chat.soloJobs[card.message], soloTaken: chat.soloTaken.contains(card.message),
                             onSoloTake: { talk in chat.takeSolo(onCard: card.message, talk: talk) }, onPage: true)
            } else if let bot = bot(card), let full = card.card {
                // A card from another of the bot's chats, such as a routine's: its buttons run through the Mac,
                // for that chat, and the bot hears how it went there.
                RichCardView(card: full, answered: tray.items.first { $0.id == card.id }?.job?.isFailed == true ? nil : handled[card.id],
                             perform: { action, final in act(action, final: final, on: card, bot: bot) },
                             mail: store.chat(for: bot), mailCard: card.message, mailSession: card.session, asksHere: false, onPage: true)
            } else {
                // Its chat isn't the one loaded here, so the card is a tap away.
                Button { open(card) } label: {
                    HStack {
                        Text(card.title).font(.system(size: scaled(16))).lineLimit(3).multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Text("Open").font(.system(size: scaled(15), weight: .semibold))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func act(_ action: RichCard.Action, final: RichCard?, on card: DeckCard, bot: Bot) {
        if action.message == nil, action.call == nil, let link = action.url.flatMap(URL.init(string:)) {
            openURL(link)
            return
        }
        // Through the card's own bot, which is the one that can find it.
        guard let api = store.api(for: card.profile), let session = card.session, action.message != nil, action.call == nil else {
            open(card)
            return
        }
        Haptics.tap()
        let inputs = (action.inputs ?? [:]).mapValues(\.summary)
        Task {
            do {
                if let job = try await api.startSolo(session: session, card: card.message, label: action.label, inputs: inputs,
                                                     helper: true) {
                    withAnimation(.snappy) { handled[card.id] = action.label }
                    tray.add(card, label: action.label, job: job)
                    tray.watch(store)
                    problem = nil
                } else {
                    // This one has to be answered in its chat.
                    open(card)
                }
            } catch {
                problem = AppStore.friendly(error)
            }
        }
    }

    /// Not relevant: it stops waiting everywhere, and its own chat shows it as not needed.
    private func dismiss(_ card: DeckCard, why: String?) {
        guard let bot = bot(card) else { return }
        Haptics.tap()
        withAnimation(.snappy) {
            handled[card.id] = "Not needed"
            store.chat(for: bot).close(card: card.message, dismissed: true, session: card.session, why: why)
        }
        tray.add(card, label: "Dismissed", note: "Not needed")
    }

    /// Not yet: it waits under Upcoming until that morning.
    private func put(off card: DeckCard, until day: String?) {
        guard let day, let session = card.session ?? bot(card)?.sessionId else { return }
        handled[card.id] = "Moved"
        tray.add(card, label: "Moved", note: "Upcoming, \(CardDay.name(day))")
        let saving = store.moveCard(card.message, session: session, profile: card.profile, to: day)
        Task {
            if await saving?.value == true {
                problem = nil
                return
            }
            // The Mac didn't save it, so the card comes back.
            withAnimation(.snappy) {
                handled[card.id] = nil
                tray.remove(card)
            }
            problem = "Not moved. " + (store.moveProblem ?? "Connect to your \(Host.name) first.")
        }
    }

    /// A card in a loaded chat: answered there as in the chat itself, which runs it apart or queues it when the
    /// bot is busy, and noted in the tray so you can see where it went.
    private func inChat(_ action: RichCard.Action, final: RichCard?, on card: DeckCard, chat: ChatModel) {
        if action.message == nil, action.call == nil, action.url != nil {
            chat.perform(action, onCard: card.message, final: final)
            return
        }
        let busy = chat.isRunning
        withAnimation(.snappy) { chat.perform(action, onCard: card.message, final: final) }
        if chat.soloJobs[card.message] != nil {
            tray.add(card, label: action.label, inChat: true)
        } else if chat.answeredCards[card.message] != nil {
            tray.add(card, label: action.label, note: busy ? "Queued in \(chat.bot.name)" : "Sent to \(chat.bot.name)")
        }
    }

    // MARK: Tray

    private var trayView: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Started here").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                HelpButton(topic: Help.tray).padding(.vertical, -6)
                Spacer()
                if tray.recent.allSatisfy({ status($0).settled }) {
                    Button("Clear") { withAnimation(.snappy) { tray.clear() } }
                        .font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                }
            }
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 2)
            ForEach(tray.recent) { item in
                Divider().overlay(Theme.hairline).padding(.leading, 40)
                trayRow(item)
            }
        }
        .padding(.vertical, 4)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
    }

    private struct Shown {
        let symbol: String
        let color: Color
        let words: String
        var spinning = false
        var settled = true
        var finish = false
    }

    private func status(_ item: DeckTray.Item) -> Shown {
        let job = item.inChat ? bot(item.card).map { store.chat(for: $0).soloJobs[item.card.message] } ?? item.job : item.job
        let where_ = bot(item.card)?.name ?? "its chat"
        if let note = item.note { return Shown(symbol: "checkmark.circle.fill", color: .green, words: note) }
        guard let job else { return Shown(symbol: "clock", color: Theme.tertiary, words: "Starting in \(where_)", spinning: true, settled: false) }
        if job.status == "queued" { return Shown(symbol: "clock", color: Theme.tertiary, words: "Waiting its turn in \(where_)", spinning: true, settled: false) }
        if job.isRunning { return Shown(symbol: "gearshape", color: tint, words: "Working in \(where_)", spinning: true, settled: false) }
        if job.isFailed { return Shown(symbol: "xmark.circle.fill", color: .red, words: "Didn't work: \(job.problem ?? "it stopped")", finish: true) }
        if let needs = job.needsYou { return Shown(symbol: "exclamationmark.circle.fill", color: .orange, words: "Needs you: \(needs)", finish: true) }
        return Shown(symbol: "checkmark.circle.fill", color: .green, words: job.result ?? "Done")
    }

    private func trayRow(_ item: DeckTray.Item) -> some View {
        let shown = status(item)
        return Button {
            Haptics.tap()
            if !shown.finish, let link = item.job?.openURL { openURL(link) } else { open(item.card) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Group {
                    if shown.spinning { ProgressView().controlSize(.small) } else {
                        Image(systemName: shown.symbol).font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(shown.color)
                    }
                }
                .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(item.label) · \(item.card.title)").font(.system(size: scaled(14), weight: .medium)).lineLimit(1)
                    Text(shown.words).font(.system(size: scaled(13)))
                        .foregroundStyle(shown.finish ? shown.color : Theme.secondary).lineLimit(2)
                }
                Spacer(minLength: 6)
                if shown.finish {
                    Text("Finish").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(tint)
                }
                Image(systemName: "chevron.right").font(.system(size: scaled(10), weight: .bold)).foregroundStyle(Theme.tertiary)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.label) on \(item.card.title): \(shown.words)")
    }

    private func fullCard(_ card: DeckCard, in chat: ChatModel) -> RichCard? {
        // A card whose row a compacted chat hid, or that's far back, comes whole from the Mac.
        chat.card(withID: card.message)
    }
}

/// Clips above and below only, so the next card still peeks in at the side.
private struct SideOpen: Shape {
    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: -1000, dy: 0)) }
}

/// What you started from project and area pages: each tap, where it's running and how it ended, shared by every
/// deck, so moving between pages doesn't lose it. A helper that ends needing you also sends a notification.
@MainActor @Observable final class DeckTray {
    static let shared = DeckTray()

    struct Item: Identifiable {
        let id: String
        let card: DeckCard
        let label: String
        var job: SoloJob?
        /// Followed through its chat's own runs, for a card in a loaded chat.
        var inChat = false
        /// Settled with no run to follow: "Sent", or queued in the chat.
        var note: String?
        let started: Date
    }

    private(set) var items: [Item] = []
    private var watching = false

    /// The last two hours of it, newest first, a few at most.
    var recent: [Item] { Array(items.filter { $0.started.timeIntervalSinceNow > -7200 }.prefix(6)) }

    func add(_ card: DeckCard, label: String, job: SoloJob? = nil, inChat: Bool = false, note: String? = nil) {
        items.removeAll { $0.id == card.id }
        items.insert(Item(id: card.id, card: card, label: label, job: job, inChat: inChat, note: note, started: .now), at: 0)
    }

    func remove(_ card: DeckCard) { items.removeAll { $0.id == card.id } }

    func clear() { items.removeAll() }

    /// Follows helper runs started from a deck until none is left working.
    func watch(_ store: AppStore) {
        guard !watching else { return }
        watching = true
        Task {
            defer { watching = false }
            for _ in 0..<400 {
                try? await Task.sleep(for: .seconds(2))
                let running = items.filter { !$0.inChat && $0.job?.isRunning == true }
                if running.isEmpty { return }
                for key in Set(running.compactMap { item in item.card.session.map { "\(item.card.profile)|\($0)" } }) {
                    let parts = key.split(separator: "|", maxSplits: 1).map(String.init)
                    guard let api = store.api(for: parts[0]), let jobs = try? await api.soloJobs(session: parts[1]) else { continue }
                    for job in jobs {
                        if let index = items.firstIndex(where: { $0.job?.id == job.id }) { items[index].job = job }
                    }
                }
            }
        }
    }
}
