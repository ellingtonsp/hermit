import Foundation

/// "What to look out for": the owner's own words, and lines bots proposed. A proposal waits until the owner
/// accepts it. Everything proactive reads the guide, and the owner's words come first. The Mac holds it.
struct WatchGuide: Codable, Equatable {
    struct Entry: Codable, Equatable, Identifiable {
        let id: String
        var text: String
        let reason: String
        /// "owner", or the profile of the bot that proposed it.
        let by: String
        /// "pending" until the owner accepts it, then "active".
        var status: String
        var until: String?
        /// "everywhere", or "bot" for the proposing bot's own work only.
        let scope: String
        /// Who added it, as the Mac names them: "You" or the bot's name.
        let title: String

        var isWaiting: Bool { status == "pending" }

        /// "Until Dec 1", for a line with a last day.
        var untilText: String? {
            guard let until, let day = Self.day.date(from: until) else { return nil }
            return "Until " + day.formatted(.dateTime.month(.abbreviated).day())
        }

        private static let day: DateFormatter = {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter
        }()
    }

    var owner: String
    let limit: Int
    var entries: [Entry]

    var waiting: [Entry] { entries.filter(\.isWaiting) }
    var active: [Entry] { entries.filter { !$0.isWaiting } }
}

extension HermesAPI {
    func watchGuide() async throws -> WatchGuide {
        try JSONDecoder().decode(WatchGuide.self, from: await send(bridgeRequest("/watch-guide")))
    }

    /// One change: `owner` for your own words, or an `action` (accept, edit, decline, remove, add) on a line.
    /// `body` is the JSON object, already encoded, so it can cross into a task.
    func changeWatchGuide(_ body: Data) async throws -> WatchGuide {
        var request = try bridgeRequest("/watch-guide")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return try JSONDecoder().decode(WatchGuide.self, from: await send(request))
    }
}
