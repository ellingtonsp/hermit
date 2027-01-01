import Foundation

/// What Siri and Shortcuts say about Hermit without opening it. Everything here only reads.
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
        /// Empty when there's none, or when it's about something private.
        var title: String
        var isPrivate = false
    }

    var items: [Item]
    /// Bots the answer said nothing about.
    var unchecked: [UUID]
    var checked: Date
}

extension WaitingList {
    /// In the order of `bots`. Hidden bots are left out, as they are on the widgets, and so are the words of
    /// anything about a private project.
    init(states: [InboxState], bots: [Bot], checked: Date) {
        let latest = Dictionary(states.map { ($0.session, $0) }) { first, _ in first }
        items = []
        unchecked = []
        self.checked = checked
        for bot in bots where bot.hidden != true {
            guard let state = bot.sessionId.flatMap({ latest[$0] }) else {
                unchecked.append(bot.id)
                continue
            }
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

    /// What Siri says. `names` holds the bots still here and not hidden, so a saved copy never names another.
    /// `fresh` is false for a saved copy, when the Mac couldn't be asked.
    func spoken(names: [UUID: String], fresh: Bool, now: Date) -> String {
        let here = items.filter { names[$0.bot] != nil }
        let missed = unchecked.compactMap { names[$0] }.map(Self.name)
        let age = SiriAnswers.age(checked, now: now)
        guard !here.isEmpty else {
            if !fresh { return "\(SiriAnswers.unreachable), so I can't say what's waiting. Nothing was, \(age)." }
            if missed.isEmpty { return "Nothing's waiting on you. You're all caught up." }
            if missed.count == names.count { return Self.unknown }
            return "I couldn't check \(Self.list(missed)). Nothing's waiting from the others."
        }
        let count = here.count == 1 ? "one thing" : "\(here.count) things"
        var said = [fresh ? "\(count.prefix(1).uppercased() + count.dropFirst()) \(here.count == 1 ? "is" : "are") waiting on you."
            : "\(SiriAnswers.unreachable), so this is from \(age). \(count.prefix(1).uppercased() + count.dropFirst()) \(here.count == 1 ? "was" : "were") waiting on you."]
        said += here.prefix(Self.read).map { Self.line($0, name: Self.name(names[$0.bot] ?? "")) }
        if here.count > Self.read { said.append("And \(here.count - Self.read) more in Hermit.") }
        if fresh, !missed.isEmpty { said.append("I couldn't check \(Self.list(missed)).") }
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
    /// The bots Siri may name.
    private var spokenNames: [UUID: String] {
        Dictionary(uniqueKeysWithValues: bots.filter { $0.hidden != true }.map { ($0.id, $0.name) })
    }

    /// What's waiting, from the Mac when it answers in time and from the last check when it doesn't.
    func sayWaiting(within limit: Duration = SiriAnswers.patience, now: Date = .now) async -> String {
        if let refusal = SiriAnswers.refusal(demo: isDemo, paired: isPaired, locked: AppLock.isOn) { return refusal }
        guard let api = bridgeAPI else { return SiriAnswers.signedOut }
        let server = serverURL, sessions = inboxSessions
        do {
            let states = try await SiriAnswers.within(limit) { try await api.inbox(sessions) }
            // Disconnected, or paired elsewhere, while the answer was on its way.
            guard server == serverURL, isPaired else { return WaitingList.unknown }
            let list = WaitingList(states: states, bots: sortedBots, checked: now)
            keepWaiting(list)
            return list.spoken(names: spokenNames, fresh: true, now: now)
        } catch {
            if SiriAnswers.isRefusal(error) { return SiriAnswers.signedOut }
            guard server == serverURL, isPaired, let saved = WaitingList.load() else { return WaitingList.unknown }
            return saved.spoken(names: spokenNames, fresh: false, now: now)
        }
    }
}

// MARK: - The morning brief

/// Today's brief, or why there isn't one to read.
enum BriefCheck: Equatable, Sendable {
    case ready(SpokenBrief)
    /// The routine ran and Hermes posted that it failed.
    case failed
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
        if checks.contains(.failed) { return .failed }
        if let waiting = checks.first(where: { if case .notYet = $0 { true } else { false } }) { return waiting }
        if !checks.isEmpty, checks.count == asked {
            if checks.allSatisfy({ $0 == .notHere }) { return .notHere }
            if checks.allSatisfy({ $0 == .signedOut }) { return .signedOut }
        }
        return .unreachable
    }

    /// What Siri says. `saved` is a brief from today found on this device, for when the Mac can't be reached.
    func spoken(saved: SpokenBrief?, now: Date, calendar: Calendar = .current) -> String {
        switch self {
        case .ready(let brief):
            return "Here's your brief from \(Self.clock(brief.at, calendar)). \(brief.words)"
        case .failed:
            return "Today's morning brief couldn't be written. Open Hermit to see why."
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

    /// Whether one bot writes the brief, and today's if it has come.
    static func check(_ api: HermesAPI, now: Date, calendar: Calendar = .current) async -> BriefCheck {
        do {
            guard let job = try await api.jobs(includingOff: true).first(where: { $0.name == SpokenBrief.routine }) else { return .notHere }
            if let chat = try await api.existingBotChat() {
                // Back through the chat until a row from before today. On a busy day the brief is a long way up.
                let midnight = calendar.startOfDay(for: now).timeIntervalSince1970
                var offset = 0
                while true {
                    let rows = try await api.olderMessages(session: chat.id, offset: offset, limit: offset == 0 ? 60 : 200)
                    if let found = today(in: rows, now: now, calendar: calendar) { return found }
                    if rows.isEmpty || rows.contains(where: { ($0.timestamp ?? .infinity) < midnight }) { break }
                    offset += rows.count
                }
            }
            return .notYet(next: job.nextRun, paused: job.isPaused)
        } catch {
            return SiriAnswers.isRefusal(error) ? .signedOut : .unreachable
        }
    }
}

extension AppStore {
    /// Today's brief from whichever bot writes it, or from a chat saved here when the Mac can't be reached.
    func sayBrief(within limit: Duration = SiriAnswers.patience, now: Date = .now) async -> String {
        if let refusal = SiriAnswers.refusal(demo: isDemo, paired: isPaired, locked: AppLock.isOn) { return refusal }
        let server = serverURL
        let main = bots.filter(\.usesBotChat)
        let apis = main.compactMap { api(for: $0.profile) }
        guard !apis.isEmpty else { return SiriAnswers.signedOut }
        // Every bot at once, and no longer than it takes: one that's stopped mustn't hold up the one that has it.
        let checks = await withTaskGroup(of: BriefCheck?.self) { group in
            for api in apis { group.addTask { await SpokenBrief.check(api, now: now) } }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            var found: [BriefCheck] = []
            while found.count < apis.count, let next = await group.next(), let check = next {
                found.append(check)
                if case .ready = check { break }
            }
            group.cancelAll()
            return found
        }
        let check = BriefCheck.settle(checks, asked: main.count)
        var saved: SpokenBrief?
        if check == .unreachable {
            let rows = await ChatCache.rows(in: main.compactMap(\.sessionId), mentioning: SpokenBrief.routine)
            if case .ready(let brief) = SpokenBrief.today(in: rows, now: now) { saved = brief }
        }
        // Disconnected, or paired elsewhere, while the answers were on their way.
        guard server == serverURL, isPaired else { return BriefCheck.unreachable.spoken(saved: nil, now: now) }
        return check.spoken(saved: saved, now: now)
    }
}
