import SwiftUI

/// Renders any `hermes_card` result: mail drafts, events, documents and more share this layout.
struct RichCardView: View {
    let card: RichCard
    let answered: String?
    /// The second value is the final draft, when this card was an editable one.
    let perform: (RichCard.Action, RichCard?) -> Void
    /// Set in a chat, where Send can go straight to Gmail.
    var mail: ChatModel? = nil
    var mailCard: String? = nil
    /// The chat the card lives in, when it isn't `mail`'s own, such as a routine's shown on a project page.
    var mailSession: String? = nil
    /// The run of this card's solo button, when one was tapped.
    var solo: SoloJob? = nil
    var soloTaken = false
    /// Got it (false) or Talk about this (true).
    var onSoloTake: ((Bool) -> Void)? = nil
    /// Off where a button that runs a connector only opens the card's chat, which asks there.
    var asksHere = true
    /// On for a project's or area's page, which doesn't ask Gmail for your addresses while Mail is off in Watching. Send
    /// asks for them then, and shows the one it goes from before sending.
    var onPage = false
    @Environment(\.openURL) private var openURL
    @Environment(\.shownProject) private var shownProject
    @Environment(\.cardInset) private var cardInset
    /// Set where a card can be talked about: the chat quotes it above the composer, Waiting on You opens its
    /// chat that way. For when none of the card's choices is right.
    @Environment(\.replyToMessage) private var replyToMessage
    @Environment(\.showCard) private var showCard
    @State private var fieldValues: [String: String] = [:]
    @State private var bodyText: String?
    @FocusState private var focusedField: String?
    @State private var accounts: [MailAccount] = []
    @State private var chosenFrom: String?
    @State private var sending = false
    @State private var sendError: String?
    @State private var cheers = 0
    @State private var confirming: RichCard.Action?
    @State private var copied: RichCard.Action?
    /// Counts taps, so copying again keeps "Copied" up for its full time.
    @State private var copies = 0
    @State private var inputs: [String: CardValue] = [:]
    @AppStorage(CardLook.key) private var decorated = true

    private var tint: Color? { decorated ? CardTint.color(card.tint) : nil }
    private var cover: RichCard.Cover? { decorated ? card.cover : nil }

    private var resolvedAnswer: String? {
        answered ?? card.decisionAnswer
    }

    private var history: CardHistory? { mailCard.flatMap { mail?.cardHistory[$0] } }

    private var isDraft: Bool {
        resolvedAnswer == nil && card.isMailDraft
    }

    /// The address shown is the address used, so the card never sends from anything you can't see.
    private var fromAddress: String? {
        let wanted = [chosenFrom, card.mail?.from, card.fields?.first { $0.label.lowercased() == "from" }?.value]
        return wanted.compactMap { $0 }.first { want in accounts.contains { $0.email == want } }
            ?? accounts.first { $0.default }?.email ?? accounts.first?.email
    }

    /// Only a real Send goes to Gmail. Something like Save draft still goes to the agent.
    private func sendsDirectly(_ action: RichCard.Action) -> Bool {
        isDraft && mail != nil && card.sendsMail(action)
    }

    /// To and Subject come from the agent. From and Cc are always offered, as in Mail.
    private var draftFields: [RichCard.Field] {
        var fields = card.fields ?? []
        if !fields.contains(where: { $0.label.lowercased() == "from" }) {
            fields.insert(.init(label: "From", value: ""), at: 0)
        }
        if !fields.contains(where: { $0.label.lowercased() == "cc" }) {
            let index = (fields.firstIndex { $0.label.lowercased() == "to" } ?? fields.count - 1) + 1
            fields.insert(.init(label: "Cc", value: ""), at: min(index, fields.count))
        }
        return fields
    }

    private var finalDraft: RichCard {
        var final = card
        final.fields = draftFields.map { field in
            let isFrom = field.label.lowercased() == "from"
            return .init(label: field.label, value: isFrom ? fromAddress ?? field.value : fieldValues[field.label] ?? field.value)
        }
        final.body = bodyText ?? card.body
        return final
    }

    private var options: [RichCard.Action] { (card.actions ?? []).filter { $0.style == "option" } }
    private var buttons: [RichCard.Action] { card.buttons }

    private var primary: RichCard.Action? { card.primaryAction }

    private var secondary: [RichCard.Action] {
        buttons.filter { $0 != primary }
    }

    private var isQuestion: Bool { !options.isEmpty }

    /// What the reply quotes, so the bot knows which card you mean.
    private var quote: String {
        [card.title, card.subtitle, card.body].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? card.app ?? "This card"
    }

    /// Talking it over is offered while the card waits on you, and not on a solo run or a finished card.
    private var chatsAbout: ReplyAction? { resolvedAnswer == nil && solo == nil ? replyToMessage : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
          if let solo, soloTaken {
            soloTakenRow(solo)
          } else {
            if let cover {
                CardCoverView(cover: cover, tint: CardTint.color(cover.tint ?? card.tint) ?? .indigo)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 25, topTrailingRadius: 25, style: .continuous))
                    .padding([.horizontal, .top], -17)
            }
            if card.app != "Question" || (decorated && card.icon != nil) { header }
            if let title = card.title, !title.isEmpty {
                Text(title).font(.system(size: scaled(18), weight: .semibold))
            }
            if let subtitle = card.subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
            }
            // Above the choices, since it may change what you'd pick.
            if let changes = history?.changes { CardChangesView(changes: changes) }
            if resolvedAnswer == nil, solo == nil, let mail, let mailCard {
                CardDayLine(session: mailSession ?? mail.bot.sessionId, card: mailCard)
            }
            // Not on that project's own page: it would open the page you're on, in another drawer.
            if let subject = Subjects.shown(card), subject.lowercased() != shownProject?.lowercased() {
                SubjectChip(name: subject)
            }
            if isDraft {
                editableDraft
            } else {
                // The native event or checklist already shows these details.
                let native = card.thread != nil || (card.message != nil && Integrations.isOn(Integrations.messagesCompose))
                    || (card.event != nil && Integrations.isOn(Integrations.calendar))
                    || (card.reminders?.isEmpty == false && Integrations.isOn(Integrations.reminders))
                if !native, let fields = card.fields, !fields.isEmpty { fieldList(fields) }
                if card.message == nil || !Integrations.isOn(Integrations.messagesCompose),
                   let body = card.body, !body.isEmpty { MarkdownText(text: body) }
            }
            if let blocks = card.blocks, !blocks.isEmpty { CardBlocksView(blocks: blocks, inputs: $inputs, locked: resolvedAnswer != nil) }
            if let event = card.event, Integrations.isOn(Integrations.calendar) {
                // A meeting with guests is made in Google Calendar, since Apple's calendar can't invite anyone.
                if event.guests?.isEmpty == false, Integrations.isOn(Integrations.invites), let mail, let mailCard {
                    InviteCardBody(event: event, cardID: mailCard, chat: mail)
                } else {
                    EventCardBody(event: event, cardID: mailCard, profile: mail?.bot.profile)
                }
            }
            if let reminders = card.reminders, !reminders.isEmpty, Integrations.isOn(Integrations.reminders) {
                RemindersCardBody(reminders: reminders, cardID: mailCard, list: card.reminderList, profile: mail?.bot.profile)
            }
            if let thread = card.thread, !thread.messages.isEmpty {
                ThreadCardBody(thread: thread)
            }
            if let message = card.message, Integrations.isOn(Integrations.messagesCompose) {
                MessageCardBody(message: message, answered: resolvedAnswer != nil) { sent in
                    guard let mail, let mailCard else { return }
                    var final = card
                    final.message = sent
                    mail.messageSent(final, onCard: mailCard)
                }
            }
            if let entry = card.browser {
                BrowserEntryCardBody(entry: entry, answered: resolvedAnswer != nil, decision: card.decision?.token,
                                     profile: mail?.bot.profile, session: mailSession ?? mail?.bot.sessionId) { outcome in
                    guard let mail, let mailCard else { return }
                    mail.browserEntered(onCard: mailCard, outcome: outcome)
                }
            }
            if isQuestion { optionList }
            if sending {
                Text("Sending…").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
            } else if let sendError {
                Text(sendError).font(.system(size: scaled(15))).foregroundStyle(Theme.danger)
            }
            footer.disabled(sending).celebrate(cheers)
          }
        }
        .task(id: copies) {
            guard copied != nil, (try? await Task.sleep(for: CardCopy.shownFor)) != nil else { return }
            withAnimation(.snappy) { copied = nil }
        }
        .onAppear { if inputs.isEmpty { inputs = CardBlocksView.defaults(card.blocks) } }
        .task(id: isDraft) {
            // Asked again on coming back into view while there are none, in case the Mac was out of reach.
            if isDraft, accounts.isEmpty, let mail { accounts = (try? await mail.mailAccounts(auto: onPage)) ?? [] }
        }
        .foregroundStyle(Theme.primary)
        .environment(\.cardTint, tint)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .padding(.trailing, cardInset)
        .contentShape(Rectangle())
        .onTapGesture {
            if card.actions?.isEmpty != false, let url = card.url.flatMap(URL.init(string:)) { openURL(url) }
        }
        .asksBeforeCall($confirming, fill: fillText) { perform(filled($0), nil) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            CardIconTile(card: card, decorated: decorated)
            Text(card.app ?? "Hermes").font(.system(size: scaled(17)))
            Spacer()
            if card.url != nil {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: scaled(13), weight: .semibold))
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    private var editableDraft: some View {
        ScrollViewReader { proxy in
            draftRows.onChange(of: focusedField) { _, field in
                guard let field else { return }
                // The keyboard pushes these rows up, behind the chat's floating header.
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation(.snappy) { proxy.scrollTo(field, anchor: UnitPoint(x: 0.5, y: 0.3)) }
                }
            }
        }
    }

    private var draftRows: some View {
        VStack(spacing: 0) {
            ForEach(draftFields, id: \.label) { field in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(field.label)
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 58, alignment: .leading)
                    if field.label.lowercased() == "from" {
                        fromPicker(fallback: field.value)
                    } else {
                        TextField("", text: fieldBinding(field),
                                  prompt: Text(field.label == "Cc" ? "name@example.com" : "").foregroundStyle(Theme.tertiary))
                            .textInputAutocapitalization(field.label.lowercased() == "subject" ? .sentences : .never)
                            .autocorrectionDisabled(field.label.lowercased() != "subject")
                            .keyboardType(field.label.lowercased() == "subject" ? .default : .emailAddress)
                            .focused($focusedField, equals: field.label)
                    }
                }
                .id(field.label)
                .font(.system(size: scaled(16)))
                .padding(.vertical, 10)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            TextField("", text: Binding(get: { bodyText ?? card.body ?? "" }, set: { bodyText = $0 }), axis: .vertical)
                .font(.system(size: scaled(17)))
                .lineSpacing(3)
                .padding(.top, 12)
        }
    }

    @ViewBuilder
    private func fromPicker(fallback: String) -> some View {
        if accounts.count > 1 {
            Menu {
                ForEach(accounts, id: \.email) { account in
                    Button(account.email) { chosenFrom = account.email }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(fromAddress ?? fallback).lineLimit(1).minimumScaleFactor(0.8)
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: scaled(11), weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
                .foregroundStyle(Theme.primary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(fromAddress ?? fallback).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func fieldBinding(_ field: RichCard.Field) -> Binding<String> {
        Binding(get: { fieldValues[field.label] ?? field.value }, set: { fieldValues[field.label] = $0 })
    }

    @ViewBuilder private var optionList: some View {
        ForEach(Array(options.enumerated()), id: \.element) { index, option in
            Button { run(option) } label: {
                HStack(spacing: 12) {
                    Text(String(UnicodeScalar(65 + index % 26).map(Character.init) ?? "?"))
                        .font(.system(size: scaled(13), weight: .medium))
                        .foregroundStyle(resolvedAnswer == option.label ? Theme.pillText : Theme.secondary)
                        .frame(width: 28, height: 28)
                        .background(resolvedAnswer == option.label ? Theme.pill : Theme.fill,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text(option.label).font(.system(size: scaled(17))).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(resolvedAnswer != nil)
        }
        // None of the choices fits: say what you'd rather, about this card.
        if let chatsAbout {
            Button { chatsAbout(quote) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bubble.left")
                        .font(.system(size: scaled(13), weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 28, height: 28)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("Something else").font(.system(size: scaled(17))).foregroundStyle(Theme.secondary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Quotes this card so you can reply in your own words")
        }
    }

    private func fieldList(_ fields: [RichCard.Field]) -> some View {
        VStack(spacing: 0) {
            ForEach(fields, id: \.self) { field in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(field.label)
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 58, alignment: .leading)
                    Text(field.value)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .font(.system(size: scaled(16)))
                .padding(.vertical, 10)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
        }
    }

    /// A finished card you took: its title and what was done, on one line, so the stack visibly shrinks.
    private func soloTakenRow(_ job: SoloJob) -> some View {
        HStack(spacing: 10) {
            Image(systemName: job.worked ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(job.worked ? Color.green : Color.orange)
            Text(job.worked ? (job.result ?? job.label) : (card.title ?? job.label))
                .font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func soloFooter(_ job: SoloJob) -> some View {
        if job.isRunning {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(job.status == "queued" && !job.id.isEmpty ? "Waiting its turn: \(job.label)" : "Working on it: \(job.label)")
                    .font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if job.worked {
                    Label { Text(job.result ?? "Done").font(.system(size: scaled(16), weight: .medium)) }
                        icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green) }
                    if let needs = job.needsYou {
                        Label { Text(needs).font(.system(size: scaled(15))) }
                            icon: { Image(systemName: "hand.raised.fill").foregroundStyle(Color.orange) }
                    }
                } else {
                    Label { Text(job.problem ?? "That didn't work.").font(.system(size: scaled(15))) }
                        icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange) }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        Spacer(minLength: 0)
                        soloButtons(job)
                    }
                    VStack(spacing: 8) { soloButtons(job) }
                }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func soloButtons(_ job: SoloJob) -> some View {
        if let url = job.openURL {
            Button("Open") { openURL(url) }.font(.system(size: scaled(16))).foregroundStyle(Theme.secondary).fixedSize()
        }
        Button("Talk about this") { Haptics.tap(); onSoloTake?(true) }
            .font(.system(size: scaled(16))).foregroundStyle(Theme.secondary).fixedSize()
        if !job.worked, let again = card.actions?.first(where: { $0.label == job.label }) {
            soloPill("Retry") { run(again) }
        } else {
            soloPill("Got it") { onSoloTake?(false) }
        }
    }

    private func soloPill(_ label: String, _ tapped: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); tapped() } label: {
            Text(label)
                .font(.system(size: scaled(16), weight: .medium))
                .foregroundStyle(Theme.pillText)
                .padding(.horizontal, 22)
                .frame(minHeight: 38)
                .background(Theme.pill, in: Capsule())
        }
        .fixedSize()
    }

    /// What a button says now: a copy button says so for a moment.
    private func label(_ action: RichCard.Action) -> String { copied == action ? "Copied" : action.label }

    /// Copying outlasts the answer: the text is often pasted after another button settles the card.
    @ViewBuilder
    private var footer: some View {
        if solo != nil || resolvedAnswer != nil, !card.copyButtons.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    settledFooter
                    Spacer(minLength: 0)
                    settledCopies
                }
                VStack(alignment: .leading, spacing: 12) {
                    settledFooter
                    settledCopies
                }
            }
        } else {
            settledFooter
        }
    }

    /// Darker than the answer beside them, which looks the same as a quiet button.
    private var settledCopies: some View {
        ForEach(card.copyButtons, id: \.self) { action in
            Button { run(action) } label: {
                Text(label(action))
                    .font(.system(size: scaled(16), weight: .semibold))
                    .foregroundStyle(Theme.primary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var settledFooter: some View {
        if let solo {
            soloFooter(solo)
        } else if let answered = resolvedAnswer {
            // A question shows its answer on the option itself, unless it closed without one.
            if let closing = history?.closing() {
                VStack(alignment: .leading, spacing: 8) {
                    Text(closing).fixedSize(horizontal: false, vertical: true)
                    if let next = history?.closed?.next, let showCard {
                        Button("See the new card") { showCard(next) }
                            .buttonStyle(.plain)
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.primary)
                            .frame(minHeight: 32)
                            .contentShape(Rectangle())
                    }
                }
                .font(.system(size: scaled(16)))
                .foregroundStyle(Theme.secondary)
            } else if !isQuestion {
                Text(answered).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary)
            }
        } else if card.status != nil || !buttons.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if let status = card.status, !fitsBesideButtons(status) {
                    Text(status).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                }
                // One row when it fits, otherwise stacked. Labels are never cut off.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) {
                        if let status = card.status, fitsBesideButtons(status) {
                            Text(status).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).fixedSize()
                        }
                        Spacer(minLength: 0)
                        if !isQuestion, let chatsAbout { chatAboutButton(chatsAbout) }
                        ForEach(secondary, id: \.self) { secondaryButton($0).fixedSize() }
                        if let primary { primaryButton(primary).fixedSize() }
                    }
                    VStack(spacing: 8) {
                        if let primary { primaryButton(primary, wide: true) }
                        ForEach(secondary, id: \.self) { secondaryButton($0).frame(maxWidth: .infinity).frame(height: scaledHeight(36)) }
                        if !isQuestion, let chatsAbout {
                            Button("Chat about this") { chatsAbout(quote) }
                                .font(.system(size: scaled(16)))
                                .foregroundStyle(Theme.secondary)
                                .frame(maxWidth: .infinity).frame(height: scaledHeight(36))
                        }
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func fitsBesideButtons(_ status: String) -> Bool { status.count <= 16 }

    /// Beside the buttons, quiet: for when neither is what you want.
    private func chatAboutButton(_ reply: ReplyAction) -> some View {
        Button { reply(quote) } label: {
            Image(systemName: "bubble.left")
                .font(.system(size: scaled(16), weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .padding(-6)
        }
        .accessibilityLabel("Chat about this")
    }

    private func secondaryButton(_ action: RichCard.Action) -> some View {
        Button(label(action)) { run(action) }
            .font(.system(size: scaled(16)))
            .foregroundStyle(Theme.secondary)
    }

    private func primaryButton(_ action: RichCard.Action, wide: Bool = false) -> some View {
        Button { run(action) } label: {
            Text(label(action))
                .font(.system(size: scaled(16), weight: .medium))
                .foregroundStyle(Theme.pillText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 22)
                .frame(maxWidth: wide ? .infinity : nil)
                .frame(minHeight: 38)
                .background(Theme.pill, in: Capsule())
        }
    }

    private func run(_ action: RichCard.Action) {
        if action.style == "option" { Haptics.step() } else { Haptics.tap() }
        if CardCopy.run(action) {
            copies += 1
            withAnimation(.snappy) { copied = action }
            return
        }
        if let url = action.url.flatMap(URL.init(string:)) {
            openURL(url)
        } else if sendsDirectly(action), let mail, let mailCard {
            if AppStore.shared.isDemo {
                // Nothing is sent in a demo. The card just celebrates as it would.
                cheers += 1
                return
            }
            sending = true
            sendError = nil
            Task {
                await sendMail(mail, onCard: mailCard)
                sending = false
            }
        } else if action.call != nil, asksHere {
            // A button that runs a connector always shows exactly what it will do first, whatever the bot wrote.
            confirming = action
        } else {
            // Discarding has no text to preserve. Anything else carries the exact final version.
            perform(filled(action), isDraft && action == primary ? finalDraft : nil)
        }
    }

    /// The accounts are asked for again when there are none yet, since not hearing from the Mac isn't the same as
    /// it having no Gmail account. An address that only turns up now is shown first, never sent from unseen.
    private func sendMail(_ mail: ChatModel, onCard id: String) async {
        do {
            if accounts.isEmpty {
                let shown = finalDraft.fields?.first { $0.label.lowercased() == "from" }?.value
                accounts = try await mail.mailAccounts()
                if let from = fromAddress, from != shown {
                    sendError = "This goes from \(from). Tap again to send it."
                    return
                }
            }
            guard let from = fromAddress else {
                sendError = "No Gmail account is set up on the \(Host.name)."
                return
            }
            try await mail.sendMail(finalDraft, from: from, onCard: id, session: mailSession)
            cheers += 1
        } catch {
            sendError = AppStore.friendly(error)
            Haptics.warning()
        }
    }

    /// {{input.x}} in a message becomes what was entered; a calling button carries the values to the Mac,
    /// where the plugin puts them into the arguments the bot wrote.
    private func filled(_ action: RichCard.Action) -> RichCard.Action {
        var action = action
        if action.call != nil {
            if !inputs.isEmpty { action.inputs = inputs }
        } else if let message = action.message {
            action.message = fillText(message)
            // The Mac runs the message as the bot wrote it, so it needs what was typed, too.
            if action.solo == true, !inputs.isEmpty { action.inputs = inputs }
        }
        return action
    }

    private func fillText(_ text: String) -> String {
        inputs.reduce(text) { text, entry in text.replacingOccurrences(of: "{{input.\(entry.key)}}", with: entry.value.summary) }
    }

    /// "Notion: update page", from mcp__notion__notion_update_page, and "Wispr flow: list folders".
    static func describe(call: String) -> String {
        let parts = call.components(separatedBy: "__")
        guard parts.count >= 3, parts[0] == "mcp" else { return call }
        let connector = parts[1]
        var tool = parts.dropFirst(2).joined(separator: "_")
        if tool.lowercased().hasPrefix(connector.lowercased() + "_") || tool.lowercased().hasPrefix(connector.lowercased() + "-") {
            tool = String(tool.dropFirst(connector.count + 1))
        }
        let words = { (text: String) in text.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ") }
        return "\(words(connector).capitalized(with: nil).prefix(1))\(words(connector).dropFirst()): \(words(tool))"
    }
}

extension View {
    /// Asks before a card's button runs a connector, showing the tool and what it's given. Every place that shows such
    /// a button goes through this.
    func asksBeforeCall(_ action: Binding<RichCard.Action?>, fill: @escaping (String) -> String = { $0 },
                        run: @escaping (RichCard.Action) -> Void) -> some View {
        confirmationDialog(action.wrappedValue.map { "\($0.label)?" } ?? "",
                           isPresented: Binding(get: { action.wrappedValue != nil }, set: { if !$0 { action.wrappedValue = nil } }),
                           titleVisibility: .visible, presenting: action.wrappedValue) { action in
            Button(action.label) { run(action) }
            Button("Cancel", role: .cancel) {}
        } message: { action in
            let args = (action.with ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key): \(fill($0.value.summary))" }
            Text(([RichCardView.describe(call: action.call ?? "")] + args).joined(separator: "\n"))
        }
    }
}
