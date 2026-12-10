import Foundation

/// A message found by search, across every bot's sessions except routine runs.
struct SearchHit: Decodable, Identifiable, Hashable, Sendable {
    let profile: String
    let session: String
    let id: String
    let role: String
    let at: Double
    let snippet: String
    /// The session it's in. An older bridge searched only Bot Chats and sends none of these.
    var title: String?
    var source: String?
    var botChat: Bool?
    /// How many messages come after it in its session, so an old one can be fetched where it is.
    var newer: Int?

    enum CodingKeys: String, CodingKey {
        case profile, session, id, role, at, snippet, title, source, newer
        case botChat = "bot_chat"
    }

    var date: Date { Date(timeIntervalSince1970: at) }
    var inBotChat: Bool { botChat ?? true }

    /// Where it was said: "Bot Chat", or the session's kind and title, like "Telegram · Trip plan".
    var place: String {
        if inBotChat { return "Bot Chat" }
        let kind = Self.sourceName(source)
        guard let title = title?.trimmingCharacters(in: .whitespaces), !title.isEmpty else { return kind }
        return "\(kind) · \(title)"
    }

    /// A session's surface in plain words.
    static func sourceName(_ source: String?) -> String {
        switch source {
        case "cron": "Routine"
        case "tui", "cli": "Terminal"
        case "desktop": "Desktop"
        case "telegram": "Telegram"
        case "api_server": "Hermit"
        case let other?: other.replacingOccurrences(of: "_", with: " ").capitalized
        case nil: "Session"
        }
    }

    /// The snippet with its matches bold, from the markers the bridge puts around them.
    var highlighted: AttributedString {
        var result = AttributedString()
        var bold = false
        for part in snippet.split(separator: "\u{27e6}", omittingEmptySubsequences: false).enumerated().flatMap({ index, chunk in
            index == 0 ? [(String(chunk), false)] : chunk.split(separator: "\u{27e7}", maxSplits: 1, omittingEmptySubsequences: false)
                .enumerated().map { (String($0.element), $0.offset == 0) }
        }) {
            var piece = AttributedString(part.0)
            bold = part.1
            if bold { piece.font = .body.weight(.semibold) }
            result += piece
        }
        return result
    }
}

struct SearchHits: Decodable, Sendable { let hits: [SearchHit] }
