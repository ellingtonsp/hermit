import Foundation

/// A small copy of the inbox for the Home and Lock Screen widgets, which run in their own process.
/// The app writes it to the app group whenever the inbox changes.
struct InboxSnapshot: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable, Identifiable {
        var profile: String
        var name: String
        var preview: String
        var unread: Int
        /// What's waiting on you, such as "Needs your OK". Nil when nothing is.
        var need: String?
        var colorHex: String
        /// An approval that can be answered on the widget, with the words to read first. Nil when there's
        /// none, when it's private, or from a build that didn't save one.
        var approval: Approval?
        /// Working on something when the app last looked. Nil from a build that didn't save it.
        var working: Bool?

        var id: String { profile }
    }

    struct Approval: Codable, Equatable, Sendable {
        var session: String
        var prompt: String
        var generation: Int
        var detail: String
        /// Why the last Allow or Deny didn't go through, and when. Nil from a build that didn't save them.
        var problem: String?
        var failedAt: Date?
    }

    /// How long a widget says that an answer didn't go through.
    static let problemLasts: TimeInterval = 5 * 60

    var items: [Item]
    var updated: Date

    /// Bots that need you, or have unread messages, first.
    var waiting: [Item] { items.filter { $0.need != nil || $0.unread > 0 } }

    /// With the approval's failure noted beside its buttons.
    func noting(_ problem: String, prompt: String, at date: Date) -> InboxSnapshot {
        changing(prompt) {
            var approval = $0
            approval.problem = problem
            approval.failedAt = date
            return approval
        }
    }

    /// Without the approval's buttons, once it's answered or no longer waiting.
    func settling(prompt: String) -> InboxSnapshot { changing(prompt) { _ in nil } }

    private func changing(_ prompt: String, _ change: (Approval) -> Approval?) -> InboxSnapshot {
        var copy = self
        for index in copy.items.indices {
            guard let approval = copy.items[index].approval, approval.prompt == prompt else { continue }
            copy.items[index].approval = change(approval)
        }
        return copy
    }

    static let suite = AppIdentity.group
    private static let key = "inboxSnapshot"

    static func load() -> InboxSnapshot? {
        guard let data = UserDefaults(suiteName: suite)?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(InboxSnapshot.self, from: data)
    }

    /// Saves and returns true when something the widgets show has changed.
    @discardableResult
    func save() -> Bool {
        var compared = self
        compared.updated = .distantPast
        if var old = Self.load() {
            old.updated = .distantPast
            if old == compared { return false }
        }
        UserDefaults(suiteName: Self.suite)?.set(try? JSONEncoder().encode(self), forKey: Self.key)
        return true
    }
}
