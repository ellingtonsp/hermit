import Foundation

/// What Siri and Shortcuts say about Hermit without opening it. It answers, approves and sends nothing. Asking
/// what's waiting is the request Home makes, with the same effects on the Mac as opening Hermit.
enum SiriAnswers {
    /// How long the Mac gets to answer. Someone is standing there waiting, and there's a saved copy.
    static let patience: Duration = .seconds(5)

    /// Why nothing can be read out at all, or nil when it can.
    ///
    /// Hermit's own lock hides every chat until Face ID passes in the app. Siri can't ask for that, and an
    /// unlocked phone isn't the same thing, so with the lock on nothing is read, not even how many.
    static func refusal(demo: Bool, paired: Bool, locked: Bool) -> String? {
        if demo { return "Hermit is showing its demo, so there's nothing of yours to read." }
        if !paired { return "Hermit isn't connected to Hermes yet. Open it to set that up." }
        if locked { return "Hermit is locked with Face ID. Open it to see what's there." }
        return nil
    }

    static let signedOut = "Hermit needs you to sign in again. Open it to reconnect."
    static let changed = "Hermit's connection just changed. Ask me again."
    static let unreachable = "I couldn't reach Hermes"

    /// True when the Mac answered and refused. A saved copy isn't read then: this device may have been removed.
    static func isRefusal(_ error: Error) -> Bool { [401, 403].contains((error as? APIError)?.status ?? 0) }

    /// Runs `work`, and gives up on it after `limit`.
    static func within<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask(operation: work)
            group.addTask {
                try await Task.sleep(for: limit)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw URLError(.timedOut) }
            return first
        }
    }

    /// "20 minutes ago", for a saved copy.
    static func age(_ date: Date, now: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "a moment ago" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        return formatter.localizedString(for: date, relativeTo: now)
    }
}

// MARK: - What's waiting

/// What waits on you, from one answer of the Mac's. Kept apart from `InboxSnapshot`, which holds one need for
/// each bot and is also saved when nothing could be checked, so an empty one doesn't mean nothing is waiting.
struct WaitingList: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable {
        var bot: UUID
        var kind: String
        /// Empty when there's none. Never saved: a project can be made private later, and a saved title couldn't tell.
        var title = ""
        var isPrivate = false

        private enum CodingKeys: String, CodingKey { case bot, kind }
    }

    var items: [Item]
    /// The chat each bot was asked about, for those the answer covered.
    var covered: [UUID: String]
    /// When the Mac was asked.
    var checked: Date
}

extension WaitingList {
    /// In the order of `bots`. What's about a private project keeps no words, as on the widgets.
    init(states: [InboxState], bots: [Bot], checked: Date) {
        let latest = Dictionary(states.map { ($0.session, $0) }) { first, _ in first }
        items = []
        covered = [:]
        self.checked = checked
        for bot in bots {
            guard let state = bot.sessionId.flatMap({ latest[$0] }) else { continue }
            covered[bot.id] = state.session
            let isPrivate = state.private == true
            items += state.needs.map { Item(bot: bot.id, kind: $0.kind, title: isPrivate ? "" : $0.title, isPrivate: isPrivate) }
        }
    }

    static let key = "waitingList"
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key) }
    static func forget() { UserDefaults.standard.removeObject(forKey: key) }
    static func load() -> WaitingList? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(WaitingList.self, from: $0) }
    }

    /// How many are read out before the rest are only counted.
    static let read = 3

    /// What Siri says about the bots here now. A hidden bot counts, as it does on Waiting on You, and isn't named.
    /// `fresh` is false for a saved copy, when the Mac couldn't be asked.
    func spoken(bots: [Bot], fresh: Bool, now: Date) -> String {
        let known = Dictionary(uniqueKeysWithValues: bots.map { ($0.id, $0) })
        let here = items.filter { known[$0.bot] != nil }
        let shown = here.filter { known[$0.bot]?.hidden != true }
        let hidden = here.count - shown.count
        // A bot or a chat that's new since isn't covered by what was found then.
        let missed = bots.filter { covered[$0.id] == nil || covered[$0.id] != $0.sessionId }
            .map { $0.hidden == true ? "a bot you've hidden" : Self.name($0.name) }
        if missed.count == bots.count { return Self.unknown }
        let age = SiriAnswers.age(checked, now: now)
        guard !here.isEmpty else {
            if fresh {
                return missed.isEmpty ? "Nothing's waiting on you. You're all caught up."
                    : "I couldn't check \(Self.list(missed)). Nothing's waiting from the others."
            }
            return "\(SiriAnswers.unreachable), so I can't say what's waiting. "
                + (missed.isEmpty ? "Nothing was, \(age)." : "My last check, \(age), missed \(Self.list(missed)).")
        }
        let count = here.count == 1 ? "One thing" : "\(here.count) things"
        let verb = fresh ? (here.count == 1 ? "is" : "are") : (here.count == 1 ? "was" : "were")
        var said = fresh ? [] : ["\(SiriAnswers.unreachable), so this is from \(age)."]
        if shown.isEmpty {
            said.append("\(count) \(verb) waiting on you, from \(hidden == 1 ? "a bot" : "bots") you've hidden.")
        } else {
            said.append("\(count) \(verb) waiting on you.")
            said += shown.prefix(Self.read).map { Self.line($0, name: Self.name(known[$0.bot]?.name ?? "")) }
            if shown.count > Self.read { said.append("And \(shown.count - Self.read) more in Hermit.") }
            if hidden > 0 { said.append("\(hidden) \(hidden == 1 ? "is from a bot" : "are from bots") you've hidden.") }
        }
        if !missed.isEmpty { said.append(fresh ? "I couldn't check \(Self.list(missed))." : "That check missed \(Self.list(missed)).") }
        return said.joined(separator: " ")
    }

    /// Nothing came back and nothing was saved.
    static let unknown = "\(SiriAnswers.unreachable), so I can't say whether anything is waiting. Try again in a minute."

    private static func name(_ name: String) -> String {
        let clean = SpokenText.title(name, limit: 40)
        return clean.isEmpty ? "A bot" : clean
    }

    private static func list(_ names: [String]) -> String {
        names.count > 2 ? "\(names.count) of your bots" : names.joined(separator: " or ")
    }

    private static func line(_ item: Item, name: String) -> String {
        let title = SpokenText.title(item.title)
        switch item.kind {
        case "approval":
            if item.isPrivate { return "\(name) needs your OK on something private." }
            return title.isEmpty ? "\(name) needs your OK." : SpokenText.sentence("\(name) needs your OK: \(title)")
        case _ where item.isPrivate: return "\(name) has something private for you."
        case "question": return title.isEmpty ? "\(name) is waiting on your answer." : SpokenText.sentence("\(name) is asking: \(title)")
        case "draft": return title.isEmpty ? "\(name) has a draft ready." : SpokenText.sentence("\(name) has a draft ready: \(title)")
        default: return title.isEmpty ? "\(name) is waiting on you." : SpokenText.sentence("\(name) is waiting on you: \(title)")
        }
    }
}

extension AppStore {
    /// Why nothing private may be said, asked before the Mac is and again right before saying it: the lock can go on,
    /// and the pairing can change, while an answer is on its way.
    private func refusalToSpeak(pairedTo server: String) -> String? {
        SiriAnswers.refusal(demo: isDemo, paired: isPaired, locked: AppLock.isOn) ?? (server == serverURL ? nil : SiriAnswers.changed)
    }

    /// What's waiting, from the Mac when it answers in time and from the last check when it doesn't.
    func sayWaiting(within limit: Duration = SiriAnswers.patience, now: Date = .now) async -> String {
        let server = serverURL, sessions = inboxSessions
        if let refusal = refusalToSpeak(pairedTo: server) { return refusal }
        guard let api = bridgeAPI else { return SiriAnswers.signedOut }
        let answer: Result<[InboxState], any Error>
        do { answer = .success(try await SiriAnswers.within(limit) { try await api.inbox(sessions) }) } catch { answer = .failure(error) }
        if server == serverURL, case .failure(let error) = answer, SiriAnswers.isRefusal(error) { noteRefused(api.profile) }
        if let refusal = refusalToSpeak(pairedTo: server) { return refusal }
        switch answer {
        case .success(let states):
            noteAnswered(api.profile)
            let list = WaitingList(states: states, bots: sortedBots, checked: now)
            keepWaiting(list)
            return list.spoken(bots: bots, fresh: true, now: now)
        case .failure(let error):
            if SiriAnswers.isRefusal(error) { return SiriAnswers.signedOut }
            guard readsSaved, let saved = WaitingList.load() else { return WaitingList.unknown }
            return saved.spoken(bots: bots, fresh: false, now: now)
        }
    }
}

// MARK: - The morning brief

/// Today's brief, or why there isn't one to read.
enum BriefCheck: Equatable, Sendable {
    case ready(SpokenBrief)
    /// It's being written now.
    case running
    /// Today's run didn't finish.
    case failed
    /// Today's run finished, and its result hasn't reached the chat.
    case undelivered
    case notYet(next: Date?, paused: Bool)
    /// This bot doesn't write the brief.
    case notHere
    case signedOut
    case unreachable

    /// One answer from every bot's. `asked` is how many were asked, since one that didn't answer in time
    /// could be the one that has it.
    static func settle(_ checks: [BriefCheck], asked: Int) -> BriefCheck {
        let ready = checks.compactMap { if case .ready(let brief) = $0 { brief } else { nil } }
        if let latest = ready.max(by: { $0.at < $1.at }) { return .ready(latest) }
        for state in [BriefCheck.running, .failed, .undelivered] where checks.contains(state) { return state }
        if let waiting = checks.first(where: { if case .notYet = $0 { true } else { false } }) { return waiting }
        if checks.contains(.signedOut) { return .signedOut }
        if asked > 0, checks.count == asked, checks.allSatisfy({ $0 == .notHere }) { return .notHere }
        return .unreachable
    }

    /// What Siri says. `saved` is a brief from today found on this device, for when the Mac can't be reached.
    func spoken(saved: SpokenBrief?, now: Date, calendar: Calendar = .current) -> String {
        switch self {
        case .ready(let brief):
            return "Here's your brief from \(Self.clock(brief.at, calendar)). \(brief.words)"
        case .running:
            return "Your morning brief is being written now. Ask me again in a few minutes."
        case .failed:
            return "Today's morning brief didn't finish. Open Hermit to see why."
        case .undelivered:
            return "Today's morning brief was written, but it hasn't reached your chat."
        case .notYet(_, paused: true):
            return "There's no morning brief from today. It's paused in Hermit."
        case .notYet(let next, _):
            guard let next else { return "There's no morning brief from today." }
            guard calendar.isDate(next, inSameDayAs: now) else {
                return next < now ? "There's no morning brief from today."
                    : "There's no morning brief from today. The next one is due \(MorningBrief.words(for: next, now: now, calendar: calendar))."
            }
            return "Today's morning brief isn't here yet." + (next > now ? " It's due at \(Self.clock(next, calendar))." : "")
        case .notHere:
            return "You don't have a morning brief yet. You can turn it on in Hermit's settings."
        case .signedOut:
            return SiriAnswers.signedOut
        case .unreachable:
            guard let saved else { return "\(SiriAnswers.unreachable), so I can't say whether today's brief is ready. Try again in a minute." }
            return "\(SiriAnswers.unreachable), so this is the copy saved here, from \(Self.clock(saved.at, calendar)) today. \(saved.words)"
        }
    }

    private static func clock(_ date: Date, _ calendar: Calendar) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = calendar.timeZone
        return date.formatted(style)
    }
}

struct SpokenBrief: Equatable, Sendable {
    let text: String
    let at: Date

    /// The routine that writes it, as `MorningBriefView` and the Mac name it. Kept here too because that one
    /// belongs to a view, on the main thread, and the chats are read off it.
    static let routine = "Morning brief"

    /// About three quarters of a minute, read aloud.
    static let limit = 700

    var words: String {
        let short = SpokenText.shortened(text, limit: Self.limit)
        if short.text.isEmpty { return "It doesn't read well aloud, so open Hermit to see it." }
        return SpokenText.sentence(short.text) + (short.more ? " The rest is in Hermit." : "")
    }

    /// The latest brief among these rows that came today, by this device's clock and time zone. Hermes hands a
    /// routine's result to the bot as a message that starts with the routine's name, and the brief is what follows
    /// that first line, as the plugin reads it too (`brief_text`). The bot's own reply isn't used: on an older plugin
    /// it's a comment on the brief. Nil when there's none from today, and `failed` when today's only says it failed.
    static func today(in rows: [TranscriptMessage], now: Date, calendar: Calendar = .current) -> BriefCheck? {
        let header = "[Cronjob \"\(SpokenBrief.routine)\""
        var failed = false
        var latest: SpokenBrief?
        for row in rows where row.role == "user" && row.content.hasPrefix(header) {
            guard let at = row.timestamp.map({ Date(timeIntervalSince1970: $0) }), calendar.isDate(at, inSameDayAs: now),
                  let end = row.content.firstIndex(of: "]") else { continue }
            let text = row.content[row.content.index(after: end)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty || ChatModel.isSilentReply(text, kind: nil) { continue }
            // Hermes's own notice, such as "⚠️ Cron 'Morning brief' failed: …", comes the same way.
            if text.unicodeScalars.first == "\u{26A0}", text.drop(while: { !$0.isLetter }).hasPrefix("Cron ") { failed = true; continue }
            if at >= latest?.at ?? .distantPast { latest = SpokenBrief(text: text, at: at) }
        }
        return latest.map(BriefCheck.ready) ?? (failed ? .failed : nil)
    }

    /// Today's from a bot's chat, going back until a row from before today. On a busy day it's a long way up.
    private static func today(in api: HermesAPI, now: Date, calendar: Calendar) async throws -> BriefCheck? {
        guard let chat = try await api.existingBotChat() else { return nil }
        let midnight = calendar.startOfDay(for: now).timeIntervalSince1970
        var offset = 0
        while true {
            let rows = try await api.olderMessages(session: chat.id, offset: offset, limit: offset == 0 ? 60 : 200)
            if let found = today(in: rows, now: now, calendar: calendar) { return found }
            if rows.isEmpty || rows.contains(where: { ($0.timestamp ?? .infinity) < midnight }) { return nil }
            offset += rows.count
        }
    }

    /// Whether one bot writes the brief, and today's if it has come.
    static func check(_ api: HermesAPI, now: Date, calendar: Calendar = .current) async -> BriefCheck {
        do {
            guard let job = try await api.jobs(includingOff: true).first(where: { $0.name == SpokenBrief.routine }) else { return .notHere }
            let found = try await today(in: api, now: now, calendar: calendar)
            let ranToday = job.lastRun.map { calendar.isDate($0, inSameDayAs: now) }
            if case .ready(let brief) = found {
                // One held up overnight is delivered today and was written yesterday. The last run is only noted once
                // its brief is delivered, so for a moment today's own belongs to the run still going.
                if ranToday != false { return .ready(brief) }
                if let began = job.liveExecution?.began, brief.at >= began { return .ready(brief) }
            }
            if job.liveExecution != nil { return .running }
            if ranToday == true, let status = job.lastStatus, status != "ok" {
                return status.hasPrefix("delivery_") ? .undelivered : .failed
            }
            if found == .failed, ranToday != false { return .failed }
            return .notYet(next: job.nextRun, paused: job.isPaused)
        } catch {
            return SiriAnswers.isRefusal(error) ? .signedOut : .unreachable
        }
    }
}

extension AppStore {
    /// Today's brief from whichever bot writes it, or from a chat saved here when the Mac can't be reached.
    func sayBrief(within limit: Duration = SiriAnswers.patience, now: Date = .now) async -> String {
        let server = serverURL
        if let refusal = refusalToSpeak(pairedTo: server) { return refusal }
        let main = bots.filter(\.usesBotChat)
        let apis = main.compactMap { api(for: $0.profile) }
        guard !apis.isEmpty else { return SiriAnswers.signedOut }
        // Every bot at once, and no longer than it takes: one that's stopped mustn't hold up the one that has it.
        let answers = await withTaskGroup(of: (profile: String, check: BriefCheck)?.self) { group in
            for api in apis { group.addTask { (api.profile, await SpokenBrief.check(api, now: now)) } }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            var found: [(profile: String, check: BriefCheck)] = []
            while found.count < apis.count, let next = await group.next(), let answer = next {
                found.append(answer)
                if case .ready = answer.check { break }
            }
            group.cancelAll()
            return found
        }
        if server == serverURL {
            for (profile, check) in answers where check != .unreachable {
                if check == .signedOut { noteRefused(profile) } else { noteAnswered(profile) }
            }
        }
        let check = BriefCheck.settle(answers.map(\.check), asked: main.count)
        var saved: SpokenBrief?
        if check == .unreachable, readsSaved, !Task.isCancelled {
            let rows = await ChatCache.rows(in: main.compactMap(\.sessionId), mentioning: SpokenBrief.routine)
            // Another ask could have been refused meanwhile.
            if readsSaved, case .ready(let brief) = SpokenBrief.today(in: rows, now: now) { saved = brief }
        }
        return refusalToSpeak(pairedTo: server) ?? check.spoken(saved: saved, now: now)
    }
}
