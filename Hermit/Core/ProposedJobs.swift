import Foundation

/// One of the jobs a bot asks to schedule in a single approval. Hermes saves only the ones an Allow names by number.
struct ProposedJob: Decodable, Identifiable, Equatable, Sendable {
    let index: Int
    let name: String
    /// Hermes's whole account of it: `"Name" (when): what it does; where results go`.
    let summary: String

    var id: Int { index }

    /// When it runs, and the rest of what Hermes says about it. `when` is nil when the summary isn't in the shape
    /// above, and `detail` is then all of it, so nothing that would be agreed to is ever left out.
    var parts: (when: String?, detail: String) {
        let opening = "\"\(name)\" ("
        guard summary.hasPrefix(opening) else { return (nil, summary) }
        let rest = summary.dropFirst(opening.count)
        guard let end = rest.range(of: "): ") else { return (nil, summary) }
        return (String(rest[..<end.lowerBound]), String(rest[end.upperBound...]))
    }
}

extension PendingControl {
    /// An approval that lists jobs, which has to be read and chosen in the chat.
    var choosesJobs: Bool { !jobs.isEmpty || jobsUnreadable }

    /// What Hermes says under the list: why the bot suggests them, and by when to answer. All of its words when the
    /// list can't be told apart from them.
    var jobsNote: String {
        let words = description ?? ""
        guard let last = jobs.last, let end = words.range(of: "\(last.index). \(last.summary)", options: .backwards) else { return words }
        return words[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The Allow button's words, which say how many jobs it schedules: a long list runs off the screen.
    func allowTitle(leavingOut: Set<Int>) -> String {
        let kept = jobs.count { !leavingOut.contains($0.index) }
        if kept == 0 { return "Allow" }
        return kept < jobs.count ? "Allow \(kept) of \(jobs.count)" : kept == 1 ? "Allow" : "Allow all \(kept)"
    }

    /// The jobs to send with an Allow, once those left out are taken away. Nil for anything but an Allow of an
    /// approval that lists jobs.
    func kept(choice: String?, leavingOut: Set<Int>) -> [Int]? {
        guard choosesJobs, let choice, choice != "deny" else { return nil }
        return jobsUnreadable ? [] : jobs.map(\.index).filter { !leavingOut.contains($0) }
    }
}

/// Where a routine's results go, from Hermes's `deliver`.
struct RoutineDelivery: Equatable {
    /// The bot's own chat, where a result notifies or waits as a message.
    static let chat = "bot-chat"

    private let places: [String]

    init(_ deliver: String?) {
        places = (deliver ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.lowercased() != "local" }
    }

    /// Hermes saves the result and sends it nowhere.
    var isKept: Bool { places.isEmpty }

    /// In words, such as "Sales's chat and Telegram". An address or a chat's ID is never shown.
    func words(profile: String, name: (String) -> String) -> String {
        guard !isKept else { return "Kept inside Hermes" }
        var said: [String] = []
        for place in places {
            let parts = place.split(separator: ":", maxSplits: 1).map(String.init)
            let kind = parts.first?.lowercased() ?? "", rest = parts.count > 1 ? parts[1] : nil
            let word = switch kind {
            case Self.chat: "\(name(rest ?? profile))'s chat"
            case "origin": "the chat it was set up in"
            case "inbox": "Hermes's Inbox on the computer"
            case "all": "all your connected messaging apps"
            case "room": "a group"
            case "sms": "SMS"
            case "whatsapp": "WhatsApp"
            case "imessage": "iMessage"
            default: kind.replacing("_", with: " ").capitalized
            }
            if !said.contains(word) { said.append(word) }
        }
        let all = said.formatted(.list(type: .and).locale(Locale(identifier: "en_US")))
        return all.prefix(1).uppercased() + all.dropFirst()
    }

    /// The bot's own chat is among them.
    func reachesChat(of profile: String) -> Bool {
        places.contains { place in
            let parts = place.split(separator: ":", maxSplits: 1).map { $0.lowercased() }
            return parts.first == Self.chat && (parts.count == 1 || parts[1] == profile.lowercased())
        }
    }
}

/// Text that Hermes sometimes stores as a list. Read loosely, so one odd routine doesn't lose the others.
@propertyWrapper struct CommaSeparated: Decodable, Sendable {
    var wrappedValue: String?

    init(wrappedValue: String?) { self.wrappedValue = wrappedValue }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        wrappedValue = (try? value.decode(String.self)) ?? (try? value.decode([String].self))?.joined(separator: ",")
    }
}

extension KeyedDecodingContainer {
    func decode(_ type: CommaSeparated.Type, forKey key: Key) throws -> CommaSeparated {
        try decodeIfPresent(type, forKey: key) ?? CommaSeparated(wrappedValue: nil)
    }
}
