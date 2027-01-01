import SwiftUI

/// The first few minutes with a Hermes just paired, as the loop itself: say what matters, see a bot bring
/// something, decide, then choose what comes by itself. Every step can be skipped, and Home brings it back.
struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @State private var welcome = Welcome.shared
    @State private var working = false
    @State private var errorText: String?
    // The brief.
    @State private var time = MorningBrief.defaultTime
    @State private var weekdaysOnly = true
    @State private var briefFrom: String?
    // What's watched.
    @State private var calendarOn = false
    @State private var chatsOn = false
    @State private var mailOn = false
    @State private var computerAllowed: Bool?
    @State private var exampleAnswer: String?
    @State private var now = Date.now
    @FocusState private var typing: Bool

    private var bots: [Bot] {
        var seen = Set<String>()
        return store.sortedBots.filter { $0.usesBotChat && seen.insert($0.profile).inserted }
    }

    private var bot: Bot? { bots.first { $0.profile == welcome.profile } ?? bots.first }
    private var name: String { bot?.name ?? "Your bot" }

    private var look: Welcome.Look {
        guard let bot else { return .nothing }
        let working = store.chat(for: bot).isRunning || bot.sessionId.flatMap { store.inbox[$0]?.working } ?? false
        return welcome.look(needs: store.needs(of: bot.profile), busy: working, now: now)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    if welcome.step != .matters, welcome.step != nil {
                        GlassCircleButton(systemName: "chevron.left", label: "Back") { change { welcome.back() } }
                    }
                    dots
                    Spacer()
                    GlassCircleButton(systemName: "xmark", label: "Finish later") { welcome.postpone() }
                }
                .frame(minHeight: 46)
                switch welcome.step {
                case .matters: matters
                case .look: lookPage
                case .rhythm: rhythm
                case .watch: watch
                case nil: EmptyView()
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .environment(\.cardInset, 0)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface.ignoresSafeArea())
        .presentationCornerRadius(40)
        .onAppear { if let bot, welcome.profile != bot.profile { welcome.profile = bot.profile } }
        .task { computerAllowed = try? await store.bridgeAPI?.devices().computerApproving }
        .task(id: welcome.step) {
            if welcome.step == .rhythm, let found = await MorningBrief.existing(in: store) { briefFrom = store.displayName(handle: found.profile) }
        }
        // The card is on the Mac before Home would next ask, so while it's awaited this asks more often.
        .task(id: welcome.askedAt) {
            while !Task.isCancelled, welcome.step == .look, welcome.askedAt != nil {
                await store.refreshInbox()
                now = .now
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(Welcome.Step.allCases, id: \.self) { step in
                Capsule().fill(step == welcome.step ? Theme.primary : Theme.hairline)
                    .frame(width: step == welcome.step ? 20 : 7, height: 7)
            }
        }
        .padding(.leading, 6)
        .accessibilityElement()
        .accessibilityLabel("Step \((welcome.step.flatMap(Welcome.Step.allCases.firstIndex) ?? 0) + 1) of \(Welcome.Step.allCases.count)")
    }

    private func change(_ action: () -> Void) {
        errorText = nil
        typing = false
        withAnimation(.snappy, action)
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: scaled(28), weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(text).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: They notice

    private var matters: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading("What matters to you?", "Say it the way you'd tell a person. Your bots look out for it, and you can change it any time.")
            TextField("Tell me when…", text: Binding(get: { welcome.words }, set: { welcome.words = $0 }), axis: .vertical)
                .font(.system(size: scaled(17)))
                .lineLimit(3...6)
                .focused($typing)
                .padding(14)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            WrapLayout(spacing: 8) {
                ForEach(Welcome.ideas, id: \.self) { idea in
                    Button { welcome.words = idea } label: {
                        Text(idea).font(.system(size: scaled(14)))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Theme.fill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if bots.count > 1 {
                Text("Who should look first?").font(.system(size: scaled(15), weight: .semibold)).padding(.top, 4)
                WrapLayout(spacing: 8) {
                    ForEach(bots) { candidate in
                        let chosen = candidate.profile == bot?.profile
                        Button { welcome.profile = candidate.profile } label: {
                            HStack(spacing: 6) {
                                BotFace(bot: candidate, size: 24)
                                Text(candidate.name).font(.system(size: scaled(14), weight: .medium))
                            }
                            .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 5)
                            .foregroundStyle(chosen ? Theme.pillText : Theme.primary)
                            .background(chosen ? Theme.pill : Theme.fill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
            }
        }
    }

    /// Kept in the watch guide, which everything proactive reads. Skipped when it's already there.
    private func keepWords() async throws {
        let words = welcome.words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !store.isDemo, let api = store.bridgeAPI else { return }
        if try await api.watchGuide().entries.contains(where: { $0.text == words }) { return }
        _ = try await api.changeWatchGuide(JSONSerialization.data(withJSONObject: ["action": "add", "text": words]))
    }

    // MARK: They bring it to you, and wait

    @ViewBuilder private var lookPage: some View {
        switch look {
        case .ready:
            heading("See it happen", "\(name) can look now, for one thing you'd want to know about.")
            if !welcome.words.isEmpty {
                HStack(spacing: 12) {
                    if let bot { BotFace(bot: bot, size: 34) }
                    Text("“\(welcome.words)”").font(.system(size: scaled(16))).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            note("It looks with the access it already has. It's told to contact no one and change nothing. What it's asked, and its answer, are in its chat.")
        case .looking:
            heading("\(name) is looking", "This can take a few minutes. If you carry on, what it brings will be in Waiting on You.")
            HStack(spacing: 14) {
                if let bot { BotFace(bot: bot, size: 44) }
                ProgressView()
            }
            .padding(.top, 8)
        case .found(let need):
            heading("This is waiting on you", "It stays in Waiting on You until you deal with it. Answer it here, and \(name) carries on.")
            if let bot { found(need, bot: bot) }
        case .nothing:
            heading("Nothing to decide this time", "\(name) didn't bring a card. Its chat has what it said. This is an example of what one looks like:")
            VStack(alignment: .leading, spacing: 8) {
                Text("Example").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.secondary)
                RichCardView(card: Welcome.example, answered: exampleAnswer) { action, _ in
                    Haptics.success()
                    withAnimation(.snappy) { exampleAnswer = action.label }
                }
                if exampleAnswer != nil { note("That's all it takes. With a real one, your answer goes to the bot and it does the rest.") }
            }
        }
    }

    @ViewBuilder private func found(_ need: InboxState.Need, bot: Bot) -> some View {
        let chat = store.chat(for: bot)
        let held = chat.waitingCards.first { $0.id == need.card }
        if let id = need.card, let card = held.flatMap({ line in if case .card(let card) = line.kind { card } else { nil } }) ?? need.full {
            // Whole, as it is in the chat: what it found is the point.
            RichCardView(card: chat.editedCards[id] ?? card, answered: chat.answeredCards[id],
                         perform: { action, final in chat.perform(action, onCard: id, final: final) },
                         mail: chat, mailCard: id,
                         solo: chat.soloJobs[id], soloTaken: chat.soloTaken.contains(id),
                         onSoloTake: { talk in chat.takeSolo(onCard: id, talk: talk) })
            HStack(spacing: 22) {
                Button("Open in Chat") { store.openChat(bot, message: id) }
                Button("Not Needed") { withAnimation(.snappy) { chat.close(card: id, dismissed: true) } }
            }
            .buttonStyle(.plain)
            .font(.system(size: scaled(15), weight: .medium))
            .foregroundStyle(Theme.secondary)
            .frame(minHeight: 36)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text(need.label).font(.system(size: scaled(16), weight: .medium))
                Button("Open") { store.openChat(bot, message: need.card) }.buttonStyle(.prominent)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    private func startLook() async {
        guard let bot else { return }
        let chat = store.chat(for: bot)
        await chat.load()
        await store.refreshInbox()
        now = .now
        exampleAnswer = nil
        welcome.asked(alreadyWaiting: store.needs(of: bot.profile))
        chat.send(Welcome.request(words: welcome.words))
    }

    // MARK: They come to you

    @ViewBuilder private var rhythm: some View {
        if let briefFrom {
            heading("Let them reach you", "Your morning brief already comes from \(briefFrom). Allow notifications, so it and anything that needs you can find you.")
        } else {
            heading("Start with your morning", "\(name) can write your day each morning: what's on, what's waiting on you, and anything you said matters.")
            SettingsCard {
                DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                    .font(.system(size: scaled(17)))
                    .padding(.horizontal, 18).padding(.vertical, 8)
                CardDivider()
                SegmentRow(title: "Days") {
                    Picker("Days", selection: $weekdaysOnly) {
                        Text("Weekdays").tag(true)
                        Text("Every day").tag(false)
                    }
                }
            }
            if let next = MorningBrief.next(time: time, weekdaysOnly: weekdaysOnly) {
                Text("Your first brief arrives \(MorningBrief.words(for: next)).").font(.system(size: scaled(16), weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            note("Times are in your \(Host.name)'s time zone. \(Device.isMac ? "Your Mac" : "Your \(Device.name)") asks to allow notifications next, so the brief and anything that needs you can reach you.")
        }
    }

    private func startBrief() async throws {
        if !store.isDemo { PushManager.requestPermission() }
        guard briefFrom == nil, !store.isDemo, let bot, let api = store.api(for: bot.profile) else { return }
        // Asked again just before, so a check that hadn't come back never makes a second brief.
        if await MorningBrief.existing(in: store) != nil { return }
        try await api.createJob(name: MorningBriefView.name, schedule: MorningBrief.cron(time: time, weekdaysOnly: weekdaysOnly),
                                prompt: MorningBrief.prompt, deliver: MorningBrief.deliver)
    }

    // MARK: What they watch

    @ViewBuilder private var watch: some View {
        heading("What may they watch?", "Everything is off until you choose it. Suggestions from these come to Tidings. Turn your calendar or mail off in Settings, under Watching, and your chats under Tidings.")
        SettingsCard {
            ToggleRow(title: "Your chats with \(name)", subtitle: "Loose ends, and things you said you'd do", isOn: $chatsOn)
            CardDivider()
            ToggleRow(title: "Your calendar", subtitle: "Clashes, and what needs preparing in the next two weeks", isOn: $calendarOn)
                .disabled(computerAllowed == false)
            CardDivider()
            ToggleRow(title: "New mail", subtitle: "Gmail on your \(Host.name): who it's from, the subject and first lines, or the whole message for Projects", isOn: $mailOn)
                .disabled(computerAllowed == false)
        }
        if computerAllowed == false, !store.isDemo {
            AllowComputerNote()
            Button("Check Again") { Task { computerAllowed = try? await store.bridgeAPI?.devices().computerApproving } }
                .font(.system(size: scaled(15), weight: .semibold))
                .foregroundStyle(Color.accentColor)
        }
    }

    private func startWatching() async throws {
        guard chatsOn || calendarOn || mailOn, !store.isDemo, let bot, let api = store.bridgeAPI else { return }
        if calendarOn {
            guard Integrations.isOn(Integrations.calendar), await AppleItems.shared.requestAccess(.event) else {
                throw APIError(status: 0, message: "Hermit can't read your calendar. Allow it for Hermit in the Settings app, or leave it off here.")
            }
        }
        var sources: [String: Bool] = [:]
        if calendarOn { sources["calendar"] = true }
        if mailOn { sources["mail"] = true }
        if !sources.isEmpty { _ = try await api.changeWatching(sources: sources) }
        var fields: [String: Any] = ["on": true]
        if chatsOn {
            let allowed = Set(try await api.tidings().allowed).union([bot.profile])
            fields["allowed"] = allowed.sorted()
        }
        // Mail is only read as it arrives.
        if mailOn { fields["live"] = true }
        store.take(try await api.changeTidings(JSONSerialization.data(withJSONObject: fields)))
        await store.sendTidingsContext(now: true)
        // A first look at what was just chosen. If it can't start now, the next one is on its own schedule.
        if chatsOn || calendarOn { _ = try? await api.refreshTidings() }
    }

    // MARK: Buttons

    private var buttons: some View {
        VStack(spacing: 4) {
            switch welcome.step {
            case .matters:
                PillButton(title: "Continue", working: working) { run { try await keepWords() } }
                    .disabled(welcome.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(welcome.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
                skip
            case .look:
                switch look {
                case .ready:
                    PillButton(title: "Look Now", working: working) {
                        working = true
                        Task {
                            await startLook()
                            working = false
                        }
                    }
                    skip
                case .looking: quiet("Carry On While It Looks") { change { welcome.advance() } }
                case .found: quiet("Answer Later") { change { welcome.advance() } }
                case .nothing:
                    PillButton(title: "Continue") { change { welcome.advance() } }
                    if let bot { quiet("Open \(name)'s Chat") { store.openChat(bot) } }
                }
            case .rhythm:
                PillButton(title: briefFrom == nil ? "Start My Brief" : "Continue", working: working) { run { try await startBrief() } }
                skip
            case .watch:
                PillButton(title: chatsOn || calendarOn || mailOn ? "Start Watching" : "Done", working: working) { run { try await startWatching() } }
            case nil: EmptyView()
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Theme.surface)
    }

    private var skip: some View { quiet("Skip") { change { welcome.advance() } }.disabled(working) }

    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: scaled(15), weight: .medium))
            .foregroundStyle(Theme.secondary)
            .frame(minHeight: 40)
            .buttonStyle(.plain)
    }

    /// Moves on only once it worked. A problem is said here, and Skip still goes on.
    private func run(_ action: @escaping () async throws -> Void) {
        typing = false
        errorText = nil
        working = true
        let step = welcome.step
        Task {
            defer { working = false }
            do {
                try await action()
                if welcome.step == step { change { welcome.advance() } }
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}
