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
                         detail: "Hermes waits until nothing is running, then restarts.")
        case "restarting":
            return .init(title: "Restarting Hermes", detail: "Your bots are away for a minute or two.")
        case "late":
            return .init(title: "Hermes hasn't come back yet", detail: "It's taking longer than it should. Hermit is still looking."
                         + (command == nil ? "" : " To start it yourself, \(HermesHealth.run(on: Host.name))"), command: command)
        case "back" where recent: return .init(title: "Hermes is back", detail: "")  // the page's own check says which bots answer
        case "cancelled" where recent: return .init(title: "Restart cancelled", detail: "Hermes wasn't restarted.")
        case "failed" where recent: return .init(title: "Hermes wasn't restarted", detail: why ?? "Try again in a minute.")
        default: return nil
        }
    }

    /// What the confirmation says will happen.
    func warning(name: (String) -> String) -> String {
        let others = HermesHealth.list((apart ?? []).map(name))
        return "Hermes waits until nothing is running. Then your bots are away for a minute or two. Anything they left running in the background stops, and so do their browsers."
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
             "They can ask \(bot) for anything it can do, and use all its commands from \(appName). That includes turning off its approval requests and restarting Hermes. "
                + (name == nil ? "They gave no name" : "They chose that name themselves") + ", so check it's who you expect: \(who).")
        }

        func removing(bot: String) -> (title: String, detail: String) {
            ("Remove \(shownName)?", "They'll need your approval again to message \(bot) from \(appName), unless another Hermes setting, such as a role or a group, lets them in. \(who).")
        }
    }

    /// False where Hermes can't say, and then there's nothing to show.
    var known: Bool
    var waiting: [Person]
    var allowed: [Person]
    /// Bots whose list couldn't be read.
    var unread: [String]?
    /// How many more are allowed than are listed.
    var hidden: Int?

    var leftOut: String? {
        guard let hidden, hidden > 0 else { return nil }
        return "\(hidden) more \(hidden == 1 ? "person is" : "people are") allowed but not shown. To see everyone a bot allows, run \u{201C}hermes -p <bot> pairing list\u{201D} on your \(Host.name)."
    }

    static func appName(_ app: String?) -> String {
        guard let app, !app.isEmpty else { return "another app" }
        let known = ["telegram": "Telegram", "discord": "Discord", "slack": "Slack", "whatsapp": "WhatsApp", "whatsapp_cloud": "WhatsApp",
                     "signal": "Signal", "matrix": "Matrix", "sms": "SMS", "email": "email", "bluebubbles": "iMessage", "imessage": "iMessage"]
        return known[app] ?? app.replacingOccurrences(of: "_", with: " ").capitalized
    }

    /// What removing someone leaves to know, when Hermes may still let them in.
    static func removed(_ still: String?, bot: String) -> String {
        let removed = "Removed from the people approved for \(bot)."
        return switch still {
        case "restart": "\(removed) Hermes may still let them in until it restarts."
        case "settings": "\(removed) Another Hermes setting still lets them in. Look at who it allows on your \(Host.name)."
        case "list": "That didn't fully work. Their approval is gone, but Hermes couldn't take them off its list of allowed people, so they can still message \(bot)."
        default: "\(removed) Another Hermes setting, such as a role or a group, could still let them in."
        }
    }
}

/// The restart as the page shows it. Only the newest look or request counts.
@MainActor @Observable final class HermesRestartWatch {
    private(set) var restart: HermesRestart?
    /// Why this device can't, in the bridge's words.
    private(set) var refused: String?
    private(set) var problem: String?
    private(set) var sending = false
    /// A restart was going when last seen, and the last look failed.
    private(set) var lost = false
    /// Goes up with each request, so following starts over at its own pace instead of after a long wait.
    private(set) var sent = 0
    /// Goes up each time Hermes is seen to have come back.
    private(set) var returns = 0
    private var turn = 0
    private var stage: String?

    var lookAgain: Duration { lost ? .seconds(2) : restart?.lookAgain ?? .seconds(30) }

    func look(_ api: HermesAPI) async {
        turn += 1
        let mine = turn
        do {
            let found = try await api.hermesRestart()
            guard mine == turn, !Task.isCancelled else { return }
            show(found)
        } catch {
            guard mine == turn, !Task.isCancelled else { return }
            // What was seen before may not be so now, so it goes, and its buttons with it.
            let barred = (error as? APIError)?.status == 403
            refused = barred ? error.localizedDescription : nil
            lost = !barred && (lost || restart?.going == true)
            restart = nil
        }
    }

    func send(cancel: Bool, _ api: HermesAPI) async {
        guard !sending else { return }
        sending = true
        problem = nil
        turn += 1
        do { show(try await api.restartHermes(cancel: cancel)) } catch { problem = AppStore.friendly(error) }
        sending = false
        sent += 1
    }

    private func show(_ found: HermesRestart?) {
        refused = nil
        lost = false
        restart = found
        if let stage, stage != "back", found?.stage == "back" { returns += 1 }
        stage = found?.stage
    }
}

/// Who may message a bot, as the page shows it.
@MainActor @Observable final class HermesPeopleWatch {
    private(set) var people: HermesPeople?
    /// The one being approved or removed.
    private(set) var answering: String?
    /// How the last approval or removal went, until the next look.
    private(set) var note: String?
    private(set) var problem: String?
    /// Goes up with each answer, which has already looked again.
    private(set) var answers = 0
    private var turn = 0

    func look(_ api: HermesAPI) async { await look(api, saying: nil) }

    private func look(_ api: HermesAPI, saying words: String?) async {
        turn += 1
        let mine = turn
        var found: HermesPeople?, trouble: String?
        do { found = try await api.hermesPeople() } catch {
            // A device that may not is told by the restart above, and when nothing answers the top of the page says so.
            if (error as? APIError)?.status != 403, !(error is URLError) {
                trouble = "Couldn't see who may message your bots. \(AppStore.friendly(error))"
            }
        }
        guard mine == turn, !Task.isCancelled else { return }
        people = found
        problem = trouble
        note = words
    }

    func answer(_ person: HermesPeople.Person, approve: Bool, bot: String, _ api: HermesAPI) async {
        guard answering == nil else { return }
        answering = person.id
        turn += 1  // a look that began before this is out of date
        do {
            let still = try await api.answerPerson(person, approve: approve)
            note = approve ? "\(person.shownName) can message \(bot) now." : HermesPeople.removed(still, bot: bot)
        } catch {
            note = AppStore.friendly(error)
        }
        await look(api, saying: note)
        answering = nil
        answers += 1
    }
}
