import Foundation

/// What the Mac reports about one chat. Equatable so a poll that brings nothing new leaves Home alone:
/// an `@Observable` property only skips telling its views when the new value equals the old one.
struct InboxState: Decodable, Equatable, Sendable {
    struct Need: Decodable, Hashable, Sendable {
        let kind: String
        let title: String
        /// The card's message ID, so the chat can find it. Approvals have none.
        var card: String? = nil
        /// The card itself, from the Mac: shown when the chat can't, because compacting hid its row or it's
        /// further back than the chat loads. Nil from an older Mac, for a very large card, or one that won't read.
        var full: RichCard? = nil
        /// The day it's for, as YYYY-MM-DD, when it has one. See `CardDay`.
        var due: String? = nil
        /// An approval's ID and turn, for Allow and Deny on a widget. Nil for a question, or from an older Mac.
        var prompt: String? = nil
        var generation: Int? = nil

        init(kind: String, title: String, card: String? = nil, full: RichCard? = nil, due: String? = nil) {
            self.kind = kind
            self.title = title
            self.card = card
            self.full = full
            self.due = due
        }

        private enum CodingKeys: String, CodingKey { case kind, title, card, full, due, prompt, generation }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            kind = try values.decode(String.self, forKey: .kind)
            title = try values.decode(String.self, forKey: .title)
            card = try values.decodeIfPresent(String.self, forKey: .card)
            // A card this build can't read still waits, by its title.
            full = try? values.decodeIfPresent(RichCard.self, forKey: .full)
            due = try? values.decodeIfPresent(String.self, forKey: .due)
            prompt = try? values.decodeIfPresent(String.self, forKey: .prompt)
            generation = try? values.decodeIfPresent(Int.self, forKey: .generation)
        }

        static func == (lhs: Need, rhs: Need) -> Bool {
            lhs.kind == rhs.kind && lhs.title == rhs.title && lhs.card == rhs.card && lhs.full == rhs.full && lhs.due == rhs.due
                && lhs.prompt == rhs.prompt && lhs.generation == rhs.generation
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(kind)
            hasher.combine(title)
            hasher.combine(card)
        }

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
    var needs: [Need]
    /// Cards put off until their day, soonest first: not waiting, not counted. Nil from a Mac that doesn't know
    /// about days, where cards can't be moved.
    var upcoming: [Need]? = nil
    /// The step a working bot is on, and what it was given.
    var tool: String? = nil
    var detail: String? = nil
    /// What waits or was just said is about a private project, so the widgets leave it out.
    var `private`: Bool? = nil
}

extension InboxState {
    /// The card put off until `day`, or back among those waiting when it's nil.
    func moving(card: String, to day: String?) -> InboxState {
        guard var need = (needs + (upcoming ?? [])).first(where: { $0.card == card }) else { return self }
        need.due = day
        var next = self
        next.needs = needs.filter { $0.card != card } + (day == nil ? [need] : [])
        next.upcoming = ((upcoming ?? []).filter { $0.card != card } + (day == nil ? [] : [need]))
            .sorted { ($0.due ?? "") < ($1.due ?? "") }
        return next
    }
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
    /// About a private project: shown in the app, not on the Lock Screen.
    var isPrivate = false

    /// What a widget may show of it: the need, and the latest message.
    func onWidgets(preview: String) -> (need: String?, preview: String) {
        guard isPrivate else { return (needs.first?.label, preview) }
        return (needs.first.map { $0.kind == "approval" ? $0.label : "Waiting on you" }, "Something private")
    }

    /// The approval a widget can answer: the first thing waiting, when its words can be shown there.
    /// Only what can be read can be allowed, so a private one opens the app instead.
    func approval(session: String?) -> InboxSnapshot.Approval? {
        guard !isPrivate, let need = needs.first, need.kind == "approval", !need.title.isEmpty, let session,
              let prompt = need.prompt, let generation = need.generation else { return nil }
        return .init(session: session, prompt: prompt, generation: generation, detail: need.title)
    }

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
