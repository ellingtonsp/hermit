import Foundation

/// Everything about one subject, as the Mac gathered it: cards from every bot's chats and Tidings cards.
struct SubjectPage: Decodable, Sendable {
    let subject: String
    let items: [Item]
    /// "focus", "active", "quiet" or "archived", as you set it.
    var state: String?
    /// Where the project lives outside Hermit, by app: sources in its key apps first.
    var sources: [Source]?
    /// Where it stands, in a few sentences written from its cards.
    var summary: String?
    /// A newer summary is being written.
    var summarizing: Bool?
    /// A guess at its type, until one is chosen.
    var suggested_type: String?
    /// What kind of project it is, such as Deal, which decides its key apps unless it has its own.
    var type: String?
    var key_apps: [String]?
    /// The key apps are this project's own choice, not its type's.
    var own_key: Bool?
    /// Every project type, with its key apps.
    var types: [ProjectType]?
    /// Its area and stage, and every area with its stages, once areas are set up.
    var area: String?
    var stage: String?
    var areas: [AreaChoice]?
    /// What done looks like, and what was said about it in your chats, newest first.
    var outcome: String?
    var talk: [Talk]?
    /// When it's due, and whether that's a day you set here rather than one read from its record.
    var due: ProjectList.Project.Due?
    var own_due: Bool?
    /// Emails written and time found, ready to send or add with a tap. Nil from an older bridge.
    var drafts: [Draft]?
    /// "off" when Mail is off in Watching, "unread" when it couldn't be read, "read" otherwise. Nil from an older
    /// bridge, or with no Google account.
    var mail: String?
    /// What went out from the page in the last day.
    var sent: [Sent]?
    /// The dashboard you chose: a kind, "none", or "auto" for whatever fits. Nil from an older bridge.
    var dashboard_choice: String?
    /// Its details stay off the Lock Screen. Nil from an older bridge.
    var `private`: Bool?

    /// The one thing to do next, with other ways to go. Nil from an older bridge, or with nothing to suggest.
    var next: Step?
    /// What the last tap on a step did, for a day.
    var did: Did?

    struct Step: Decodable, Sendable, Hashable, Identifiable {
        /// Stands for exactly what the button says, so one that changed since isn't done unseen.
        let id: String
        /// "item" or "ask" for a bot, "done", "record", "wait", "quiet" or "archive"; "draft", "decide" or "card"
        /// for something already on the page; "parked" while it waits for a day.
        let `do`: String
        let text: String?
        let label: String
        var why: String?
        /// What the button does, in a line.
        var detail: String?
        /// The draft it's about.
        var draft: String?
        var options: [Step]?
        var evidence: [Brief.Evidence]?

        var symbol: String {
            switch `do` {
            case "archive": "archivebox"
            case "quiet": "moon.zzz"
            case "wait", "parked": "calendar"
            case "record": "square.and.pencil"
            case "done": "checkmark"
            default: "sparkles"
            }
        }
    }

    struct Did: Decodable, Sendable, Hashable {
        let text: String
        let at: Double
        let undo: Bool
    }

    struct Draft: Decodable, Sendable, Hashable, Identifiable {
        let id: String
        /// "mail" or "hold", time set aside on your own calendar.
        let kind: String
        /// The open item it's for, and what that rests on.
        let `for`: String
        let evidence: [Brief.Evidence]
        var from: String?
        var to: String?
        var cc: String?
        var subject: String?
        var body: String?
        var reply_to_message_id: String?
        var account: String?
        var title: String?
        var start: String?
        var end: String?

        /// The [gaps] some text leaves for you, such as [which hotel]. A link's own brackets aren't one.
        static func gaps(in text: String) -> [String] {
            text.matches(of: /\[[^\]]+\](?!\()/).map { String($0.output) }
        }

        /// "Mon, Dec 28, 10:00 – 11:00 AM".
        var time: String? {
            guard let start = start.flatMap({ try? Date($0, strategy: .iso8601) }),
                  let end = end.flatMap({ try? Date($0, strategy: .iso8601) }) else { return nil }
            return start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + ", "
                + (start..<end).formatted(.interval.hour().minute())
        }
    }

    struct Sent: Decodable, Sendable, Hashable {
        let kind: String
        let at: Double
        let title: String
        var to: String?
        var link: String?
    }

    struct Talk: Decodable, Sendable, Hashable {
        let bot: String
        /// A day, as YYYY-MM-DD, or empty.
        var date: String?
        let text: String
    }
    /// What the page leads with once there are areas: facts and open actions, each resting on mail or cards.
    var brief: Brief?
    /// Bringing the page up to date. Nil from an older bridge, or for a subject that isn't a project.
    var update: Update?

    struct Update: Decodable, Sendable, Hashable {
        let running: Bool
        /// Why the last one couldn't do it all.
        var problem: String?
        var ended: Double?
        var steps: [Step]?
        /// The first look, just after it was made.
        var build: Bool?

        struct Step: Decodable, Sendable, Hashable {
            let label: String
            let done: Bool
        }

        /// What's still going: "Reading Notion CRM, searching Wispr Flow, checking mail and cards".
        var words: String {
            let left = (steps ?? []).filter { !$0.done }.map(\.label)
            guard let first = left.first else { return "Updating" }
            return ([first] + left.dropFirst().map { $0.prefix(1).lowercased() + $0.dropFirst() }).joined(separator: ", ")
        }
    }

    /// When the page was last checked: the older of its row and its brief.
    var checked: Date? {
        [record?.checked, brief?.at].compactMap(\.self).filter { $0 > 0 }.min().map { Date(timeIntervalSince1970: $0) }
    }

    /// Its row in the area's source of truth, such as a Notion CRM, as a bot last read it. Its stage comes from here.
    var record: Record?

    struct Record: Decodable, Sendable, Hashable {
        /// The source's name, such as "Notion CRM".
        let source: String
        var stage: String?
        var url: String?
        var fields: [Source.Field]?
        /// When a bot last read the row.
        var checked: Double?
        /// When a bot looked and found no row.
        var missing: Double?
        /// A bot is reading the rows right now.
        var reading: Bool?
        /// Its fields can be changed from here. Nil from an older bridge.
        var can_change: Bool?
        /// Changes on their way, or that didn't go through.
        var changes: [Change]?

        struct Change: Decodable, Sendable, Hashable {
            let field: String
            let to: String
            /// "working" or "failed".
            let state: String
            var problem: String?
        }

        func change(_ field: String) -> Change? { changes?.first { $0.field == field } }
        var stageField: Source.Field? { fields?.first { $0.label == stageLabel } }

        var link: URL? { url.flatMap(URL.init(string:)) }
        /// The row's fields other than its status, which shows as the stage.
        var details: [Source.Field] {
            (fields ?? []).filter { $0.label != stageLabel }
        }
        /// What it's worth, when the row says so in a figure: shown large, over its stage.
        var amount: Source.Field? {
            details.first {
                $0.label.range(of: #"\b(amount|value|arr|mrr|deal size|price|budget)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
                    && $0.value.count <= 16 && $0.value.contains(where: \.isNumber) && $0.day == nil
            }
        }

        /// How far along the area's stages it is. Nil for a stage that isn't one of them, or that ended it without
        /// getting there: a bar filled up to Lost would read as nearly won.
        func reached(in stages: [String]) -> Int? {
            guard stages.count > 1, let stage,
                  stage.range(of: #"\b(lost|dead|declined|rejected|cancell?ed|inactive|abandoned|on hold)\b"#,
                              options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
            return stages.firstIndex { $0.caseInsensitiveCompare(stage) == .orderedSame }
        }

        /// Which field the stage came from, so it isn't shown twice.
        var stageLabel: String? {
            (fields ?? []).first { $0.value.split(separator: " ").joined(separator: " ").prefix(24) == (stage ?? "\u{0}") }?.label
        }
    }

    struct Brief: Decodable, Sendable, Hashable {
        let line: String?
        let information: [Item]?
        let actions: [Item]?
        /// Where the record is out of date, by newer mail or cards: a change for you to approve.
        var behind: [Behind]?
        /// What only you can answer, for a project that was just set up.
        var questions: [String]?
        /// Choices only you can make, with the answers worth picking from. Nil from an older bridge.
        var decisions: [Decision]?
        /// When it was written.
        let at: Double?
        /// What it was written from. Nil from an older bridge, which always checked the mail.
        var seen: Seen?
        /// What fits this project at a glance. Nil when nothing does, or from an older bridge.
        var dashboard: ProjectDashboard?

        struct Decision: Decodable, Sendable, Hashable {
            let question: String
            /// Empty for one that's answered in words.
            var options: [String]
            /// The option the evidence points to, and why.
            var suggest: String?
            var why: String?
            var evidence: [Evidence]
        }

        struct Seen: Decodable, Sendable, Hashable { var checked: Bool? }

        /// The small line under what's true now.
        var checkedLine: String? {
            at.map {
                (seen?.checked == false ? "Written " : "Checked against mail ")
                    + Date(timeIntervalSince1970: $0).formatted(.relative(presentation: .named))
            }
        }

        /// Everything to put to you, choices first.
        var toDecide: [Decision] {
            (decisions ?? []) + (questions ?? []).map { Decision(question: $0, options: [], evidence: []) }
        }

        struct Behind: Decodable, Sendable, Hashable {
            let field: String
            /// What the record says, and what it should say.
            let record: String
            let now: String
            let evidence: [Evidence]
        }

        struct Item: Decodable, Sendable, Hashable {
            let text: String
            /// "you", "them" or "bot", for actions.
            let who: String?
            let evidence: [Evidence]
            /// What has to happen before it can be done. Nil when nothing does, or from an older bridge.
            var waits_on: String?
        }

        struct Evidence: Decodable, Sendable, Hashable {
            /// "mail", "card", "record", "note" for what a bot found, "talk" for something said in a chat, or "you".
            let kind: String
            let title: String
            let at: Double
            let url: String?
            let sent: Bool?
            let profile: String?
            let session: String?
            let message: String?

            /// Whether a tap goes anywhere: your own words don't, nor does a note with no link.
            var leads: Bool { kind != "you" && (kind != "note" || url != nil) }
            var spoken: String {
                switch kind {
                case "mail": "Mail, opens Gmail"
                case "record": "Record, opens it"
                case "note": leads ? "Found by a bot, opens it" : "Found by a bot"
                case "talk": "Said in a chat, opens it"
                case "you": "You said"
                default: "Card, opens its chat"
                }
            }
        }
    }

    struct AreaChoice: Decodable, Sendable, Hashable {
        let slug: String
        let name: String
        let stages: [String]
        var prepares: Bool?
    }

    struct ProjectType: Decodable, Sendable, Hashable {
        let name: String
        let key: [String]
    }

    /// The apps a project's sources can come from, in the order they're offered.
    static let apps: [(kind: String, name: String)] = [
        ("notion", "Notion"), ("gmail", "Gmail"), ("linear", "Linear"), ("drive", "Google Drive"),
        ("calendar", "Calendar"), ("reminder", "Reminders"), ("github", "GitHub"), ("slack", "Slack"),
        ("figma", "Figma"), ("zoom", "Zoom"), ("meet", "Google Meet"), ("hubspot", "HubSpot"),
        ("salesforce", "Salesforce"), ("pipedrive", "Pipedrive"), ("attio", "Attio"), ("jira", "Jira"),
        ("asana", "Asana"), ("clickup", "ClickUp"), ("monday", "monday.com"), ("airtable", "Airtable"),
        ("web", "Websites"),
    ]

    struct Source: Decodable, Sendable, Hashable {
        /// notion, gmail, linear, drive, calendar, github, slack, figma, web, event or reminder.
        let kind: String
        let url: String?
        let title: String?
        let primary: Bool?
        /// From one of the project's key apps, or marked by hand.
        let key: Bool?
        let fields: [Field]?
        let by: String?
        let at: Double?
        /// An event's start, or a reminder's due date, as the card gave it.
        let start: String?
        let due: String?

        struct Field: Decodable, Sendable, Hashable {
            let label: String
            let value: String

            /// The bridge keeps a value up to this long, so one that reaches it may be cut short.
            static let limit = 1200
            var mayBeCut: Bool { value.count >= Self.limit }
            /// The day, for a field that holds one as YYYY-MM-DD and nothing else.
            var day: Date? {
                value.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) == nil ? nil : ProjectList.Project.Due(date: value).day
            }
            /// A date as people read it, anything else as it is.
            var shown: String { day?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()) ?? value }

            static func written(_ day: Date, calendar: Calendar = .current) -> String {
                let parts = calendar.dateComponents([.year, .month, .day], from: day)
                return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            }
        }

        var identity: String { url ?? "\(kind)/\(title ?? "")" }
        /// Found through a connector, such as a meeting transcript: what was said is shown in full.
        var isNote: Bool { kind.hasPrefix("mcp:") }
        var link: URL? { url.flatMap(URL.init(string:)) }
        var appName: String {
            switch kind {
            case "notion": "Notion"
            case "gmail": "Gmail"
            case "linear": "Linear"
            case "drive": "Google Drive"
            case "calendar", "event": "Calendar"
            case "reminder": "Reminders"
            case "github": "GitHub"
            case "slack": "Slack"
            case "figma": "Figma"
            case "zoom": "Zoom"
            case "meet": "Google Meet"
            case "hubspot": "HubSpot"
            case "salesforce": "Salesforce"
            case "pipedrive": "Pipedrive"
            case "attio": "Attio"
            case "jira": "Jira"
            case "asana": "Asana"
            case "clickup": "ClickUp"
            case "monday": "monday.com"
            case "airtable": "Airtable"
            case let connector where connector.hasPrefix("mcp:"): ProjectList.Connector.title(connector)
            default: link?.host()?.replacingOccurrences(of: "www.", with: "") ?? "Link"
            }
        }
    }

    struct Item: Decodable, Sendable, Hashable {
        /// "card" or "tiding".
        let kind: String
        let profile: String?
        let session: String?
        let message: String?
        let id: String?
        let title: String
        let app: String?
        let status: String?
        let body: String?
        let at: Double
        /// A card still waiting on your answer.
        let waiting: Bool?
        /// A notice about mail, answered in Gmail rather than chosen.
        var mail: Bool?
        /// The whole card, for one that waits on you.
        var card: RichCard?
        /// Dealt with outside the chat, as Gmail shows: "replied" or "sent", and when.
        var settled: Settled?

        struct Settled: Decodable, Sendable, Hashable {
            let how: String
            let at: Double
        }

        var identity: String { [kind, profile, session, message, id].compactMap { $0 }.joined(separator: "/") }
        static func == (a: Item, b: Item) -> Bool { a.identity == b.identity }
        func hash(into hasher: inout Hasher) { hasher.combine(identity) }
    }
}

extension SubjectPage.Item {
    var date: Date { Date(timeIntervalSince1970: at) }
}

/// The subject a card names, while Subjects is on.
enum Subjects {
    static var isOn: Bool { Integrations.isOn(Integrations.subjects, default: false) }

    static func shown(_ card: RichCard) -> String? {
        guard isOn, let subject = card.subject?.trimmingCharacters(in: .whitespacesAndNewlines), !subject.isEmpty else { return nil }
        return subject
    }
}

/// Every project: the ones you've shaped and the subjects bots named lately.
struct ProjectList: Decodable, Sendable {
    let projects: [Project]
    /// Older cards are being sorted into projects right now.
    var sorting: Bool?
    /// When cards were last sorted.
    var sorted: Double?
    /// The owner's areas, and what bots suggest. Both empty until areas are set up.
    var areas: [Area]?
    var suggestions: [Suggestion]?
    /// Every connector a bot has, such as Wispr Flow, for an area to name as somewhere its work lives.
    var connectors: [Connector]?
    /// Looking for projects in your chats. Nil from an older bridge.
    var finder: Finder?
    /// A new project can be made from a brief, and looks things up for itself. Nil from an older bridge.
    var builds: Bool?

    struct Finder: Decodable, Sendable, Hashable {
        /// Nil until you've chosen: then nothing is read.
        var on: Bool?
        /// Whose chats are read, or before you've chosen, the ones offered.
        var bots: [String]
        var ran: Double?
        var running: Bool?
        var problem: String?
    }

    struct Connector: Decodable, Sendable, Hashable {
        /// "mcp:" and the connector's name, such as mcp:wispr-flow.
        let kind: String
        let name: String
        let bots: [String]

        /// A connector's name for people, from its kind: mcp:wispr-flow is Wispr Flow.
        static func title(_ kind: String) -> String {
            String(kind.dropFirst(4)).split(whereSeparator: { $0 == "-" || $0 == "_" })
                .map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
    }

    struct Project: Decodable, Sendable, Hashable {
        let slug: String
        let name: String
        let type: String?
        /// "focus", "active", "quiet" or "archived".
        let state: String
        let order: Int?
        let cards: Int
        let waiting: Int
        /// Decisions and drafts on its page. Nil from an older bridge.
        var ready: Int?
        var forYou: Int { waiting + (ready ?? 0) }
        let bots: [String]
        let tasks: Int
        let at: Double
        /// The apps it lives in, such as gmail or notion.
        var apps: [String]?
        /// The newest card waiting on you, and the latest card of all.
        var next: Moment?
        var latest: Moment?
        /// What its page suggests doing next.
        var step: Step?
        var summary: String?
        var suggested_type: String?
        /// The area it lives in, by slug, and its stage there.
        var area: String?
        var stage: String?
        /// When it's next due, and what for, as its area's source of truth has it. Nil without one.
        var due: Due?
        /// Its page is being filled for the first time.
        var building: Bool?

        struct Step: Decodable, Sendable, Hashable {
            let `do`: String
            let text: String
        }

        struct Due: Decodable, Sendable, Hashable {
            /// A day, as YYYY-MM-DD.
            let date: String
            var text: String?
            /// When its row was last read.
            var checked: Double?

            /// Days from today, negative once it's late. Nil for a date that can't be read.
            func days(from now: Date = .now, calendar: Calendar = .current) -> Int? {
                guard let day = day(in: calendar) else { return nil }
                return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: day).day
            }

            var day: Date? { day(in: .current) }

            private func day(in calendar: Calendar) -> Date? {
                let parts = date.split(separator: "-").compactMap { Int($0) }
                guard parts.count == 3 else { return nil }
                return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            }

            /// "3 days late", "Today", "Tomorrow", "Friday" or "Jan 4".
            func label(from now: Date = .now, calendar: Calendar = .current) -> String {
                guard let days = days(from: now, calendar: calendar) else { return date }
                switch days {
                case ..<0: return days == -1 ? "1 day late" : "\(-days) days late"
                case 0: return "Today"
                case 1: return "Tomorrow"
                default:
                    guard let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: now)) else { return date }
                    return days < 7 ? day.formatted(.dateTime.weekday(.wide)) : day.formatted(.dateTime.month(.abbreviated).day())
                }
            }
        }

        var date: Date { Date(timeIntervalSince1970: at) }

        struct Moment: Decodable, Sendable, Hashable {
            let title: String
            let at: Double
            let by: String?
        }
    }
}

/// Projects by when they're next due, for Next up and for an area sorted by next date.
struct DueGroups: Equatable {
    var late: [ProjectList.Project] = []
    var today: [ProjectList.Project] = []
    var soon: [ProjectList.Project] = []
    var later: [ProjectList.Project] = []
    var undated: [ProjectList.Project] = []

    init(_ projects: [ProjectList.Project], now: Date = .now, calendar: Calendar = .current) {
        let dated = projects.map { ($0, $0.due?.days(from: now, calendar: calendar)) }
        func pick(_ range: (Int) -> Bool) -> [(ProjectList.Project, Int)] {
            dated.compactMap { project, days in days.flatMap { range($0) ? (project, $0) : nil } }
        }
        // The latest to slip first: something nine days late has usually been let go.
        late = pick { $0 < 0 }.sorted { ($0.1, $0.0.name) > ($1.1, $1.0.name) }.map(\.0)
        today = pick { $0 == 0 }.map(\.0)
        soon = pick { (1...7).contains($0) }.sorted { ($0.1, $0.0.name) < ($1.1, $1.0.name) }.map(\.0)
        later = pick { $0 > 7 }.sorted { ($0.1, $0.0.name) < ($1.1, $1.0.name) }.map(\.0)
        undated = dated.filter { $0.1 == nil }.map(\.0).sorted { $0.at > $1.at }
    }

    /// What Projects opens with: what's live in the areas that show their dates.
    static func nextUp(_ list: ProjectList, now: Date = .now, calendar: Calendar = .current) -> DueGroups {
        let shown = Set((list.areas ?? []).filter { $0.next_up == true }.map(\.slug))
        return DueGroups(list.projects.filter {
            // In no area, a date is one you set yourself.
            $0.due != nil && ["focus", "active"].contains($0.state) && ($0.area.map(shown.contains) ?? true)
        }, now: now, calendar: calendar)
    }
}

/// A part of the owner's life or work, with its own rules: where its truth lives, what a project is there, its
/// stages and its bots. What isn't a project is its pulse.
struct Area: Decodable, Sendable, Hashable, Identifiable {
    let slug: String
    let name: String
    var about: String?
    var project_is: String?
    var apps: [String]?
    var stages: [String]?
    /// The stages that mean a project is over. Nil until chosen, and empty for none of them.
    var finished: [String]?
    /// Stages its projects are at that aren't in `stages`, to choose from too.
    var other_stages: [String]?
    /// What's worth raising, in your own words. Nil from an older bridge, which keeps neither this nor `finished`.
    var raising: String?
    /// The bot that last changed `raising`, and your own words before that. Nil once you've written it yourself.
    var raising_by: Change?
    var bots: [String]?
    var quiet_days: Int?
    /// "record" also counts the next date in its source of truth, "cards" only new cards. Nil from an older bridge,
    /// as are the next two.
    var quiet_by: String?
    /// How its projects are listed: "next", "stage" or "recent".
    var sort: String?
    /// Whether its dates show in Next up on Projects.
    var next_up: Bool?
    var bots_add: Bool?
    /// Its bots prepare what's open on your side, ready to approve.
    var prepares: Bool?
    /// Where its projects' truth is kept, such as "Notion CRM": their stage and dates are read from there.
    var record: String?
    /// The bot that reads its rows there and makes the changes you approve.
    var record_bot: String?
    /// It names a source of truth but has no bot to read it, so nothing is ever read.
    var unread: Bool?
    var symbol: String?
    var color: String?
    var projects: Int?
    var waiting: Int?
    var pulse: Pulse?

    var id: String { slug }

    struct Change: Decodable, Sendable, Hashable {
        let bot: String
        let at: Double
        var was: String?
    }

    struct Pulse: Decodable, Sendable, Hashable {
        let line: String?
        let waiting: Int?
        let items: Int?
        let at: Double?
    }

    /// Nothing in it yet: listed last on Projects, dimmed.
    var isEmpty: Bool { (projects ?? 0) == 0 && (pulse?.items ?? 0) == 0 }
}

/// Which of an area's stages mean a project is over, while its owner chooses.
struct FinishedStages: Equatable {
    /// Whether the owner has chosen. None picked is a choice too.
    var chosen = false
    private(set) var picked: [String] = []

    init(_ saved: [String]? = nil) {
        chosen = saved != nil
        picked = saved ?? []
    }

    /// Nil until chosen.
    var saved: [String]? { chosen ? picked : nil }

    /// What to pick from: the area's stages, then others its projects are at, then picked ones that are neither.
    func offered(stages: [String], others: [String]) -> [String] {
        var seen: Set<String> = []
        return (stages + others + picked).filter { !$0.isEmpty && seen.insert(Self.key($0)).inserted }
    }

    func has(_ stage: String) -> Bool { picked.contains { Self.key($0) == Self.key(stage) } }

    mutating func set(_ stage: String, _ on: Bool) {
        picked.removeAll { Self.key($0) == Self.key(stage) }
        if on { picked.append(stage) }
    }

    /// As the bridge compares them: whatever the capitals, by the 24 characters it keeps.
    private static func key(_ stage: String) -> String {
        String(stage.prefix(24)).trimmingCharacters(in: .whitespaces).lowercased()
    }
}

/// A bot's proposal, or a subject bots keep naming: a new area or project, a merge, an archive or a move.
struct Suggestion: Decodable, Sendable, Hashable, Identifiable {
    let id: String
    /// "area", "project", "merge", "archive" or "move".
    let kind: String
    let name: String
    var by: String?
    var at: Double?
    var why: String?
    var found: [String]?
    var area: String?
    var into: String?
    var about: String?
    /// For one found in your chats: every bot it came up with, and a date you gave, as YYYY-MM-DD.
    var bots: [String]?
    var due: String?
    /// How it would be set up, line by line, and whether that changes one you have.
    var design: [Line]?
    var changes: Bool?

    struct Line: Decodable, Sendable, Hashable {
        let label: String
        let value: String
        /// What it says now, when this would change it.
        var was: String?
        /// Shown in place of the value, for an area's symbol.
        var symbol: String?
    }
}

/// One area's page: its projects and its pulse.
struct AreaPage: Decodable, Sendable {
    let area: Area?
    var projects: [ProjectList.Project]?
    /// Every card waiting on you in the area, from its projects and its pulse.
    var waiting: [Waiting]?

    struct Waiting: Decodable, Sendable, Hashable {
        let profile: String
        let session: String
        let message: String
        let title: String
        let project: String?
        var card: RichCard?

        static func == (a: Waiting, b: Waiting) -> Bool { a.profile == b.profile && a.message == b.message }
        func hash(into hasher: inout Hasher) { hasher.combine(profile); hasher.combine(message) }
    }
    var pulse: [PulseItem]?
    var suggestions: [Suggestion]?

    struct PulseItem: Decodable, Sendable, Hashable, Identifiable {
        let profile: String
        let session: String
        let message: String
        let key: String
        let title: String
        var app: String?
        var status: String?
        let at: Double
        var waiting: Bool?
        /// The same card this many times, such as a daily digest.
        var count: Int?

        var id: String { key }
        var date: Date { Date(timeIntervalSince1970: at) }
    }
}

/// What came of asking for a new project: its name, or the one you already have.
struct NewProject: Decodable, Sendable {
    var made: String?
    var match: Match?

    struct Match: Decodable, Sendable, Hashable {
        let name: String
        var state: String?
        var area: String?

        /// "In Sales", "Archived, in Sales" or "Active".
        var place: String {
            let state = state == "archived" ? "Archived" : state == "quiet" ? "Quiet" : nil
            switch (state, area) {
            case (let state?, let area?): return "\(state), in \(area)"
            case (nil, let area?): return "In \(area)"
            case (let state, nil): return state ?? "Active"
            }
        }
    }
}

/// What can be done to a project.
enum ProjectChange {
    case area(String?), stage(String?), fromCard(key: String, area: String)
    case state(String), order([String]), rename(String), merge(into: String), forget, create
    case addSource(url: String, title: String), removeSource(url: String), primarySource(url: String)
    /// Takes off something a bot found through a connector, which may have no link: by its connector and title.
    case removeNote(kind: String, title: String)
    case type(String), key([String]?), typeKey([String])
    /// A day as YYYY-MM-DD, or nil for none.
    case due(String?)
    /// A kind of dashboard, "none", or "auto".
    case dashboard(String)
    /// Whether its details stay off the Lock Screen.
    case keepPrivate(Bool)

    var fields: [String: any Sendable] {
        switch self {
        case .area(let area): ["area": area ?? ""]
        case .stage(let stage): ["stage": stage ?? ""]
        case .fromCard(let key, let area): ["card": key, "area": area, "state": "active"]
        case .state(let state): ["state": state]
        case .order(let names): ["order": names]
        case .rename(let name): ["rename": name]
        case .merge(let into): ["merge_into": into]
        case .forget: ["forget": true]
        case .create: ["state": "active"]
        case .addSource(let url, let title): ["source": ["url": url, "title": title] as [String: any Sendable]]
        case .removeSource(let url): ["source": ["url": url, "remove": true] as [String: any Sendable]]
        case .primarySource(let url): ["source": ["url": url, "primary": true] as [String: any Sendable]]
        case .removeNote(let kind, let title):
            ["source": ["app": String(kind.dropFirst(4)), "title": title, "remove": true] as [String: any Sendable]]
        case .type(let name): ["type": name]
        case .key(let apps): ["key": apps.map { $0 as any Sendable } ?? NSNull()]
        case .typeKey(let apps): ["type_key": apps]
        case .due(let day): ["due": day ?? ""]
        case .dashboard(let kind): ["dashboard": kind]
        case .keepPrivate(let on): ["private": on]
        }
    }
}

extension HermesAPI {
    func projects() async throws -> ProjectList {
        try await cached(bridgeRequest("/projects"), key: PageCache.projects)
    }

    /// Decodes a page and keeps it, so it shows at once the next time it's opened.
    func cached<T: Decodable & Sendable>(_ request: URLRequest, key: String) async throws -> T {
        let data = try await send(request)
        let value = try JSONDecoder().decode(T.self, from: data)
        PageCache.save(value, data: data, key: key)
        return value
    }

    /// Sorts cards that name no project into projects, in the background on the Mac.
    func sortProjects() async throws -> ProjectList {
        var request = try bridgeRequest("/projects")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["sort": true])
        return try await cached(request, key: PageCache.projects)
    }

    func area(_ name: String) async throws -> AreaPage {
        var parts = URLComponents()
        parts.queryItems = [URLQueryItem(name: "name", value: name)]
        return try await cached(bridgeRequest("/area?" + (parts.percentEncodedQuery ?? "")), key: PageCache.area(name))
    }

    /// Makes, changes or removes an area. `fields` carries its name and whatever changes.
    func changeArea(_ fields: [String: any Sendable]) async throws -> ProjectList {
        try await projectsPost(["area_change": fields])
    }

    /// Turns looking for projects in your chats on or off, chooses whose, or looks now.
    func changeFinder(on: Bool? = nil, bots: [String]? = nil, look: Bool = false) async throws -> ProjectList {
        var fields: [String: any Sendable] = [:]
        fields["on"] = on
        fields["bots"] = bots
        if look { fields["look"] = true }
        return try await projectsPost(["finder": fields])
    }

    /// Yes or no to a suggestion. Yes can carry a new name, an area, or a project to merge into.
    func answer(_ suggestion: Suggestion, accept: Bool, rename: String? = nil, area: String? = nil,
                into: String? = nil) async throws -> ProjectList {
        var fields: [String: any Sendable] = ["suggestion": suggestion.id, "answer": accept ? "accept" : "decline"]
        if suggestion.design != nil { fields["design"] = true }  // shown on its card, so agreed to with it
        fields["rename"] = rename
        fields["area"] = area
        fields["into"] = into
        return try await projectsPost(fields)
    }

    private func projectsPost(_ fields: [String: any Sendable]) async throws -> ProjectList {
        var request = try bridgeRequest("/projects")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try await cached(request, key: PageCache.projects)
    }

    /// Asks a bot something from a project's or an area's page. It answers in its Bot Chat, and its cards come
    /// back to the page. Returns the bot that was asked.
    func nudge(project: String?, area: String?, bot: String, text: String) async throws -> String {
        var request = try bridgeRequest("/projects")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields: [String: any Sendable] = ["bot": bot, "text": text]
        fields["project"] = project
        fields["area"] = area
        request.httpBody = try JSONSerialization.data(withJSONObject: ["nudge": fields])
        let data = try await send(request)
        struct Asked: Decodable { let bot: String }
        return try JSONDecoder().decode(Asked.self, from: data).bot
    }

    /// Says a brief item is wrong, done, or (for a change to the record) not to be made. It goes, and the next brief
    /// knows.
    func wrongBriefItem(project: String, text: String, how: String = "wrong") async throws {
        _ = try await projectsPost(["name": project, "wrong": text, "how": how])
    }

    /// Makes a project from a few words or a whole brief. `anyway` makes one even when it looks like one you have.
    func newProject(_ text: String, area: String?, anyway: Bool) async throws -> NewProject {
        var request = try bridgeRequest("/projects")
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields: [String: any Sendable] = ["text": text, "anyway": anyway]
        fields["area"] = area
        request.httpBody = try JSONSerialization.data(withJSONObject: ["new_project": fields])
        return try JSONDecoder().decode(NewProject.self, from: try await send(request))
    }

    /// Answers one of a project's questions. Returns its page.
    func answerQuestion(_ name: String, question: String, text: String) async throws -> SubjectPage {
        try await subjectPost(["name": name, "question": question, "text": text], name: name)
    }

    /// Sends a draft as it's shown, with the words as edited, or turns it down. Returns the project's page.
    func answerDraft(_ name: String, _ draft: SubjectPage.Draft, send: Bool, body: String?) async throws -> SubjectPage {
        var fields: [String: any Sendable] = ["id": draft.id, "do": send ? "send" : "drop"]
        fields["body"] = body
        return try await subjectPost(["name": name, "draft": fields], name: name, timeout: 120)
    }

    /// Takes a step a project's page offers ("go"), turns it down ("pass"), or takes the last one back ("undo").
    func takeStep(_ name: String, id: String, _ how: String) async throws -> SubjectPage {
        try await subjectPost(["name": name, "step": ["id": id, "do": how] as [String: any Sendable]], name: name)
    }

    /// Puts today's number on a project's trend, or with nil takes back the last one. Returns its page.
    func logNumber(_ name: String, _ value: Double?) async throws -> SubjectPage {
        let day = SubjectPage.Source.Field.written(.now)
        let log: [String: any Sendable] = value.map { ["value": $0, "date": day] } ?? ["undo": true]
        return try await subjectPost(["name": name, "log": log], name: name)
    }

    /// Brings a project's page up to date on the Mac. Returns the page as it stands, with the update under way.
    func updateProject(_ name: String) async throws -> SubjectPage {
        try await subjectPost(["name": name, "update": true], name: name)
    }

    /// Changes fields of a project's row in its source of truth, through the bot that reads it.
    func changeRecord(_ name: String, _ changes: [(field: String, to: String)]) async throws -> SubjectPage {
        let list: [any Sendable] = changes.map { ["field": $0.field, "to": $0.to] as [String: any Sendable] }
        return try await subjectPost(["name": name, "record_change": list], name: name)
    }

    private func subjectPost(_ fields: [String: any Sendable], name: String, timeout: TimeInterval = 60) async throws -> SubjectPage {
        var request = try bridgeRequest("/projects")
        request.timeoutInterval = timeout
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try await cached(request, key: PageCache.subject(name))
    }

    func changeProject(_ name: String, _ change: ProjectChange) async throws -> ProjectList {
        var request = try bridgeRequest("/projects")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var fields = change.fields
        fields["name"] = name
        request.httpBody = try JSONSerialization.data(withJSONObject: fields)
        return try await cached(request, key: PageCache.projects)
    }
}
