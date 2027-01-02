import SwiftUI
import WatchKit

/// A bot's last few messages, and a way to say something back. Everything here is gone once it leaves the screen.
struct ChatView: View {
    let bot: WristSummary.Bot
    /// Whether this is still on screen. Lowering the wrist puts it away, and a message may be on its way then.
    let isShown: () -> Bool
    @Environment(PhoneLink.self) private var phone
    /// Nil until the iPhone first answers.
    @State private var reply: WristChatReply?
    /// The last look failed, and what's shown is from the one before.
    @State private var isStale = false
    @State private var asked = 0
    @State private var outbox = WristOutbox()
    @State private var suggestion: String?

    private var chat: WristChat? { if case .open(let chat)? = reply { chat } else { nil } }

    var body: some View {
        Group {
            // Two views, so the chat opens on its newest message whatever was there before it.
            if let chat {
                ScrollViewReader { scroll in
                    page { open(chat) }.defaultScrollAnchor(.bottom)
                        // A question is read before its answers, which alone would fill the screen.
                        .onChange(of: chat.lines.first { $0.asks != nil }?.id, initial: true) { _, card in
                            guard let card else { return }
                            Task { scroll.scrollTo(card, anchor: .top) }
                        }
                }
            } else {
                page { closed }
            }
        }
        .navigationTitle(bot.name)
        .task {
            while !Task.isCancelled {
                await load()
                // Sooner while it works, and after a miss: a watch that just woke can take a moment to find the iPhone.
                try? await Task.sleep(for: .seconds(isStale || chat?.step != nil ? 2.5 : 8))
            }
        }
        .task(id: chat?.finished) {
            suggestion = nil
            guard let chat, chat.finished != nil else { return }
            let found = await phone.suggestion(bot: bot.id, chat: chat.chat)
            if !Task.isCancelled { suggestion = found }
        }
    }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    // MARK: Messages

    @ViewBuilder private func open(_ chat: WristChat) -> some View {
        if chat.hasEarlier { small("Earlier messages are on your iPhone.") }
        if chat.lines.isEmpty, outbox.unsent == nil { small("No messages yet.") }
        ForEach(chat.lines) { line in
            switch line.kind {
            case .you: said(line.text, isCut: line.isCut)
            case .bot:
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.text).font(.body).privacySensitive()
                    if line.isCut { more }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(bot.name): \(line.text)\(line.isCut ? " The rest is on your iPhone." : "")")
            case .card: card(line, in: chat).id(line.id)
            }
        }
        if let unsent = outbox.unsent { said(unsent.words, isCut: false).opacity(0.6) }
        if outbox.isSending {
            doing("Sending…")
        } else if let step = chat.step {
            doing(step).accessibilityLabel("\(bot.name) is working. \(step)")
        }
        if chat.needsOK { needsOK }
        if isStale { small("Your iPhone or Hermes didn't answer. This may be out of date.") }
        ForEach([outbox.cardNote, outbox.unsent?.note].compactMap { $0 }, id: \.self) { note in
            Label(note, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange)
        }
        if !outbox.isSending { VStack(spacing: 6) { replies(chat) }.frame(maxWidth: .infinity) }
    }

    private func said(_ text: String, isCut: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text).privacySensitive()
            if isCut { more }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.white.opacity(0.17), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You: \(text)\(isCut ? " The rest is on your iPhone." : "")")
    }

    private func card(_ line: WristChat.Line, in chat: WristChat) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(line.text).font(.headline)
                if !line.detail.isEmpty { Text(line.detail).font(.footnote).foregroundStyle(.secondary) }
                if line.isCut { more }
            }
            .privacySensitive()
            .accessibilityElement(children: .combine)
            if let asks = line.asks {
                if asks.choices.isEmpty { small("Answer this in Hermit on your iPhone.") }
                ForEach(asks.choices, id: \.self) { choice in
                    Button { send(outbox.choose(card: line.id, mark: asks.mark, label: choice, in: chat.chat, bot: bot.id)) } label: {
                        Text(choice).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(outbox.isSending)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private var needsOK: some View {
        if let need = phone.summary?.needs.first(where: { $0.bot?.id == bot.id && $0.prompt != nil }) {
            NavigationLink(value: Stop.need(need)) { Text("Needs your OK") }.tint(.orange)
        } else {
            small("Needs your OK. Answer it in Hermit on your iPhone.")
        }
    }

    // MARK: Saying something

    @ViewBuilder private func replies(_ chat: WristChat) -> some View {
        if outbox.unsent?.canSendAgain == true {
            Button("Send again") { send(outbox.sendAgain(in: chat.chat, bot: bot.id)) }
            Button("Discard", role: .destructive) { outbox.discard(in: chat.chat) }
        } else {
            // The system's own screen for dictating, writing or typing. It shows the words, and its button hands them back.
            TextFieldLink(prompt: Text("Message \(bot.name)")) {
                Label("Say something", systemImage: "mic.fill").frame(maxWidth: .infinity)
            } onSubmit: { say($0) }
            .tint(Color(hex: bot.colorHex))
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
            if outbox.unsent == nil, let last = chat.finished {
                if let suggestion {
                    Button { say(suggestion) } label: { Text(suggestion).font(.footnote).frame(maxWidth: .infinity, alignment: .leading) }
                        .accessibilityLabel("Send: \(suggestion)")
                }
                let short = last.isCut ? [] : WristWords.replies(to: last.text)
                if !short.isEmpty {
                    HStack { ForEach(short, id: \.self) { word in Button(word) { say(word) } } }
                }
            }
        }
    }

    private func say(_ text: String) {
        guard let chat else { return }
        suggestion = nil
        send(outbox.say(text, in: chat.chat, bot: bot.id))
    }

    /// One at a time, and once for each tap. Nothing is ever sent again without another.
    private func send(_ message: WristMessage?) {
        guard let message else { return }
        suggestion = nil
        Task {
            let said = await phone.say(message)
            WKInterfaceDevice.current().play(said == .sent ? .success : .failure)
            outbox.heard(said, of: message)
            if said != .sent, !isShown(), phone.summary?.chats == true { phone.unsaid = "\(bot.name): \((said ?? .unsure).words)" }
            // Until the chat has it, the message keeps its place and an answered card takes no second tap.
            if isShown() { await load() }
            outbox.finish(message, said, in: chat?.chat)
        }
    }

    // MARK: Around them

    @ViewBuilder private var closed: some View {
        switch reply {
        case nil where isStale:
            small("Your iPhone didn't answer.")
            again
        case nil: doing("Getting messages…")
        case .privateChat?: small("Something private is in this chat. Open it in Hermit on your iPhone.")
        case .unchecked?:
            small("Hermes couldn't check this chat for anything private. Open it in Hermit on your iPhone.")
            again
        case .outdated?: small("To chat from here, Hermit's plugin for Hermes needs its update. For now, open this chat in Hermit on your iPhone.")
        case .gone?: small("This chat isn't here anymore. Open Hermit on your iPhone.")
        case .unreachable?:
            small(WristProblem.hermes.words + ".")
            again
        case .switchedOff?: small("Chat from Apple Watch is off in Hermit's settings on your iPhone.")
        case .closed(let summary)? where summary.state == .signedOut: small("Open Hermit on your iPhone to reconnect to Hermes.")
        case .closed?, .open?: small("Hermit is locked.")
        }
        // Words that didn't go stay until they're sent or let go, even while the chat can't show.
        if let unsent = outbox.unsent, !outbox.isSending {
            said(unsent.words, isCut: false)
            if let note = unsent.note { small(note) }
            Button("Discard", role: .destructive) { outbox.discard(in: nil) }
        }
    }

    private var again: some View { Button("Check again") { Task { await load() } } }
    private var more: some View { Text("More on your iPhone").font(.caption2).foregroundStyle(.secondary) }

    private func doing(_ text: String) -> some View {
        HStack(spacing: 8) { ProgressView().frame(width: 22, height: 22); small(text) }.accessibilityElement(children: .combine)
    }

    private func small(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    /// Only the newest look counts, so a slow one can't bring back what a later one cleared.
    private func load() async {
        asked += 1
        let mine = asked
        let found = await phone.chat(bot.id)
        guard mine == asked, !Task.isCancelled else { return }
        switch found {
        case nil: isStale = true
        // Only the asking failed. What's shown had been judged, and stays.
        case .unreachable? where chat != nil: isStale = true
        default:
            reply = found
            isStale = false
            // No words outlast the lock, the switch or the bot.
            switch found {
            case .open(let chat)?: outbox.shows(chat.chat)
            case .closed?, .switchedOff?, .gone?, .privateChat?: outbox.clear()
            default: break
            }
        }
    }
}
