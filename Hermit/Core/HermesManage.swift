import Foundation

/// Restarting Hermes once its bots are quiet, as the bridge last saw it.
struct HermesRestart: Decodable, Equatable, Sendable {
    struct Bot: Decodable, Equatable, Sendable {
        let profile: String
        var name: String?
    }

    var can: Bool
    /// Why it can't be done here, and what to run instead.
    var cannot: String?
    var command: String?
    /// "waiting", "restarting", "late", "back", "cancelled" or "failed". Nil when there hasn't been one.
    var stage: String?
    var since: Double?
    var why: String?
    /// The bots it's waiting for, and whether it's waiting for anything that names none.
    var bots: [Bot]?
    var more: Bool?
    /// Bots that run a Hermes of their own, which stays as it is.
    var apart: [String]?

    var waiting: Bool { stage == "waiting" }
    var going: Bool { ["waiting", "restarting", "late"].contains(stage) }
    /// How long to leave it before looking again, while there's something to follow.
    var lookAgain: Duration? { stage == "late" ? .seconds(10) : going ? .seconds(2) : nil }
    /// An older bridge, or a Hermes too old for it, has nothing to show.
    var hasSomething: Bool { can || cannot != nil || stage != nil }

    /// How it's going, or how it went for a while after. Nil when there's nothing to say.
    func status(now: Date = .now, name: (Bot) -> String) -> HermesHealth.Step? {
        let recent = since.map { now.timeIntervalSince1970 - $0 < 15 * 60 } ?? false
        switch stage {
        case "waiting":
            let names = HermesHealth.list((bots ?? []).map(name))
            return .init(title: !names.isEmpty ? "Waiting for \(names)" : more == true ? "Waiting for work to finish" : "Waiting for a quiet moment",
                         detail: "Nothing is cut off. Hermes restarts as soon as nothing is running.")
        case "restarting":
            return .init(title: "Restarting Hermes", detail: "Your bots are away for about a minute.")
        case "late":
            return .init(title: "Hermes hasn't come back yet", detail: "It's taking longer than it should. Hermit is still looking."
                         + (command == nil ? "" : " To start it yourself, \(HermesHealth.run(on: Host.name))"), command: command)
        case "back" where recent: return .init(title: "Hermes is back", detail: "It restarted, and your bots can answer again.")
        case "cancelled" where recent: return .init(title: "Restart cancelled", detail: "Hermes wasn't restarted.")
        case "failed" where recent: return .init(title: "Hermes wasn't restarted", detail: why ?? "Try again in a minute.")
        default: return nil
        }
    }

    /// What the confirmation says will happen.
    func warning(name: (String) -> String) -> String {
        let others = HermesHealth.list((apart ?? []).map(name))
        return "Bots finish what they're doing first. Then they're away for about a minute. Anything they left running in the background stops, and so do their browsers."
            + (others.isEmpty ? "" : " \(others) \(apart?.count == 1 ? "runs a Hermes of its own, which isn't" : "run a Hermes of their own, which aren't") restarted.")
    }
}

/// Who is waiting to message a bot from another app, and who already may.
struct HermesPeople: Decodable, Equatable, Sendable {
    struct Person: Decodable, Equatable, Identifiable, Sendable {
        /// Names this one request or entry as it was shown. It stops working once that changes.
        let id: String
        let profile: String
        var app: String?
        /// What they called themselves, or nil.
        var name: String?
        var account: String?
        var at: Double?

        /// Kept apart from the words around it, since a name may be written in either direction.
        var shownName: String { name.map { "\u{2068}\($0)\u{2069}" } ?? "Someone with no name" }
        var appName: String { HermesPeople.appName(app) }
        private var who: String { account.map { "\(appName) account \u{2068}\($0)\u{2069}" } ?? appName }

        func line(bot: String, waiting: Bool) -> String {
            let day = at.map { Date(timeIntervalSince1970: $0) }
            let when = day.map { waiting ? "Asked \($0.formatted(.relative(presentation: .named)))" : "Allowed \($0.formatted(date: .abbreviated, time: .omitted))" }
            return [waiting ? "Wants to message \(bot)" : "Can message \(bot)", who, when].compactMap { $0 }.joined(separator: " · ")
        }

        func approving(bot: String) -> (title: String, detail: String) {
            ("Let \(shownName) message \(bot)?",
             "They'll be able to message \(bot) from \(appName), ask for anything it can do, and answer its requests for approval in their own chat. "
                + (name == nil ? "They gave no name" : "They chose that name themselves") + ", so check it's who you expect: \(who).")
        }

        func removing(bot: String) -> (title: String, detail: String) {
            ("Remove \(shownName)?", "They won't be able to message \(bot) from \(appName) until they ask again and you approve them. \(who).")
        }
    }

    /// False where Hermes can't say, and then there's nothing to show.
    var known: Bool
    var waiting: [Person]
    var allowed: [Person]
    /// Bots whose list couldn't be read.
    var unread: [String]?

    static func appName(_ app: String?) -> String {
        guard let app, !app.isEmpty else { return "another app" }
        let known = ["telegram": "Telegram", "discord": "Discord", "slack": "Slack", "whatsapp": "WhatsApp", "whatsapp_cloud": "WhatsApp",
                     "signal": "Signal", "matrix": "Matrix", "sms": "SMS", "email": "email", "bluebubbles": "iMessage", "imessage": "iMessage"]
        return known[app] ?? app.replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// What removing someone leaves to know, when Hermes may still let them in.
    static func removed(_ still: String?, bot: String) -> String {
        switch still {
        case "restart": "Removed. Hermes may still let them message \(bot) until it restarts."
        case "settings": "Removed, but another Hermes setting still lets them message \(bot). Look at who it allows on your \(Host.name)."
        default: "Removed. They can't message \(bot) any more."
        }
    }
}
