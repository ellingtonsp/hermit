import SwiftUI

/// What only you can settle, one question at a time: the answers worth picking from, with the suggested one marked
/// and why, or your own words.
struct DecideCard<Chips: View>: View {
    let decisions: [SubjectPage.Brief.Decision]
    let tint: Color
    let answer: (_ question: String, _ text: String) -> Void
    let skip: (String) -> Void
    @ViewBuilder let chips: ([SubjectPage.Brief.Evidence]) -> Chips
    @State private var writing = false
    @State private var text = ""
    /// The question just answered, until the page comes back without it.
    @State private var settled: String?
    @FocusState private var typing: Bool

    private var current: SubjectPage.Brief.Decision? { decisions.first }

    var body: some View {
        if let current {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SectionLabel(text: "Decide", tint: tint, symbol: "arrow.triangle.branch", help: Help.decide)
                    Spacer(minLength: 0)
                    if decisions.count > 1 {
                        Text("1 of \(decisions.count)").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                            .padding(.trailing, 6)
                    }
                }
                card(current)
            }
            .animation(.snappy, value: current)
            .onChange(of: current) { writing = false; text = ""; settled = nil }
        }
    }

    private func card(_ decision: SubjectPage.Brief.Decision) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(decision.question).font(.system(size: scaled(18), weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                if let why = decision.why {
                    Text(why).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !decision.options.isEmpty {
                VStack(spacing: 8) { ForEach(decision.options, id: \.self) { option($0, of: decision) } }
            }
            if writing || decision.options.isEmpty { field(decision) }
            HStack {
                if !decision.options.isEmpty, !writing {
                    Button("Something else") { Haptics.tap(); writing = true; typing = true }
                }
                Spacer(minLength: 0)
                Button("Doesn't matter") { settle(decision) { skip(decision.question) } }
            }
            .buttonStyle(.plain)
            .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
            if !decision.evidence.isEmpty { chips(decision.evidence) }
        }
        .disabled(settled == decision.question)
        .opacity(settled == decision.question ? 0.5 : 1)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(tint.opacity(0.3)))
    }

    private func option(_ option: String, of decision: SubjectPage.Brief.Decision) -> some View {
        let suggested = option == decision.suggest
        return Button { settle(decision) { answer(decision.question, option) } } label: {
            HStack(spacing: 8) {
                Text(option).font(.system(size: scaled(16), weight: .medium)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if suggested {
                    Text("Suggested").font(.system(size: scaled(12), weight: .semibold)).opacity(0.75)
                }
            }
            .foregroundStyle(suggested ? Theme.pillText : Theme.primary)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: scaledHeight(46), alignment: .leading)
            .background(suggested ? Theme.pill : Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(suggested ? .clear : Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func field(_ decision: SubjectPage.Brief.Decision) -> some View {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return HStack(alignment: .bottom, spacing: 8) {
            TextField("Your answer", text: $text, axis: .vertical).lineLimit(1...5).focused($typing)
                .font(.system(size: scaled(16)))
                .padding(.horizontal, 14).padding(.vertical, 11)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.hairline))
            Button { settle(decision) { answer(decision.question, words) } } label: {
                Image(systemName: "arrow.up").font(.system(size: scaled(16), weight: .bold)).foregroundStyle(Theme.pillText)
                    .frame(width: 42, height: 42).background(Theme.pill, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(words.isEmpty).opacity(words.isEmpty ? 0.35 : 1)
            .accessibilityLabel("Save answer")
        }
    }

    private func settle(_ decision: SubjectPage.Brief.Decision, _ act: () -> Void) {
        Haptics.step()
        settled = decision.question
        typing = false
        act()
        // One that didn't go through can be answered again.
        Task { try? await Task.sleep(for: .seconds(8)); if settled == decision.question { settled = nil } }
    }
}

/// Emails written and time found, to read and approve. The first is open; the rest are a line each until tapped, so
/// nothing is sent without its words on screen.
struct ReadyCard<Chips: View>: View {
    let drafts: [SubjectPage.Draft]
    let sent: [SubjectPage.Sent]
    let tint: Color
    /// Sends or puts away, and says why when it couldn't.
    let answer: (_ draft: SubjectPage.Draft, _ send: Bool, _ body: String?) async -> String?
    /// Named "Ready for your OK", unless it's inside a step that says what it is.
    var titled = true
    @ViewBuilder let chips: ([SubjectPage.Brief.Evidence]) -> Chips
    @State private var opened: String?
    @State private var words: [String: String] = [:]
    @State private var editing: String?
    @State private var working: String?
    @State private var problems: [String: String] = [:]
    @FocusState private var focused: Bool

    private var showing: String? { drafts.contains { $0.id == opened } ? opened : drafts.first?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !drafts.isEmpty, titled { SectionLabel(text: "Ready for your OK", tint: tint, symbol: "checkmark.seal", help: Help.ready) }
            ForEach(drafts) { draft in
                ProjectPanel(spacing: 12) {
                    header(draft)
                    if draft.id == showing { contents(draft) }
                }
            }
            ForEach(sent, id: \.self) { sentRow($0) }
        }
        .animation(.snappy, value: showing)
        .animation(.snappy, value: drafts)
    }

    private func header(_ draft: SubjectPage.Draft) -> some View {
        Button { Haptics.tap(); opened = draft.id } label: {
            HStack(spacing: 12) {
                Image(systemName: draft.kind == "mail" ? "envelope.fill" : "calendar.badge.plus")
                    .font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(tint)
                    .frame(width: 34, height: 34).background(tint.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.kind == "mail" ? "To \(draft.to ?? "")" : draft.time ?? "")
                        .font(.system(size: scaled(15), weight: .semibold))
                    if let cc = draft.cc, !cc.isEmpty {
                        Text("Cc \(cc)").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    }
                    Text(draft.subject ?? draft.title ?? "").font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if draft.id != showing {
                    Image(systemName: "chevron.down").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Not disabled, which would dim who it goes to.
        .allowsHitTesting(draft.id != showing)
    }

    @ViewBuilder private func contents(_ draft: SubjectPage.Draft) -> some View {
        let text = words[draft.id] ?? draft.body ?? ""
        let gaps = draft.kind == "mail" ? SubjectPage.Draft.gaps(in: text) : []
        let blocked = !gaps.isEmpty || draft.kind == "mail" && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if draft.kind == "mail" {
            if editing == draft.id {
                TextField("Your message", text: Binding(get: { text }, set: { words[draft.id] = $0 }), axis: .vertical)
                    .font(.system(size: scaled(15))).focused($focused)
                    .padding(12)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Text(text).font(.system(size: scaled(15))).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = draft.id; focused = true }
            }
            if !gaps.isEmpty {
                Label("Fill \(gaps.joined(separator: ", ")) before sending", systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(.orange)
            }
            if let from = draft.from {
                Text("From \(from)").font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
            }
        } else {
            Text("Only on your own calendar, \(draft.account ?? ""). Nobody is invited.")
                .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if let problem = problems[draft.id] {
            Text(problem).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 8) {
            Button("Not now") { act(draft, send: false) }
                .font(.system(size: scaled(15), weight: .medium)).foregroundStyle(Theme.secondary)
            Spacer(minLength: 0)
            if draft.kind == "mail" {
                Button { Haptics.tap(); editing = editing == draft.id ? nil : draft.id; focused = editing != nil } label: {
                    Text(editing == draft.id ? "Done" : "Edit").font(.system(size: scaled(15), weight: .semibold))
                        .padding(.horizontal, 18).frame(height: scaledHeight(40)).background(Theme.fill, in: Capsule())
                }
            }
            Button { act(draft, send: true) } label: {
                HStack(spacing: 6) {
                    if working == draft.id { ProgressView().controlSize(.small).tint(Theme.pillText) }
                    Text(draft.kind == "mail" ? "Send" : "Add").font(.system(size: scaled(15), weight: .semibold))
                }
                .foregroundStyle(blocked ? Theme.tertiary : Theme.pillText)
                .padding(.horizontal, 24).frame(height: scaledHeight(40)).background(blocked ? Theme.fill : Theme.pill, in: Capsule())
            }
            .disabled(blocked)
        }
        .buttonStyle(.plain)
        .disabled(working != nil)
        chips(draft.evidence)
    }

    private func sentRow(_ item: SubjectPage.Sent) -> some View {
        let row = HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text(item.kind == "mail" ? "Sent to \(item.to ?? ""): \(item.title)" : "On your calendar: \(item.title)").lineLimit(1)
            Spacer(minLength: 0)
            Text(Date(timeIntervalSince1970: item.at).formatted(.relative(presentation: .named))).foregroundStyle(Theme.tertiary)
        }
        .font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .contentShape(Rectangle())
        return Group {
            if let link = item.link.flatMap(URL.init(string:)) { Link(destination: link) { row } } else { row }
        }
    }

    private func act(_ draft: SubjectPage.Draft, send: Bool) {
        Haptics.step()
        working = draft.id
        editing = nil
        problems[draft.id] = nil
        Task {
            let problem = await answer(draft, send, draft.kind == "mail" && send ? words[draft.id] ?? draft.body : nil)
            problems[draft.id] = problem
            working = nil
            if problem != nil { Haptics.warning() } else if send { Haptics.success() }
        }
    }
}

/// The one thing a project needs next: a button that does it, other ways to go, or neither for now.
struct NextStepCard<Ready: View, Chips: View>: View {
    let step: SubjectPage.Step
    let tint: Color
    /// Does a step or turns it down, and says why when it couldn't.
    let act: (_ step: SubjectPage.Step, _ how: String) async -> String?
    /// Asks a bot for something of your own.
    let ask: () -> Void
    /// The email or time it's about, to approve right here.
    @ViewBuilder let ready: () -> Ready
    @ViewBuilder let chips: ([SubjectPage.Brief.Evidence]) -> Chips
    @State private var working: String?
    @State private var problem: String?

    var body: some View {
        if step.do == "parked" { parked } else {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Next step", tint: tint, symbol: "arrow.forward.circle", help: Help.nextStep)
                card
            }
            .onChange(of: step.id) { problem = nil }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(step.text ?? step.label).font(.system(size: scaled(18), weight: .semibold))
                if let why = step.why, !why.isEmpty {
                    Text(why).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if step.do == "draft" { ready() } else {
                VStack(alignment: .leading, spacing: 6) {
                    button(step, leads: true)
                    if let detail = step.detail, detail != step.text {
                        Text(detail).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
                    }
                }
            }
            if let options = step.options, !options.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Or").font(.system(size: scaled(13), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                    ForEach(options) { button($0, leads: false) }
                }
            }
            if let problem {
                Text(problem).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Something else") { Haptics.tap(); ask() }
                Spacer(minLength: 0)
                // A draft has its own Not now, which puts the draft away.
                if step.do != "draft" { Button("Not now") { take(step, "pass") } }
            }
            .buttonStyle(.plain)
            .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
            if let evidence = step.evidence, !evidence.isEmpty, step.do != "draft" { chips(evidence) }
        }
        .disabled(working != nil)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(tint.opacity(0.3)))
    }

    private func button(_ choice: SubjectPage.Step, leads: Bool) -> some View {
        Button { take(choice, "go") } label: {
            HStack(spacing: 10) {
                Group {
                    if working == choice.id { ProgressView().controlSize(.small).tint(leads ? Theme.pillText : Theme.primary) }
                    else { Image(systemName: choice.symbol).font(.system(size: scaled(14), weight: .semibold)) }
                }
                .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.label).font(.system(size: scaled(16), weight: leads ? .semibold : .medium))
                    // The first has its line below. Of the others, waiting and putting away speak for themselves.
                    if !leads, !["wait", "quiet", "archive"].contains(choice.do), let detail = choice.detail {
                        Text(detail).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(leads ? Theme.pillText : Theme.primary)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: scaledHeight(46), alignment: .leading)
            .background(leads ? Theme.pill : Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(leads ? .clear : Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var parked: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Label(step.text ?? "", systemImage: "calendar").foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Button(step.label) { take(step, "go") }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(tint)
                    .disabled(working != nil)
            }
            if let problem { Text(problem).foregroundStyle(Theme.danger) }
        }
        .font(.system(size: scaled(14))).padding(.horizontal, 6)
    }

    private func take(_ choice: SubjectPage.Step, _ how: String) {
        guard working == nil else { return }
        Haptics.step()
        working = choice.id
        problem = nil
        Task {
            problem = await act(choice, how)
            working = nil
            if problem != nil { Haptics.warning() } else if how == "go" { Haptics.success() }
        }
    }
}

/// What the last step did, with a way back while there is one.
struct StepDoneRow: View {
    let did: SubjectPage.Did
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            Text(did.text).lineLimit(2)
            Spacer(minLength: 0)
            if did.undo { Button("Undo", action: undo).buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(Theme.primary) }
        }
        .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
        .padding(.horizontal, 6)
    }
}
