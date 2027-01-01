import UIKit

/// Tidings as the Mac has it: the switches, which bots it may read, and the cards still open.
struct Tidings: Decodable, Sendable, Equatable {
    struct Card: Decodable, Sendable, Equatable, Identifiable {
        struct Action: Decodable, Sendable, Equatable {
            let label: String
            let bot: String
            let message: String
        }

        /// An event or reminder the card is about, to show again in its own app.
        struct Open: Decodable, Sendable, Equatable, Hashable {
            /// "calendar" or "reminders".
            let kind: String
            /// For an event, its start in seconds, then "|" and the name it has on every device. For a reminder,
            /// its identifier. Empty when the device didn't say.
            let value: String

            /// When the event starts, or now for a card that only says it came from Calendar.
            var start: Date {
                Date(timeIntervalSince1970: Double(value.split(separator: "|").first ?? "") ?? Date().timeIntervalSince1970)
            }

            var eventName: String { value.split(separator: "|", maxSplits: 1).dropFirst().first.map(String.init) ?? "" }

            var label: String { kind == "calendar" ? "Calendar" : "Reminders" }
            var symbol: String { kind == "calendar" ? "calendar" : "checklist" }

            var url: URL? {
                if kind == "calendar" {
                    let start = start.timeIntervalSince1970
                    if TidingsOpen.calendar == "google" {
                        let day = Calendar.current.dateComponents([.year, .month, .day], from: self.start)
                        return URL(string: "https://calendar.google.com/calendar/r/day/\(day.year ?? 0)/\(day.month ?? 0)/\(day.day ?? 0)")
                    }
                    return URL(string: "calshow:\(Int(start - Date.timeIntervalBetween1970AndReferenceDate))")
                }
                return URL(string: value.isEmpty ? "x-apple-reminderkit://" : "x-apple-reminderkit://REMCDReminder/\(value)")
            }
        }

        let id: String
        let kind: String
        let title: String
        let body: String?
        let from: [String]?
        let link: String?
        let open: [Open]?
        /// An address or a named place the card is about, for Maps.
        let place: String?
        let action: Action?
        let at: Double?
        /// Your thumb on it: "up", "down" or none.
        let rating: String?
        let note: String?
        /// Needs you today or is overdue: it leads the feed, outlined in its kind's colour.
        var urgent: Bool? = nil
        /// A small picture of what the card says. Decoded on its own, so a bad one never stops the feed.
        var visual: TidingVisual? = nil
        /// A faded photo behind the card's top: what it's of, where it came from, and the Mac's copy.
        var image: TidingImage? = nil
        /// Noticed as it happened, from new mail or a calendar change.
        var signal: Bool? = nil
        /// Written just before a meeting.
        var prep: Bool? = nil
        /// Who wrote the mail it's about, as an address, when it came from mail.
        var sender: String? = nil

        /// Something to do or answer, which leads the grouped feed. The rest is good to know.
        var needsDoing: Bool { ["action", "followup"].contains(kind) || signal == true || prep == true }

        enum CodingKeys: String, CodingKey {
            case id, kind, title, body, from, link, open, place, action, at, rating, note, urgent, visual, image
            case signal, prep, mail
        }

        private struct Mail: Decodable { let sender: String? }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            kind = try c.decode(String.self, forKey: .kind)
            title = try c.decode(String.self, forKey: .title)
            body = try c.decodeIfPresent(String.self, forKey: .body)
            from = try c.decodeIfPresent([String].self, forKey: .from)
            link = try c.decodeIfPresent(String.self, forKey: .link)
            open = try c.decodeIfPresent([Open].self, forKey: .open)
            place = try c.decodeIfPresent(String.self, forKey: .place)
            action = try c.decodeIfPresent(Action.self, forKey: .action)
            at = try c.decodeIfPresent(Double.self, forKey: .at)
            rating = try c.decodeIfPresent(String.self, forKey: .rating)
            note = try c.decodeIfPresent(String.self, forKey: .note)
            urgent = (try? c.decodeIfPresent(Bool.self, forKey: .urgent)) ?? nil
            visual = (try? c.decodeIfPresent(TidingVisual.self, forKey: .visual)) ?? nil
            image = (try? c.decodeIfPresent(TidingImage.self, forKey: .image)) ?? nil
            signal = (try? c.decodeIfPresent(Bool.self, forKey: .signal)) ?? nil
            prep = (try? c.decodeIfPresent(Bool.self, forKey: .prep)) ?? nil
            sender = ((try? c.decodeIfPresent(Mail.self, forKey: .mail)) ?? nil)?.sender
        }
    }

    var on: Bool
    var web: Bool
    var calendar: Bool
    var reminders: Bool
    var allowed: [String]
    var model: ConfiguredModel?
    let defaultModel: ConfiguredModel?
    /// What it writes, how much and when. A Mac whose bridge is older than these sends none of them.
    var kinds: [String]?
    var asks: Bool?
    var thumbs: Bool?
    /// Whether recent thumbs, and what was written with them, go into each run.
    var learns: Bool?
    var guide: String?
    var hours: [Int]?
    var limit: Int?
    var days: Int?
    var keep: Int?
    /// The bot "Chat about this" goes to for a card that came from no bot's chat.
    var chat: String?
    /// Which button stands out when a card has several: "ask" for its request to a bot, "open" for what it's about.
    var lead: String?
    /// Meeting prep: a card before a meeting with guests, this many minutes ahead. Nil from an older bridge.
    var prep: Bool?
    var prepMinutes: Int?
    /// Notice as it happens: new mail and calendar changes checked every few minutes. Nil from an older bridge.
    var live: Bool?
    /// "grouped" puts what needs doing first and folds the rest, "single" is one list. Nil from an older bridge.
    var layout: String?
    /// Whether a card leaves once the meeting or day it's about has passed. Nil from an older bridge.
    var clearPast: Bool?
    /// Addresses, or "@domain", whose mail never becomes a card. Nil from an older bridge.
    var muted: [String]?
    /// Card pictures (the small shapes), background photos, and each place a photo may come from.
    /// Nil from an older bridge.
    var pictures: Bool?
    var photos: Bool?
    var photoLinks: Bool?
    var photoMaps: Bool?
    var photoGoogle: Bool?
    var photoContacts: Bool?
    let running: Bool
    let ran: Double?
    let problem: String?
    let cards: [Card]
}

/// Which apps this device opens a card's place or event in. Kept per device, since the apps on each differ.
enum TidingsOpen {
    static let mapsApps = [("apple", "Apple Maps"), ("google", "Google Maps"), ("waze", "Waze")]
    static let calendarApps = [("apple", "Calendar"), ("google", "Google Calendar")]

    static var maps: String {
        get { UserDefaults.standard.string(forKey: "tidings.maps") ?? "apple" }
        set { UserDefaults.standard.set(newValue, forKey: "tidings.maps") }
    }

    /// Names this copy of the app to the Mac, which keeps it beside the Calendar and Reminders lines sent
    /// from here. It says nothing about the device, and is only ever compared with itself.
    static var device: String {
        if let saved = UserDefaults.standard.string(forKey: "tidings.device") { return saved }
        let made = UUID().uuidString
        UserDefaults.standard.set(made, forKey: "tidings.device")
        return made
    }

    static var calendar: String {
        get { UserDefaults.standard.string(forKey: "tidings.calendar") ?? "apple" }
        set { UserDefaults.standard.set(newValue, forKey: "tidings.calendar") }
    }

    /// The place, searched for by its name or address. Each of these opens the app when it's installed and
    /// the website when it isn't.
    static func mapsLink(_ place: String) -> URL? {
        let (base, name, more): (String, String, [URLQueryItem]) = switch maps {
        case "google": ("https://www.google.com/maps/search/", "query", [URLQueryItem(name: "api", value: "1")])
        case "waze": ("https://waze.com/ul", "q", [])
        default: ("https://maps.apple.com/", "q", [])
        }
        var parts = URLComponents(string: base)
        parts?.queryItems = more + [URLQueryItem(name: name, value: place)]
        return parts?.url
    }

    /// The app's own links to Calendar, Reminders and Maps. The app-wide filter for links a bot wrote would
    /// drop the ones that aren't web addresses, and a web address should reach its app when there is one.
    @MainActor static func open(_ url: URL) {
        if url.scheme == "https" {
            Task { await AppLinks.open(url) }
        } else {
            UIApplication.shared.open(url)
        }
    }
}

/// A line Tidings may read from Calendar or Reminders, and what shows that item again on a device.
struct TidingsItem: Sendable {
    let line: String
    let open: String
}

extension Tidings {
    /// What to send to choose a model, or nil for Hermes's default.
    static func modelFields(_ choice: ConfiguredModel?) -> [String: Any] {
        ["model": choice.map { ["model": $0.model, "provider": $0.provider] } ?? NSNull()]
    }
}

extension HermesAPI {
    func tidings() async throws -> Tidings {
        try JSONDecoder().decode(Tidings.self, from: await send(bridgeRequest("/tidings")))
    }

    /// Changes switches on the Mac, where they're enforced. Switching Tidings on the first time makes its bot.
    func changeTidings(_ fields: Data) async throws -> Tidings {
        try await tidingsPost("/tidings/settings", fields, timeout: 150)
    }

    func refreshTidings() async throws -> Tidings {
        try await tidingsPost("/tidings/refresh", Data("{}".utf8))
    }

    /// Sends this device's coming events and open reminders. The Mac keeps only what's switched on.
    /// `withdrawn` names what this device has stopped sharing, so the Mac drops the lines it had from here.
    func sendTidingsContext(calendar: [TidingsItem]?, reminders: [TidingsItem]?, withdrawn: [String] = []) async throws {
        var fields: [String: Any] = ["device": TidingsOpen.device, "withdrawn": withdrawn]
        fields["calendar"] = calendar?.map(\.line)
        fields["calendar_open"] = calendar?.map(\.open)
        fields["reminders"] = reminders?.map(\.line)
        fields["reminders_open"] = reminders?.map(\.open)
        var request = try bridgeRequest("/tidings/context")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        _ = try await send(request)
    }

    /// A thumb on a card, with a few words when it's a thumbs down. Kept on the Mac to improve Tidings.
    func rateTiding(_ id: String, rating: String?, note: String?) async throws -> Tidings {
        var fields: [String: Any] = ["id": id, "rating": rating ?? NSNull()]
        fields["note"] = note
        return try await tidingsPost("/tidings/rate", JSONSerialization.data(withJSONObject: fields))
    }

    func closeTiding(_ id: String, done: Bool) async throws -> Tidings {
        try await tidingsPost("/tidings/close", JSONSerialization.data(withJSONObject: ["id": id, "how": done ? "done" : "dismissed"]))
    }

    /// Dismisses several cards in one go.
    func closeTidings(_ ids: [String]) async throws -> Tidings {
        try await tidingsPost("/tidings/close", JSONSerialization.data(withJSONObject: ["ids": ids, "how": "dismissed"]))
    }

    /// Never raises mail from this card's sender again. The Mac takes the address from its own copy of the card.
    func muteTidingSender(_ id: String) async throws -> Tidings {
        try await tidingsPost("/tidings/mute", JSONSerialization.data(withJSONObject: ["id": id]))
    }

    private func tidingsPost(_ path: String, _ body: Data, timeout: TimeInterval = 30) async throws -> Tidings {
        var request = try bridgeRequest(path)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try JSONDecoder().decode(Tidings.self, from: await send(request))
    }
}

/// One small picture on a Tidings card, drawn from the facts the writer gave. The app does the arithmetic:
/// countdowns, overlaps and meter fills.
struct TidingVisual: Decodable, Sendable, Equatable {
    struct Block: Decodable, Sendable, Equatable { let label: String; let start: String; let end: String }
    struct Option: Decodable, Sendable, Equatable { let label: String; let value: String? }
    struct Item: Decodable, Sendable, Equatable { let label: String; let state: String?; let age: String? }
    struct Person: Decodable, Sendable, Equatable { let name: String; let note: String? }

    let type: String
    let note: String?
    // timeline
    let day: String?
    let blocks: [Block]?
    // date
    let date: String?
    let end: String?
    let days: [String]?
    let time: String?
    let label: String?
    // change
    let from: String?
    let to: String?
    let unit: String?
    let scale: Double?
    let tone: String?
    // choice, queue, people
    let options: [Option]?
    let items: [Item]?
    let people: [Person]?
    // place
    let minutes: Int?
    let by: String?

    static let types: Set<String> = ["timeline", "date", "change", "choice", "queue", "place", "people"]

    /// Whether it has what its shape needs. One that doesn't is left off and the card shows as text.
    var drawable: Bool {
        switch type {
        case "timeline": (blocks?.count ?? 0) >= 2
        case "date": date.flatMap(Self.day) != nil
        case "change": from != nil && to != nil
        case "choice": (options?.count ?? 0) >= 2
        case "queue": !(items ?? []).isEmpty
        case "people": !(people ?? []).isEmpty
        case "place": true
        default: false
        }
    }

    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Minutes since midnight of "HH:MM".
    static func minutes(_ clock: String) -> Int? {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : nil
    }
}

/// What a card's background photo is of, where it came from, and the Mac's small copy when it made one.
struct TidingImage: Decodable, Sendable, Equatable {
    /// "link", "place" or "person".
    let of: String
    let person: String?
    /// "link", "maps", "google-contact" or "contact".
    let from: String?
    /// The Mac's copy, by name, for link and Google contact photos.
    let src: String?
}

extension HermesAPI {
    /// A photo the Mac keeps for a Tidings card.
    func tidingImage(_ name: String) async throws -> Data {
        try await send(bridgeRequest("/tidings/images/\(name)"))
    }
}
