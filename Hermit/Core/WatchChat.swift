import Foundation

/// A bot's chat for the Apple Watch, and what's said from there. The iPhone checks the switch, Hermit's lock, the server,
/// the chat and whether it's private at every read and every send.
extension AppStore {
    /// This bot's chat on this Hermes, without saying which.
    func wristMark(_ bot: Bot) -> String? {
        bot.sessionId.map { WristSummary.opaque("\(wristServer)/\(bot.id)/\($0)") }
    }

    private func wristBot(_ id: UUID) -> Bot? { bots.first { $0.id == id && $0.hidden != true } }

    private struct Look {
        let state: InboxState
        /// With messages sent from here that the Mac hasn't saved yet.
        var lines: [ChatLine] = []
    }

    /// What the Mac says of words about to go to the watch. Only `open` lets them.
    private enum Verdict { case open, privateChat, unchecked, outdated }

    private func wristVerdict(_ words: WristWords.Heard, session: String, api: HermesAPI) async -> Verdict {
        guard words.isWhole else { return .unchecked }
        do {
            let answer = try await SiriAnswers.within(Self.wristPatience) {
                try await api.isPrivate(session: session, texts: words.texts, titles: words.titles)
            }
            return answer.map { $0 ? .privateChat : .open } ?? .outdated
        } catch {
            return .unchecked
        }
    }

    // MARK: Reading

    func wristChat(_ id: UUID) async -> WristChatReply {
        func refusal() -> WristChatReply? {
            // Signed out counts too: what's on the watch must go, and not stay as a look that failed.
            let state = wristState
            if state != .ready { return .closed(WristSummary(state: state, made: .now, isDemo: isDemo)) }
            return WatchRelay.chats ? nil : .switchedOff
        }
        if let refusal = refusal() { return refusal }
        guard let bot = wristBot(id), let session = bot.sessionId, let mark = wristMark(bot), let api = api(for: bot.profile) else { return .gone }
        let look = await wristLook(bot)
        if let refusal = refusal() { return refusal }
        // Hidden, moved to another chat, or paired elsewhere while Hermes was asked.
        guard let now = wristBot(id), wristMark(now) == mark else { return .gone }
        guard let look else { return .unreachable }
        if look.state.private == true { return .privateChat }
        // Put together first and judged after, so the words that were judged are the words that go, a reply still being
        // written included.
        let (chat, words) = wristDraft(look, bot: now, mark: mark)
        let verdict = await wristVerdict(words, session: session, api: api)
        if let refusal = refusal() { return refusal }
        guard let after = wristBot(id), wristMark(after) == mark else { return .gone }
        return switch verdict {
        case .open: .open(chat)
        case .privateChat: .privateChat
        case .unchecked: .unchecked
        case .outdated: .outdated
        }
    }

    private func wristDraft(_ look: Look, bot: Bot, mark: String) -> (WristChat, WristWords.Heard) {
        let held = chat(for: bot)
        // The app can still hold the bot's last chat, whose reply and step aren't this one's.
        let model = held.bot.sessionId == bot.sessionId ? held : nil
        let answered = Decisions.answered(in: look.lines).union(model?.answeredCards.keys.map { $0 } ?? [])
        // Its turn may have ended while iOS had this app suspended. Then the reply is already in the chat.
        let waitsForReply = look.lines.last { if case .time = $0.kind { false } else { true } }.map { if case .user = $0.kind { true } else { false } } ?? false
        let isRunning = model?.isRunning == true
        let isWorking = look.state.working || isRunning && (waitsForReply || isDemo)
        var step: String?
        if isWorking {
            step = look.state.tool.map { ActivityNarrator.fallback(forTool: $0) } ?? (isRunning ? model?.liveStatus : nil) ?? "Working on it"
        }
        return WristChat.draft(bot: .init(bot), chat: mark, lines: look.lines, needs: look.state.needs, answered: answered,
                               streaming: isWorking && isRunning ? model?.streamingText ?? "" : "", step: step)
    }

    /// The chat's newest messages and what the Mac says of it, asked for together. Nil when either can't be had.
    private func wristLook(_ bot: Bot) async -> Look? {
        guard let session = bot.sessionId, let bridge = bridgeAPI, let api = api(for: bot.profile) else { return nil }
        let demo = isDemo
        async let inbox = wristInbox(bridge)
        async let fetched = demo ? [] : SiriAnswers.within(Self.wristPatience) { try await api.recentMessages(session: session, limit: ChatModel.tailSize) }
        guard let states = try? await inbox, let rows = try? await fetched,
              let state = states.first(where: { $0.session == session }) else { return nil }
        let model = chat(for: bot)
        if demo { return Look(state: state, lines: model.lines) }
        let waiting = model.bot.sessionId == session ? model.unsaved.filter { $0.place != .failed } : []
        return Look(state: state, lines: UnsavedLine.merge(waiting, into: ChatModel.buildLines(rows), rows: rows).lines)
    }

    /// What's worth doing once the watch has its answer: Home, the widgets and the watch's own copy after something was
    /// said, and a chat that opened there read and caught up, so the first message sent doesn't wait on it.
    func followUp(_ ask: WristAsk, _ reply: WristReply) async {
        switch (ask, reply) {
        case (.answer, _), (.say, _): await refreshInbox()
        // One that the watch wasn't shown isn't read any further on its account.
        case (.chat(let id), .chat(.open)): await warmForWrist(id)
        default: break
        }
    }

    private func warmForWrist(_ id: UUID) async {
        guard wristState == .ready, WatchRelay.chats, let bot = wristBot(id) else { return }
        await chat(for: bot).load()
    }

    /// Hermit's suggested next message, by the same switches as in the chat.
    func wristSuggestion(bot id: UUID, chat mark: String) async -> String? {
        func bot() -> Bot? {
            guard wristState == .ready, WatchRelay.chats, Integrations.isOn(Integrations.nextMessage), let bot = wristBot(id),
                  suggestsNext(bot.profile), wristMark(bot) == mark else { return nil }
            return bot
        }
        guard let asked = bot(), let session = asked.sessionId, let bridge = bridgeAPI, let api = api(for: asked.profile) else { return nil }
        guard let text = try? await SiriAnswers.within(.seconds(18), { try await api.nextMessage(session: session) }).text,
              let states = try? await wristInbox(bridge), let state = states.first(where: { $0.session == session }), state.private != true,
              !state.working, state.needs.isEmpty, bot() != nil else { return nil }
        let words = ChatModel.withoutCalls(text).trimmingCharacters(in: .whitespacesAndNewlines)
        // Its button sends it, so it has to be read whole first.
        guard !words.isEmpty, words.count <= 200,
              await wristVerdict(.init(texts: [text, words]), session: session, api: api) == .open, bot() != nil else { return nil }
        return words
    }

    // MARK: Saying something

    func wristSay(_ message: WristMessage) async -> WristSaid {
        // The same message again is only heard once. Send again has the same ID and a later time, and goes unless it had arrived.
        while let known = wrist.said.first(where: { $0.id == message.id }) {
            let outcome = await known.outcome.value
            if outcome == .sent || known.sent == message.sent { return outcome }
            wrist.said.removeAll { $0.id == known.id && $0.sent == known.sent }
        }
        let work = Task { await wristSend(message) }
        wrist.said = wrist.said.suffix(30) + [(message.id, message.sent, work)]
        return await work.value
    }

    private func wristSend(_ message: WristMessage) async -> WristSaid {
        func refusal() -> WristSaid? {
            if message.isLate(now: .now) { return .late }
            switch wristState {
            case .ready: break
            case .locked: return .locked
            case .unpaired, .signedOut: return .notSent
            }
            if !WatchRelay.chats { return .switchedOff }
            guard let bot = bots.first(where: { $0.id == message.bot }), wristMark(bot) == message.chat else { return .moved }
            return bot.hidden == true ? .elsewhere : nil
        }
        if let refusal = refusal() { return refusal }
        if case .words(let text) = message.body, text.utf8.count > WristMessage.limit { return .tooLong }
        guard let bot = wristBot(message.bot), let session = bot.sessionId, let api = api(for: bot.profile) else { return .elsewhere }
        // Loaded, so the message is matched to its own row later and not to an older one with the same words.
        let model = chat(for: bot)
        async let loaded: Void = model.load()
        let look = await wristLook(bot)
        await loaded
        // Hermes can have moved the bot to a new chat since the app last had it open. Opening it there catches up the same way.
        if model.bot.sessionId != session, !model.isRunning { await model.load(force: true) }
        if let refusal = refusal() { return refusal }
        guard let look else { return .notSent }
        if look.state.private == true { return .privateChat }
        let (shown, words) = wristDraft(look, bot: bot, mark: message.chat)
        let verdict = await wristVerdict(words, session: session, api: api)
        // Anything can have changed while Hermes was asked. Nothing waits between this and the sending.
        if let refusal = refusal() { return refusal }
        if verdict != .open { return verdict == .privateChat ? .privateChat : .notSent }
        guard model.bot.sessionId == session else { return .moved }
        let id = message.id.uuidString, isRepeat = message.isRepeat == true
        var stopped: WristSaid?
        func mayGoOn() -> Bool {
            stopped = refusal()
            return stopped == nil
        }
        switch message.body {
        case .words(let text):
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .notSent }
            let lost = await model.deliver(ChatModel.withoutDecisions(text), id: id, to: session, isRepeat: isRepeat, mayGoOn: mayGoOn)
            return stopped ?? WristSaid(lost)
        case .choice(let asked, let mark, let label):
            guard let card = WristChat.waiting(look.lines, needs: look.state.needs).first(where: { $0.id == asked })?.card,
                  card.wristMark == mark, model.answeredCards[asked] == nil, !Decisions.answered(in: look.lines).contains(asked) else { return .changed }
            // Only from a card whose words were just judged, which an older one behind newer cards wasn't.
            guard shown.lines.contains(where: { $0.id == asked && $0.asks?.mark == mark }),
                  let action = card.wristChoices.first(where: { $0.label == label }) else { return .elsewhere }
            let lost = await model.answer(action, on: card, id: asked, as: id, to: session, isRepeat: isRepeat, mayGoOn: mayGoOn)
            return stopped ?? WristSaid(lost)
        }
    }
}

extension WristSaid {
    init(_ lost: Delivery?) {
        self = switch lost {
        case nil: .sent
        case .notSent: .notSent
        case .refused: .refused
        case .unsure: .unsure
        }
    }
}

// MARK: - What the watch shows of a chat

extension WristChat {
    /// The most messages, and how much of each: the newest gets more room.
    static let most = 12, long = 3000, short = 700

    struct Waiting {
        let id: String
        let card: RichCard
    }

    /// The cards waiting on you, oldest first. One compacted out of the chat comes from the Mac's own copy.
    static func waiting(_ lines: [ChatLine], needs: [InboxState.Need]) -> [Waiting] {
        let shown = lines.compactMap { line in if case .card(let card) = line.kind { Waiting(id: line.id, card: card) } else { nil } }
        let here = Set(shown.map(\.id)), wanted = Set(needs.compactMap(\.card))
        let far = needs.compactMap { need -> Waiting? in
            guard let id = need.card, let card = need.full, !here.contains(id) else { return nil }
            return Waiting(id: id, card: card)
        }
        return far + shown.filter { wanted.contains($0.id) }
    }

    /// The chat as the watch gets it, and every word in it before any was cut, for the Mac to judge.
    static func draft(bot: WristSummary.Bot, chat: String, lines all: [ChatLine], needs: [InboxState.Need], answered: Set<String>,
                      streaming: String, step: String?) -> (WristChat, WristWords.Heard) {
        let waiting = Self.waiting(all, needs: needs).filter { !answered.contains($0.id) }.suffix(3)
        let asking = Set(waiting.map(\.id))
        var found = all.filter { !asking.contains($0.id) }.compactMap(Self.raw)
        // The reply so far, unless the Mac has saved it already.
        let live = ChatModel.isSilentReply(streaming, kind: nil) ? "" : WristText.plain(streaming)
        if !live.isEmpty, !found.contains(where: { $0.kind == .bot && ($0.text.hasPrefix(live) || live.hasPrefix($0.text)) }) {
            found.append(Line(id: "live", kind: .bot, text: live))
        }
        let hasEarlier = found.count > Self.most
        found = Array(found.suffix(Self.most))

        var heard = WristWords.Heard(texts: found.map(\.text) + needs.map(\.title) + [step ?? "", streaming])
        let shown = Set(found.map(\.id))
        for line in all where shown.contains(line.id) {
            switch line.kind {
            case .user(let text), .assistant(let text): heard.texts.append(text)
            case .card(let card):
                heard.take(card)
                heard.texts.append(Self.words(of: card, waits: false).shown)
            default: break
            }
        }
        for one in waiting {
            heard.take(one.card)
            heard.texts.append(Self.words(of: one.card, waits: true).shown)
        }

        for index in found.indices {
            let (text, isCut) = WristText.cut(found[index].text, to: index == found.indices.last ? Self.long : Self.short)
            found[index].text = text
            found[index].isCut = found[index].isCut || isCut
        }
        // Under the messages, as the chat's own tray of waiting cards is.
        let chat = WristChat(bot: bot, chat: chat, lines: found + waiting.map { Self.card($0.card, id: $0.id, waits: true) },
                             hasEarlier: hasEarlier, step: step.map { WristText.cut($0, to: 200).text }, needsOK: needs.contains { $0.kind == "approval" })
        return (chat.fitted(), heard)
    }

    private static func raw(_ line: ChatLine) -> Line? {
        switch line.kind {
        case .user(let text):
            return text.isEmpty ? nil : Line(id: line.id, kind: .you, text: text)
        case .assistant(let text):
            let plain = WristText.plain(text)
            return plain.isEmpty ? nil : Line(id: line.id, kind: .bot, text: plain)
        case .attachments(let files):
            let photos = files.allSatisfy(\.isImage)
            return Line(id: line.id, kind: .you, text: files.count == 1 ? (photos ? "Sent a photo" : "Sent a file") : "Sent \(files.count) \(photos ? "photos" : "files")")
        case .card(let card): return Self.card(card, id: line.id, waits: false)
        case .handoff, .time, .answered, .growth, .helper, .call: return nil
        }
    }

    /// What the watch writes on a card, before any is cut. Its parts can make a name together that none of them has alone.
    private static func words(of card: RichCard, waits: Bool) -> (title: String, detail: String, shown: String) {
        let title = WristText.plain(card.title ?? card.app ?? "A card")
        let parts = ([card.subtitle, card.body].compactMap { $0 }.map(WristText.plain) + (card.fields ?? []).map { "\($0.label): \($0.value)" })
            .filter { !$0.isEmpty }
        let detail = waits ? parts.joined(separator: "\n") : parts.first?.replacing(/\s+/, with: " ") ?? ""
        return (title, detail, ([title, detail] + (waits ? card.wristChoices.map(\.label) : [])).joined(separator: "\n"))
    }

    /// A card's title and a short line. One that waits has more of its words, since it's answered from them.
    private static func card(_ card: RichCard, id: String, waits: Bool) -> Line {
        let words = Self.words(of: card, waits: waits)
        let title = WristText.cut(words.title, to: 200), detail = WristText.cut(words.detail, to: waits ? 900 : 140)
        return Line(id: id, kind: .card, text: title.text, detail: detail.text,
                    isCut: title.isCut || (waits && (detail.isCut || card.blocks?.isEmpty == false)),
                    asks: waits ? Asks(mark: card.wristMark, choices: card.wristChoices.map(\.label)) : nil)
    }
}

extension WristWords {
    /// What's about to go to the watch, whole, for the Mac to judge.
    struct Heard {
        var texts: [String] = []
        /// Cards' titles, which the Mac knows by their project.
        var titles: [String] = []
        /// False when something couldn't be read, so it can't be judged.
        var isWhole = true

        /// Every word on a card, wherever in it: its fields, blocks and buttons too.
        mutating func take(_ card: RichCard) {
            if let title = card.title { titles.append(title) }
            guard let data = try? JSONEncoder().encode(card), let whole = try? JSONSerialization.jsonObject(with: data) else { return isWhole = false }
            var words: [String] = []
            Self.collect(whole, into: &words)
            texts += words + words.map(WristText.plain)
        }

        private static func collect(_ value: Any, into texts: inout [String]) {
            switch value {
            case let text as String: texts.append(text)
            case let many as [Any]: many.forEach { collect($0, into: &texts) }
            case let fields as [String: Any]: fields.values.forEach { collect($0, into: &texts) }
            default: break
            }
        }
    }
}

extension RichCard {
    /// The choices that can be made on the watch: only when every button on the card that does something is a plain
    /// answer to the bot. Mail, invitations, texts, things to type, connector calls and work of its own stay on the iPhone.
    var wristChoices: [Action] {
        guard info != true, mail == nil, message == nil, event == nil, reminders == nil, browser == nil, thread == nil, !isMailDraft,
              blocks?.contains(where: { $0.type == "input" }) != true else { return [] }
        let all = actions ?? []
        guard all.allSatisfy({ $0.call == nil && $0.solo != true && $0.with == nil && $0.inputs == nil }) else { return [] }
        let choices = all.filter { $0.message != nil }
        guard choices.allSatisfy({ Triage.isChoice($0, on: self) && $0.label.count <= 80 }), (1...8).contains(choices.count),
              Set(choices.map(\.label)).count == choices.count else { return [] }
        return choices
    }

    /// The same for the same words and choices, wherever the card was read from.
    var wristMark: String {
        let fields = (fields ?? []).flatMap { [$0.label, $0.value] }
        let buttons = (actions ?? []).flatMap { [$0.label, $0.message ?? "", $0.call ?? ""] }
        return WristSummary.opaque(([title ?? "", subtitle ?? "", body ?? ""] + fields + ["\u{1}"] + buttons).joined(separator: "\u{0}"))
    }
}

/// A message's words for a small screen: no markdown, tables as plain rows, and links by their names.
enum WristText {
    static func plain(_ text: String) -> String {
        let words = MessageMedia.preview(text, options: .init(images: true, namedPaths: false))
        var isCode = false
        let lines = words.components(separatedBy: .newlines).compactMap { raw -> String? in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") { isCode.toggle(); return nil }
            if isCode { return raw }
            // Rules, and the line of dashes in a table.
            if line.count > 2, line.wholeMatch(of: /[\s|:\-*_=]+/) != nil { return nil }
            if line.count > 1, line.hasPrefix("|") {
                return line.split(separator: "|").map { inline($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }.joined(separator: " · ")
            }
            return inline(line.replacing(/^(>\s*)+/, with: "").replacing(/^#{1,6}\s+/, with: "").replacing(/^[-*+]\s+(\[[ xX]\]\s+)?/, with: "• "))
        }
        return lines.joined(separator: "\n").replacing(/\n{3,}/, with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func inline(_ line: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let plain = (try? AttributedString(markdown: line, options: options)).map { String($0.characters) } ?? line
        // A bare address is its site.
        return plain.replacing(/https?:\/\/(?:www\.)?([^\/\s?#)>]+)[^\s)>]*/) { String($0.output.1) }
    }

    /// The start of `text`, by its size in a message, ending between words.
    static func cut(_ text: String, to limit: Int) -> (text: String, isCut: Bool) {
        guard text.utf8.count > limit else { return (text, false) }
        var size = 0
        let kept = text.prefix { character in
            size += character.utf8.count
            return size <= limit
        }
        let words = kept.lastIndex(where: \.isWhitespace).map { kept[..<$0] } ?? kept
        return (words.trimmingCharacters(in: .whitespacesAndNewlines) + "…", true)
    }
}
