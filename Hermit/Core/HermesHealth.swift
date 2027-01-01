import Foundation
import Observation

/// Whether Hermes is well, as the bridge saw it: each bot, and the sign-ins Hermes says are over. It only looks.
struct HermesHealth: Decodable, Equatable, Sendable {
    struct Bot: Decodable, Equatable, Sendable {
        let profile: String
        var name: String?
        /// "yes", "no" when Hermes isn't running for it, "stuck" when it took too long, "unserved" when Hermes runs but
        /// not for this bot. Nil, or a word this app doesn't know, isn't known.
        var answers: String?
        /// What to run on the computer about it. Nil when no one command would help.
        var fix: String?
        var pausedItself: Bool?
        var pausedWithAll: Bool?
        var resume: String?

        var paused: Bool { pausedItself == true || pausedWithAll == true }
        var known: Bool { ["yes", "no", "stuck", "unserved"].contains(answers) && pausedItself != nil && pausedWithAll != nil }

        /// A word or two for the list of bots. A pause never reads as stopped, since chats here go on.
        var state: String {
            switch answers {
            case "yes": paused ? "Paused" : "Answering"
            case "no": "Not running"
            case "stuck", "unserved": "Not answering"
            default: "Not known"
            }
        }

        var note: String? {
            guard answers == "yes" else { return nil }
            if paused { return "Chats in Hermit still work" }
            return known ? nil : "Whether it's paused isn't known"
        }
    }

    struct SignIn: Decodable, Equatable, Sendable {
        /// Nil for one the bridge won't name, such as someone's own server.
        var provider: String?
        /// False when Hermes doesn't say, which is never the same as fine.
        let needed: Bool
        /// The provider stopped offering this sign-in, so there's no signing in again.
        var ended: Bool?
        var command: String?
        /// The bots whose main model uses it.
        var bots: [String]
    }

    /// One thing to do, and what to run for it.
    struct Step: Equatable, Sendable {
        let title: String
        let detail: String
        var command: String?
    }

    var checked: Double
    var bots: [Bot]
    var signIns: [SignIn]

    static let tooOld = "Your Hermit plugin is too old to check Hermes. Update it in Settings, under Hermit plugin, then look here again."

    /// What one key was told. Kept flat on purpose: as a `Result` of an optional, Swift 6.4's optimizer lost every answer on
    /// its way out of the task group, so a release build said the plugin was too old. Debug builds were fine.
    private enum Answer: Sendable {
        case found(HermesHealth), tooOld, failed(String, any Error)
    }

    /// Asks with each key at once. A device's own key hears about every bot, so it's the only one. With several bots' keys,
    /// one that's refused leaves its bot not known, and only all of them failing is a failure. Nil from an older bridge.
    static func ask(_ apis: [HermesAPI]) async throws -> HermesHealth? {
        let answers = await withTaskGroup(of: Answer.self) { group in
            for api in apis {
                group.addTask {
                    do { return try await api.hermesHealth().map { .found($0) } ?? .tooOld } catch { return .failed(api.profile, error) }
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
        var parts: [HermesHealth] = [], unknown: [Bot] = [], failure: (any Error)?
        for answer in answers {
            switch answer {
            case .found(let part): parts.append(part)
            case .tooOld: return nil
            case .failed(let profile, let error): unknown.append(Bot(profile: profile)); failure = error
            }
        }
        if parts.isEmpty, let failure { throw failure }
        return merged(parts + (unknown.isEmpty ? [] : [HermesHealth(checked: Date.now.timeIntervalSince1970, bots: unknown, signIns: [])]))
    }

    /// A device that still holds each bot's key is told about one bot at a time, so its answers are put together.
    static func merged(_ parts: [HermesHealth]) -> HermesHealth? {
        guard var all = parts.first else { return nil }
        for part in parts.dropFirst() {
            all.checked = min(all.checked, part.checked)
            all.bots += part.bots.filter { bot in !all.bots.contains { $0.profile == bot.profile } }
            for signIn in part.signIns {
                if let same = all.signIns.firstIndex(where: { $0.provider == signIn.provider && $0.command == signIn.command }) {
                    all.signIns[same].bots += signIn.bots.filter { !all.signIns[same].bots.contains($0) }
                } else {
                    all.signIns.append(signIn)
                }
            }
        }
        return all
    }

    /// Whether Hermes itself is up, from what its bots said.
    var running: String {
        if bots.contains(where: { ["yes", "unserved"].contains($0.answers) }) { return "Running" }
        if bots.isEmpty || bots.contains(where: { !["no", "stuck"].contains($0.answers) }) { return "Not known" }
        return bots.contains { $0.answers == "stuck" } ? "Not answering" : "Not running"
    }

    func summary(steps: Int, compatible: Bool?, now: Date = .now) -> String {
        let known = compatible != nil && !bots.isEmpty && bots.allSatisfy(\.known)
        // A key or sign-in Hermes doesn't track isn't something wrong with the check, and `unknownSignIns` explains it.
        let found = steps == 1 ? "1 thing needs attention." : steps > 1 ? "\(steps) things need attention."
            : !known ? "No problems found, but some of this isn't known."
            : signIns.allSatisfy(\.needed) ? "Nothing needs attention." : "No problems found."
        return "\(found) Checked \(Self.when(Date(timeIntervalSince1970: checked), now: now))."
    }

    /// For when it couldn't look: that, and when it last did. What it saw then isn't shown, since it may not be so now.
    static func notChecked(since last: Date?, now: Date = .now) -> String {
        "Hermes couldn't be checked just now." + (last.map { " Last checked \(when($0, now: now))." } ?? "")
    }

    /// While it looks again, so what it saw before doesn't read as now.
    static func checking(since last: Date?, now: Date = .now) -> String {
        "Checking now." + (last.map { " Last checked \(when($0, now: now))." } ?? "")
    }

    /// "at 9:41", with the day when it wasn't today.
    static func when(_ date: Date, now: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        return Calendar.current.isDate(date, inSameDayAs: now) ? "at \(time)"
            : "on \(date.formatted(.dateTime.weekday(.wide).day().month(.wide))) at \(time)"
    }

    /// The providers Hermes can't speak for, in one line.
    var unknownSignIns: String? {
        let unknown = signIns.filter { !$0.needed }
        guard !unknown.isEmpty else { return nil }
        let names = Set(unknown.compactMap(\.provider)).sorted() + (unknown.contains { $0.provider == nil } ? ["another provider"] : [])
        return "Hermes doesn't say whether your sign-in or key for \(names.formatted(.list(type: .or).locale(Self.english))) still works. If a bot can't answer, its chat usually says why."
    }

    /// What's wrong and what to do, the most serious first. `name` gives a bot's name and `host` is "Mac" or "server".
    func steps(compatibility problem: String?, host: String, name: (Bot) -> String) -> [Step] {
        let run = Self.run(on: host)
        var steps: [Step] = []
        if let problem { steps.append(Step(title: "Hermes and Hermit don't match", detail: problem)) }

        func each(_ answer: String, _ step: ([Bot], String?) -> Step) {
            let those = bots.filter { $0.answers == answer }
            var fixes: [String?] = []
            for bot in those where !fixes.contains(bot.fix) { fixes.append(bot.fix) }
            steps += fixes.map { fix in step(those.filter { $0.fix == fix }, fix) }
        }
        func names(_ some: [Bot]) -> String { Self.list(some.map(name)) }
        each("no") { some, fix in
            Step(title: "\(names(some)) \(some.count == 1 ? "isn't" : "aren't") running",
                 detail: "Hermes is off for \(some.count == 1 ? "this bot" : "these bots"), so chats and routines don't work. "
                    + (fix == nil ? "Start Hermes on your \(host) the way it was first set up." : "To start it, \(run)"), command: fix)
        }
        each("stuck") { some, fix in
            Step(title: "\(names(some)) \(some.count == 1 ? "isn't" : "aren't") answering",
                 detail: "Hermes took too long to answer for \(some.count == 1 ? "this bot" : "these bots"). It may be busy, so check again in a minute."
                    + (fix == nil ? "" : " If it stays like this, restarting Hermes may help, though it can interrupt a bot that's working. To restart it, \(run)"),
                 command: fix)
        }
        each("unserved") { some, fix in
            Step(title: "Hermes isn't answering for \(names(some))",
                 detail: "Hermes is running, but not for \(some.count == 1 ? "this bot" : "these bots"). To see which bots it runs, \(run)", command: fix)
        }
        for signIn in signIns where signIn.needed {
            let provider = signIn.provider ?? "a provider"
            let users = bots.filter { signIn.bots.contains($0.profile) }
            let who = users.isEmpty ? "Anything that uses it" : names(users)
            steps.append(signIn.ended == true
                ? Step(title: "\(provider) needs replacing",
                       detail: "\(provider) no longer offers this sign-in, so \(users.isEmpty ? "anything that uses it has" : "\(who) \(users.count == 1 ? "has" : "have")") to change. To choose another model, \(run)",
                       command: signIn.command)
                : Step(title: "Sign in to \(provider) again",
                       detail: "\(who) can't use \(provider) until you do. To sign in, \(run)", command: signIn.command))
        }
        func working(_ some: [Bot]) -> String {
            some.allSatisfy { $0.answers == "yes" } ? "Chats in Hermit still work, and work already going carries on." : "Work already going carries on."
        }
        if bots.contains(where: { $0.pausedWithAll == true }) {
            steps.append(Step(title: "Every bot is paused",
                              detail: "Routines and the task board (Kanban) aren't starting anything. Messages from other apps, such as Telegram, mostly get a note that Hermes is paused. \(working(bots)) To lift the pause, \(run)",
                              command: "hermes -p default resume"))
        }
        for bot in bots where bot.pausedItself == true {
            let also = bot.pausedWithAll == true ? " It lifts the pause on every bot too." : ""
            steps.append(Step(title: "\(name(bot)) is paused\(bot.pausedWithAll == true ? " by itself too" : "")",
                              detail: "Its routines aren't starting. Messages to it from other apps, such as Telegram, mostly get a note that it's paused. \(working([bot])) To lift the pause, \(run)\(also)",
                              command: bot.resume))
        }
        return steps
    }

    static func run(on host: String) -> String {
        host == "Mac" ? "open Terminal on your Mac and run this." : "run this on your \(host)."
    }

    private static let english = Locale(identifier: "en_US")
    /// "Sales, Family and 3 others", so a long list of bots doesn't fill the page.
    static func list(_ names: [String]) -> String {
        let shown = names.count > 4 ? Array(names.prefix(3)) + ["\(names.count - 3) others"] : names
        return shown.count < 2 ? shown.first ?? "" : shown.dropLast().joined(separator: ", ") + " and " + shown[shown.count - 1]
    }
}

/// What the Hermes page knows, and looking again. Only the newest look counts, so a slow one never brings back an old answer.
@MainActor @Observable final class HermesCheck {
    private(set) var health: HermesHealth?
    private(set) var hermes: BridgeStatus.Hermes?
    private(set) var reached = true
    private(set) var loading = true
    private(set) var note: String?
    private(set) var lastChecked: Date?
    /// Goes up with each look, so the rest of the page looks again too.
    private(set) var looks = 0

    /// The plugin was too old or it couldn't look, so there's a button to try again.
    var canCheckAgain: Bool { !loading && health == nil }

    /// `asking` has a device's own key, or each bot's.
    func look(_ asking: [HermesAPI]) async {
        looks += 1
        let look = looks
        loading = true
        note = nil
        async let answered = try? asking.first?.bridgeStatus()
        var found: HermesHealth?, failure: (any Error)?
        do { found = try await HermesHealth.ask(asking) } catch { failure = error }
        let status = await answered
        // Cut short, as when the page closes: the next look says.
        guard look == looks, !Task.isCancelled else { return }
        loading = false
        hermes = status?.hermes
        // After a failure, what was seen before may not be so now, so only the time it was seen stays.
        health = found
        reached = !(failure is URLError)
        if let failure {
            note = "\(HermesHealth.notChecked(since: lastChecked)) \(AppStore.friendly(failure))"
        } else if let found {
            lastChecked = Date(timeIntervalSince1970: found.checked)
        } else {
            note = HermesHealth.tooOld
        }
    }
}
