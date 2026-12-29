import Foundation

/// A card kept on the Home Screen: a small, flat copy the widget can draw without the app. The app saves it
/// to the app group when you pin a card, and again whenever the bot sends a newer one in its place.
struct PinnedCard: Codable, Equatable, Identifiable, Sendable {
    struct Row: Codable, Equatable, Sendable {
        var label: String
        var value: String
        /// A color name from the card, such as "green", for a value that carries one.
        var tint: String?
    }

    /// The bot's profile and what the card is known by: its own id, or its title when it has none.
    var id: String
    var profile: String
    var botName: String
    var colorHex: String
    var app: String?
    var title: String
    var subtitle: String?
    var status: String?
    var body: String?
    var rows: [Row]
    /// From a progress block, 0 to 1.
    var progress: Double?
    var updated: Date

    private static let key = "pinnedCards"
    /// A Home Screen has room for a handful, and each is drawn from this one list.
    static let most = 12

    static func load() -> [PinnedCard] {
        guard let data = UserDefaults(suiteName: AppIdentity.group)?.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PinnedCard].self, from: data)) ?? []
    }

    static func save(_ cards: [PinnedCard]) {
        UserDefaults(suiteName: AppIdentity.group)?.set(try? JSONEncoder().encode(Array(cards.suffix(most))), forKey: key)
    }
}
