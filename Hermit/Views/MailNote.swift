import SwiftUI

/// What a Gmail message says, read from Gmail itself.
struct MailPreview: Decodable, Sendable, Hashable {
    let from: String
    var address: String?
    let subject: String
    let says: String
    let at: Double
    /// When you wrote in the thread since, if you did.
    var replied: Double?

    /// The account and message a Gmail link points to.
    static func reference(_ link: String?) -> (account: String, id: String)? {
        guard let link, link.contains("mail.google.com"),
              let match = link.firstMatch(of: /authuser=([^&#\s]+)[^#\s]*#[a-z]+\/(?:[^\/\s]+\/)?([0-9a-f]{16})/) else { return nil }
        return (String(match.1).removingPercentEncoding ?? String(match.1), String(match.2))
    }
}

/// An email made ready on the Mac: what it says in a sentence, the whole of it, and either the reply, drafted in
/// your voice, or why none is needed.
struct MailNoteData: Decodable, Sendable, Hashable {
    let from: String
    let subject: String
    let says: String
    let at: Double
    var replied: Double?
    var summary: String?
    var body: String?
    var reply: Bool?
    var why: String?
    var draft: Draft?

    struct Draft: Decodable, Sendable, Hashable {
        let from: String
        let to: String
        var cc: String?
        let subject: String
        let body: String
        var reply_to_message_id: String?
    }

    /// The draft as a mail card, so it edits and sends like any other, through the Mac.
    var draftCard: RichCard? {
        guard let draft else { return nil }
        var fields: [[String: String]] = [["label": "To", "value": draft.to], ["label": "Subject", "value": draft.subject]]
        if let cc = draft.cc, !cc.isEmpty { fields.insert(["label": "Cc", "value": cc], at: 1) }
        var mail: [String: String] = ["from": draft.from]
        if let reply = draft.reply_to_message_id { mail["reply_to_message_id"] = reply }
        let card: [String: Any] = ["app": "Mail", "title": draft.subject, "fields": fields, "body": draft.body, "mail": mail,
                                   "actions": [["label": "Send", "style": "primary", "message": "Send"]]]
        return (try? JSONSerialization.data(withJSONObject: card)).flatMap { try? JSONDecoder().decode(RichCard.self, from: $0) }
    }

    /// The [gaps] the draft leaves for you, such as [date].
    var gaps: [String] {
        guard let body = draft?.body else { return [] }
        return body.matches(of: /\[[^\]\n]{1,40}\]/).map { String($0.output) }
    }
}

enum MailNote {
    /// A notice about mail, not a draft of it: a draft already shows its words.
    static func about(_ card: RichCard) -> (account: String, id: String)? {
        guard !["mail", "email", "gmail"].contains((card.app ?? "").lowercased()) else { return nil }
        // Text to copy has to be in view, which the note wouldn't show.
        guard card.copyButtons.isEmpty else { return nil }
        return MailPreview.reference(card.url) ?? card.actions?.lazy.compactMap { MailPreview.reference($0.url) }.first
    }

    /// The notice's own buttons that still mean something here: not its draft request, nor its Gmail link,
    /// which the note does better.
    static func leftover(_ card: RichCard) -> [RichCard.Action] {
        (card.actions ?? []).filter { action in
            !action.label.lowercased().contains("draft") && MailPreview.reference(action.url) == nil
        }
    }
}

/// A card that only said someone wrote, made useful: who, what they want in a sentence, the whole email a tap
/// away, and the reply ready to send, or why none is needed. The notice's other buttons stay, small.
struct MailNoticeView: View {
    let notice: RichCard
    let tint: Color
    /// The chat the reply is sent from, so the bot hears it went, and the card it answers.
    let chat: ChatModel
    let cardID: String
    /// The chat the notice lives in, so sending answers it there.
    var session: String? = nil
    var onSent: () -> Void = {}
    /// Off where a button that runs a connector only opens the notice's chat, which asks there.
    var asksHere = true
    let perform: (RichCard.Action) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    @State private var preview: MailPreview?
    @State private var note: MailNoteData?
    @State private var reading = true
    /// Mail is off in Watching, so the email is read only when you ask.
    @State private var waitsForTap = false
    @State private var whole = false
    @State private var confirming: RichCard.Action?

    private var ref: (account: String, id: String)? { MailNote.about(notice) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if let draft = note?.draftCard {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Your reply, ready", tint: tint, symbol: "arrowshape.turn.up.left.fill", help: Help.reply).padding(.leading, -6)
                    if let gaps = note?.gaps, !gaps.isEmpty {
                        Label("Fill \(gaps.joined(separator: ", ")) before sending", systemImage: "exclamationmark.circle.fill")
                            .font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(.orange)
                    }
                    ReplyDraft(draft: draft, chat: chat, cardID: cardID, session: session, tint: tint, onSent: onSent)
                }
            }
            buttons
        }
        .task(id: notice.url) { await load(auto: true) }
        .asksBeforeCall($confirming) { perform($0) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "envelope.fill").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(tint)
                Text(preview?.from ?? notice.title ?? "Mail").font(.system(size: scaled(15), weight: .semibold)).lineLimit(1)
                Spacer(minLength: 6)
                if let at = preview?.at {
                    Text(Date(timeIntervalSince1970: at).formatted(.relative(presentation: .named)))
                        .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
                if let ref, let link = URL(string: "https://mail.google.com/mail/?authuser=\(ref.account)#all/\(ref.id)") {
                    Button { TidingsOpen.open(link) } label: {
                        Image(systemName: "arrow.up.right").font(.system(size: scaled(12), weight: .bold)).foregroundStyle(Theme.tertiary)
                            .frame(width: 28, height: 28).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open in Gmail")
                }
            }
            if let subject = preview?.subject, !subject.isEmpty {
                Text(subject).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            if let summary = note?.summary, !summary.isEmpty {
                Text(summary).font(.system(size: scaled(17))).fixedSize(horizontal: false, vertical: true)
            } else if let says = preview?.says {
                Text(says).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).lineLimit(3)
            }
            if waitsForTap {
                if let body = notice.body, !body.isEmpty {
                    Text(body).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).lineLimit(4)
                }
                Button {
                    waitsForTap = false
                    reading = true
                    Task { await load(auto: false) }
                } label: {
                    Text("Read the email").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(tint)
                        .frame(minHeight: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if reading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Reading it").font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
            }
            if let body = note?.body, !body.isEmpty {
                Button {
                    withAnimation(.snappy) { whole.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Text(whole ? "Hide the email" : "Show the whole email")
                        Image(systemName: whole ? "chevron.up" : "chevron.down").font(.system(size: scaled(10), weight: .bold))
                    }
                    .font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(tint)
                }
                .buttonStyle(.plain)
                if whole {
                    Text(body).font(.system(size: scaled(14))).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
            if let replied = note?.replied ?? preview?.replied {
                Label("You replied \(Date(timeIntervalSince1970: replied).formatted(.relative(presentation: .named)))",
                      systemImage: "checkmark.circle.fill")
                    .font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(.green)
            } else if note?.reply == false {
                Label(["No reply needed", note?.why].compactMap { $0 }.joined(separator: ": "), systemImage: "checkmark.circle")
                    .font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.hairline))
    }

    @ViewBuilder private var buttons: some View {
        let rest = MailNote.leftover(notice)
        if !rest.isEmpty, chat.answeredCards[cardID] == nil {
            HStack(spacing: 8) {
                ForEach(rest, id: \.label) { action in
                    // With no reply needed, dismissing it is the thing to do.
                    let leads = note?.reply == false && action == rest.first
                    Button {
                        Haptics.tap()
                        if action.call != nil, asksHere { confirming = action } else { perform(action) }
                    } label: {
                        Text(action.label).font(.system(size: scaled(14), weight: .semibold))
                            .foregroundStyle(leads ? Theme.background : Theme.primary)
                            .padding(.horizontal, 16).frame(height: 36)
                            .background(leads ? Theme.primary : Theme.fill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func load(auto: Bool) async {
        defer { reading = false }
        guard let api = store.bridgeAPI, let ref else { return }
        do {
            if preview == nil { preview = try await api.mailMessage(account: ref.account, id: ref.id, auto: auto) }
        } catch where auto && (error as? APIError)?.status == 409 {
            waitsForTap = true
            return
        } catch {}
        if note == nil { note = try? await api.mailNote(account: ref.account, id: ref.id, auto: auto) }
    }
}

/// The reply, compact: who it goes to, its words, and Send. Edit opens the words in place.
struct ReplyDraft: View {
    let draft: RichCard
    let chat: ChatModel
    let cardID: String
    var session: String? = nil
    let tint: Color
    var onSent: () -> Void = {}
    @State private var text = ""
    @State private var editing = false
    @State private var sending = false
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var to: String { draft.fields?.first { $0.label == "To" }?.value ?? "" }
    private var sent: Bool { chat.answeredCards[cardID] == "Sent" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("To \(to)").font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).lineLimit(1)
            if editing {
                TextField("Your reply", text: $text, axis: .vertical)
                    .font(.system(size: scaled(15))).focused($focused)
                    .padding(10)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text(text).font(.system(size: scaled(15))).fixedSize(horizontal: false, vertical: true)
                    .onTapGesture { editing = true; focused = true }
            }
            if let problem { Text(problem).font(.system(size: scaled(13))).foregroundStyle(.red) }
            if sent {
                Label("Sent", systemImage: "checkmark.circle.fill").font(.system(size: scaled(15), weight: .semibold)).foregroundStyle(.green)
            } else {
                HStack(spacing: 8) {
                    Button { editing.toggle(); focused = editing } label: {
                        Text(editing ? "Done" : "Edit").font(.system(size: scaled(15), weight: .semibold))
                            .padding(.horizontal, 18).frame(height: 40).background(Theme.fill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button { send() } label: {
                        HStack(spacing: 6) {
                            if sending { ProgressView().controlSize(.small) }
                            Text("Send").font(.system(size: scaled(15), weight: .semibold))
                        }
                        .foregroundStyle(Theme.background)
                        .padding(.horizontal, 24).frame(height: 40).background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    // A [gap] left in would go out as it is.
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || text.contains(/\[[^\]\n]{1,40}\]/))
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(tint.opacity(0.4)))
        .onAppear { if text.isEmpty { text = draft.body ?? "" } }
    }

    private func send() {
        guard let from = draft.mail?.from else { return }
        var final = draft
        final.body = text
        sending = true
        problem = nil
        editing = false
        Task {
            do {
                try await chat.sendMail(final, from: from, onCard: cardID, session: session)
                onSent()
            } catch {
                problem = AppStore.friendly(error)
                Haptics.warning()
            }
            sending = false
        }
    }
}
