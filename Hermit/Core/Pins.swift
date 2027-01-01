import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

extension PinnedCard {
    /// What a card is known by, so a later one from the same bot can take its place: the id a bot gives a
    /// card it means to update, or else the title. Nil for a card with neither, which can't be pinned.
    static func key(for card: RichCard) -> String? {
        if let id = card.id, !id.isEmpty { return "id:" + id }
        let title = (card.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return title.isEmpty ? nil : "title:" + title
    }

    static func id(for card: RichCard, profile: String) -> String? { key(for: card).map { profile + "/" + $0 } }

    /// The card flattened to what fits a widget: its heading, up to six labelled values, and a progress bar.
    init?(card: RichCard, profile: String, botName: String, colorHex: String, now: Date = .now) {
        guard let id = Self.id(for: card, profile: profile) else { return nil }
        var rows = (card.fields ?? []).map { Row(label: $0.label, value: $0.value) }
        var progress: Double?
        var text = card.body
        for block in card.blocks ?? [] {
            switch block.type {
            case "fields", "metrics":
                rows += (block.items ?? []).compactMap { item in
                    guard let value = item.value ?? item.text else { return nil }
                    let shown = [value, item.delta].compactMap { $0 }.joined(separator: " ")
                    return Row(label: item.label ?? item.title ?? "", value: shown, tint: item.tint)
                }
            case "list":
                rows += (block.items ?? []).compactMap { item in
                    guard let title = item.title ?? item.text ?? item.label else { return nil }
                    return Row(label: title, value: item.trailing ?? item.value ?? "", tint: item.tint)
                }
            case "progress":
                if progress == nil, let value = block.value { progress = min(1, max(0, value)) }
            case "text":
                if text == nil { text = block.text }
            default: break
            }
        }
        self.init(id: id, profile: profile, botName: botName, colorHex: colorHex, app: card.app,
                  title: card.title ?? card.app ?? botName, subtitle: card.subtitle, status: card.status,
                  body: text, rows: Array(rows.prefix(6)), progress: progress, updated: now)
    }

    /// Whether two copies would draw the same, whenever they were saved.
    func sameContent(as other: PinnedCard) -> Bool {
        var copy = other
        copy.updated = updated
        return copy == self
    }
}

/// Cards pinned to the Home Screen.
@MainActor
enum Pins {
    static func isPinned(_ card: RichCard, profile: String) -> Bool {
        guard let id = PinnedCard.id(for: card, profile: profile) else { return false }
        return load().contains { $0.id == id }
    }

    static func canPin(_ card: RichCard) -> Bool { PinnedCard.key(for: card) != nil }

    static func pin(_ card: RichCard, bot: Bot) {
        guard let pinned = PinnedCard(card: card, profile: bot.profile, botName: bot.name,
                                      colorHex: AppStore.hex(AvatarStore.shared.accent(for: bot).fill)) else { return }
        save(load().filter { $0.id != pinned.id } + [pinned])
    }

    static func unpin(_ card: RichCard, profile: String) {
        guard let id = PinnedCard.id(for: card, profile: profile) else { return }
        save(load().filter { $0.id != id })
    }

    /// Every pinned copy, for a device that has disconnected. The widgets go back to asking for a card.
    static func clear() { save([]) }

    /// The pinned copies as they should be after this chat's cards: each takes the newest card it's known by.
    /// Nil when nothing changes.
    nonisolated static func updated(_ pinned: [PinnedCard], profile: String, cards: [RichCard], now: Date = .now) -> [PinnedCard]? {
        guard pinned.contains(where: { $0.profile == profile }) else { return nil }
        var newest: [String: RichCard] = [:]
        for card in cards { if let id = PinnedCard.id(for: card, profile: profile) { newest[id] = card } }
        var changed = false
        let result = pinned.map { old -> PinnedCard in
            guard let card = newest[old.id],
                  let fresh = PinnedCard(card: card, profile: profile, botName: old.botName, colorHex: old.colorHex, now: now),
                  !fresh.sameContent(as: old) else { return old }
            changed = true
            return fresh
        }
        return changed ? result : nil
    }

    /// Bots with a pinned card, kept in memory: a chat's lines change with every streamed word, and only a
    /// chat with something pinned needs a look.
    private static var profiles: Set<String>?

    /// Run when a chat's lines change, so a pinned card follows the bot's newer one.
    static func follow(profile: String, lines: [ChatLine]) {
        if profiles == nil { profiles = Set(load().map(\.profile)) }
        guard profiles?.contains(profile) == true else { return }
        let pinned = load()
        let cards = lines.compactMap { line -> RichCard? in if case .card(let card) = line.kind { card } else { nil } }
        if let next = updated(pinned, profile: profile, cards: cards) { save(next) }
    }

    private static let key = "pinnedCards"

    /// The app's own copy, which stays while the lock keeps the widgets' empty. Before there was one, it's theirs.
    static func load() -> [PinnedCard] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return PinnedCard.load() }
        return (try? JSONDecoder().decode([PinnedCard].self, from: data)) ?? []
    }

    /// Gives the widgets the pinned cards, or with the lock on none of them.
    static func share() { save(load()) }

    private static func save(_ cards: [PinnedCard]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(cards.suffix(PinnedCard.most))), forKey: key)
        PinnedCard.save(AppLock.isOn ? [] : cards)
        profiles = Set(cards.map(\.profile))
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: "PinnedCard")
        #endif
    }
}
