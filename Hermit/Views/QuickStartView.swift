import SwiftUI

/// For someone who has never run Hermes: what an agent with hands, a clock and your accounts can do that a
/// chat app can't, laid out as a path from a first chore to a team of agents, then how to get it running.
/// Opened from the first screen, and from Settings.
struct QuickStartView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var copied: String?

    static let installCommand = "curl -fsSL https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh | bash"
    static let bridgeCommand = "hermes plugins install ellingtonsp/hermit-bridge --enable && hermes hermit setup"

    private struct Reason: Identifiable {
        let symbol: String, title: String, text: String, tint: Color
        var id: String { title }
    }

    /// One example on the path. `flow` is for the multi-step ones; `prompt` is what Copy puts on the clipboard.
    private struct Example: Identifiable {
        let title: String
        let text: String
        var flow: [String] = []
        var prompt: String? = nil
        var id: String { title }
    }

    private struct Level: Identifiable {
        let number: Int, title: String, unlock: String, tint: Color
        let uses: [String]
        let examples: [Example]
        var id: Int { number }
    }

    private let reasons: [Reason] = [
        Reason(symbol: "terminal", title: "It has hands",
               text: "It runs commands and scripts on your own computer, and reads and writes your files. A chat app can only tell you what to type.",
               tint: .orange),
        Reason(symbol: "clock.arrow.circlepath", title: "It has a clock",
               text: "It works on a schedule and keeps watch while you sleep, then taps you on the shoulder only when something needs you.",
               tint: .blue),
        Reason(symbol: "link", title: "It's signed in",
               text: "Mail, calendar, Notion, Linear, GitHub and more, so it can act where your work actually lives, not in a copy you pasted.",
               tint: .purple),
        Reason(symbol: "lock.shield", title: "It's yours",
               text: "It remembers your people and projects across months, runs the model you choose, and keeps it all on your machine.",
               tint: .teal),
    ]

    private let levels: [Level] = [
        Level(number: 1, title: "Hand it a chore",
              unlock: "One-off jobs on your own computer, done rather than explained.",
              tint: .green, uses: ["Your files", "Commands"],
              examples: [
                Example(title: "Tidy up",
                        text: "File every invoice in Downloads by vendor and month, and delete installers older than 30 days."),
                Example(title: "Find out why",
                        text: "My Mac feels slow. Work out why and tell me what you'd change before you change anything."),
              ]),
        Level(number: 2, title: "Put it on a schedule",
              unlock: "Routines that run on time, whether or not you remember.",
              tint: .mint, uses: ["Schedules", "Mail", "Calendar"],
              examples: [
                Example(title: "Morning brief",
                        text: "Every weekday at 6:30, send me today's meetings, anything in my inbox that really needs me, and any clashes."),
                Example(title: "Money check",
                        text: "On the 1st of each month, read my card statements in email and tell me about new subscriptions and price rises."),
              ]),
        Level(number: 3, title: "Let it keep watch",
              unlock: "It checks for you and stays quiet until something changes.",
              tint: .teal, uses: ["Schedules", "The web"],
              examples: [
                Example(title: "The slot you need",
                        text: "Check the passport office's booking page every 15 minutes and tell me the moment a slot opens before June."),
                Example(title: "Is it up?",
                        text: "Every 5 minutes, check my website and the backup drive. Only tell me if something's wrong."),
              ]),
        Level(number: 4, title: "Let it act for you",
              unlock: "It does the next step itself and asks before anything you'd want to see first.",
              tint: .blue, uses: ["Connectors", "Approvals"],
              examples: [
                Example(title: "Scheduling",
                        text: "When someone asks to meet, find a time that works, draft the reply, and send it once I approve."),
                Example(title: "After the call",
                        text: "After each customer meeting, draft the follow-up email and update the deal in our CRM."),
              ]),
        Level(number: 5, title: "Build a pipeline",
              unlock: "Several steps that run end to end, with little to no input from you.",
              tint: .indigo, uses: ["Schedules", "Connectors", "Commands", "The web"],
              examples: [
                Example(title: "Sales: meeting briefs",
                        text: "Walk into every meeting already knowing the room.",
                        flow: ["Tomorrow's calendar", "Research each company and attendee online", "Past emails and CRM notes", "A one-page brief before each meeting"],
                        prompt: "Every evening at 8, look at tomorrow's meetings. For each one with people outside my company, research the company and every attendee online (recent news, funding, role, anything they've published), check our past emails and CRM notes, and send me a one-page brief with talking points and open questions. Don't contact anyone."),
                Example(title: "Product: research to requirements",
                        text: "Turn what the market is saying into work your team can pick up.",
                        flow: ["Competitor changelogs, reviews and forums", "A weekly intel brief in Notion", "Top themes become draft requirements", "Issues in Linear for your review"],
                        prompt: "Every Monday, read our competitors' changelogs, new app reviews, and forum threads about our category. Write an intel brief in Notion with what changed and what customers are asking for. For the top three themes, draft a short requirements doc and open Linear issues in Triage for me to review."),
                Example(title: "DevOps: always on call",
                        text: "Fix the routine problems itself, and wake you only for the rest.",
                        flow: ["Health checks every 5 minutes", "Runbook fix: restart, clear space, roll back", "An incident with logs in Linear", "Pages you only if the fix didn't work"],
                        prompt: "Every 5 minutes, check our services' health endpoints, error rates and disk space. If something's wrong and it's in the runbook, apply the fix and note what you did. If that doesn't clear it within 10 minutes, open an urgent Linear incident with the logs attached and message me."),
              ]),
        Level(number: 6, title: "Run a team",
              unlock: "A few bots with their own jobs and memory, handing work to each other.",
              tint: .purple, uses: ["Several bots", "Everything above"],
              examples: [
                Example(title: "A product team",
                        text: "Research flows into product, product into engineering, and ops watches what ships.",
                        flow: ["A researcher bot gathers market signals", "A product bot turns them into requirements", "An engineering bot opens draft fixes and PRs", "An ops bot watches releases and escalates to you"]),
                Example(title: "A small shop",
                        text: "The back office runs itself while you serve customers.",
                        flow: ["A support bot answers routine email", "A stock bot reorders before you run out", "A books bot reconciles receipts monthly and flags gaps"]),
                Example(title: "A research lab",
                        text: "Keep up with your field without losing your evenings.",
                        flow: ["A reader bot scans new papers each night", "A lab bot reruns the promising ones in a notebook on your Mac", "A writer bot sends the group a Friday digest"]),
              ]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                header
                section("Why not just ChatGPT or Claude?") {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(reasons) { reason in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: reason.symbol)
                                    .symbolRenderingMode(.hierarchical)
                                    .font(.system(size: scaled(19), weight: .semibold))
                                    .foregroundStyle(reason.tint)
                                    .frame(width: 42, height: 42)
                                    .background(reason.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(reason.title).font(.system(size: scaled(16), weight: .semibold))
                                    Text(reason.text).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                }
                section("From a first chore to a team",
                        note: "Start at the top. Each step builds on the one before, and most people are surprised how soon they reach the pipelines.") {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(levels) { level in
                            levelRow(level, last: level.number == levels.count)
                        }
                    }
                }
                section("Get Hermes running") {
                    VStack(alignment: .leading, spacing: 18) {
                        step(1, "A Mac or Linux computer that stays on. A Mac mini on a shelf is ideal; a laptop works while it's awake.")
                        step(2, "Tailscale on that computer and on this \(Device.name), signed in to the same account. It lets your phone reach home from anywhere, privately.") {
                            if let url = URL(string: "https://tailscale.com/download") {
                                Link("Get Tailscale", destination: url).font(.system(size: scaled(15), weight: .medium))
                            }
                        }
                        step(3, "On the computer, open Terminal and install Hermes. It walks you through picking a model, from Claude or GPT with your own key to a free one running on the Mac.") {
                            command(Self.installCommand)
                        }
                        step(4, "Then add Hermit's connection. It asks before each change and ends with an address and a short code.") {
                            command(Self.bridgeCommand)
                        }
                        step(5, "Copy what it printed, come back here, and tap Paste.")
                        if let docs = URL(string: "https://hermes-agent.nousresearch.com/docs") {
                            Link(destination: docs) {
                                Label("Hermes documentation", systemImage: "book")
                                    .font(.system(size: scaled(15), weight: .medium))
                            }
                            .padding(.leading, 38)
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            Button { dismiss() } label: {
                Text("Got It")
                    .font(.system(size: scaled(17), weight: .semibold))
                    .foregroundStyle(Theme.pillText)
                    .frame(maxWidth: 512)
                    .frame(height: 54)
                    .background(Theme.pill, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Theme.background)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.background.ignoresSafeArea())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image("HermitMark")
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text("Meet your own agent").font(.system(size: scaled(28), weight: .bold))
            Text("Hermes is an AI agent that lives on your own computer, signed in to your accounts, working on a schedule. Hermit is how you reach it from your phone.")
                .font(.system(size: scaled(16)))
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 32)
    }

    private func section<Content: View>(_ title: String, note: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: scaled(20), weight: .semibold))
                if let note {
                    Text(note).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            content()
        }
    }

    // MARK: The path

    /// A numbered stop on a line that runs down the left, so the levels read as one climb.
    private func levelRow(_ level: Level, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Text("\(level.number)")
                    .font(.system(size: scaled(15), weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(level.tint.gradient, in: Circle())
                if !last {
                    Rectangle()
                        .fill(LinearGradient(colors: [level.tint.opacity(0.7), level.tint.opacity(0.15)], startPoint: .top, endPoint: .bottom))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("LEVEL \(level.number)")
                        .font(.system(size: scaled(11), weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(level.tint)
                    Text(level.title).font(.system(size: scaled(18), weight: .semibold))
                    Text(level.unlock).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
                .accessibilityElement(children: .combine)
                WrapLayout(spacing: 6) {
                    ForEach(level.uses, id: \.self) { use in
                        Text(use)
                            .font(.system(size: scaled(12), weight: .medium))
                            .foregroundStyle(level.tint)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(level.tint.opacity(0.14), in: Capsule())
                    }
                }
                ForEach(level.examples) { example in
                    exampleCard(example, tint: level.tint)
                }
            }
            .padding(.bottom, last ? 0 : 26)
        }
    }

    private func exampleCard(_ example: Example, tint: Color) -> some View {
        let prompt = example.prompt ?? example.text
        let isPrompt = example.flow.isEmpty
        return VStack(alignment: .leading, spacing: 8) {
            Text(example.title).font(.system(size: scaled(15), weight: .semibold))
            Text(isPrompt ? "“\(example.text)”" : example.text)
                .font(.system(size: scaled(15)))
                .foregroundStyle(isPrompt ? Theme.primary : Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !example.flow.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(example.flow.enumerated()), id: \.offset) { index, stage in
                        HStack(alignment: .top, spacing: 10) {
                            VStack(spacing: 0) {
                                Circle().fill(tint).frame(width: 8, height: 8).padding(.top, 6)
                                if index < example.flow.count - 1 {
                                    Rectangle().fill(tint.opacity(0.35)).frame(width: 1.5).frame(maxHeight: .infinity)
                                }
                            }
                            .frame(width: 8)
                            Text(stage).font(.system(size: scaled(14)))
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.bottom, index < example.flow.count - 1 ? 8 : 0)
                        }
                    }
                }
                .padding(.top, 2)
                .accessibilityElement(children: .combine)
            }
            if isPrompt || example.prompt != nil {
                Button {
                    UIPasteboard.general.string = prompt
                    Haptics.step()
                    copied = prompt
                } label: {
                    Label(copied == prompt ? "Copied" : "Copy prompt", systemImage: copied == prompt ? "checkmark" : "doc.on.doc")
                        .font(.system(size: scaled(13), weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Setup

    private func step<Extra: View>(_ number: Int, _ text: String, @ViewBuilder extra: () -> Extra = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.system(size: scaled(14), weight: .semibold))
                .foregroundStyle(Theme.pillText)
                .frame(width: 26, height: 26)
                .background(Theme.pill, in: Circle())
            VStack(alignment: .leading, spacing: 10) {
                Text(text).font(.system(size: scaled(15)))
                    .fixedSize(horizontal: false, vertical: true)
                extra()
            }
        }
    }

    private func command(_ text: String) -> some View {
        Button {
            UIPasteboard.general.string = text
            Haptics.step()
            copied = text
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.system(size: scaled(13), design: .monospaced))
                    .foregroundStyle(Theme.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Label(copied == text ? "Copied" : "Copy", systemImage: copied == text ? "checkmark" : "doc.on.doc")
                    .font(.system(size: scaled(13), weight: .medium))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.codeFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied == text ? "Copied" : "Copy command")
    }
}

/// On the first screen: one tap into the guide for someone who doesn't have Hermes yet.
struct QuickStartCard: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                Image(systemName: "sparkles")
                    .font(.system(size: scaled(18), weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("New to Hermes?").font(.system(size: scaled(16), weight: .semibold))
                    Text("What a personal agent can do, and how to set one up.")
                        .font(.system(size: scaled(14)))
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: scaled(14), weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.primary)
    }
}
