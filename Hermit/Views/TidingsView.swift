import EventKit
import EventKitUI
import SwiftUI

/// The feed: cards Tidings wrote from what it's allowed to read. A card's button asks one of your bots,
/// in its chat, so nothing happens that you can't see there.
struct TidingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.inColumn) private var inColumn
    @Environment(\.openURL) private var openURL
    /// Opens a bot's chat, after a card has asked it something.
    let open: (Bot) -> Void
    /// Opens a bot's chat with a card quoted above the composer, to talk about it.
    let chat: (Bot, String) -> Void
    let settings: () -> Void
    /// Where a tip's button goes.
    var go: (Tips.Destination) -> Void = { _ in }
    @State private var waiting = false
    @State private var tips: [Tips.Tip] = []
    /// The tip being dismissed, waiting on Don't Show Again or Remind Me Later.
    @State private var dismissing: Tips.Tip?
    @State private var note: String?
    /// Cards on their way out, hidden at once so the rest close up while the Mac is told.
    @State private var leaving: Set<String> = []
    /// Whether the first look at the Mac has finished, and whether the latest one failed. Without these an
    /// unreachable Mac read as "Nothing new".
    @State private var looked = false
    /// When the feed was last opened before this time, so what's arrived since can be set apart.
    @State private var seenBefore = UserDefaults.standard.double(forKey: "tidingsSeen")
    /// False until the feed has been on screen a moment, which is what the cards' entrance waits for.
    @State private var arrived = false
    @State private var offline = false
    @State private var outdated = false
    /// The kind chosen in the chips above the feed, or nil for all of them.
    @State private var only: String?
    /// Whether Good to know is unfolded, remembered on this device.
    @AppStorage("tidings.restOpen") private var restOpen = false
    /// The cards Clear all would dismiss, while it asks.
    @State private var clearing: [Tidings.Card] = []

    private var tidings: Tidings? { store.tidings }
    private var all: [Tidings.Card] { (tidings?.cards ?? []).filter { !leaving.contains($0.id) } }
    /// Urgent cards first, then the rest in the order they were written.
    private var cards: [Tidings.Card] {
        // A chosen kind whose last card was put away shows everything again.
        let picked = all.filter { only == nil || $0.kind == only }
        let shown = picked.isEmpty ? all : picked
        return shown.filter { $0.urgent == true } + shown.filter { $0.urgent != true }
    }
    /// What needs doing first with the rest folded. A chosen kind is already a short list, so it isn't grouped.
    private var grouped: Bool { tidings?.layout == "grouped" && only == nil }
    private var isWorking: Bool { waiting || tidings?.running == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    if !inColumn { GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() } }
                    VStack(alignment: .leading, spacing: 1) {
                        PlaceTitle(title: "Tidings")
                        if let status {
                            Text(status).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .contentTransition(.opacity)
                        }
                    }
                    if isWorking { ProgressView().transition(.opacity) }
                    Spacer()
                    GlassCircleButton(systemName: "arrow.clockwise", label: "Look again") { Task { await lookAgain() } }
                        .disabled(isWorking)
                    GlassCircleButton(systemName: "slider.horizontal.3", label: "Tidings settings", action: settings)
                }
                .padding(.bottom, 8)
                // With nothing loaded yet, the empty state says the same thing.
                if let text = note ?? (offline && tidings != nil ? "Can't reach your \(Host.name). This may be out of date." : nil) ?? tidings?.problem {
                    Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                }
                ForEach(tips) { tip in
                    TipCard(tip: tip, go: { go($0) }, close: { dismissing = tip })
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
                if all.isEmpty { empty }
                kindChips
                if grouped { groups } else { single }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await lookAgain() }
        .onAppear { arrived = true }
        .confirmationDialog(dismissing?.title ?? "", isPresented: Binding(get: { dismissing != nil }, set: { if !$0 { dismissing = nil } }),
                            titleVisibility: .visible) {
            Button("Don't Show Again") { closeTip(forGood: true) }
            Button("Remind Me Later") { closeTip(forGood: false) }
            Button("Cancel", role: .cancel) { dismissing = nil }
        } message: {
            Text("Remind Me Later brings it back in two weeks.")
        }
        .confirmationDialog("Clear \(clearing.count) cards?", isPresented: Binding(get: { !clearing.isEmpty }, set: { if !$0 { clearing = [] } }),
                            titleVisibility: .visible) {
            Button("Clear all", role: .destructive) { clear(clearing) }
            Button("Cancel", role: .cancel) { clearing = [] }
        } message: {
            Text("They won't come back.")
        }
        .animation(.snappy, value: isWorking)
        .foregroundStyle(Theme.primary)
        .background(inColumn ? Theme.background : Theme.surface)
        .presentationCornerRadius(40)
        .task {
            tips = Tips.due(store: store)
            await load()
            looked = true
            withAnimation(.snappy) { tips = Tips.due(store: store) }
            // A run takes a little while, so the feed keeps looking while one is going.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(tidings?.running == true ? 3 : 20))
                guard !Task.isCancelled else { return }
                await load()
            }
        }
    }

    /// One list: what needs you first, or new cards apart from earlier ones.
    @ViewBuilder private var single: some View {
        let urgentCount = cards.filter { $0.urgent == true }.count
        let fresh = cards.filter { ($0.at ?? 0) > seenBefore }
        ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
            // What needs you leads, under its own heading. With nothing urgent, new and earlier cards
            // are told apart instead, only when there's some of each.
            if urgentCount > 0, index == 0 || index == urgentCount, urgentCount < cards.count || index == 0 {
                heading(index == 0 ? "Needs you" : "This week", first: index == 0)
            } else if urgentCount == 0, !fresh.isEmpty, fresh.count < cards.count, index == 0 || index == fresh.count {
                heading(index == 0 ? "New" : "Earlier", first: index == 0)
            }
            row(card, index: index)
        }
    }

    /// Needs you, then To do, then the rest folded under Good to know.
    @ViewBuilder private var groups: some View {
        let urgent = all.filter { $0.urgent == true }
        let doing = all.filter { $0.urgent != true && $0.needsDoing }
        let rest = all.filter { $0.urgent != true && !$0.needsDoing }
        // With nothing above it, a folded list would look like an empty feed.
        let alone = urgent.isEmpty && doing.isEmpty
        if !urgent.isEmpty {
            heading("Needs you", first: true)
            ForEach(Array(urgent.enumerated()), id: \.element.id) { index, card in row(card, index: index) }
        }
        if !doing.isEmpty {
            heading("To do", first: urgent.isEmpty)
            ForEach(Array(doing.enumerated()), id: \.element.id) { index, card in row(card, index: urgent.count + index) }
        }
        if !rest.isEmpty {
            restHeading(rest, alone: alone)
            if restOpen || alone {
                ForEach(Array(rest.enumerated()), id: \.element.id) { index, card in
                    row(card, index: urgent.count + doing.count + index)
                }
            }
        }
    }

    private func restHeading(_ rest: [Tidings.Card], alone: Bool) -> some View {
        let fresh = rest.filter { ($0.at ?? 0) > seenBefore }.count
        return HStack(spacing: 8) {
            Button {
                Haptics.step()
                withAnimation(.snappy) { restOpen.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text("Good to know")
                    Text("\(rest.count)").monospacedDigit().opacity(0.7)
                    if fresh > 0, !restOpen, !alone { Text("· \(fresh) new") }
                    if !alone {
                        Image(systemName: "chevron.down").font(.system(size: scaled(11), weight: .semibold))
                            .rotationEffect(.degrees(restOpen ? 180 : 0))
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(alone)
            .accessibilityLabel("Good to know, \(rest.count)")
            .accessibilityValue(alone ? "" : restOpen ? "Expanded" : "Collapsed")
            Spacer(minLength: 0)
            // Only beside cards you can see.
            if rest.count > 1, restOpen || alone {
                Button("Clear all") { clearing = rest }.buttonStyle(.plain).frame(minHeight: 44)
            }
        }
        .font(.system(size: scaled(13), weight: .medium))
        .foregroundStyle(Theme.tertiary)
        .padding(.horizontal, 6)
    }

    private func row(_ card: Tidings.Card, index: Int) -> some View {
        TidingCard(card: card, botName: card.action.flatMap { action in bot(action.bot)?.name },
                   leadsWithOpen: tidings?.lead == "open", showsThumbs: tidings?.thumbs != false,
                   sources: sources(of: card),
                   act: { act(on: card) }, close: { close(card, done: false) },
                   rate: { rating, note in await rate(card, rating, note) },
                   chat: { bot in
                       let body = card.body.map { " \($0)" } ?? ""
                       chat(bot, ChatModel.tidingQuotePrefix + card.title + "." + body)
                   },
                   openURL: { openURL($0) },
                   mute: tidings?.muted == nil ? nil : { mute(card) },
                   look: TidingLook(tidings, api: store.bridgeAPI))
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            // Cards settle in one after another as the feed opens.
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived ? 0 : 14)
            .animation(.spring(duration: 0.5, bounce: 0.2).delay(Double(min(index, 8)) * 0.05), value: arrived)
    }

    private func heading(_ text: String, first: Bool) -> some View {
        Text(text).font(.system(size: scaled(13), weight: .medium))
            .foregroundStyle(Theme.tertiary).padding(.leading, 6).padding(.top, first ? 0 : 6)
    }

    /// One chip for each kind in the feed, with its count, shown when there are two kinds or more.
    @ViewBuilder private var kindChips: some View {
        let counts = Dictionary(grouping: all, by: \.kind).mapValues(\.count)
        let kinds = TidingKind.order.filter { counts[$0] != nil } + counts.keys.filter { !TidingKind.order.contains($0) }.sorted()
        if kinds.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("All", count: all.count, kind: nil)
                    ForEach(kinds, id: \.self) { kind in chip(TidingKind.name(kind), count: counts[kind] ?? 0, kind: kind) }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func chip(_ name: String, count: Int, kind: String?) -> some View {
        let chosen = only == kind
        return Button {
            Haptics.tap()
            withAnimation(.snappy) { only = kind }
        } label: {
            HStack(spacing: 6) {
                if let kind { Circle().fill(TidingKind.tint(kind)).frame(width: 8, height: 8) }
                Text(name).font(.system(size: scaled(14), weight: .semibold))
                Text("\(count)").font(.system(size: scaled(14))).monospacedDigit().opacity(0.6)
            }
            .foregroundStyle(chosen ? Theme.pillText : Theme.primary)
            .padding(.horizontal, 12)
            .frame(height: scaledHeight(32))
            .background(chosen ? Theme.pill : Theme.fill, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(count)")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// As `AppStore.refreshTidings`, but it notes when the Mac didn't answer.
    private func load() async {
        defer { store.tidingsSeen = Date().timeIntervalSince1970 }
        guard let api = store.bridgeAPI else { return }
        do {
            let latest = try await api.tidings()
            offline = false
            store.take(latest)
            await store.sendTidingsContext()
        } catch {
            // A bridge older than Tidings answers "not found", and one older than the app may leave out what
            // it needs: the Mac is there, it just can't do this yet.
            outdated = (error as? APIError)?.status == 404 || error is DecodingError
            offline = !outdated
        }
    }

    /// When it last looked, under the title.
    private var status: String? {
        if isWorking { return "Looking now" }
        guard let ran = tidings?.ran, tidings?.on == true else { return nil }
        return "Looked \(Date(timeIntervalSince1970: ran).formatted(.relative(presentation: .named)))"
    }

    /// Nothing left to read is the good outcome, so it gets the hermit and not a blank.
    private var caughtUp: Bool {
        tidings?.on == true && tidings?.allowed.isEmpty == false && !isWorking && !(tidings == nil && offline)
    }

    @ViewBuilder private var empty: some View {
        VStack(spacing: 10) {
            if caughtUp, Whimsy.isOn {
                Image("HermitMark").resizable().frame(width: 64, height: 64).foregroundStyle(Theme.tertiary)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: tidings == nil && offline ? "wifi.slash" : "sparkles").font(.system(size: scaled(30))).foregroundStyle(Theme.tertiary)
            }
            if tidings == nil {
                if outdated {
                    Text("Update the Hermit plugin on your \(Host.name) to use Tidings.").foregroundStyle(Theme.secondary)
                } else if offline {
                    Text("Can't reach your \(Host.name)").foregroundStyle(Theme.secondary)
                    Text("Hermit will keep trying.").font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
                } else if !looked {
                    ProgressView()
                } else {
                    Text("Nothing new").foregroundStyle(Theme.secondary)
                }
            } else if tidings?.on == false {
                Text("Tidings is off").foregroundStyle(Theme.secondary)
                Button("Turn it on in settings", action: settings).font(.system(size: scaled(15), weight: .semibold))
            } else if tidings?.allowed.isEmpty == true {
                Text("Tidings isn't reading anything yet").foregroundStyle(Theme.secondary)
                Button("Choose what it can read", action: settings).font(.system(size: scaled(15), weight: .semibold))
            } else if isWorking {
                Text("Looking through what you've allowed").foregroundStyle(Theme.secondary)
            } else {
                Text("All caught up").foregroundStyle(Theme.secondary)
                Text("Tidings will look again later today.").font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
    }

    private func closeTip(forGood: Bool) {
        guard let tip = dismissing else { return }
        Haptics.tap()
        if forGood { Tips.neverShow(tip.id) } else { Tips.remindLater(tip.id) }
        dismissing = nil
        withAnimation(.spring(duration: 0.4, bounce: 0.15)) { tips = Tips.due(store: store) }
    }

    private func bot(_ profile: String) -> Bot? { store.bots.first { $0.profile == profile } }

    /// The bots a card drew on, then the one its button asks. Tidings names a source by the start of its
    /// name, so that's how they're matched. Calendar and Reminders match no bot.
    private func sources(of card: Tidings.Card) -> [Bot] {
        var found: [Bot] = []
        for source in (card.from ?? []).map({ $0.lowercased() }) where !source.isEmpty {
            let match = store.bots.first { bot in
                let name = bot.name.lowercased()
                // A bot with no name would otherwise be the start of every source.
                return bot.profile == source || !name.isEmpty && (name.hasPrefix(source) || source.hasPrefix(name))
            }
            if let match, !found.contains(match) { found.append(match) }
        }
        if let asked = card.action.flatMap({ bot($0.bot) }), !found.contains(asked) { found.append(asked) }
        // A card from Calendar or Reminders alone has no chat of its own, so it goes to the bot chosen for that.
        if found.isEmpty, let usual = tidings?.chat.flatMap(bot) { found.append(usual) }
        return found
    }

    private func lookAgain() async {
        guard let api = store.bridgeAPI, !waiting else { return }
        waiting = true
        defer { waiting = false }
        note = nil
        guard let latest = try? await api.refreshTidings() else {
            note = "Tidings couldn't reach your \(Host.name)."
            return
        }
        offline = false
        store.take(latest)
        if !latest.running { note = "Tidings looked a few minutes ago. It can look again a little later." }
    }

    private func close(_ card: Tidings.Card, done: Bool) {
        guard let api = store.bridgeAPI else { return }
        Haptics.tap()
        withAnimation(.spring(duration: 0.4, bounce: 0.15)) { _ = leaving.insert(card.id) }
        Task {
            if let latest = try? await api.closeTiding(card.id, done: done) {
                store.take(latest)
            } else {
                // The Mac didn't hear, so the card is still open there and comes back here.
                withAnimation(.snappy) { _ = leaving.remove(card.id) }
            }
        }
    }

    private func clear(_ cards: [Tidings.Card]) {
        guard let api = store.bridgeAPI else { return }
        Haptics.tap()
        let ids = cards.map(\.id)
        withAnimation(.snappy) { leaving.formUnion(ids) }
        Task {
            if let latest = try? await api.closeTidings(ids) {
                store.take(latest)
            } else {
                withAnimation(.snappy) { leaving.subtract(ids) }
                note = "Those cards couldn't be cleared. Your \(Host.name) didn't answer."
            }
        }
    }

    /// Stops mail from a card's sender becoming cards, and puts away the ones open from them.
    private func mute(_ card: Tidings.Card) {
        guard let api = store.bridgeAPI else { return }
        Haptics.tap()
        Task {
            if let latest = try? await api.muteTidingSender(card.id) {
                withAnimation(.snappy) { store.take(latest) }
                if let sender = card.sender { note = "Mail from \(sender) won't show here. Undo it in Tidings settings." }
            } else {
                note = "That didn't reach your \(Host.name)."
            }
        }
    }

    private static var ratingLost: String { "That rating didn't reach your \(Host.name)." }

    /// Whether the Mac took it, so the card can take back a thumb it showed early.
    private func rate(_ card: Tidings.Card, _ rating: String?, _ note: String?) async -> Bool {
        guard let api = store.bridgeAPI, let latest = try? await api.rateTiding(card.id, rating: rating, note: note) else {
            self.note = Self.ratingLost
            return false
        }
        if self.note == Self.ratingLost { self.note = nil }
        store.take(latest)
        return true
    }

    /// Hands the card's request to its bot as a message from you, then shows that chat.
    private func act(on card: Tidings.Card) {
        guard let action = card.action, let bot = bot(action.bot) else { return }
        let chat = store.chat(for: bot)
        close(card, done: true)
        Task {
            await chat.load()
            chat.send(action.message)
            open(bot)
        }
    }
}

/// A tip about something in Hermit you aren't using yet: a glyph, a line, and a way to it.
private struct TipCard: View {
    let tip: Tips.Tip
    let go: (Tips.Destination) -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: tip.symbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: scaled(20), weight: .semibold))
                    .foregroundStyle(tip.tint)
                    .frame(width: 44, height: 44)
                    .background(tip.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("TIP").font(.system(size: scaled(11), weight: .semibold)).foregroundStyle(Theme.tertiary)
                    Text(tip.title).font(.system(size: scaled(17), weight: .semibold))
                    Text(tip.text).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: scaled(12), weight: .bold)).foregroundStyle(Theme.tertiary)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss tip")
            }
            if let button = tip.button, let destination = tip.destination {
                Button {
                    Haptics.tap()
                    go(destination)
                } label: {
                    Text(button)
                        .font(.system(size: scaled(15), weight: .semibold))
                        .foregroundStyle(Theme.pillText)
                        .padding(.horizontal, 16)
                        .frame(height: scaledHeight(36))
                        .background(Theme.pill, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 58)
            }
        }
        .padding(16)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .swipeToDismiss(close)
    }
}

private struct TidingCard: View {
    let card: Tidings.Card
    /// The bot its button asks, when that bot is paired here.
    let botName: String?
    /// Whether what the card is about stands out over its request to a bot, when it has both.
    let leadsWithOpen: Bool
    let showsThumbs: Bool
    /// The bots it was written from, for their faces and for talking about it.
    let sources: [Bot]
    let act: () -> Void
    let close: () -> Void
    /// "up", "down" or nil to take a thumb back, and a few words with a thumbs down. True when the Mac took it.
    let rate: (String?, String?) async -> Bool
    let chat: (Bot) -> Void
    let openURL: (URL) -> Void
    /// Stops mail from the card's sender. Nil when the Mac's bridge can't.
    var mute: (() -> Void)?
    /// Card pictures and background photos, as switched on here and on the Mac.
    var look = TidingLook()
    /// A person's photo found for the backdrop, shown again in a people shape.
    @State private var face: UIImage?
    /// Shown at once, since the Mac's answer takes a moment, and dropped when it answers so the card shows
    /// what the Mac has. Before, a thumb the Mac never got stayed lit.
    @State private var thumb: String??
    /// Counts thumbs given, so only the answer to the latest one clears `thumb`.
    @State private var rated = 0
    @State private var asking = false
    @State private var words = ""
    @FocusState private var typing: Bool
    @State private var showing: ShownEvent?

    private var rating: String? { thumb ?? card.rating }

    private var urgent: Bool { card.urgent == true }
    private var icon: String { TidingKind.symbol(card.kind) + (urgent ? ".fill" : "") }
    private var kindName: String { TidingKind.name(card.kind) }
    private var tint: Color { TidingKind.tint(card.kind) }

    private var visual: TidingVisual? {
        guard look.pictures, let visual = card.visual, TidingVisual.types.contains(visual.type), visual.drawable else { return nil }
        return visual
    }

    private var backdrop: TidingImage? {
        guard look.photos, let image = card.image else { return nil }
        return image
    }

    /// How long ago it was written, as briefly as it can be said.
    private var age: String? {
        guard let at = card.at else { return nil }
        let seconds = Date().timeIntervalSince1970 - at
        if seconds < 3600 { return seconds < 90 ? "now" : "\(Int(seconds / 60))m" }
        return seconds < 86_400 ? "\(Int(seconds / 3600))h" : "\(Int(seconds / 86_400))d"
    }

    /// The event or reminder the card is about. A card written before the Mac kept track of that still
    /// says it came from Calendar or Reminders, so it opens the app itself.
    private var targets: [Tidings.Card.Open] {
        if let open = card.open, !open.isEmpty {
            // Once each: the buttons are drawn by what they open, and a repeat would be two of the same.
            var seen = Set<Tidings.Card.Open>()
            return open.filter { seen.insert($0).inserted }
        }
        let from = (card.from ?? []).map { $0.lowercased() }
        return ["calendar", "reminders"].filter { kind in from.contains { $0.hasPrefix(kind) } }
            .map { Tidings.Card.Open(kind: $0, value: "") }
    }


    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The kind is named in its colour above the title, so the title gets the card's full width.
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                    .background(tint.opacity(urgent ? 0.22 : 0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text(kindName).font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(tint)
                if let age {
                    Text("· \(age)").font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary).fixedSize()
                        .accessibilityLabel(age == "now" ? "Just now" : "\(age) ago")
                }
                Spacer(minLength: 8)
                Button(action: close) {
                    // Drawn small, and tappable over 44 points without moving anything.
                    Image(systemName: "xmark").font(.system(size: scaled(12), weight: .bold)).foregroundStyle(Theme.tertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .padding(-12)
                        .padding(.trailing, -4)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(urgent ? "\(kindName), needs you" : kindName)
            Text(card.title).font(.system(size: scaled(17), weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let visual {
                TidingVisualView(visual: visual, place: card.place, tint: tint, face: face,
                                 maps: look.photos && look.allowed("photoMaps"))
            }
            if let body = card.body, !body.isEmpty {
                Text(body).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let action = card.action, let botName {
                // What the bot will be asked is shown, because it's sent as a message from you.
                Text("Asks \(botName): \u{201C}\(action.message)\u{201D}")
                    .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary).lineLimit(3)
            }
            HStack(spacing: 8) {
                // In full when there's room, then with only the first button saying "Open", then with names
                // alone, then with what opens shown by its icon alone, then with the request to a bot on a line
                // above what opens, and last every button on a line of its own. A row
                // that scrolled sideways used to come last, and it looked cut off: "Book the transfer" beside
                // a "C".
                ViewThatFits(in: .horizontal) {
                    pills(tight: 0)
                    pills(tight: 1)
                    pills(tight: 2)
                    pills(tight: 3)
                    pills(tight: 2, split: true)
                    pills(tight: 3, split: true)
                    pills(tight: 2, stacked: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if asking { feedbackBox }
            HStack(spacing: 6) {
                if !sources.isEmpty {
                    HStack(spacing: -5) {
                        ForEach(sources.prefix(3)) { bot in
                            BotFace(bot: bot, size: 18).clipShape(Circle())
                        }
                    }
                }
                if let from = card.from, !from.isEmpty {
                    // The bot names a source by its heading, which for these two says more than is needed here.
                    let names = from.map { name in
                        ["Calendar", "Reminders"].first { name.lowercased().hasPrefix($0.lowercased()) } ?? name
                    }
                    Text("From \(names.joined(separator: ", "))").font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary).lineLimit(1)
                }
                Spacer(minLength: 8)
                // Chat and thumbs sit with where the card came from, as icons, so the button row is only buttons.
                if let sender = card.sender, let mute {
                    Menu {
                        Button("Never from \(sender)", systemImage: "bell.slash", action: mute)
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: scaled(15), weight: .medium))
                            .foregroundStyle(Theme.tertiary).frame(width: 34, height: 34).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More")
                }
                chatButton
                if showsThumbs {
                    thumbButton("up")
                    thumbButton("down")
                }
            }
        }
        .padding(16)
        .background {
            ZStack(alignment: .top) {
                Theme.background
                if let backdrop {
                    TidingBackdrop(image: backdrop, place: card.place, api: look.api, allowed: look.allowed) { found in
                        face = found
                    }
                    .frame(height: 150)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        // Urgent shows as an outline in its kind's colour and a filled glyph: no red, no badge.
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .stroke(urgent ? tint.opacity(0.7) : Theme.hairline, lineWidth: urgent ? 1.5 : 1))
        .swipeToDismiss(close)
        .sheet(item: $showing) { shown in EventSheet(event: shown.event).ignoresSafeArea() }
        // An empty box goes away by itself a while after it appeared, was tapped, or was cleared. One with
        // anything written in it never does: it waits to be sent, however long that takes.
        .task(id: "\(asking) \(typing) \(words.isEmpty)") {
            // Seven seconds is too short to find the box with VoiceOver, so there it waits to be sent.
            guard asking, words.isEmpty, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(7))
            guard !Task.isCancelled, words.isEmpty else { return }
            typing = false
            withAnimation(.snappy) { asking = false }
        }
    }

    /// Takes the card to a bot it came from, quoted, so you can say what you think of it there.
    @ViewBuilder private var chatButton: some View {
        let label = Label("Chat about this", systemImage: "bubble.left")
            .font(.system(size: scaled(15), weight: .medium)).foregroundStyle(Theme.tertiary)
            .labelStyle(.iconOnly)
            .frame(width: 34, height: 34)
            .contentShape(Rectangle())
        if sources.count == 1, let bot = sources.first {
            Button {
                Haptics.tap()
                chat(bot)
            } label: { label }
            .buttonStyle(.plain)
        } else if sources.count > 1 {
            Menu {
                ForEach(sources) { bot in
                    Button(bot.name) { chat(bot) }
                }
            } label: { label }
        }
    }

    private func thumbButton(_ which: String) -> some View {
        let chosen = rating == which
        return Button {
            Haptics.tap()
            let next: String? = chosen ? nil : which
            give(next, nil)
            withAnimation(.snappy) {
                asking = next == "down"
                if !asking {
                    words = ""
                    typing = false
                }
            }
        } label: {
            Image(systemName: "hand.thumbs\(which).\(chosen ? "fill" : "")".trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                .font(.system(size: scaled(15), weight: .medium))
                .foregroundStyle(chosen ? Theme.primary : Theme.tertiary)
                .symbolEffect(.bounce, value: chosen)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 34, height: 34)
                .background(chosen ? Theme.fill : .clear, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(which == "up" ? "Useful" : "Not useful")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var feedbackBox: some View {
        HStack(spacing: 8) {
            TextField("What was off? Optional", text: $words, axis: .vertical)
                .focused($typing)
                .lineLimit(1...4)
                .font(.system(size: scaled(15)))
                .submitLabel(.send)
                .onSubmit(sendWords)
                .onChange(of: words) { _, text in
                    // Return sends, as in a chat. A field that grows has no submit of its own.
                    if text.contains("\n") {
                        words = text.replacingOccurrences(of: "\n", with: " ")
                        sendWords()
                    }
                }
            Button(action: sendWords) {
                Image(systemName: "arrow.up").font(.system(size: scaled(13), weight: .bold))
                    .foregroundStyle(Theme.pillText)
                    .frame(width: 28, height: 28)
                    .background(Theme.pill, in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .padding(-8)
            }
            .buttonStyle(.plain)
            .opacity(words.trimmingCharacters(in: .whitespaces).isEmpty ? 0.35 : 1)
            .accessibilityLabel("Send feedback")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// Shows the thumb at once and tells the Mac. `done` hears whether the Mac took it.
    private func give(_ rating: String?, _ note: String?, done: @escaping (Bool) -> Void = { _ in }) {
        thumb = .some(rating)
        rated += 1
        let mine = rated
        Task {
            let took = await rate(rating, note)
            if mine == rated { thumb = nil }
            done(took)
        }
    }

    /// The only way the box closes once something is written in it. If the words don't reach the Mac,
    /// the box comes back with them, rather than losing what was written.
    private func sendWords() {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        typing = false
        withAnimation(.snappy) { asking = false }
        words = ""
        guard !text.isEmpty else { return }
        Haptics.tap()
        give("down", text) { took in
            guard !took else { return }
            words = text
            withAnimation(.snappy) { asking = true }
        }
    }

    /// What the card can do or show: its request to a bot, then whatever it's about that has a place of its
    /// own, such as the event, the reminder, the place or the page.
    /// `split` puts the request to a bot on a line of its own, with what opens beside each other under it.
    /// `stacked` puts every button on a line of its own.
    private func pills(tight: Int, split: Bool = false, stacked: Bool = false) -> some View {
        let layout = split || stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            if let action = card.action, asks {
                pill(action.label, primary: !openLeads, wraps: stacked, action: act)
            }
            if split {
                HStack(spacing: 8) { openPills(tight: tight, wraps: false) }
            } else {
                openPills(tight: tight, wraps: stacked)
            }
        }
    }

    private var asks: Bool { card.action != nil && botName != nil }

    /// One button stands out: the request to a bot, unless the owner would rather it be what opens.
    private var openLeads: Bool {
        let place = card.place.flatMap(TidingsOpen.mapsLink)
        let link = card.link.flatMap(URL.init(string:)).flatMap { $0.host() == nil ? nil : $0 }
        let opens = !targets.isEmpty || place != nil || link != nil
        return !asks || (leadsWithOpen && opens)
    }

    @ViewBuilder
    private func openPills(tight: Int, wraps stacked: Bool) -> some View {
        let place = card.place.flatMap(TidingsOpen.mapsLink)
        let link = card.link.flatMap(URL.init(string:)).flatMap { $0.host() == nil ? nil : $0 }
        ForEach(targets, id: \.self) { target in
            if let url = target.url {
                pill(target.label, symbol: target.symbol, primary: openLeads && target == targets.first, tight: tight, wraps: stacked) {
                    // The event itself when this device has it. Calendar has no link to one event, only
                    // to a moment, so that's what's left when it doesn't.
                    if target.kind == "calendar", TidingsOpen.calendar == "apple",
                       let event = AppleItems.shared.event(named: target.eventName, startingAt: target.start) {
                        showing = ShownEvent(event: event)
                    } else {
                        TidingsOpen.open(url)
                    }
                }
            }
        }
        if let place {
            pill("Maps", symbol: "map", primary: openLeads && targets.isEmpty, tight: tight, wraps: stacked) { TidingsOpen.open(place) }
        }
        if let link {
            let found = LinkName.of(link)
            pill(found.name, site: found.icon, primary: openLeads && targets.isEmpty && place == nil, tight: tight, wraps: stacked) { openURL(link) }
        }
    }

    /// A button, with the icon of what it opens: a symbol for an app on the device, or a site's own.
    /// `tight` is set for something to open, which is named alone as the row runs out of room: first the
    /// buttons after the first (1), then all of them (2), then by its icon alone (3). `wraps` is for the
    /// last resort, buttons one above the other, where a name too long for the card runs to a second line.
    private func pill(_ name: String, symbol: String? = nil, site: String? = nil, primary: Bool, tight: Int? = nil,
                      wraps: Bool = false, action: @escaping () -> Void) -> some View {
        let title = tight == nil || tight == 2 || tight == 3 || (tight == 1 && !primary) ? name : "Open \(name)"
        let iconOnly = tight == 3 && (symbol != nil || site != nil)
        return Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 7) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: scaled(14), weight: .semibold))
                } else if let site {
                    SiteIcon(site: site)
                }
                if !iconOnly {
                    Text(title).font(.system(size: scaled(15), weight: .semibold)).lineLimit(wraps ? 3 : 1)
                        .fixedSize(horizontal: false, vertical: wraps)
                }
            }
                .foregroundStyle(primary ? Theme.pillText : Theme.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, wraps ? 7 : 0)
                .frame(minHeight: scaledHeight(34))
                .frame(height: wraps ? nil : scaledHeight(34))
                .background(primary ? Theme.pill : Theme.fill, in: wraps ? AnyShape(RoundedRectangle(cornerRadius: 17, style: .continuous)) : AnyShape(Capsule()))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tight == nil ? name : "Open \(name)")
    }
}

private struct ShownEvent: Identifiable {
    let id = UUID()
    let event: EKEvent
}

/// An event as Calendar shows it, with its guests, notes and a way to change it.
private struct EventSheet: UIViewControllerRepresentable {
    let event: EKEvent
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(close: { dismiss() }) }

    func makeUIViewController(context: Context) -> UINavigationController {
        let screen = EKEventViewController()
        screen.event = event
        screen.allowsEditing = true
        screen.delegate = context.coordinator
        return UINavigationController(rootViewController: screen)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, EKEventViewDelegate {
        let close: () -> Void
        init(close: @escaping () -> Void) { self.close = close }

        func eventViewController(_ controller: EKEventViewController, didCompleteWith action: EKEventViewAction) { close() }
    }
}

/// A site's icon at the size of a button's text, and a globe until it has arrived.
private struct SiteIcon: View {
    let site: String
    @State private var icons = AppIconCache.shared

    var body: some View {
        Group {
            if let image = icons.image(for: site) {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                // Something has to be here for the icon to be asked for at all.
                Image(systemName: "globe").font(.system(size: scaled(14), weight: .semibold))
            }
        }
        .task(id: site) { icons.load(site) }
        .accessibilityHidden(true)
    }
}

private extension View {
    /// Drag a card off either side to dismiss it. It follows the finger, and a short flick is enough.
    func swipeToDismiss(_ dismiss: @escaping () -> Void) -> some View { modifier(SwipeToDismiss(dismiss: dismiss)) }
}

private struct SwipeToDismiss: ViewModifier {
    let dismiss: () -> Void
    @State private var offset: CGFloat = 0
    @State private var armed = false

    private static let trigger: CGFloat = 110

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .rotationEffect(.degrees(Double(offset) / 60), anchor: .bottom)
            .opacity(1 - min(abs(Double(offset)) / 420, 0.7))
            .gesture(SidewaysPan(moved: moved, ended: ended))
    }

    private func moved(_ travel: CGFloat) {
        offset = travel
        let nowArmed = abs(offset) >= Self.trigger
        if nowArmed != armed {
            armed = nowArmed
            if nowArmed { Haptics.step() }
        }
    }

    private func ended(_ travel: CGFloat, _ speed: CGFloat) {
        armed = false
        let flung = abs(speed) > 700 && speed * travel > 0 && abs(travel) > 30
        guard abs(travel) >= Self.trigger || flung else {
            withAnimation(.spring(duration: 0.35, bounce: 0.3)) { offset = 0 }
            return
        }
        // Carries on the way it was going, then the cards below close up.
        withAnimation(.easeOut(duration: 0.2)) {
            offset = travel > 0 ? 600 : -600
        } completion: {
            dismiss()
        }
    }
}

/// A drag that only starts when the finger sets off sideways. A SwiftUI drag on something inside a scroll
/// view takes every touch on a real phone, sideways or not, and the feed then can't be scrolled.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let moved: (CGFloat) -> Void
    /// How far it went and how fast it was going, both along the screen's width.
    let ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .changed: moved(pan.translation(in: pan.view).x)
        case .ended: ended(pan.translation(in: pan.view).x, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.5
        }

        /// The row of buttons is a scroll view that usually has nothing to scroll. It may watch the same
        /// drag, so it can't stop the card from moving. One that really scrolls keeps the drag to itself.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return scroll.contentSize.width <= scroll.bounds.width + 1 && scroll.contentSize.height <= scroll.bounds.height + 1
        }
    }
}

/// What a card may draw beyond its words: the Mac's switches, read again here so a source turned off is
/// never drawn, and where to fetch the Mac's photos.
struct TidingLook {
    var pictures = true
    var photos = true
    var sources: [String: Bool] = [:]
    var api: HermesAPI?

    func allowed(_ source: String) -> Bool { sources[source] ?? true }

    @MainActor init(_ tidings: Tidings? = nil, api: HermesAPI? = nil) {
        pictures = tidings?.pictures ?? true
        photos = tidings?.photos ?? true
        sources = ["photoLinks": tidings?.photoLinks ?? true, "photoMaps": tidings?.photoMaps ?? true,
                   "photoGoogle": tidings?.photoGoogle ?? true, "photoContacts": tidings?.photoContacts ?? true]
        self.api = api
    }
}
