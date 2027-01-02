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
    @State private var sending = false
    /// Words on their way, or that didn't go or may not have.
    @State private var unsent: Unsent?
    @State private var note: String?
    @State private var suggestion: String?

    private struct Unsent: Equatable {
        var id = UUID()
        let words: String
        var canSendAgain = false
    }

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
        if chat.lines.isEmpty, unsent == nil { small("No messages yet.") }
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
        if let unsent { said(unsent.words, isCut: false).opacity(0.6) }
        if sending {
            doing("Sending…")
        } else if let step = chat.step {
            doing(step).accessibilityLabel("\(bot.name) is working. \(step)")
        }
        if chat.needsOK { needsOK }
        if isStale { small("Your iPhone or Hermes didn't answer. This may be out of date.") }
        if let note { Label(note, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange) }
        if !sending { VStack(spacing: 6) { replies(chat) }.frame(maxWidth: .infinity) }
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
                    Button { send(.choice(card: line.id, mark: asks.mark, label: choice), in: chat) } label: {
                        Text(choice).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(sending)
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
        if let unsent, unsent.canSendAgain {
            Button("Send again") { send(.words(unsent.words), in: chat, id: unsent.id) }
            Button("Discard", role: .destructive) { self.unsent = nil; note = nil }
        } else {
            // The system's own screen for dictating, writing or typing. It shows the words, and its button hands them back.
            TextFieldLink(prompt: Text("Message \(bot.name)")) {
                Label("Say something", systemImage: "mic.fill").frame(maxWidth: .infinity)
            } onSubmit: { say($0) }
            .tint(Color(hex: bot.colorHex))
            .buttonStyle(.borderedProminent)
            .foregroundStyle(.black)
            if unsent == nil, let last = chat.finished {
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
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let chat else { return }
        send(.words(words), in: chat)
    }

    /// One at a time, and once for each tap. Nothing is ever sent again without another.
    private func send(_ body: WristMessage.Body, in chat: WristChat, id: UUID = UUID()) {
        guard !sending else { return }
        sending = true
        note = nil
        suggestion = nil
        if case .words(let words) = body { unsent = Unsent(id: id, words: words) }
        let message = WristMessage(id: id, bot: bot.id, chat: chat.chat, body: body, sent: .now)
        Task {
            defer { sending = false }
            let heard = await phone.say(message)
            let said = heard ?? .unsure
            WKInterfaceDevice.current().play(said == .sent ? .success : .failure)
            if said != .sent {
                note = said.words
                // With no word back it keeps its id, so an iPhone that did get it says so and doesn't send it twice.
                if let words = unsent?.words { unsent = Unsent(id: heard == nil ? id : UUID(), words: words, canSendAgain: said.canSendAgain) }
                if !isShown(), phone.summary?.chats == true { phone.unsaid = "\(bot.name): \(said.words)" }
            }
            // Until the chat has it, the message keeps its place and an answered card takes no second tap.
            if isShown() { await load() }
            if said == .sent { unsent = nil }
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
        case .closed?, .open?: small("Hermit is locked.")
        }
        // Words that didn't go stay until they're sent or let go, even while the chat can't show.
        if let unsent, !sending {
            said(unsent.words, isCut: false)
            if let note { small(note) }
            Button("Discard", role: .destructive) { self.unsent = nil; note = nil }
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
            case .closed?, .switchedOff?, .gone?, .privateChat?: if !sending { unsent = nil; note = nil }
            default: break
            }
        }
    }
}
