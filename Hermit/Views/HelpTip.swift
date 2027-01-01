import SwiftUI

/// One piece of the areas and projects guide (docs/AREAS-GUIDE.md), shown where it applies: what the thing is,
/// how to use it, and an example. The examples are made up, so they suit anyone.
struct HelpTopic: Sendable {
    let title: String
    let text: String
    var example: String? = nil
}

enum Help {
    static let areas = HelpTopic(
        title: "Areas and projects",
        text: "Areas are the big parts of your work or life, each with its own rules: what a project is there, its stages, its bots and where its records are kept. Projects live in an area: one ongoing thing worth following, with its own page. Everything else in an area is its pulse. Bots suggest new projects, and Hermit can find them in the chats you choose; you decide.",
        example: "Area: Sales. Projects: Acme deal, Globex deal. Pulse: a one-off intro and a newsletter.")
    static let projectIs = HelpTopic(
        title: "What a project is here",
        text: "One line that lets bots tell a project from a one-off, so only things worth following become projects.",
        example: "Sales: \"a deal with one customer\". Family: \"a trip or an event\". Engineering: \"a release\".")
    static let stages = HelpTopic(
        title: "Stages",
        text: "The order your work moves through, separated by commas. They label and order the stage strip on the area's page. With a source of truth, each project's stage is the record's own, and stages the record uses that aren't listed still show.",
        example: "Lead, Demo, Proposal, Won, Lost")
    static let finishedStages = HelpTopic(
        title: "Finished stages",
        text: "Which stages mean a project is over, whatever you call them. At one of them its next date is hidden and you're offered to archive it. A follow-up with a date of its own still comes up on its day. Until you pick, it's judged from the project's stage and what the area is about. Turn it on and pick none if no stage means that.",
        example: "Engineering: Shipped, Dropped. School: Enrolled. Travel: Home again.")
    static let raising = HelpTopic(
        title: "What's worth raising",
        text: "What you want brought up in this area, in a few lines of your own. It comes before the usual advice when a project's open items, decisions and next step are chosen, and bots prepare drafts from those. You can also ask a bot to change it: the change shows here, with Undo. It never lets a bot send, change or contact anything without your OK.",
        example: "\"Once a release has shipped, only raise bugs people reported and follow-ups with a date.\"")
    static let sourceOfTruth = HelpTopic(
        title: "Source of truth",
        text: "Where this area's records are kept. Each project's stage, dates and next step are copied from its record, never guessed, by the bot under Read by, which needs a connector to that system. Records are read every six hours and when you open a page. When newer mail shows one is out of date, you approve the change.",
        example: "HubSpot, read by your sales bot: the Acme deal shows Deal Stage \"Contract Sent\" from HubSpot. Jira: each project is an epic, and its stage is the epic's Status.")
    static let whereItLives = HelpTopic(
        title: "Where it lives",
        text: "The apps this area's work happens in. Their links lead each project's Sources, so what matters is at the top. Bots are told where to look. Connectors your bots have, such as meeting transcripts, are listed below the apps: a bot searches the ones you choose for each project.",
        example: "Sales: Gmail, Calendar and HubSpot. Engineering: GitHub and Jira.")
    static let bots = HelpTopic(
        title: "Bots",
        text: "The bots that work in this area. Their cards are sorted into it and its projects, and they can suggest new projects here.",
        example: "Sales: your sales bot and your chief of staff.")
    static let rules = HelpTopic(
        title: "Rules",
        text: "Prepare drafts and updates: what's open on your side of each project is made ready to approve by its bot, such as a reply with Send or a record change with Approve. Nothing is sent or changed until you tap. Bots add projects: without it, a bot suggests and you choose. Quiet after: a project with nothing new goes quiet by itself. With a source of truth, a next date there keeps it in sight.",
        example: "With Prepare on, \"Reply to Dana about pricing\" arrives as a drafted reply, ready to send.")
    static let pulse = HelpTopic(
        title: "Pulse",
        text: "Everything in this area that isn't a project, newest first: one-off cards, notices, small asks. Hold an item to make it a project.",
        example: "\"Intro from Sam to Globex\" in the pulse, held and made into the Globex deal.")
    static let deck = HelpTopic(
        title: "Waiting on you",
        text: "The cards waiting for you, full size. Swipe sideways to go through them and answer each right here. A tap never waits on a busy bot: it runs alongside the others, and the card leaves at once. The strip underneath shows where each went. The clock puts a card off until the morning of a day you pick. × marks a card as not needed, after confirmation unless you turn it off in Settings.",
        example: "Tap Not needed on one card and Send on the next; both run, and the strip shows \"Done\" and \"Sent\".")
    static let tray = HelpTopic(
        title: "Started here",
        text: "What you started from these pages in the last two hours: working, done, sent, or Needs you. You're notified when one needs you or doesn't work. Tap a row to open its card.",
        example: "\"Draft reply · Dana wrote back — Needs you: pick a time\". Tap Finish to choose one.")
    /// Made each time, since it names the computer.
    static var reply: HelpTopic { HelpTopic(
        title: "Your reply, ready",
        text: "A reply drafted in your voice from the email. Edit it or send it as it is; it goes from your \(Host.name) as a reply in the same thread. Send stays off while the draft has a [gap] for you to fill.",
        example: "\"Thanks Dana, Tuesday at 2 works. I'll send the invite. [your title]\" — fill the gap, then Send.") }
    static let record = HelpTopic(
        title: "The record",
        text: "This project's record in its source of truth, as its bot last read it: the status, then the other fields. Tap a field to change it: its bot makes the change there and reads the record back. Open goes to the record itself.",
        example: "HubSpot · Contract Sent. Amount 12,000. Close date Jan 15. Read 2 hours ago.")
    static let behind = HelpTopic(
        title: "When the record is behind",
        text: "Mail or cards newer than the record show something it doesn't have yet. Update makes the change, Edit lets you change the words first, and Not this drops it. The record's bot makes the change and reads the record back, and nothing changes there until you tap.",
        example: "Stage: Contacted → Demo Scheduled, from the calendar invite sent Dec 4.")
    static let nextStep = HelpTopic(
        title: "Next step",
        text: "The one thing this project needs next, from its mail, cards and record, with other ways to go below it. The button does it: a bot prepares something, a field of the record changes, or the project waits, goes on hold or is archived. Bots send nothing until you approve their card. Not now shows the next idea. Turn this off in Settings, under Features.",
        example: "Archive this project. The clinic signed with someone else on Dec 12. Or: check back Jan 5.")
    static let decide = HelpTopic(
        title: "Decide",
        text: "What only you can settle, one at a time. Where your mail, cards or notes point to an answer, it's marked Suggested, with why. Something else takes your own words. Your answer goes into where the project stands, and drafts that depend on it are written again. Doesn't matter drops the question for good.",
        example: "Which quote do you want to go with? Harbor Print, suggested: it's $200 less and ready a week sooner.")
    static let ready = HelpTopic(
        title: "Ready for your OK",
        text: "Emails written in your voice and time found on your calendar for what's still open. Read it, change any words, then Send or Add. Nothing goes out or onto your calendar until you tap, and Not now puts a draft away. In an area whose bots prepare work, theirs arrive as cards instead.",
        example: "To Dana, Re: Terms. \"60 days works for us.\" Send.")
    static let standing = HelpTopic(
        title: "Where it stands",
        text: "What's true now, in a line and a few facts. Each fact shows what it rests on: a mail chip opens Gmail, a card chip opens its chat. The dots beside a fact let you say it's wrong, and the next brief won't repeat it. Update reads everything again.",
        example: "\"Pricing is with Dana's finance team; she expects an answer by Friday.\" Mail: Re: pricing, Dec 2.")
    static let actions = HelpTopic(
        title: "Still open",
        text: "What's left to do: yours first, with a solid ring, then what you're waiting on from someone else, dashed. Tap a ring when it's done. Tap the words to see what they came from, and hold one to say it's wrong.",
        example: "Reply to Dana's note. Waiting on them: the signed order form.")
    static let sources = HelpTopic(
        title: "Sources",
        text: "Every link about this project, by app, the area's key apps first: records, threads, files, events. Links on its cards gather here by themselves; Add a link for anything else.",
        example: "HubSpot: Acme deal. Gmail: 4 threads. Drive: Acme proposal.")
}

/// A small ⓘ that opens its topic in a bubble beside it.
struct HelpButton: View {
    let topic: HelpTopic
    var tint: Color = Theme.tertiary
    @State private var shown = false

    var body: some View {
        Button {
            Haptics.tap()
            shown = true
        } label: {
            Image(systemName: "questionmark.circle").font(.system(size: scaled(13), weight: .medium)).foregroundStyle(tint)
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("About \(topic.title)")
        // Opening down, under the ⓘ: sideways, a bubble near the screen's edge was squeezed and cut its text.
        .popover(isPresented: $shown, arrowEdge: .top) {
            HelpCard(topic: topic).presentationCompactAdaptation(.popover)
        }
    }
}

struct HelpCard: View {
    let topic: HelpTopic
    @State private var height: CGFloat = 240

    var body: some View {
        // Scrolls inside a capped height: low on a form, a long topic ran out of room and its text was cut.
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 300, height: min(height, 260))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(topic.title).font(.system(size: scaled(16), weight: .semibold))
            Text(topic.text).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let example = topic.example {
                VStack(alignment: .leading, spacing: 4) {
                    Text("EXAMPLE").font(.system(size: scaled(11), weight: .bold)).tracking(0.6).foregroundStyle(Theme.tertiary)
                    Text(example).font(.system(size: scaled(14))).fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(16)
        .frame(width: 300, alignment: .leading)
        .foregroundStyle(Theme.primary)
    }
}
