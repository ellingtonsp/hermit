import Foundation

/// What the Mac reports about one chat. Equatable so a poll that brings nothing new leaves Home alone:
/// an `@Observable` property only skips telling its views when the new value equals the old one.
struct InboxState: Decodable, Equatable, Sendable {
    struct Need: Decodable, Hashable, Sendable {
        let kind: String
        let title: String
        /// The card's message ID, so the chat can find it. Approvals have none.
        var card: String? = nil

        /// Shown on the row in place of the latest message.
        var label: String {
            switch kind {
            case "approval": "Needs your OK"
            case "question": title.isEmpty ? "Waiting on your answer" : "Waiting on you: \(title)"
            case "draft": title.isEmpty ? "Draft ready" : "Draft ready: \(title)"
            default: title.isEmpty ? "Waiting on you" : title
            }
        }
    }

    let session: String
    var unread: Int
    let working: Bool
    let needs: [Need]
    /// The step a working bot is on, and what it was given.
    var tool: String? = nil
    var detail: String? = nil
}

struct InboxStates: Decodable, Sendable { let items: [InboxState] }

/// Groups live in Hermes, so how you've filed them stays on the phone.
struct GroupPrefs: Codable, Sendable {
    var pinned = false
    var hidden = false
    var markedUnread = false
    var lastRead: Double?
}

/// One row in the inbox, either a bot or a group.
struct InboxEntry: Identifiable {
    enum Item: Hashable {
        case bot(Bot)
        case group(GroupRoom)
    }

    let item: Item
    var pinned = false
    var hidden = false
    var date: Date?
    var unread = 0
    var working = false
    var needs: [InboxState.Need] = []
    var tool: String?

    var id: String {
        switch item {
        case .bot(let bot): "bot-\(bot.id)"
        case .group(let room): "group-\(room.id)"
        }
    }

    var name: String {
        switch item {
        case .bot(let bot): bot.name
        case .group(let room): room.name
        }
    }

    /// Most recent first. A stable sort, so rows with the same date stay put.
    static func sorted(_ entries: [InboxEntry]) -> [InboxEntry] {
        entries.enumerated().sorted { left, right in
            let leftDate = left.element.date ?? .distantPast, rightDate = right.element.date ?? .distantPast
            return leftDate == rightDate ? left.offset < right.offset : leftDate > rightDate
        }.map(\.element)
    }

    /// Splits entries the way Home shows them. Needs You and search ignore pins and show one flat list.
    static func sections(_ entries: [InboxEntry]) -> (pinned: [InboxEntry], rows: [InboxEntry], hidden: [InboxEntry]) {
        let shown = entries.filter { !$0.hidden }
        return (shown.filter(\.pinned), shown.filter { !$0.pinned }, entries.filter(\.hidden))
    }
}
