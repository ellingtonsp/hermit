import Foundation

/// Fictional content for trying Hermit without a Hermes install, which is also how App Review sees it.
/// Each bot has a chat of its own that shows a different part of the app, and the inbox, the waiting
/// cards and the previews on Home are all read from those chats so they can't disagree.
enum DemoData {
    static let bots: [Bot] = [
        ("default", "Chief of Staff", AvatarShape.drop, BotColor.teal, true),
        ("family", "Family", .heart, .green, true),
        ("research", "Research Lead", .triangle, .red, false),
        ("devops", "DevOps", .hexagon, .blue, false),
        ("product", "Product", .squircle, .orange, false),
        ("marketing", "Marketing", .circle, .amber, false),
    ].map { Bot(profile: $0.0, name: $0.1, shape: $0.2, color: $0.3, sessionId: "demo-\($0.0)", pinned: $0.4) }

    // MARK: Chats

    /// The chat for a bot. Card ids are plain numbers, as a real transcript's are.
    static func lines(for profile: String) -> [ChatLine] {
        switch profile {
        case "family": family
        case "research": research
        case "devops": devops
        case "product": product
        case "marketing": marketing
        default: chief
        }
    }

    /// Kept for the link check, which reads the first few lines of the main chat.
    static var lines: [ChatLine] { chief }

    private static func ago(_ hours: Double) -> Date { Date(timeIntervalSinceNow: -hours * 3600) }

    /// A time on a coming day, as a card's event carries it.
    private static func coming(_ weekday: Int, hour: Int, minute: Int = 0) -> String {
        let calendar = Calendar.current
        let day = calendar.nextDate(after: .now, matching: DateComponents(hour: hour, minute: minute, weekday: weekday),
                                    matchingPolicy: .nextTime) ?? .now
        let format = ISO8601DateFormatter()
        format.timeZone = .current
        return format.string(from: day)
    }

    private static var chief: [ChatLine] {
        [
            ChatLine(id: "101", kind: .time(ago(3))),
            ChatLine(id: "102", kind: .assistant("""
            Good morning, Alex. Three things for today:

            - **Contoso** wants an answer on the renewal terms. Priya asked about the notice period, and a reply is drafted below for you to check.
            - **Board prep** is Thursday at 4:00 PM. Jordan's budget numbers are the only thing missing from [the deck](https://docs.google.com/presentation/d/demo-board-deck).
            - The [Q4 plan](https://www.notion.so/q4-plan) has three new comments on pricing, which Product is collecting.

            | Vendor | Status | Next step | Owner |
            |---|---|---|---|
            | Contoso | **Open** | Reply on the notice period | Alex |
            | Fabrikam | Waiting | Security questionnaire | DevOps |
            | Northwind | Closed | None | Jordan |
            """)),
            ChatLine(id: "103", kind: .user("Draft the reply to Priya. We can offer 45 days' notice, not 30.")),
            ChatLine(id: "104", kind: .growth(Growth(kind: .used, names: ["email-drafts"]))),
            ChatLine(id: "105", kind: .assistant("Here's the draft. Nothing goes out until you send it.")),
            ChatLine(id: "106", kind: .card(RichCard(
                app: "Mail", title: "Re: Contoso renewal terms",
                fields: [.init(label: "From", value: "alex@example.com"), .init(label: "To", value: "priya@example.com")],
                body: "Hi Priya,\n\nThanks for the revised terms. We're happy with everything except the notice period: we can offer 45 days in place of 30. If that works on your side, send the updated agreement and I'll sign this week.\n\nBest,\nAlex",
                status: "Draft",
                actions: [.init(label: "Discard", style: "secondary", message: "Discard the draft."),
                          .init(label: "Send", style: "primary", message: "Send the draft.")]))),
            ChatLine(id: "107", kind: .card(RichCard(
                app: "Notion", title: "Q4 plan", subtitle: "Three new comments",
                url: "https://www.notion.so/q4-plan"))),
            ChatLine(id: "108", kind: .handoff(BotHandoff(handle: "marketing", text: "Please hold the 4.2 launch email until the release notes are final.", incoming: false, count: 2))),
            ChatLine(id: "109", kind: .assistant("Marketing is holding the launch email until Product finishes the 4.2 release notes, so nothing goes out early.")),
        ]
    }

    private static var family: [ChatLine] {
        [
            ChatLine(id: "201", kind: .time(ago(5))),
            ChatLine(id: "202", kind: .user("Where are we with Lisbon?")),
            ChatLine(id: "203", kind: .assistant("""
            Nearly set. The flight is Friday at 9:15 AM, the hotel is confirmed, and the packing list is below.

            One clash to know about: Maya's concert is Thursday at 4:00 PM, the same time as your board prep.
            """)),
            ChatLine(id: "204", kind: .card(RichCard(
                app: "Calendar", title: "Flight to Lisbon",
                event: .init(title: "Flight to Lisbon", start: coming(6, hour: 9, minute: 15), end: coming(6, hour: 16, minute: 40),
                             location: "Portland International Airport", notes: "Bags drop closes at 8:15 AM. Passports are in the hall drawer.")))),
            ChatLine(id: "205", kind: .card(RichCard(
                app: "Reminders", title: "Pack for Lisbon",
                reminders: [.init(title: "Passports and boarding passes"), .init(title: "Plug adapters"),
                            .init(title: "Maya's headphones"), .init(title: "Sunscreen and hats")]))),
            ChatLine(id: "206", kind: .card(RichCard(
                app: "Question", title: "Book the airport transfer for Friday?",
                actions: [.init(label: "Yes, for 6:45 AM", style: "option", message: "Yes, for 6:45 AM."),
                          .init(label: "Yes, for 7:15 AM", style: "option", message: "Yes, for 7:15 AM."),
                          .init(label: "No, we'll drive", style: "option", message: "No, we'll drive.")]))),
            ChatLine(id: "207", kind: .growth(Growth(kind: .remembered, names: []))),
        ]
    }

    private static var research: [ChatLine] {
        [
            ChatLine(id: "301", kind: .time(ago(1))),
            ChatLine(id: "302", kind: .user("Compare Contoso and Fabrikam on price for a team of 50, and tell me who you'd pick.")),
            ChatLine(id: "303", kind: .growth(Growth(kind: .learned, names: ["pricing-briefs"]))),
            ChatLine(id: "304", kind: .assistant("""
            **Contoso** is the one I'd pick.

            - **Price:** for 50 people, Contoso comes out about a fifth cheaper than Fabrikam over three years.
            - **Support:** both answer within a business day. Fabrikam adds a named contact, at a higher tier.
            - **Risk:** Fabrikam's [status page](https://status.example.com) shows two long outages this quarter.

            MEDIA:/demo/research/reports/three-year-cost.png

            The full comparison is in [the pricing brief](https://docs.google.com/document/d/demo-pricing-brief). I've sent two helpers to gather sources on regional discounts, and I'll add what they find.
            """)),
        ]
    }

    private static var devops: [ChatLine] {
        [
            ChatLine(id: "401", kind: .time(ago(2))),
            ChatLine(id: "402", kind: .user("Why was checkout slow this morning?")),
            ChatLine(id: "403", kind: .assistant("""
            Checkout slowed for 25 minutes after the 9:08 AM deploy. The cause is a new query in [the pricing change](https://github.com/acme/app/pull/48) that runs once per item in the cart.

            The other two deploys today are healthy. Rolling checkout back to the 9:02 AM version fixes it straight away, and it needs your OK.
            """)),
        ]
    }

    private static var product: [ChatLine] {
        [
            ChatLine(id: "501", kind: .time(ago(30))),
            ChatLine(id: "502", kind: .assistant("""
            The 4.2 release notes are drafted. Three things lead:

            - **Exports** to spreadsheet and PDF, the most requested feature this year.
            - **Offline drafts**, which now sync when you're back online.
            - **A faster checkout**, once DevOps finishes this morning's fix.

            The draft is in [the release doc](https://docs.google.com/document/d/demo-release-notes), and the [Q4 plan](https://www.notion.so/q4-plan) has three new comments on pricing that need your call before Tuesday.
            """)),
            ChatLine(id: "503", kind: .user("Lead with exports, and keep it to five bullets.")),
            ChatLine(id: "504", kind: .growth(Growth(kind: .improved, names: ["release-notes"]))),
            ChatLine(id: "505", kind: .assistant("Done. Exports lead, it's five bullets, and I've told Marketing the notes are nearly final."))
        ]
    }

    private static var marketing: [ChatLine] {
        [
            ChatLine(id: "601", kind: .time(ago(4))),
            ChatLine(id: "602", kind: .handoff(BotHandoff(handle: "default", text: "Please hold the 4.2 launch email until the release notes are final.", incoming: true))),
            ChatLine(id: "603", kind: .assistant("""
            Holding it. The 4.2 launch email is drafted and ready, and the newsletter routine is paused until after the launch.

            | Campaign | Reach | Sign-ups | Cost per sign-up |
            |---|---|---|---|
            | Autumn launch | 48,200 | 1,130 | $4.10 |
            | Partner newsletter | 12,600 | 540 | $1.85 |
            | Webinar series | 6,900 | 410 | $2.40 |

            The partner newsletter is still the clear winner on cost, so I'd send the launch there first.
            """)),
        ]
    }

    // MARK: Home

    /// What needs you in each chat, read from the chat itself so Home, the tray and Waiting on You agree.
    static var inbox: [String: InboxState] {
        func state(_ profile: String, unread: Int = 0, working: Bool = false, need: InboxState.Need? = nil,
                   upcoming: [InboxState.Need] = []) -> (String, InboxState) {
            let session = "demo-\(profile)"
            return (session, InboxState(session: session, unread: unread, working: working, needs: need.map { [$0] } ?? [],
                                        upcoming: upcoming))
        }
        var rollback = InboxState.Need(kind: "approval", title: "Roll back checkout")
        rollback.prompt = "a"
        rollback.generation = 1
        func day(_ days: Double) -> String { CardDay.string(Date(timeIntervalSinceNow: days * 86_400)) }
        return Dictionary(uniqueKeysWithValues: [
            state("default", unread: 1, need: .init(kind: "draft", title: "Re: Contoso renewal terms", card: "106", due: day(0)),
                  upcoming: [.init(kind: "draft", title: "Check in with Fabrikam", card: "190", full: RichCard(
                      app: "Mail", title: "Check in with Fabrikam",
                      fields: [.init(label: "From", value: "alex@example.com"), .init(label: "To", value: "sam@example.com")],
                      body: "Hi Sam,\n\nYou asked me to check back once your new budget was set. Is this a good week to pick it up again?\n\nBest,\nAlex",
                      actions: [.init(label: "Discard", style: "secondary", message: "Discard the draft."),
                                .init(label: "Send", style: "primary", message: "Send the draft.")]), due: day(12))]),
            state("family", unread: 2, need: .init(kind: "question", title: "Book the airport transfer for Friday?", card: "206")),
            state("research", working: true),
            state("devops", need: rollback),
            state("product", upcoming: [.init(kind: "question", title: "Which features go in the spring release?", card: "590", full: RichCard(
                app: "Question", title: "Which features go in the spring release?",
                actions: [.init(label: "Search first", style: "option", message: "Search first."),
                          .init(label: "Exports first", style: "option", message: "Exports first.")]), due: day(20))]),
            state("marketing"),
        ])
    }

    static var summaries: [UUID: BotSummary] {
        Dictionary(uniqueKeysWithValues: bots.map { bot in
            let chat = lines(for: bot.profile)
            let last = chat.reversed().lazy.compactMap { line -> String? in
                if case .assistant(let text) = line.kind { return text }
                return nil
            }.first ?? ""
            let opened = chat.lazy.compactMap { line -> Date? in
                if case .time(let date) = line.kind { return date }
                return nil
            }.first
            let unread = (inbox["demo-\(bot.profile)"]?.unread ?? 0) > 0
            return (bot.id, BotSummary(preview: RowLines.plain(last), date: opened, isUnread: unread, fromBot: true))
        })
    }

    /// Only DevOps is waiting on an approval, so the other chats end on their own content.
    static func control(for bot: Bot) -> PendingControl? {
        guard bot.profile == "devops" else { return nil }
        #if DEBUG
        if ProcessInfo.processInfo.environment["HERMES_APPROVAL"] == "jobs" { return jobsControl }
        #endif
        return PendingControl(kind: "approval", promptId: "a", executionGeneration: 1,
                              command: "deploy rollback checkout --to 9:02",
                              description: "Roll checkout back to the 9:02 AM version",
                              choices: ["once", "deny", "session", "always"])
    }

    /// Three jobs in one approval, as Hermes words them.
    static let jobsControl: PendingControl = {
        let tail = "runs on the bot's own model; results go to this chat"
        let jobs = [
            ProposedJob(index: 1, name: "Morning error check",
                        summary: "\"Morning error check\" (every weekday at 8:00 AM, first run Mon 8:00 AM): Look through checkout's errors since yesterday and say what changed; \(tail)"),
            ProposedJob(index: 2, name: "Certificate reminder",
                        summary: "\"Certificate reminder\" (once, Mar 3 at 9:00 AM): Remind me that the store's certificate runs out in a week; \(tail)"),
            ProposedJob(index: 3, name: "Friday cost report",
                        summary: "\"Friday cost report\" (Fridays at 4:00 PM, first run Fri 4:00 PM): Add up this week's hosting costs, compare them with last week's, and list anything that grew by more than a tenth, with the service, the amount and the likely reason for it; \(tail)"),
        ]
        return PendingControl(kind: "approval", promptId: "jobs", executionGeneration: 1, command: "<cronjob_manage> (schedule \"Morning error check\")",
                              description: (["Schedule these 3 jobs:"] + jobs.map { "\($0.index). \($0.summary)" }
                                            + ["Why: you said \"keep an eye on checkout for me\""]).joined(separator: "\n"),
                              choices: ["once", "deny", "session", "always"], jobs: jobs)
    }()

    // MARK: Replies

    /// What a made-up bot says back: a short step it "takes", then its answer. Nothing leaves the device.
    static func reply(for bot: Bot, to input: String) -> (step: String, text: String) {
        let said = input.lowercased()
        let closing = "\n\nThis is a demo, so nothing was really sent or changed. With your own Hermes connected, I'd do it for real."
        switch bot.profile {
        case "devops":
            return ("Checking the servers", "Checkout is the only thing off today. The other two deploys are healthy, and the rollback is ready the moment you allow it." + closing)
        case "family":
            if said.contains("yes") {
                return ("Booking the transfer", "Booked. The car will be outside at the time you picked, and I've added it to Friday on the calendar." + closing)
            }
            if said.contains("drive") {
                return ("Checking parking", "Driving it is. Long-stay parking has space, and I'd leave by 6:30 AM to be safe." + closing)
            }
            return ("Looking at the calendar", "Friday's flight is the big one. Before that, Thursday at 4:00 PM has both Maya's concert and your board prep." + closing)
        case "research":
            return ("Reading the sources", "I'd still pick **Contoso**. Nothing I've found since changes the picture: about a fifth cheaper over three years, with support that answers within a day." + closing)
        case "product":
            return ("Updating the release notes", "Noted, and the release notes are updated. Exports still lead, and it's still five bullets." + closing)
        case "marketing":
            return ("Checking the schedule", "The launch email is ready and held. It goes to the partner newsletter list first, as soon as the release notes are final." + closing)
        default:
            if said.contains("send") {
                return ("Sending the draft", "Sent. I'll watch for Priya's answer and tell you when the updated agreement arrives." + closing)
            }
            if said.contains("discard") {
                return ("Discarding the draft", "Discarded. Tell me if you'd like a different reply to Priya." + closing)
            }
            return ("Checking the tracker", "The Contoso reply is the only decision open today. Board prep is Thursday at 4:00 PM, and Jordan's numbers are due before then." + closing)
        }
    }
}
