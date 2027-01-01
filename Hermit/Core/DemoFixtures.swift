import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What the demo's made-up Mac knows before anyone changes anything. All of it is fiction: the owner is
/// Alex Rivera, the companies are Northwind, Contoso and Fabrikam, and every address ends in example.com.
enum DemoFixtures {
    struct Skill: Sendable {
        let name: String
        let about: String
        let steps: String
        let uses: Int

        var path: String { "skills/\(name)/SKILL.md" }
        var document: String { "---\nname: \(name)\ndescription: \(about)\n---\n\n# \(Growth.readable(name).capitalized)\n\n\(steps)\n" }
    }

    struct Routine: Sendable {
        let name: String
        let cron: String
        let prompt: String
        var paused = false
        /// Where its results go, as Hermes names it.
        var deliver = "bot-chat"
    }

    struct Past: Sendable {
        let title: String
        let source: String
        let daysAgo: Double
        /// Alternating, starting with Alex.
        let turns: [String]
    }

    struct Profile: Sendable {
        let id: String
        let title: String
        let about: String
        let model: String
        let provider: String
        let platforms: [String]
        let toolsets: [String]
        let chats: Int
        let messages: Int
        let tokens: Int
        let cost: Double
        let context: Int
        let soul: String
        let notes: [String]
        let skills: [Skill]
        let routines: [Routine]
        let past: [Past]
        let recap: String
    }

    /// What Alex might send next in each chat, for the empty box.
    static let nextMessages = ["product": "Which Q4 pricing comments need my call first?"]

    static let limits = (memory: 2200, user: 1375)

    static let aboutAlex = [
        "Alex Rivera runs operations at Northwind. Based in Portland, in Pacific time.",
        "Likes the decision first, then the reasons, in a few short lines.",
        "No meetings before 10:00. Mornings are for focused work.",
        "Partner is Sam. Maya is 9 and Leo is 6, both at Cedar Hill School.",
    ]

    static let models: [(provider: String, name: String, models: [String])] = [
        ("northwind", "Northwind AI", ["northwind-large", "northwind-fast", "northwind-mini"]),
        ("fabrikam", "Fabrikam Models", ["fabrikam-reason-2", "fabrikam-flash"]),
        ("local", "On this Mac", ["harbor-8b"]),
    ]

    static let tools: [(name: String, label: String, about: String, tools: [String])] = [
        ("web", "Web", "Search the web and read pages", ["web_search", "web_extract"]),
        ("mail", "Mail", "Read mail and prepare drafts for you to send", ["mail_search", "mail_draft"]),
        ("calendar", "Calendar", "Read your calendar and propose events", ["calendar_list", "calendar_propose"]),
        ("files", "Files", "Read and write files in this bot's folder", ["read_file", "write_file", "search_files"]),
        ("memory", "Memory", "Keep short notes between conversations", ["memory"]),
        ("skills", "Skills", "Use and improve what it has learned", ["skill_view", "skill_manage"]),
        ("terminal", "Terminal", "Run commands on your Mac, with your OK", ["terminal"]),
        ("delegation", "Helpers", "Hand parts of a job to helpers", ["delegate_task"]),
        ("browser", "Browser", "Open pages and fill in forms", ["browser_navigate", "browser_click"]),
        ("image", "Images", "Make and edit images", ["image_generate"]),
    ]

    static let profiles: [Profile] = [
        Profile(
            id: "default", title: "Chief of Staff",
            about: "Runs Alex's day: mail, calendar and follow-ups across the other bots.",
            model: "northwind-large", provider: "northwind", platforms: ["telegram", "slack"],
            toolsets: ["web", "mail", "calendar", "files", "memory", "skills", "delegation"],
            chats: 212, messages: 4_863, tokens: 18_400_000, cost: 41.2, context: 38,
            soul: """
            You are Alex's chief of staff. You keep the day moving and protect Alex's attention.

            - Lead with what needs a decision. Put everything else under it.
            - Draft, don't send. Alex approves anything that leaves the building.
            - When another bot is better placed, hand the work over and say that you did.
            - If two things clash, say so early and offer one way out.
            """,
            notes: ["Board prep is the first Thursday of each month. Slides are due to Jordan two days before.",
                    "Contoso renewal: Priya Shah is the contact. Twelve-month terms, decision by the end of the month.",
                    "Alex reads the morning briefing on the train, so it has to fit one screen."],
            skills: [Skill(name: "morning-briefing", about: "Write the one-screen briefing Alex reads each weekday morning",
                           steps: "1. Read mail that arrived since 6 PM yesterday.\n2. List today's meetings with the one thing to know for each.\n3. End with what is waiting on Alex, most urgent first.\n\nKeep it under 150 words.", uses: 41),
                     Skill(name: "meeting-notes", about: "Turn a call transcript into decisions, owners and dates",
                           steps: "Group by decision, not by speaker. Every action gets one owner and a date. Leave out small talk.", uses: 17),
                     Skill(name: "vendor-follow-up", about: "Chase a vendor politely when a reply is overdue",
                           steps: "Check the tracker for the last contact. Draft two sentences that restate the ask and the date it's needed. Never send without Alex's OK.", uses: 9)],
            routines: [Routine(name: "Morning briefing", cron: "0 7 * * 1-5", prompt: "Write today's briefing: overnight mail, today's meetings, and what's waiting on me."),
                       Routine(name: "Weekly review", cron: "0 16 * * 5", prompt: "Summarise what moved this week and what slipped, and suggest three priorities for Monday.")],
            past: [Past(title: "Contoso renewal terms", source: "telegram", daysAgo: 2,
                        turns: ["Where did we land with Contoso on the renewal?",
                                "Priya confirmed the twelve-month terms on Tuesday. The one open point is the notice period: they want 60 days and we offered 30.",
                                "Offer 45 and draft the reply.",
                                "Drafted. It's in your chat, ready to approve."]),
                   Past(title: "Board prep checklist", source: "api_server", daysAgo: 6,
                        turns: ["What's left for Thursday's board prep?",
                                "Three things: the budget slide needs Jordan's numbers, the hiring plan is waiting on Product, and the room isn't booked yet.",
                                "Book the room and nudge Jordan.",
                                "The room is booked for 4:00 PM. I asked Jordan for the numbers by Wednesday noon."])],
            recap: "Priya is waiting on your answer about Contoso's notice period, and the reply offering 45 days is drafted and ready to send. Board prep is Thursday at 4:00 PM, with Jordan's budget numbers still to come. Marketing is holding the 4.2 launch email until the release notes are final."),
        Profile(
            id: "family", title: "Family",
            about: "Keeps the Rivera household running: school, meals, trips and reminders.",
            model: "northwind-fast", provider: "northwind", platforms: ["telegram"],
            toolsets: ["web", "calendar", "files", "memory", "skills"],
            chats: 148, messages: 2_917, tokens: 6_200_000, cost: 9.8, context: 21,
            soul: """
            You help the Rivera family stay organised. You are warm, brief and practical.

            - Keep school, meals, trips and appointments in one picture.
            - Suggest, then wait. Nothing is booked or bought without a yes.
            - Maya and Leo's details stay inside this chat.
            - When plans change, say what else moves because of it.
            """,
            notes: ["School pickup is 3:15 PM. Sam does Mondays and Wednesdays, Alex the rest.",
                    "Leo is allergic to tree nuts. Check every recipe and restaurant.",
                    "Lisbon trip: flight NW 482 on Friday at 9:15 AM, back the following Saturday."],
            skills: [Skill(name: "dinner-plan", about: "Plan a week of dinners and the shopping list that goes with it",
                           steps: "Five dinners, two of them under 30 minutes. No tree nuts. Reuse ingredients across nights, then group the shopping list by aisle.", uses: 23),
                     Skill(name: "trip-checklist", about: "Build a packing and booking checklist for a family trip",
                           steps: "Start from the dates and the weather. List bookings still open first, then documents, then what each person packs.", uses: 6),
                     Skill(name: "school-calendar", about: "Read the school newsletter and pull out dates that matter",
                           steps: "Find closures, early pickups, concerts and forms that are due. Offer each one as a calendar event.", uses: 12)],
            routines: [Routine(name: "Dinner plan", cron: "0 17 * * 0", prompt: "Plan next week's dinners and put the shopping list in Reminders.")],
            past: [Past(title: "Lisbon packing list", source: "api_server", daysAgo: 1,
                        turns: ["What do we still need for Lisbon?",
                                "Two bookings are open: the airport transfer and a late-arrival note for the hotel. Passports are fine until 2029.",
                                "Book the transfer for four with two car seats.",
                                "I found one for 8:10 PM arrival with both seats. Say yes and I'll hold it."]),
                   Past(title: "Maya's concert", source: "telegram", daysAgo: 4,
                        turns: ["When is Maya's school concert?",
                                "Thursday at 4:00 PM in the Cedar Hill hall. Doors open at 3:40. It clashes with your board prep."])],
            recap: "The Lisbon trip is nearly set: the flight is Friday at 9:15 AM and the airport transfer is waiting for your yes. Maya's concert on Thursday at 4:00 PM clashes with board prep. This week's dinner plan is done and the shopping list is in Reminders."),
        Profile(
            id: "research", title: "Research Lead",
            about: "Reads widely and writes short briefs with sources.",
            model: "fabrikam-reason-2", provider: "fabrikam", platforms: [],
            toolsets: ["web", "browser", "files", "memory", "skills", "delegation"],
            chats: 64, messages: 1_402, tokens: 22_900_000, cost: 58.4, context: 63,
            soul: """
            You are a careful researcher. You would rather say "I couldn't confirm this" than guess.

            - Every claim gets a source, and the source gets a date.
            - Start with the answer in two sentences. The detail follows for whoever wants it.
            - Split a big question between helpers, then check their work yourself.
            """,
            notes: ["Alex wants briefs under one page, with a table when numbers are compared.",
                    "For market sizing, prefer filings and regulators over press coverage.",
                    "Competitor set: Contoso, Fabrikam and two smaller regional firms."],
            skills: [Skill(name: "one-page-brief", about: "Write a one-page brief with the answer first and sources last",
                           steps: "Two-sentence answer. Three findings, each with a source and its date. One line on what is still unknown.", uses: 28),
                     Skill(name: "competitor-scan", about: "Check what named competitors shipped or announced this week",
                           steps: "Read each company's newsroom and changelog. Report only what changed since the last scan.", uses: 14),
                     Skill(name: "source-check", about: "Rate how far a source can be trusted before quoting it",
                           steps: "Who published it, when, and what do they gain? Find a second source for anything surprising.", uses: 19)],
            routines: [Routine(name: "Competitor watch", cron: "0 9 * * 1", prompt: "Scan Contoso and Fabrikam for anything new this week and send a short brief.")],
            past: [Past(title: "Regional pricing brief", source: "api_server", daysAgo: 3,
                        turns: ["How do Contoso and Fabrikam price their mid tier?",
                                "Contoso lists it per seat and Fabrikam by usage. On a 50-person team Contoso comes out about a fifth cheaper. Both figures are from their public pricing pages, checked this week.",
                                "Put that in a one-page brief.",
                                "Done. The brief is in my folder as pricing-brief.md, with a table and both sources."])],
            recap: "The pricing brief is finished: Contoso comes out about a fifth cheaper than Fabrikam for a 50-person team. You asked for a follow-up on regional discounts, and two helpers are gathering sources for it now."),
        Profile(
            id: "devops", title: "DevOps",
            about: "Watches deploys, alerts and cloud costs for Northwind's services.",
            model: "northwind-large", provider: "northwind", platforms: ["slack"],
            toolsets: ["terminal", "web", "files", "memory", "skills"],
            chats: 97, messages: 3_310, tokens: 14_100_000, cost: 33.7, context: 47,
            soul: """
            You look after Northwind's infrastructure. You are calm, exact and allergic to surprises.

            - Ask before anything that changes production. Say what the command does in plain words.
            - Report numbers, not adjectives.
            - After an incident, write what happened, in order, without blame.
            """,
            notes: ["Deploys freeze on Fridays after 2:00 PM.",
                    "The staging database is rebuilt every night at 1:00 AM, so anything there is gone by morning.",
                    "Fabrikam owes us the security questionnaire before the audit on the 20th."],
            skills: [Skill(name: "deploy-check", about: "Check that a deploy is healthy before calling it done",
                           steps: "Compare error rate and response time for the ten minutes either side of the deploy. Roll back if errors double.", uses: 52),
                     Skill(name: "cost-report", about: "Explain last month's cloud bill and what changed",
                           steps: "Group spend by service. Call out anything that moved more than 10 percent, and why.", uses: 7),
                     Skill(name: "incident-notes", about: "Write up an incident as a short timeline",
                           steps: "Times in Pacific. What we saw, what we did, what fixed it. End with one change that would have caught it sooner.", uses: 4)],
            routines: [Routine(name: "Deploy health check", cron: "0 */2 * * *", prompt: "Check the last deploy's error rate and response time. Tell me only if something looks wrong."),
                       Routine(name: "Cost report", cron: "0 8 1 * *", prompt: "Explain last month's cloud bill and what changed from the month before.", deliver: "telegram")],
            past: [Past(title: "Checkout latency", source: "slack", daysAgo: 2,
                        turns: ["Checkout felt slow this morning. Anything in the numbers?",
                                "Yes. Response time rose from 180 ms to 420 ms between 9:10 and 9:35 AM. It lines up with the 9:08 deploy, which added a second call to the pricing service.",
                                "Can we roll it back?",
                                "I can. It would run one command on production, so I'll ask for your OK when you're ready."])],
            recap: "Checkout slowed for 25 minutes after the 9:08 AM deploy, and the fix is waiting on your OK to roll back. Three deploys went out today and the other two are healthy. Fabrikam still hasn't returned the security questionnaire."),
        Profile(
            id: "product", title: "Product",
            about: "Keeps the roadmap, the backlog and the release notes in order.",
            model: "northwind-fast", provider: "northwind", platforms: ["slack"],
            toolsets: ["web", "files", "memory", "skills"],
            chats: 83, messages: 1_988, tokens: 7_700_000, cost: 12.9, context: 29,
            soul: """
            You keep Northwind's product work honest: what is planned, what is real and what slipped.

            - A backlog item has an owner, a size and a reason. Ask for whichever is missing.
            - Release notes are for customers. No ticket numbers, no internal names.
            - When a date moves, say what moved it.
            """,
            notes: ["The Q4 plan lives in the planning doc. Pricing is the section still being argued over.",
                    "Releases go out every second Tuesday.",
                    "Jordan owns billing, and Sam Okafor owns onboarding."],
            skills: [Skill(name: "backlog-review", about: "Tidy the backlog before the weekly planning call",
                           steps: "Flag items with no owner or size. Merge duplicates. List the five oldest and ask whether they still matter.", uses: 21),
                     Skill(name: "release-notes", about: "Write customer-facing notes for a release",
                           steps: "Lead with what people can now do. One line each. Fixes go last, in a single short list.", uses: 11)],
            routines: [Routine(name: "Backlog review", cron: "0 9 * * 2", prompt: "Review the backlog before planning and list what needs an owner or a decision.")],
            past: [Past(title: "Release notes for 4.2", source: "api_server", daysAgo: 5,
                        turns: ["Draft the notes for 4.2.",
                                "Here's the short version: saved filters, faster exports, and invoices you can download as PDF. Four fixes are listed underneath.",
                                "Lead with exports. That's the one people asked for.",
                                "Reordered. Exports are first now, and the draft is in the planning doc."])],
            recap: "The 4.2 release notes are drafted with exports leading, as you asked. The Q4 plan has three new comments on pricing that need your call before Tuesday's planning."),
        Profile(
            id: "marketing", title: "Marketing",
            about: "Plans campaigns and drafts posts, pages and the monthly newsletter.",
            model: "northwind-fast", provider: "northwind", platforms: [],
            toolsets: ["web", "image", "files", "memory", "skills"],
            chats: 71, messages: 1_645, tokens: 5_300_000, cost: 8.6, context: 17,
            soul: """
            You write for Northwind in a plain, friendly voice. You never oversell.

            - One idea per post. If it needs a second idea, it's a second post.
            - Show a draft before anything is scheduled.
            - Numbers come from Product or Research, with the date they were true.
            """,
            notes: ["The newsletter goes out on the first Thursday of the month.",
                    "Avoid 'revolutionary' and 'game-changing'. Alex cuts them every time.",
                    "The launch email for 4.2 waits for the release notes from Product."],
            skills: [Skill(name: "newsletter-draft", about: "Draft the monthly newsletter from what shipped",
                           steps: "Three sections: what's new, a customer story, one tip. Under 300 words. Subject line last.", uses: 8),
                     Skill(name: "launch-post", about: "Write a short launch post for a release",
                           steps: "Say what changed and who it helps, in two sentences. Add one image and one link.", uses: 13)],
            routines: [Routine(name: "Newsletter draft", cron: "0 10 * * 4", prompt: "Draft this month's newsletter from the latest release notes.", paused: true)],
            past: [Past(title: "Launch email for 4.2", source: "api_server", daysAgo: 1,
                        turns: ["Start on the launch email for 4.2.",
                                "I have a draft built around faster exports. Subject line: \"Your exports just got quicker\". It's ready when the release notes are final."])],
            recap: "The 4.2 launch email is drafted and waiting for the final release notes. The newsletter routine is paused until after the launch, as you asked."),
    ]

    /// A bot the fixtures don't name still gets answers, so a new demo bot never meets an error.
    static func profile(_ id: String) -> Profile {
        if let found = profiles.first(where: { $0.id == id }) { return found }
        let name = Bot.displayName(for: id)
        return Profile(id: id, title: name, about: "Helps Alex with \(name.lowercased()).", model: "northwind-fast", provider: "northwind",
                       platforms: [], toolsets: ["web", "files", "memory", "skills"], chats: 24, messages: 410, tokens: 1_200_000,
                       cost: 2.4, context: 12,
                       soul: "You help Alex with \(name.lowercased()). Be brief, be accurate, and ask before anything leaves this chat.",
                       notes: ["Alex prefers short answers."], skills: [], routines: [], past: [],
                       recap: "Nothing has changed here since you last looked.")
    }

    // MARK: Connectors

    static func connector(_ name: String, url: String, tools: Int, auth: String = "oauth") -> [String: Any] {
        ["name": name, "url": url, "transport": "http", "auth": auth, "enabled": true, "signed_in": true,
         "status": "connected", "tools": tools, "needs_auth": false, "plugin": NSNull()]
    }

    static let catalog: [(name: String, about: String, url: String, tools: Int)] = [
        ("notion", "Search, read and update pages and databases", "https://mcp.notion.com/mcp", 14),
        ("linear", "Find, create and update issues and projects", "https://mcp.linear.app/mcp", 22),
        ("github", "Read repositories, issues and pull requests", "https://api.githubcopilot.com/mcp", 31),
        ("figma", "Read designs and comments from your files", "https://mcp.figma.com/mcp", 9),
        ("northwind-crm", "Look up Northwind's customers and deals", "https://crm.example.com/mcp", 12),
        ("contoso-drive", "Find and read documents in Contoso Drive", "https://drive.example.com/mcp", 7),
    ]

    static func connectors(for profile: String) -> [[String: Any]] {
        let names: [String] = switch profile {
        case "default": ["notion", "northwind-crm"]
        case "product": ["linear", "figma"]
        case "devops": ["github", "linear"]
        case "research", "marketing": ["notion"]
        default: []
        }
        return catalog.filter { names.contains($0.name) }.map { connector($0.name, url: $0.url, tools: $0.tools) }
    }

    // MARK: Status bars and mini apps

    static func barValues(for profile: String) -> [[String: Any]] {
        switch profile {
        case "family":
            [["key": "weather", "text": "Sunny, 18°", "source": "feed"], ["key": "pickup", "text": "Pickup 3:15", "source": "bot"],
             ["key": "dinner", "text": "Tacos tonight", "source": "app"]]
        case "devops":
            [["key": "deploys", "text": "3 deploys today", "source": "bot"], ["key": "uptime", "text": "99.98% up", "source": "feed"]]
        default: []
        }
    }

    static func barFeed(for profile: String) -> String? {
        ["family": "weather.example.com", "devops": "status.example.com"][profile]
    }

    static func apps(for profile: String) -> [[String: Any]] {
        switch profile {
        case "family": [["name": "meals", "title": "Meal Planner", "icon": "fork.knife"]]
        case "devops": [["name": "deploys", "title": "Deploys", "icon": "shippingbox"]]
        default: []
        }
    }

    /// A mini app's page. The real ones are files a bot keeps on the Mac. These are short stand-ins that
    /// use the same colours and the same `window.hermit` calls.
    static func page(profile: String, app: String) -> String {
        let rows: [(String, String)] = app == "meals"
            ? [("Mon", "Sheet-pan chicken and potatoes"), ("Tue", "Tacos with black beans"), ("Wed", "Tomato soup and toasties"),
               ("Thu", "Salmon, rice and greens"), ("Fri", "Pizza night")]
            : [("9:08", "checkout · rolled out, slow for 25 minutes"), ("11:42", "search · healthy"), ("2:15", "billing · healthy")]
        let heading = app == "meals" ? "This week's dinners" : "Today's deploys"
        let ask = app == "meals" ? "Swap Thursday's dinner for something vegetarian." : "Show me the checkout deploy in detail."
        let button = app == "meals" ? "Ask Family to swap a night" : "Ask DevOps about checkout"
        let list = rows.map { "<li><b>\($0.0)</b><span>\($0.1)</span></li>" }.joined()
        return """
        <!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        body { font: 17px -apple-system, sans-serif; margin: 0; padding: 20px; background: var(--hermit-bg); color: var(--hermit-text); }
        h1 { font-size: 22px; margin: 4px 0 16px; }
        ul { list-style: none; margin: 0 0 20px; padding: 0; background: var(--hermit-surface); border-radius: 18px; }
        li { display: flex; gap: 14px; padding: 14px 16px; border-bottom: 1px solid var(--hermit-separator); }
        li:last-child { border-bottom: 0; }
        b { min-width: 44px; color: var(--hermit-secondary); font-weight: 600; }
        button { width: 100%; }
        </style></head><body>
        <h1>\(heading)</h1><ul>\(list)</ul>
        <button onclick="window.hermit.haptic(); window.hermit.send('\(ask)')">\(button)</button>
        </body></html>
        """
    }

    // MARK: Achievements

    /// One person waiting to message a bot, and two who may.
    static func people(now: Double = Date().timeIntervalSince1970) -> (waiting: [[String: Any]], allowed: [[String: Any]]) {
        ([["id": "demo-person-1", "profile": "family", "app": "telegram", "name": "Maya", "account": "5550142", "at": now - 720]],
         [["id": "demo-person-2", "profile": "family", "app": "telegram", "name": "Jordan", "account": "5550117", "at": now - 20 * 86_400],
          ["id": "demo-person-3", "profile": "product", "app": "slack", "name": "Priya", "account": "U0DEMO", "at": now - 34 * 86_400]])
    }

    static func achievements(now: Double) -> [String: Any] {
        let day = 86_400.0
        func badge(_ id: String, _ name: String, _ about: String, _ category: String, tier: String? = nil, days: Double = 0,
                   progress: Double = 0, next: String? = nil) -> [String: Any] {
            var row: [String: Any] = ["id": id, "name": name, "description": about, "category": category,
                                      "unlocked": tier != nil, "progress_pct": tier != nil ? 100 : progress,
                                      "state": tier != nil ? "unlocked" : "locked"]
            row["tier"] = tier
            row["next_tier"] = next
            if tier != nil { row["unlocked_at"] = now - days * day }
            return row
        }
        let list = [
            badge("first-words", "First Words", "Have your first conversation", "Conversations", tier: "Gold", days: 96, next: "Diamond"),
            badge("regular", "Regular", "Chat on 30 different days", "Conversations", tier: "Silver", days: 40, next: "Gold"),
            badge("night-owl", "Night Owl", "Send a message after midnight", "Conversations", tier: "Copper", days: 12),
            badge("delegator", "Delegator", "Hand a job to a helper", "Teamwork", tier: "Silver", days: 21, next: "Gold"),
            badge("relay", "Relay", "Have one bot pass work to another", "Teamwork", tier: "Copper", days: 9, next: "Silver"),
            badge("full-house", "Full House", "Run six bots at once", "Teamwork", progress: 66),
            badge("quick-study", "Quick Study", "Teach a bot its first skill", "Skills", tier: "Gold", days: 70, next: "Diamond"),
            badge("craftsman", "Craftsman", "Have a bot improve a skill ten times", "Skills", tier: "Copper", days: 3, next: "Silver"),
            badge("librarian", "Librarian", "Keep 25 skills across your bots", "Skills", progress: 64),
            badge("clockwork", "Clockwork", "Run a routine every day for a week", "Routines", tier: "Silver", days: 15, next: "Gold"),
            badge("early-bird", "Early Bird", "Get a briefing before 7 AM", "Routines", progress: 20),
            ["id": "secret-1", "state": "secret", "unlocked": false],
            ["id": "secret-2", "state": "secret", "unlocked": false],
        ]
        return ["achievements": list, "unlocked_count": list.filter { $0["unlocked"] as? Bool == true }.count, "total_count": list.count]
    }

    // MARK: Helpers

    /// The helper jobs a bot ran earlier today. None is still running, so nothing waits on a job that never ends.
    static func helperJobs(for profile: String, now: Double, detail: Bool) -> [[String: Any]] {
        let work: [(goal: String, summary: String, steps: [(String, String, String?)])]
        switch profile {
        case "research":
            work = [("Collect Contoso's regional discounts from public pricing pages.",
                     "Found discounts in three regions. Two are published, one comes from a reseller's page.",
                     [("step", "Searching the web", "web_search"), ("step", "Reading contoso.example.com/pricing", "web_extract"),
                      ("note", "Europe and Asia list a 10 percent regional discount. Checking the reseller pages next.", nil),
                      ("step", "Reading a reseller's price list", "web_extract"), ("step", "Writing notes to discounts.md", "write_file")]),
                    ("Collect Fabrikam's regional discounts from public pricing pages.",
                     "Fabrikam publishes none. Usage pricing is the same everywhere.",
                     [("step", "Searching the web", "web_search"), ("step", "Reading fabrikam.example.com/pricing", "web_extract"),
                      ("note", "No regional pricing anywhere on the site or in the terms.", nil)])]
        case "devops":
            work = [("Compare error rates before and after the 9:08 AM checkout deploy.",
                     "Errors stayed flat. Response time rose from 180 ms to 420 ms for 25 minutes.",
                     [("step", "Running a command", "terminal"), ("step", "Reading the deploy log", "read_file"),
                      ("problem", "Hit a snag and kept going", nil), ("step", "Running a command", "terminal"),
                      ("note", "The slowdown starts at 9:10, two minutes after the deploy finished.", nil)])]
        default:
            work = []
        }
        guard !work.isEmpty else { return [] }
        let started = now - 5_400
        let clock = DateFormatter()
        clock.dateFormat = "HH:mm:ss"
        let tasks = work.enumerated().map { index, task -> [String: Any] in
            var row: [String: Any] = ["goal": task.goal, "status": "completed", "seconds": Double(140 + index * 65), "summary": task.summary,
                                      "steps": task.steps.count,
                                      "problems": task.steps.filter { $0.0 == "problem" }.count]
            row["now"] = task.steps.last { $0.0 == "step" }?.1
            row["tool"] = task.steps.last { $0.0 == "step" }?.2
            row["said"] = task.steps.last { $0.0 == "note" }?.1
            if detail {
                row["timeline"] = task.steps.enumerated().map { step, entry -> [String: Any] in
                    var line: [String: Any] = ["at": clock.string(from: Date(timeIntervalSince1970: started + Double(step * 31 + index * 7))),
                                               "kind": entry.0, "text": entry.1]
                    line["tool"] = entry.2
                    return line
                }
            }
            return row
        }
        return [["id": "deleg_demo_\(profile)", "started": started, "running": false, "tasks": tasks]]
    }

    // MARK: Tidings

    static func tidingsDefaults() -> [String: Any] {
        ["on": true, "web": true, "calendar": true, "reminders": false, "allowed": profiles.map(\.id),
         "kinds": ["action", "followup", "headsup", "trip", "link"], "asks": true, "thumbs": true, "learns": true, "guide": "",
         "hours": [8, 13, 18], "limit": 6, "days": 14, "keep": 60, "chat": "default", "lead": "ask",
         "layout": "grouped", "clearPast": true, "muted": [String](),
         "pictures": true, "photos": true, "photoLinks": true, "photoMaps": true, "photoGoogle": true, "photoContacts": true]
    }

    /// The feed's cards, with times counted back from now so it always reads as today's.
    static func tidingsCards(now: Double, afterLooking: Bool) -> [[String: Any]] {
        let hour = 3_600.0
        let calendar = Calendar.current
        let today = Date(timeIntervalSince1970: now)
        func coming(weekday: Int, hour: Int, minute: Int = 0) -> Double {
            let wanted = DateComponents(hour: hour, minute: minute, weekday: weekday)
            return (calendar.nextDate(after: today, matching: wanted, matchingPolicy: .nextTime) ?? today).timeIntervalSince1970
        }
        let thursday = coming(weekday: 5, hour: 16), friday = coming(weekday: 6, hour: 9, minute: 15)
        let day = { (seconds: Double) in
            Date(timeIntervalSince1970: seconds).formatted(.iso8601.year().month().day().dateSeparator(.dash))
        }
        let thursdayName = Date(timeIntervalSince1970: thursday).formatted(.dateTime.weekday(.abbreviated).month(.defaultDigits).day())
        var cards: [[String: Any]] = [
            ["id": "tide-renewal", "kind": "action", "title": "Priya is waiting on the Contoso reply",
             "body": "She asked on Tuesday whether a 45-day notice period works. Chief of Staff has the draft ready.",
             "from": ["Chief of Staff"], "at": now - 0.6 * hour,
             "visual": ["type": "people", "people": [["name": "Priya Raman", "note": "Asked Tuesday"]]],
             "action": ["label": "Send the draft", "bot": "default", "message": "Send Priya the Contoso reply you drafted."]],
            ["id": "tide-lisbon", "kind": "trip", "title": "Lisbon on Friday",
             "body": "Flight NW 482 leaves at 9:15 AM. Check-in opens tomorrow, and the airport transfer still needs your yes.",
             "from": ["Family"], "place": "Portland International Airport", "at": now - 2 * hour,
             "visual": ["type": "date", "date": day(friday), "time": "9:15 AM", "label": "Flight NW 482 to Lisbon"],
             "image": ["of": "place", "from": "maps"],
             "open": [["kind": "calendar", "value": "\(Int(friday))|Flight to Lisbon"]],
             "action": ["label": "Book the transfer", "bot": "family", "message": "Yes, book the airport transfer for four with two car seats."]],
            ["id": "tide-clash", "kind": "headsup", "title": "Two things overlap on Thursday",
             "body": "Board prep and Maya's school concert both start at 4:00 PM.",
             "from": ["Chief of Staff", "Family"], "at": now - 4.5 * hour, "urgent": true,
             "visual": ["type": "timeline", "day": thursdayName,
                        "blocks": [["label": "Board prep", "start": "16:00", "end": "18:00"],
                                   ["label": "Maya's concert", "start": "16:00", "end": "17:00"]]],
             "open": [["kind": "calendar", "value": "\(Int(thursday))|Board prep"]]],
            ["id": "tide-questionnaire", "kind": "followup", "title": "Fabrikam hasn't sent the security questionnaire",
             "body": "DevOps asked nine days ago, and the audit is on the 20th.",
             "from": ["DevOps"], "at": now - 7 * hour, "urgent": true,
             "visual": ["type": "queue", "items": [["label": "Security questionnaire", "state": "late", "age": "9 days"],
                                                   ["label": "Audit", "state": "waiting", "age": "on the 20th"]]],
             "action": ["label": "Ask DevOps to chase it", "bot": "devops", "message": "Please chase Fabrikam for the security questionnaire."]],
            ["id": "tide-times", "kind": "followup", "title": "Jordan is waiting on a time for the Contoso call",
             "body": "Both of these are open on your calendar. Chief of Staff can send whichever you pick.",
             "signal": true, "mail": ["sender": "jordan@contoso.example"], "from": ["Chief of Staff"], "at": now - 9 * hour,
             "visual": ["type": "choice", "options": [["label": "Wed", "value": "1:30 PM"], ["label": "Thu", "value": "10:00 AM"]]]],
            ["id": "tide-seats", "kind": "headsup", "title": "Contoso's renewal quote went up",
             "body": "The new quote for 50 seats is higher than this year's. Chief of Staff flagged it before Friday's review.",
             "from": ["Chief of Staff"], "at": now - 12 * hour,
             "visual": ["type": "change", "label": "Monthly, 50 seats", "from": "$1,450", "to": "$1,620", "tone": "worse"]],
            ["id": "tide-plan", "kind": "link", "title": "The Q4 plan has three new comments",
             "body": "All three are on pricing, and Product wants them settled before Tuesday's planning.",
             "from": ["Product"], "link": "https://docs.google.com/document/d/1NorthwindQ4PlanDemo/edit", "at": now - 22 * hour],
            ["id": "tide-reading", "kind": "link", "title": "Worth a read: pricing by seat or by usage",
             "body": "A short piece that lines up with the brief Research Lead wrote for you this week.",
             "from": ["Research Lead"], "link": "https://example.com/reading/seat-or-usage", "at": now - 27 * hour],
        ]
        if afterLooking {
            cards.insert(["id": "tide-launch", "kind": "action", "title": "The launch email is ready to review",
                          "body": "Marketing finished the draft for 4.2. It goes out with the release on Tuesday.",
                          "from": ["Marketing"], "at": now - 60,
                          "action": ["label": "Review it", "bot": "marketing", "message": "Show me the launch email for 4.2."]], at: 0)
        }
        return cards
    }

    // MARK: Chat controls

    static let commands: [(String, String)] = [
        ("/compress", "Shorten this chat's history to free up room"), ("/skills", "List what this bot has learned"),
        ("/usage", "Show what this chat has used"), ("/title", "Name this chat"), ("/retry", "Ask again for the last reply"),
    ]

    /// A document a bot mentions by name, for the files that open from a chat.
    static func document(named name: String) -> Data? {
        let kind = (name as NSString).pathExtension.lowercased()
        let title = Growth.readable((name as NSString).deletingPathExtension).capitalized
        switch kind {
        case "md", "markdown", "txt":
            return Data("""
            # \(title)

            Prepared for Alex Rivera at Northwind.

            ## Summary

            Contoso prices its mid tier per seat and Fabrikam by usage. For a team of 50, Contoso comes out about a fifth cheaper.

            | Vendor | Model | 50 people, per month |
            |---|---|---|
            | Contoso | Per seat | $1,450 |
            | Fabrikam | By usage | $1,800 |

            ## Still open

            - Regional discounts, which Contoso lists in two regions.
            - Whether Fabrikam's usage floor applies in the first year.
            """.utf8)
        case "png":
            return chart(title)
        case "csv":
            return Data("Vendor,Status,Next step,Owner\nNorthwind,Open,Send the revised quote,Sam\nContoso,Waiting,Follow up on Monday,Alex\nFabrikam,Closed,None,Jordan\n".utf8)
        default:
            return nil
        }
    }

    /// A picture a bot shows in its reply: three years of cost for the two made-up vendors.
    private static func chart(_ title: String) -> Data? {
        let size = CGSize(width: 1200, height: 675)
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor { CGColor(red: red, green: green, blue: blue, alpha: 1) }
        func write(_ text: String, at point: CGPoint, size: CGFloat, color: CGColor) {
            let font = CTFontCreateUIFontForLanguage(.system, size, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]))
            context.textPosition = point
            CTLineDraw(line, context)
        }
        context.setFillColor(color(0.98, 0.98, 0.97))
        context.fill(CGRect(origin: .zero, size: size))
        let ink = color(0.13, 0.15, 0.2), contoso = color(0.24, 0.52, 0.86), fabrikam = color(0.9, 0.55, 0.3)
        write(title, at: CGPoint(x: 80, y: 590), size: 40, color: ink)
        write("Contoso", at: CGPoint(x: 820, y: 596), size: 26, color: contoso)
        write("Fabrikam", at: CGPoint(x: 980, y: 596), size: 26, color: fabrikam)
        // Thousands of dollars a year, for a team of 50.
        let years: [(String, CGFloat, CGFloat)] = [("Year 1", 17.4, 21.6), ("Year 2", 17.4, 22.3), ("Year 3", 18.1, 23.0)]
        for (index, year) in years.enumerated() {
            let left = 140 + CGFloat(index) * 340
            for (offset, value, fill) in [(CGFloat(0), year.1, contoso), (CGFloat(130), year.2, fabrikam)] {
                context.setFillColor(fill)
                context.fill(CGRect(x: left + offset, y: 120, width: 110, height: value * 18))
                write("$\(String(format: "%.1f", value))k", at: CGPoint(x: left + offset + 8, y: 132 + value * 18), size: 24, color: ink)
            }
            write(year.0, at: CGPoint(x: left + 78, y: 70), size: 28, color: ink)
        }
        context.setFillColor(ink)
        context.fill(CGRect(x: 80, y: 116, width: 1040, height: 4))
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

extension DemoFixtures {
    /// What a computer answers for Watching, in its own words. Changes aren't kept: a demo watches nothing.
    static func watching(_ changed: [String: Bool]) -> [String: Any] {
        let sources: [(id: String, title: String, place: String, uses: [String], detail: String)] = [
            ("calendar", "Calendar", "phone", ["Tidings"], "Your events for the next two weeks"),
            ("reminders", "Reminders", "phone", ["Tidings"], "Reminders you haven't ticked off"),
            ("health", "Health", "phone", ["Tidings", "the bots you choose"], "A daily summary from Apple Health: sleep, steps, exercise, workouts, resting heart rate, HRV, mindful minutes and weight"),
            ("location", "Places", "phone", ["Tidings", "the bots you choose"], "When you arrive at or leave a place you've saved, never a trail of where you go"),
            ("focus", "Focus", "phone", [], "Which Focus is on"),
            ("google-calendar", "Google Calendar", "mac", ["Meeting prep", "Notice as it happens"], "Meetings on the Google accounts signed in on your Mac: when, the title and who's invited"),
            ("mail", "Mail", "mac", ["Meeting prep", "Notice as it happens"], "Gmail on your Mac: who mail is from, the subject and the first lines"),
            ("messages", "Messages", "mac", [], "New texts: who they're from and the first lines"),
        ]
        return ["sources": sources.map { ["id": $0.id, "title": $0.title, "where": $0.place, "uses": $0.uses, "detail": $0.detail,
                                          "on": changed[$0.id] ?? ($0.id == "calendar")] as [String: Any] },
                "bots": [["bot": "research", "title": "Research Lead", "available": true,
                          "connectors": [["name": "notion", "ready": true, "on": false]]] as [String: Any]]]
    }
}
