import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    let chat: ChatModel
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.besideList) private var besideList
    @State private var viewingFile: LinkedFile?
    @State private var showContext = false
    @State private var launching: MiniAppLaunch?
    @State private var showChatModel = false
    @State private var showBar = false
    /// A waiting card the chat can't show, because compacting hid its row or it's far back: shown whole in a sheet.
    @State private var hiddenCard: HiddenCard?
    @State private var voice = VoiceSession()
    /// Dictation with whichever engine is chosen. Changing it in Settings takes effect at the next one.
    @State private var dictation = DictationController()
    /// The Dictate button is being held to talk, and whether the finger has slid away to keep the words.
    @State private var holdingDictate = false
    @State private var holdSlidAway = false
    @State private var holdTimer: Task<Void, Never>?
    /// True while a finger is on the Dictate button. It resets when the touch ends and also when it's taken
    /// away, such as by a permission prompt, which never reports an end.
    @GestureState private var touchingDictate = false
    @State private var call = CallSession.shared
    @State private var isLoaded = false
    /// Pinned to the newest text. Only the person dragging away turns this off.
    @State private var following = true
    @State private var scroller = TranscriptScroller()
    @AppStorage(BusySend.typedKey) private var busySendMode = BusySend.queue
    @State private var selecting: String?
    @AppStorage("chatTextSize") private var textSize = 17.0
    @State private var rowContext = TranscriptContext()
    @Environment(\.openURL) private var openURL
    @State private var learnedSince: [BotGrowth.Event] = []
    /// "Where we left off", when this chat sat unopened long enough. `recapAway` set means the card shows.
    @State private var recap: ChatRecap?
    @State private var recapAway: String?
    @State private var recapPlayer = RecapPlayer()
    @State private var helpers: [HelperJobs.Job] = []
    @State private var openHelper: HelperJobs.Job?
    @State private var editor: BotEditorMode?
    @State private var showHistory = false
    /// The session pills under the status bar, set per chat from the menu.
    @State private var sessionsChoice: Bool?
    /// True from opening a search result or a waiting card until it's scrolled to, so opening the chat doesn't
    /// jump to the end.
    @State private var openingAtMessage = false
    /// The header and the rows under it, which the chat starts below. 52 is the header alone.
    @State private var barsHeight: CGFloat = 52
    @State private var photos: [PhotosPickerItem] = []
    @State private var showPhotos = false
    @State private var showCamera = false
    @State private var showFiles = false
    /// Photos still being shrunk, which keeps Send from going out without them.
    @State private var preparing = 0
    @AppStorage("returnSends") private var returnSends = Device.isMac
    @State private var composerFocused = false
    /// A card's field has the keyboard. The composer steps aside, since it rode up on the keyboard and
    /// covered the card's Send, with Dictate over it.
    @State private var cardEditing = false

    private var showSessions: Bool { SessionPills.shows(chat.bot, choice: sessionsChoice) }

    // What's in the box belongs to the session, so leaving the chat keeps it.
    private var draft: String {
        get { chat.composer.draft }
        nonmutating set { chat.composer.draft = newValue }
    }
    private var attachments: [PendingAttachment] {
        get { chat.composer.attachments }
        nonmutating set { chat.composer.attachments = newValue }
    }
    private var replyingTo: String? {
        get { chat.composer.replyingTo }
        nonmutating set { chat.composer.replyingTo = newValue }
    }
    private var replacing: Int? {
        get { chat.composer.replacing }
        nonmutating set { chat.composer.replacing = newValue }
    }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()
            transcript
            VStack(spacing: 10) {
                // Measured, so the chat starts below whatever stacks up here. A fixed inset for the header
                // alone left the first message under the pinned line and the session pills.
                VStack(spacing: 10) {
                    header
                    if call.isActive, call.bot?.id == chat.bot.id { VoiceBar(bot: chat.bot, call: call) }
                    PinnedRow(profile: chat.bot.profile, status: chat.pinnedStatus, apps: chat.miniApps, openStatus: openPinned, configure: { showBar = true }) { launching = MiniAppLaunch(app: $0) }
                    if !store.isDemo, showSessions {
                        SessionPillRow(chat: chat) { showHistory = true }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { barsHeight = $0 }
                if let recapAway {
                    WhereWeLeftOff(text: recap?.text, away: recapAway, player: recapPlayer, canPlay: !call.isActive,
                                   play: {
                                       Haptics.tap()
                                       recapPlayer.toggle(recap?.text ?? "", voice: Recap.voice, api: store.api(for: chat.bot.profile))
                                   },
                                   dismiss: { closeRecap() })
                        .padding(.horizontal, Theme.gutter)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                ScrollStatsChip()
            }
            // The chat is solid behind the header and whatever sits under it, then clears. Glass alone left
            // every word behind it readable, like two things printed on each other. As a background it's
            // always the height of what's really there: a call's bar, a pinned line, or neither.
            .background(alignment: .top) {
                LinearGradient(stops: [.init(color: Theme.background, location: 0),
                                       .init(color: Theme.background, location: 0.8),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .padding(.bottom, -34)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .modifier(FileDrop { addDropped($0) })
        // Files named anywhere on this screen, or on a sheet it opens, are in this bot's folder.
        .environment(\.fileBot, chat.bot)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            sessionsChoice = SessionPills.choice(chat.bot)
            ScrollMeter.shared.chat = chat.bot.name
            await chat.preload()
            if !chat.lines.isEmpty {
                // A shortcut can connect using the saved conversation while fresh messages load.
                isLoaded = true
                takePendingCall()
                takePendingDictation()
            }
            await chat.load()
            // Without saved context, wait for the first load before connecting.
            isLoaded = true
            takePendingCall()
            takePendingDictation()
            // Rows are measured as they appear, so settle on the true end once they have been. Not when opened
            // from search, which scrolls to the message instead; settling here pulled it back to the end.
            if !openingAtMessage { scroller.scrollToBottom() }
            try? await Task.sleep(for: .milliseconds(250))
            if !openingAtMessage { scroller.scrollToBottom() }
            await chat.refreshControls()
            #if DEBUG
            if let text = ProcessInfo.processInfo.environment["HERMES_AUTOSEND"] { chat.send(text) }
            // HERMES_CARD={"card": {...}} shows that card at the end of the chat, to try one no bot has sent.
            if let card = ProcessInfo.processInfo.environment["HERMES_CARD"].flatMap(RichCard.parse(toolResult:)) { chat.show(card) }
            // HERMES_REPLY=<text> shows that as a reply at the end of the chat. "\n" in it is a new line.
            if let text = ProcessInfo.processInfo.environment["HERMES_REPLY"] { chat.show(reply: text.replacingOccurrences(of: "\\n", with: "\n")) }
            // HERMES_PHOTOS=3 shows that many photos as if you had sent them, drawn in the app.
            if let count = ProcessInfo.processInfo.environment["HERMES_PHOTOS"].flatMap(Int.init) { chat.show(photos: count) }
            if ProcessInfo.processInfo.environment["HERMES_CALL"] != nil { startCall() }
            if let name = ProcessInfo.processInfo.environment["HERMES_MINIAPP"], let app = chat.miniApps.first(where: { $0.name == name }) {
                launching = MiniAppLaunch(app: app)
            }
            #endif
        }
        // Often while something is happening, so a status never sits stale. Slower once it's been quiet.
        // Started over when the app becomes active, not checked inside: a task keeps the `scenePhase` it began
        // with, so a chat opened as the app launched would never ask at all.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            var quiet = 0
            while !Task.isCancelled {
                let busy = chat.isRunning || chat.awayActivity != nil || chat.pendingControl != nil
                try? await Task.sleep(for: .seconds(busy || quiet < 15 ? 2 : 5))
                guard !Task.isCancelled else { return }
                let before = chat.lines.last?.id
                // Beside the list, the list already asks every three seconds, so asking here too doubled it.
                if !besideList { await store.refreshInbox() }
                await chat.syncTail()
                quiet = busy || chat.lines.last?.id != before ? 0 : quiet + 1
            }
        }
        // While the chat is on screen, it tells the Mac every 30 seconds. Leaving or locking stops it at once.
        // Another session opened here stops the old one too, or its notifications stayed quiet.
        .task(id: scenePhase == .active ? chat.bot.sessionId : nil) {
            guard scenePhase == .active, let session = chat.bot.sessionId,
                  let api = store.api(for: chat.bot.profile) else { return }
            while !Task.isCancelled {
                try? await api.presence(session: session, visible: true)
                try? await Task.sleep(for: .seconds(30))
            }
            if chat.bot.sessionId != session { Task { try? await api.presence(session: session, visible: false) } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, let session = chat.bot.sessionId, let api = store.api(for: chat.bot.profile) {
                Task { try? await api.presence(session: session, visible: false) }
            }
            // Leaving is when the clock starts for "Where we left off", and coming back is when it's read.
            if phase == .active { Task { await offerRecap() } } else { markSeen() }
            guard phase == .active, !chat.isRunning else { return }
            // Coming back to this chat is when you see what arrived while you were away.
            LiveActivities.chatSeen(session: chat.bot.sessionId)
            store.markRead(chat.bot)
            Task { await chat.load(force: true) }
        }
        .task {
            // What the bot learned since this chat was last opened. The first visit only remembers.
            let key = "growthSeen.\(chat.bot.profile)"
            let last = UserDefaults.standard.double(forKey: key)
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: key)
            guard last > 0, Whimsy.isOn, let growth = try? await store.api(for: chat.bot.profile)?.growth() else { return }
            learnedSince = growth.events.filter { $0.at > last }
        }
        .task { await offerRecap() }
        // A request started elsewhere, such as a new card design, waits in the composer for the user to send.
        .onChange(of: store.pendingDraft, initial: true) { _, waiting in
            guard let waiting, waiting.profile == chat.bot.profile else { return }
            store.pendingDraft = nil
            chat.composer.add(waiting.text)
        }
        .onAppear {
            chat.isOpen = true
            call.shownChat = chat.bot.id
            if !chat.isRunning { LiveActivities.chatSeen(session: chat.bot.sessionId) }
            Haptics.step()
        }
        .onDisappear {
            if let session = chat.bot.sessionId, let api = store.api(for: chat.bot.profile) {
                Task { try? await api.presence(session: session, visible: false) }
            }
            chat.isOpen = false
            // The next chat may have appeared first, on iPad or from a notification.
            if call.shownChat == chat.bot.id { call.shownChat = nil }
            store.markRead(chat.bot)
            markSeen()
            recapPlayer.stop()
            // Nothing records once the chat is gone.
            if dictation.isBusy { dictation.cancel() }
        }
        .sheet(item: $editor) { mode in BotSheet(mode: mode).environment(store).followsCall(always: true) }
        .sheet(isPresented: $showHistory) { HistoryView(bot: chat.bot).environment(store).followsCall(always: true) }
        .sheet(item: $viewingFile) { file in LinkedFileView(file: file, bot: chat.bot).environment(store).followsCall(always: true) }
        .sheet(isPresented: $showContext) { ContextSheet(chat: chat) }
        .sheet(item: $hiddenCard) { item in
            HiddenCardSheet(id: item.id, chat: chat) { quote in
                hiddenCard = nil
                withAnimation(.snappy) { replyingTo = quote }
                composerFocused = true
            }
            .environment(store).followsCall(always: true)
        }
        .sheet(isPresented: $showBar) { StatusBarSheet(bot: chat.bot).environment(store).followsCall(always: true) }
        .sheet(item: $launching) { launch in
            MiniAppSheet(app: launch.app, bot: chat.bot) { text in chat.send(text) }.environment(store).followsCall(always: true)
        }
        .sheet(isPresented: $showChatModel) {
            if let session = chat.bot.sessionId {
                NavigationStack {
                    ModelPickerView(scope: .chat(profile: chat.bot.profile, session: session), current: chat.modelName) {
                        Task { await chat.refreshControls() }
                    }
                }
                .environment(store)
            }
        }
        .sheet(item: Binding(get: { chat.commandResult }, set: { chat.commandResult = $0 })) { CommandResultSheet(result: $0) }
        .onChange(of: draft) { _, text in
            if text.hasPrefix("/") { Task { await chat.loadSlashCommands() } }
            if text.isEmpty, replacing != nil { withAnimation(.snappy) { replacing = nil } }
        }
        .sheet(item: Binding(get: { selecting.map(SelectionText.init) }, set: { selecting = $0?.text })) { SelectTextSheet(text: $0.text) }
        .sheet(item: $openHelper) { job in NavigationStack { HelperJobView(bot: chat.bot, jobID: job.id) }.environment(store).followsCall(always: true) }
        // The call strip on one of these sheets goes back to the call's chat, so they close.
        .onChange(of: store.pendingChat) { _, bot in
            guard bot != nil else { return }
            editor = nil
            showHistory = false
            viewingFile = nil
            showBar = false
            launching = nil
            openHelper = nil
        }
        // Helpers at work, and those that finished in the last ten minutes.
        .task(id: scenePhase == .active) { await watchHelpers() }
        // From the Call Bot shortcut, when this chat was already open.
        // One modifier for both: this body is as long a chain as the compiler will type-check on a slow Mac.
        .onChange(of: store.pendingStart) {
            takePendingCall()
            takePendingDictation()
        }
        // From the Ask Bot shortcut: send its message once, in this bot's chat.
        .onChange(of: store.pendingAsk, initial: true) { _, ask in
            guard let ask, ask.profile == chat.bot.profile, chat.bot.usesBotChat else { return }
            store.pendingAsk = nil
            chat.send(ask.text)
        }
        // From a Tidings card: quote it, ready for what you want to say about it.
        .onChange(of: store.pendingQuote, initial: true) { _, quote in
            guard let quote, quote.profile == chat.bot.profile else { return }
            store.pendingQuote = nil
            withAnimation(.snappy) { replyingTo = quote.text }
            composerFocused = true
        }
        // From search or a waiting card: once the message is loaded, scroll to it.
        .onChange(of: chat.lines.count, initial: true) {
            takePendingJump()
        }
        // The chat may already be open and loaded, so nothing above changes. A search result older than the
        // loaded transcript is fetched, then scrolled to. Not found, the chat just stays at its end.
        .task(id: store.pendingJump) {
            await openPendingJump()
        }
        .photosPicker(isPresented: $showPhotos, selection: $photos, maxSelectionCount: 6, matching: .images)
        .onChange(of: photos) { _, items in
            if !items.isEmpty { Task { await addPhotos(items) } }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(onImage: { addImage($0) }, onClose: { showCamera = false })
                .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { addFiles(urls) }
        }
    }

    private static var demoRecapShown = false

    /// Scrolls to the message search or a waiting card asked for, if it's here. True once it's dealt with.
    @discardableResult
    private func takePendingJump() -> Bool {
        guard let target = store.pendingJump, target.profile == chat.bot.profile else { return true }
        let rendered = chat.renderedMessageID(target.message)
        guard chat.lines.contains(where: { $0.id == rendered }) || chat.card(withID: target.message) != nil
        else { return false }
        store.pendingJump = nil
        holdPlace()
        jump(to: target.message)
        return true
    }

    /// Past the chat's own settling at its end, which waits a quarter second after loading.
    private func holdPlace() {
        openingAtMessage = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            openingAtMessage = false
        }
    }

    private func openPendingJump() async {
        guard let target = store.pendingJump, target.profile == chat.bot.profile else { return }
        if target.search { holdPlace() }
        guard !takePendingJump() else { return }
        if target.search {
            _ = await chat.reveal(message: target.message, newer: target.newer)
        } else {
            // A card that has only just arrived.
            await chat.load(force: true)
        }
        guard store.pendingJump == target, !takePendingJump() else { return }
        // Not in this chat. Left waiting, it would pull the chat to it whenever it turned up later.
        store.pendingJump = nil
    }

    private static let activityRoom: CGFloat = 26

    private var recapKey: String? {
        chat.bot.sessionId.map { Recap.seenKey(profile: chat.bot.profile, session: $0) }
    }

    private func markSeen() {
        guard let recapKey else { return }
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: recapKey)
    }

    /// Shows where this chat was left if it has sat unopened here for as long as the owner chose. The Mac
    /// writes the summary, so the card says so while it waits and goes away if there's nothing to say.
    private func offerRecap() async {
        guard let recapKey, let session = chat.bot.sessionId else { return }
        let stamp = UserDefaults.standard.double(forKey: recapKey)
        var seen = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        markSeen()
        #if DEBUG
        // HERMES_RECAP=30 pretends this chat was last opened that many hours ago.
        if let hours = ProcessInfo.processInfo.environment["HERMES_RECAP"].flatMap(Double.init) { seen = .now.addingTimeInterval(-hours * 3600) }
        #endif
        var after = Recap.afterHours
        // The demo shows it once, on the main chat, without anyone having to wait eight hours for it.
        if store.isDemo, chat.bot.profile == "default", !Self.demoRecapShown {
            Self.demoRecapShown = true
            seen = .now.addingTimeInterval(-8 * 3600)
            after = 8
        }
        guard recapAway == nil, let seen, Recap.isDue(seen: seen, now: .now, afterHours: after),
              let api = store.api(for: chat.bot.profile) else { return }
        withAnimation(.snappy) { recapAway = Recap.away(seen: seen, now: .now) }
        let found = try? await api.recap(session: session)
        withAnimation(.snappy) {
            if found?.text?.isEmpty == false { recap = found } else { recapAway = nil }
        }
    }

    private func closeRecap() {
        recapPlayer.stop()
        withAnimation(.snappy) {
            recapAway = nil
            recap = nil
        }
    }

    private var transcript: some View {
        GeometryReader { proxy in
            ChatTranscript(
                lines: chat.lines,
                belowLive: chat.linesBelowLive,
                topKey: AnyHashable(learnedSince.count),
                insets: UIEdgeInsets(top: proxy.safeAreaInsets.top + barsHeight + 18, left: 0,
                                     // Room under the last bubble for the line about work elsewhere, which floats
                                     // there. Always kept, so the chat never moves when that line comes and goes,
                                     // and the line never sits on the bubble. Fading the bubble under it was tried,
                                     // and hid the last lines of a reply.
                                     bottom: proxy.safeAreaInsets.bottom + Self.activityRoom, right: 0),
                scroller: scroller,
                onFollowing: { following = $0 },
                onRowEditing: { editing in withAnimation(.snappy) { cardEditing = editing } },
                keepsState: { line in
                    if case .card = line.kind { return true }
                    // Only a reply that folds under its card has state to keep. Every reply after a card
                    // used to count, and each became a row of its own kind that was never reused.
                    return rowContext.value(for: chat.lines, notSent: chat.notSent).echoes.contains(line.id)
                },
                liveIsBare: { chat.liveIsBare },
                liveIsShort: { chat.liveIsShort },
                pending: chat.pendingMessages.union(chat.notSent),
                owner: chat.bot.profile,
                width: proxy.size.width,
                textSize: textSize,
                userStyle: .init(fill: UIColor(accent.fill), text: UIColor(accent.ink)),
                botStyle: .init(fill: UIColor(Theme.surface), text: UIColor(Theme.primary)),
                actions: messageActions,
                top: {
                    TranscriptTop(chat: chat, learnedSince: learnedSince, clear: { withAnimation(.snappy) { learnedSince = [] } })
                },
                row: { line in
                    TranscriptRow(line: line, context: rowContext.value(for: chat.lines, notSent: chat.notSent), accent: accent, bot: chat.bot, chat: chat,
                                  onEdit: { beginEdit($0) },
                                  onRead: { voice.readAloud($0) })
                        .id(line.id)
                        .environment(store)
                        .environment(\.openURL, OpenURLAction { url in
                            open(url)
                            return .handled
                        })
                        .tint(Theme.primary)
                        .environment(\.replyToMessage, ReplyAction { text in
                            Haptics.step()
                            withAnimation(.snappy) { replyingTo = text }
                            composerFocused = true
                        })
                        .environment(\.showCard, ReplyAction { jump(to: $0) })
                },
                live: { TranscriptLive(chat: chat, voice: voice, dictation: dictation, call: call).environment(store).environment(\.openURL, OpenURLAction { url in
                    open(url)
                    return .handled
                }).tint(Theme.primary) }
            )
            // Full height, because the insets above already include the composer and keyboard. The sides stay
            // inside the safe area, which on a Mac or iPad is where the list of chats sits.
            .ignoresSafeArea(edges: .vertical)
        }
    }

    /// The pinned line opens the bot's mini app if it names one, else its link.
    private func openPinned() {
        guard let status = chat.pinnedStatus else { return }
        Haptics.step()
        if let name = status.app, let app = chat.miniApps.first(where: { $0.name == name }) {
            launching = MiniAppLaunch(app: app)
        } else if let link = status.url.flatMap(URL.init(string:)) {
            open(link)
        }
    }

    /// Files open here, from this bot's folder on the Mac. Everything else goes the usual way.
    private func open(_ url: URL) {
        if let path = FileLinks.path(from: url) {
            Haptics.step()
            viewingFile = LinkedFile(path: path)
        } else {
            openURL(url)
        }
    }

    /// One of a message's pictures, opened full screen with the rest to swipe through.
    private func open(_ refs: [MediaRef], at index: Int) {
        switch MediaViewing.opening(refs, tapped: index, state: { MediaSizes.shared.state($0.id) }) {
        case .viewer(let shown, let start): FilePresenter.view(shown, start: start)
        case .file(let item): open(item)
        case .load(let url): PictureGate.allow(url)
        case nil: break
        }
    }

    /// A picture that can't be shown, opened as a file, which says why. One from the Mac needs Files on.
    private func open(_ item: MessageMedia.Item) {
        if case .path = item.source, !Integrations.isOn(Integrations.files) { return }
        Haptics.step()
        viewingFile = LinkedFile(item)
    }

    /// Puts a message back in the box. If it's your last one, sending takes the old turn out of the chat
    /// first, so the bot answers the new wording and not both.
    private func beginEdit(_ text: String) {
        draft = text
        composerFocused = true
        let last = chat.lastSentMessage
        withAnimation(.snappy) { replacing = last?.text == text ? last?.id : nil }
    }

    private var slashMatches: [SlashCommand] { SlashCommand.matches(draft, in: chat.slashCommands) }

    private var messageActions: MessageCell.Actions {
        .init(reply: { text in
                  Haptics.step()
                  withAnimation(.snappy) { replyingTo = text }
                  composerFocused = true
              },
              select: { selecting = $0 },
              changePending: { chat.changePending($0, to: $1) },
              removePending: { chat.removePending($0) },
              isNotSent: { chat.notSent.contains($0) },
              sendAgain: { chat.retry() },
              canSteer: chat.canCorrect,
              edit: { beginEdit($0) },
              read: { voice.readAloud($0) },
              open: { open($0) },
              openMedia: { open($0, at: $1) })
    }

    /// The page this chat's bot last asked you about in the bot browser, so picking it up opens that tab.
    private var lastBrowserEntry: RichCard.BrowserEntry? {
        for line in chat.lines.reversed() {
            if case .card(let card) = line.kind, let entry = card.browser { return entry }
        }
        return nil
    }

    private var header: some View {
        HStack {
            if besideList {
                SidebarToggle()
            } else {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
            }
            Spacer()
            Button { editor = .edit(chat.bot) } label: {
                HStack(spacing: 8) {
                    BotFace(bot: chat.bot, size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(chat.bot.name)
                            .font(.system(size: scaled(chat.modelName == nil ? 17 : 15), weight: .medium))
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                        if let status = threadStatus {
                            Text(status)
                                .font(.system(size: scaled(10.5)))
                                .foregroundStyle(contextIsHigh ? Theme.danger : Theme.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 46)
                .glass(Capsule())
            }
            .buttonStyle(.plain)
            Spacer()
            BotBrowserButton(site: lastBrowserEntry?.site, tab: lastBrowserEntry?.tab)
            Menu {
                Button("All Conversations", systemImage: "clock.arrow.circlepath") { showHistory = true }
                // Every mini app is here too, since only a few fit as buttons under the header.
                ForEach(chat.miniApps) { app in
                    Button(app.title, systemImage: app.symbol) { launching = MiniAppLaunch(app: app) }
                }
                if !store.isDemo {
                    Button("Status Bar", systemImage: "slider.horizontal.3") { showBar = true }
                    Toggle(isOn: Binding(get: { showSessions }, set: { on in
                        SessionPills.set(on, bot: chat.bot)
                        withAnimation(.spring(duration: 0.35)) { sessionsChoice = on }
                    })) {
                        Label("Sessions", systemImage: "rectangle.stack")
                    }
                }
                if chat.bot.sessionId != nil, !store.isDemo {
                    Button("Context", systemImage: "gauge.with.dots.needle.33percent") { showContext = true }
                    Button("Model for This Chat", systemImage: "cpu") { showChatModel = true }
                    Menu("Thinking", systemImage: "brain") {
                        ForEach(ThinkingEffort.choices, id: \.name) { choice in
                            Button {
                                Task { await chat.setThinking(choice.value) }
                            } label: {
                                if chat.thinkingEffort == choice.value { Label(choice.name, systemImage: "checkmark") } else { Text(choice.name) }
                            }
                        }
                    }
                }
                // Here whether or not the pills show, so hiding them never hides the way back.
                if chat.bot.usesBotChat, !chat.bot.followsBotChat, !store.isDemo {
                    Button("Back to Bot Chat", systemImage: "arrow.uturn.backward") { chat.open(session: nil) }
                        .disabled(!chat.canSwitch)
                }
                Button("New Conversation", systemImage: "square.and.pencil") { chat.startNewConversation() }
                    .disabled(!chat.canSwitch || store.isDemo)
                Button("Bot Profile", systemImage: "person.crop.circle") { editor = .edit(chat.bot) }
                ComputerMenuItem()
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: scaled(18), weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 46, height: 46)
                    .glass(Circle())
            }
            .accessibilityLabel("More")
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 6)
    }

    private func watchHelpers() async {
        guard scenePhase == .active, let api = store.api(for: chat.bot.profile) else { return }
        while !Task.isCancelled {
            if let jobs = try? await api.helperJobs().jobs {
                let visible = HelperJobs.visible(jobs)
                // Only on a change, since a new value redraws the whole chat screen.
                if visible != helpers { withAnimation(.snappy) { helpers = visible } }
            }
            // Often while one is working, so its row keeps up with it.
            let wait: Double = helpers.contains(where: \.running) ? 3 : 30
            try? await Task.sleep(for: .seconds(wait))
        }
    }

    /// Shows a card that may be far back in the chat, loading earlier lines if needed.
    private func jump(to source: String) {
        let id = chat.renderedMessageID(source)
        Haptics.step()
        if !chat.lines.contains(where: { $0.id == id }), chat.card(withID: id) != nil {
            hiddenCard = HiddenCard(id: id)
            return
        }
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            scroller.scroll(to: id)
        }
    }

    private var composer: some View {
        VStack(spacing: 10) {
            // While a card's field has the keyboard, the composer steps aside, since it rode up on the
            // keyboard and covered the card's Send.
            if !cardEditing { composerRows }
        }
        .padding(.horizontal, Theme.gutter)
        .frame(maxWidth: 760 + Theme.gutter * 2)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
        // The chat fades out behind the composer, as it does behind the header.
        .background(alignment: .bottom) {
            // Solid by the composer's top edge, so nothing is read through its glass.
            LinearGradient(stops: [.init(color: .clear, location: 0),
                                   .init(color: Theme.background.opacity(0.85), location: 0.2),
                                   .init(color: Theme.background, location: 0.3)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.top, -36)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
        // An overlay, because a change in the composer's height would move the bottom of the scroll.
        .overlay(alignment: .topLeading) {
            // A turn started somewhere else, such as Telegram or a routine, or the bot's own work after a
            // reply. Floating, so the chat doesn't move when it comes and goes.
            AwayLine(chat: chat)
        }
        .overlay(alignment: .topTrailing) {
            // That it's hearing you, how loud, and when the words are being finished.
            DictationBar(dictation: dictation)
                .padding(.horizontal, Theme.gutter + 6)
                .offset(y: -30)
        }
        .overlay(alignment: .top) {
            LatestButton(chat: chat, following: following, accent: accent) {
                Haptics.step()
                jumpToLatest()
            }
            .offset(y: -46)
        }
    }

    @ViewBuilder
    private var composerRows: some View {
        // Above the composer, so it stays in view however far you scroll.
        if !helpers.isEmpty {
            HelperStrip(jobs: helpers, open: { openHelper = $0 }) { job in
                HelperJobs.dismiss(job.id)
                withAnimation(.snappy) { helpers.removeAll { $0.id == job.id } }
            }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        WaitingTray(chat: chat) { jump(to: $0) }
        if !attachments.isEmpty {
            PendingAttachmentsRow(items: Bindable(chat.composer).attachments).padding(.horizontal, -Theme.gutter)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        if let quote = replyingTo {
            ReplyingStrip(quote: quote) { withAnimation(.snappy) { replyingTo = nil } }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        if replacing != nil {
            ReplacingStrip { withAnimation(.snappy) { replacing = nil } }
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        if !slashMatches.isEmpty {
            SlashSuggestions(commands: slashMatches) { command in
                draft = command.name + " "
                Haptics.step()
            }
            .transition(.opacity)
        }
        HStack(alignment: .bottom, spacing: 8) {
            Menu {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take Photo", systemImage: "camera") { showCamera = true }
                }
                Button("Photo Library", systemImage: "photo.on.rectangle") { showPhotos = true }
                Button("Choose File", systemImage: "folder") { showFiles = true }
                if UIPasteboard.general.hasImages {
                    Button("Paste Image", systemImage: "doc.on.clipboard", action: pasteImage)
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: scaled(18), weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 38, height: 38)
                    .background(Theme.fill, in: Circle())
            }
            .accessibilityLabel("Add attachment")
            ComposerField(text: Bindable(chat.composer).draft, isFocused: $composerFocused, placeholder: "Ask \(chat.bot.name)",
                          suggestion: suggestion, returnSends: returnSends, flows: dictation.isBusy, onTake: takeSuggestion,
                          onSend: { sendDraft() }) { image in
                addImage(image, name: "Pasted.jpg")
            } onDrop: { addDropped($0) }
            .padding(.vertical, 8)
            .background { NextMessageLoader(chat: chat) }
            if suggestion != nil {
                Button(action: takeSuggestion) {
                    Image(systemName: "arrow.right.to.line")
                        .font(.system(size: scaled(14), weight: .medium))
                        .foregroundStyle(Theme.tertiary)
                        .frame(width: 28, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Use suggestion")
                .transition(.opacity)
            }
            // Send, Stop and the microphone trade places with a small pop. Only these move: animating the row
            // would slide the words being typed.
            HStack(spacing: 8) { trailingControls }
                .motion(.snappy(duration: 0.22), value: controlsShown)
        }
        .padding(6)
        .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// What you might send next, while the box is empty and nothing else is going on in it.
    private var suggestion: String? {
        guard chat.composer.isBlank, !chat.isRunning, !dictation.isBusy, !call.isActive else { return nil }
        return chat.composer.suggestion
    }

    private func takeSuggestion() {
        guard suggestion != nil else { return }
        Haptics.step()
        chat.composer.takeSuggestion()
    }

    private var hasDraft: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }

    /// Everything that decides which of `trailingControls` show.
    private var controlsShown: [Bool] {
        [chat.isUploading || preparing > 0 || dictation.holdsSend, holdingDictate, hasDraft, chat.isRunning, dictation.isRecording]
    }

    @ViewBuilder
    private var trailingControls: some View {
        let hasDraft = hasDraft
        // After Stop, until the words are written out, so nothing is sent without them. Not for the tidy: Send
        // takes it along.
        if chat.isUploading || preparing > 0 || dictation.holdsSend {
            ProgressView().frame(width: 38, height: 38)
        } else if dictation.isRecording, !holdingDictate {
            circleAction("stop.fill", label: "Stop dictation", foreground: Theme.secondary, background: Theme.fill,
                         action: toggleDictation)
            // Send straight from dictation: the words are finished first, then sent.
            if hasDraft, !chat.isRunning {
                circleAction("arrow.up", label: "Send", foreground: accent.ink, background: accent.fill) {
                    dictation.send { sendDraft(tidy: $0) }
                }
            }
        } else {
            // It stays beside Send once there are words, to go on by voice with what you typed. One branch for the
            // button before and while it's held, so the finger's touch isn't lost when recording starts and the
            // controls change.
            if holdingDictate || hasDraft || !chat.isRunning { dictateButton }
            if holdingDictate {
                EmptyView()
            } else if hasDraft {
                if chat.isRunning {
                    busySendButton
                } else {
                    circleAction("arrow.up", label: "Send", foreground: accent.ink, background: accent.fill) { sendDraft() }
                }
            } else if chat.isRunning {
                circleAction("stop.fill", label: "Stop", foreground: accent.ink, background: accent.fill) { chat.stop() }
            } else if !store.isDemo, store.voicePrefs(for: chat.bot.profile).calls {
                circleAction("waveform", label: "Start voice chat", foreground: accent.ink,
                             background: accent.fill, action: startCall)
            }
        }
    }

    /// Tap to dictate into the box. Touch and hold to talk: letting go finishes the words, tidies them and
    /// sends them. Sliding away before letting go keeps them in the box instead.
    private var dictateButton: some View {
        let away = holdingDictate && holdSlidAway
        return Image(systemName: holdingDictate ? (away ? "xmark" : "arrow.up") : "mic")
            .font(.system(size: scaled(17), weight: .semibold))
            .foregroundStyle(holdingDictate && !away ? accent.ink : Theme.secondary)
            .frame(width: 38, height: 38)
            .background(holdingDictate && !away ? accent.fill : Theme.fill, in: Circle())
            .scaleEffect(holdingDictate ? 1.25 : 1)
            .animation(.snappy, value: holdingDictate)
            .animation(.snappy, value: away)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($touchingDictate) { _, touching, _ in touching = true }
                .onChanged { value in
                    if holdTimer == nil, !holdingDictate {
                        holdTimer = Task {
                            try? await Task.sleep(for: .milliseconds(350))
                            guard !Task.isCancelled else { return }
                            beginHold()
                        }
                    }
                    guard holdingDictate else { return }
                    let slid = hypot(value.translation.width, value.translation.height) > 70
                    if slid != holdSlidAway {
                        holdSlidAway = slid
                        Haptics.tap()
                        dictation.holdHint = slid ? "Let go to keep it in the box" : "Let go to send · Slide away to keep"
                    }
                }
                .onEnded { _ in
                    holdTimer?.cancel()
                    holdTimer = nil
                    guard holdingDictate else { return toggleDictation() }
                    endHold()
                })
            .onChange(of: touchingDictate) { _, touching in
                // The touch was taken away without ending: stop as if let go, but keep the words in the box.
                guard !touching else { return }
                holdTimer?.cancel()
                holdTimer = nil
                // A turn later, so a real let-go, which also ends here, has already sent.
                Task { if holdingDictate { endHold(send: false) } }
            }
            .accessibilityElement()
            .accessibilityLabel("Dictate")
            .accessibilityHint("Touch and hold to talk, then let go to send.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { toggleDictation() }
    }

    private func beginHold() {
        holdTimer = nil
        guard dictation.canStart, !call.isActive else { return }
        holdingDictate = true
        holdSlidAway = false
        Haptics.tap()
        toggleDictation()
        dictation.holdHint = "Let go to send · Slide away to keep"
    }

    private func endHold(send: Bool = true) {
        let send = send && !holdSlidAway
        holdingDictate = false
        holdSlidAway = false
        dictation.holdHint = nil
        // Slid away: the words stay in the box and are tidied there.
        guard send else { return dictation.stop() }
        dictation.send { tidy in
            // Nothing heard: nothing to send.
            guard !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            sendDraft(tidy: tidy)
        }
    }

    /// Quiet model and context readout, turning red when a chat is close to compacting.
    private var threadStatus: String? {
        guard let model = chat.modelName else { return nil }
        return chat.contextPercent.map { "\(model) · \($0)% context" } ?? model
    }

    private var contextIsHigh: Bool { (chat.contextPercent ?? 0) >= 85 }

    private var accent: BotAccent { AvatarStore.shared.accent(for: chat.bot) }

    private func circleAction(_ icon: String, label: String, foreground: Color, background: Color,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: scaled(17), weight: .semibold))
                .foregroundStyle(foreground)
                .frame(width: 38, height: 38)
                .background(background, in: Circle())
        }
        .buttonStyle(.pressable(0.88))
        .accessibilityLabel(label)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    /// Steering needs the bot chat's live session, so elsewhere a message waits its turn.
    private var busyChoices: [BusySend] { BusySend.allCases.filter { $0 != .steer || chat.canCorrect } }
    private var defaultBusySend: BusySend { busyChoices.contains(busySendMode) ? busySendMode : .queue }

    /// Tap for your default. Touch and hold to pick another just this once.
    private var busySendButton: some View {
        Menu {
            ForEach(busyChoices) { mode in
                Button(mode.title, systemImage: mode.icon) { sendDraft(mode) }
            }
        } label: {
            Image(systemName: defaultBusySend.icon)
                .font(.system(size: scaled(17), weight: .semibold))
                .foregroundStyle(accent.ink)
                .frame(width: 38, height: 38)
                .background(accent.fill, in: Circle())
        } primaryAction: {
            sendDraft()
        }
        .accessibilityLabel("Send, \(defaultBusySend.title)")
    }

    /// `tidy` is the Mac's tidy of dictated words, still on its way: the message shows now and goes tidied.
    private func sendDraft(_ mode: BusySend? = nil, tidy: TidyLater? = nil) {
        // Return pressed mid-dictation: the words are written out first, then sent, with the tidy to follow.
        if dictation.isBusy { return dictation.send { sendDraft(mode, tidy: $0) } }
        Haptics.tap()
        // A slash command goes to Hermes itself, which is where it does something. Sent as a message, the
        // bot would only read it as words.
        if attachments.isEmpty, let command = SlashCommand.command(in: draft, known: chat.slashCommands) {
            draft = ""
            replacing = nil
            Task { await chat.runCommand(command) }
            return
        }
        // Left and come back to, the old message may no longer be the last. Taking it out would take the rest too.
        if replacing != nil, !chat.isRunning, chat.lastSentMessage?.id != replacing { replacing = nil }
        if let message = replacing {
            let rewritten = draft, sendMode = mode ?? defaultBusySend
            draft = ""
            withAnimation(.snappy) { replacing = nil }
            Task { if await chat.replace(message: message, with: rewritten, mode: sendMode, tidy: tidy) { jumpToLatest() } }
            return
        }
        var text = draft
        var note = ""
        let quote = replyingTo
        if let quote, !(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty) {
            note = "\n\n" + ChatModel.replyNote(quoting: quote)
            text += note
            withAnimation(.snappy) { replyingTo = nil }
        }
        // A page up in the bot browser by your own hand goes along, so "this page" needs no describing.
        if !(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty),
           let page = BrowserPiP.shared.pageNote(for: chat.bot.profile) {
            note += "\n\n" + page
            text += "\n\n" + page
            BrowserPiP.shared.noted(for: chat.bot.profile)
        }
        var tidied: TidyLater?
        if let tidy {
            let after = note
            tidied = { await tidy().map { $0 + after } }
        }
        // Emptied first: a message that can't go comes straight back.
        let files = attachments
        draft = ""
        attachments = []
        chat.send(text, attachments: files, mode: mode ?? defaultBusySend, tidy: tidied, quote: quote)
        jumpToLatest()
    }

    private func pasteImage() {
        if let image = UIPasteboard.general.image { addImage(image, name: "Pasted.jpg") }
    }

    private func addImage(_ image: UIImage, name: String = "Photo.jpg") {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return unreadable(1, "photo") }
        preparing += 1
        let box = chat.composer
        Task {
            if let item = await PendingAttachment.prepare(data, name: name) { attach(item, to: box) } else { unreadable(1, "photo") }
            preparing -= 1
        }
    }

    private func attach(_ item: PendingAttachment, to box: Composer) {
        withAnimation(.snappy) { box.attachments.append(item) }
    }

    private func addFiles(_ urls: [URL]) {
        var missed = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) {
                attach(PendingAttachment(name: url.lastPathComponent, data: data), to: chat.composer)
            } else {
                missed += 1
            }
        }
        unreadable(missed, "file")
    }

    private func addPhotos(_ items: [PhotosPickerItem]) async {
        preparing += items.count
        let box = chat.composer
        var missed = 0
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self),
               let attachment = await PendingAttachment.prepare(data) {
                attach(attachment, to: box)
            } else {
                missed += 1
            }
            preparing -= 1
        }
        photos = []
        unreadable(missed, "photo")
    }

    /// Files, pictures, links and words dragged in from another app.
    private func addDropped(_ providers: [NSItemProvider]) {
        let taken = providers.prefix(DroppedItem.mostItems)
        let box = chat.composer
        preparing += 1
        Task {
            var problems: [DroppedItem.Problem] = []
            for provider in taken {
                switch await DroppedItem.load(provider) {
                case .file(let item): attach(item, to: box)
                case .words(let words): box.draft += (box.draft.isEmpty || box.draft.last?.isWhitespace == true ? "" : " ") + words
                case .failed(let problem): problems.append(problem)
                }
            }
            preparing -= 1
            if let said = DroppedItem.problems(problems, left: providers.count - taken.count) { chat.errorText = said }
            composerFocused = true
        }
    }

    /// Says so when something you chose couldn't be added, rather than leaving it out without a word.
    private func unreadable(_ count: Int, _ what: String) {
        guard count > 0 else { return }
        chat.errorText = count == 1 ? "Couldn't read that \(what)." : "Couldn't read \(count) of those \(what)s."
    }

    private func jumpToLatest() {
        following = true
        scroller.scrollToBottom(animated: true)
    }

    private func toggleDictation() {
        if dictation.isRecording { return dictation.stop() }
        // A call has the microphone, and the last dictation may still be finishing.
        guard !call.isActive, dictation.canStart else { return }
        let engine = DictationEngine.chosen
        let transcriber = engine.hearsStretches ? stretchTranscriber(engine) : nil
        if engine.hearsStretches, transcriber == nil { return }
        // Names it should expect, which it would otherwise mishear.
        let vocabulary = [chat.bot.name] + store.bots.map(\.name)
        // The box it started in, even if another session opens before the words are written out.
        let box = chat.composer
        Task {
            await dictation.start(engine: engine, transcriber: transcriber,
                                  api: store.isDemo ? nil : store.api(for: chat.bot.profile), vocabulary: vocabulary,
                                  read: { box.draft }, write: { box.draft = $0 })
        }
    }

    /// Never another engine than the one chosen: if it can't run, dictation says so and doesn't start.
    private func stretchTranscriber(_ engine: DictationEngine) -> (any StretchTranscriber)? {
        switch engine {
        case .apple:
            return nil
        case .mac:
            guard let api = store.api(for: chat.bot.profile), !store.isDemo else {
                dictation.stretches.errorText = "Dictation on your \(Host.name) needs a connection to it."
                return nil
            }
            return MacTranscriber(api: api)
        case .whisper:
            guard let model = WhisperLibrary.shared.chosen else {
                dictation.stretches.errorText = "Download a Whisper model in Settings to dictate with it."
                return nil
            }
            return WhisperTranscriber(model: model)
        }
    }

    /// Starts the call a shortcut asked for, once, in the chat it named.
    private func takePendingCall() {
        guard isLoaded, store.pendingCall == chat.bot.profile, chat.bot.usesBotChat else { return }
        store.pendingCall = nil
        guard !store.isDemo, !call.isActive, store.voicePrefs(for: chat.bot.profile).calls else { return }
        startCall()
    }

    /// Starts the dictation a widget or a control asked for, once, in the chat it named.
    private func takePendingDictation() {
        guard isLoaded, store.pendingDictation == chat.bot.profile, chat.bot.usesBotChat else { return }
        store.pendingDictation = nil
        if !dictation.isRecording { toggleDictation() }
    }

    private func startCall() {
        guard !dictation.isBusy else { return }
        composerFocused = false
        call.start(chat: chat)
    }
}

/// What rows need to know about their neighbours. Worked out once per change to the messages.
@MainActor
final class TranscriptContext {
    struct Value {
        /// Replies that mostly repeat the card they follow in the same turn, so they fold away under it.
        var echoes: Set<String> = []
        /// Cards answered from somewhere else, such as a notification or another device.
        var replied: Set<String> = []
    }

    private var lines: [ChatLine]?
    private var notSent: Set<String> = []
    private var cached = Value()

    func value(for lines: [ChatLine], notSent: Set<String> = []) -> Value {
        if lines == self.lines, notSent == self.notSent { return cached }
        var echoes = Set<String>()
        var latest: RichCard?
        for line in lines {
            switch line.kind {
            case .user: latest = nil
            case .card(let card): latest = card
            case .assistant(let text):
                if let latest, CardEcho.isEcho(text, of: latest) { echoes.insert(line.id) }
            default: break
            }
        }
        self.lines = lines
        self.notSent = notSent
        // An answer that never went hasn't answered its card.
        cached = Value(echoes: echoes, replied: Decisions.answered(in: notSent.isEmpty ? lines : lines.filter { !notSent.contains($0.id) }))
        return cached
    }
}

/// Cards waiting on you, worked out here rather than in the chat screen. They depend on the inbox, which
/// every poll replaces, and reading them in the chat screen redrew all of it, transcript included.
private struct WaitingTray: View {
    let chat: ChatModel
    let jump: (String) -> Void

    var body: some View {
        let cards = chat.waitingCards
        DecisionTray(cards: cards, chat: chat, jump: jump)
            // A card can come or go from anywhere: the bot, another device, a tap here.
            .motion(.snappy, value: cards.map(\.id))
    }
}

/// Back to the newest message, while you're reading further up. A dot in the bot's color says a reply finished
/// down there since you left the end.
private struct LatestButton: View {
    let chat: ChatModel
    let following: Bool
    let accent: BotAccent
    let jump: () -> Void
    @State private var landed = false

    var body: some View {
        ZStack {
            if !following {
                Button(action: jump) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: scaled(15), weight: .semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 36, height: 36)
                        .glass(Circle())
                        .overlay(alignment: .topTrailing) {
                            if landed {
                                Circle().fill(accent.fill)
                                    .frame(width: 11, height: 11)
                                    .overlay(Circle().stroke(Theme.background, lineWidth: 2))
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                }
                .buttonStyle(.pressable(0.88))
                .accessibilityLabel("Scroll to latest")
                .accessibilityValue(landed ? "New reply" : "")
                .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .motion(.snappy(duration: 0.25), value: [following, landed])
        .onChange(of: chat.isRunning) { was, running in
            if was, !running, !following, chat.errorText == nil { landed = true }
        }
        .onChange(of: following) { _, now in if now { landed = false } }
    }
}

/// The line about work elsewhere, worked out here rather than in the chat screen. It depends on the inbox,
/// which every poll replaces, and reading it in the chat screen redrew all of it whenever any bot moved.
private struct AwayLine: View {
    let chat: ChatModel

    /// A turn started somewhere else, or the bot's own work after a reply, with nothing of this chat's own
    /// going on to say it instead. The running check comes first, so a streaming reply never wakes this.
    private var activity: String? {
        guard !chat.isRunning, chat.pendingControl == nil, chat.streamingText.isEmpty else { return nil }
        return chat.awayActivity
    }

    var body: some View {
        let activity = activity
        ZStack(alignment: .topLeading) {
            if let activity {
                ActivityLine(bot: chat.bot, text: activity, icon: ActivityIcon.thinking)
                    .padding(.horizontal, Theme.gutter + 6)
                    .offset(y: -30)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.25), value: activity != nil)
    }
}

/// Above the messages: what's new, and the empty and loading states.
private struct TranscriptTop: View {
    let chat: ChatModel
    let learnedSince: [BotGrowth.Event]
    let clear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !learnedSince.isEmpty { SinceLastLooked(events: learnedSince, dismiss: clear) }
            if chat.isLoading { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
            if chat.lines.isEmpty && !chat.isLoading && !chat.isRunning {
                EmptyChat(bot: chat.bot)
            }
        }
    }
}

/// A chat with nothing in it yet. The bot hops as you arrive, and again when you tap it.
private struct EmptyChat: View {
    let bot: Bot
    @State private var hops = 0

    var body: some View {
        VStack(spacing: 14) {
            BotFace(bot: bot, size: 72)
                .hop(on: hops)
                .onTapGesture {
                    Haptics.tap()
                    hops += 1
                }
            Text("Ask \(bot.name) anything").foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 180)
        .onAppear { hops += 1 }
    }
}

/// Below the messages: whatever is still happening.
private struct TranscriptLive: View {
    let chat: ChatModel
    let voice: VoiceSession
    let dictation: DictationController
    let call: CallSession

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !chat.streamingText.isEmpty {
                HStack {
                    MarkdownText(text: chat.streamingText, isStreaming: true)
                        // Never squeezed. The row's height trails the text by a frame while it grows, and
                        // squeezed paragraphs were drawn over each other until it caught up.
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    Spacer(minLength: 36)
                }
            } else if chat.isStaging {
                // A dictated message waiting a moment on its tidy: to you it's already sent.
                ActivityLine(bot: chat.bot, text: "Reading your message", icon: ActivityIcon.thinking)
            } else if chat.isRunning && chat.pendingControl == nil {
                if let teammate = chat.liveTeammate {
                    TeammateActivity(bot: chat.bot, handle: teammate, text: chat.liveStatus)
                } else {
                    ActivityLine(bot: chat.bot, text: chat.liveStatus, icon: chat.liveIcon, app: chat.liveApp)
                }
            }
            // What a bot is doing away from this chat floats above the composer, not here. It often starts
            // the moment a reply lands, such as tidying its memory, and as a row here it pushed the reply
            // up and let it drop back when it finished.
            if let control = chat.pendingControl {
                if control.kind == "clarify" {
                    ClarifyCard(control: control) { chat.respond(answer: $0) }
                } else {
                    ApprovalCard(control: control, leftOut: chat.jobsLeftOut, problem: chat.jobsProblem,
                                 toggle: { chat.toggleJob($0, of: control) }) { chat.respond(choice: $0, to: control) }
                }
            }
            if let error = chat.errorText ?? voice.errorText ?? dictation.errorText ?? call.errorText {
                HStack(spacing: 10) {
                    Text(error).font(.system(size: scaled(13))).foregroundStyle(Theme.danger)
                    if chat.lastFailedInput != nil {
                        Button("Retry") { chat.retry() }.font(.system(size: scaled(13), weight: .semibold))
                    }
                }
                .padding(.horizontal, 6)
            }
            // Keeps the last bubble clear of the composer.
            Color.clear.frame(height: 8)
        }
    }
}

/// One entry in the chat. Reads answered and edited cards here, so a change redraws only that card.
private struct TranscriptRow: View {
    let line: ChatLine
    let context: TranscriptContext.Value
    let accent: BotAccent
    let bot: Bot
    let chat: ChatModel
    let onEdit: (String) -> Void
    let onRead: (String) -> Void

    var body: some View {
        if case .assistant = line.kind, context.echoes.contains(line.id) {
            FoldedReply(line: line, accent: accent, onEdit: onEdit, onRead: onRead)
        } else if case .helper(let id, let goal) = line.kind {
            HelperRow(bot: bot, id: id, goal: goal)
        } else if case .handoff(let handoff) = line.kind {
            HandoffRow(handoff: handoff)
        } else if case .attachments(let files) = line.kind {
            AttachmentStack(files: files, bot: bot)
        } else if case .card(let card) = line.kind {
            RichCardView(card: chat.editedCards[line.id] ?? card,
                         answered: chat.answeredCards[line.id] ?? (context.replied.contains(line.id) ? "Answered" : nil),
                         perform: { action, final in
                chat.perform(action, onCard: line.id, final: final)
            }, mail: chat, mailCard: line.id,
                         solo: chat.soloJobs[line.id], soloTaken: chat.soloTaken.contains(line.id),
                         onSoloTake: { talk in chat.takeSolo(onCard: line.id, talk: talk) })
                .contextMenu { PinCardButton(card: card, bot: bot) }
        } else {
            LineView(line: line, accent: accent, onEdit: onEdit, onRead: onRead).equatable()
        }
    }
}

/// A reply that mostly repeats the card above it: its first sentence, with the rest a tap away.
private struct FoldedReply: View {
    let line: ChatLine
    let accent: BotAccent
    let onEdit: (String) -> Void
    let onRead: (String) -> Void
    @State private var expanded = false
    @AppStorage("chatTextSize") private var textSize = 17.0

    var body: some View {
        if expanded {
            LineView(line: line, accent: accent, onEdit: onEdit, onRead: onRead)
        } else if case .assistant(let text) = line.kind {
            VStack(alignment: .leading, spacing: 6) {
                Text(CardEcho.lead(text)).font(.system(size: textSize))
                Button {
                    withAnimation(.snappy) { expanded = true }
                } label: {
                    Text("Show full reply").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 36)
        }
    }
}

private struct SelectionText: Identifiable {
    let text: String
    var id: String { text }
}

/// Equatable so that adding rows, or a change elsewhere in the chat, doesn't re-render every message
/// above it. Re-rendering them all is what blocked the screen while a chat filled in.
private struct LineView: View, Equatable {
    nonisolated static func == (lhs: LineView, rhs: LineView) -> Bool {
        lhs.line == rhs.line && lhs.accent == rhs.accent
    }

    let line: ChatLine
    let accent: BotAccent
    let onEdit: ((String) -> Void)?
    let onRead: ((String) -> Void)?
    @AppStorage("chatTextSize") private var textSize = 17.0
    @State private var selecting: String?
    @Environment(\.replyToMessage) private var replyToMessage

    @ViewBuilder
    private func actions(for text: String, editable: Bool) -> some View {
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
        Button("Select Text", systemImage: "selection.pin.in.out") { selecting = text }
        if let replyToMessage {
            Button("Reply", systemImage: "arrowshape.turn.up.left") { replyToMessage(text) }
        }
        ShareLink(item: text)
        if editable, let onEdit {
            Button("Edit and Resend", systemImage: "pencil") { onEdit(text) }
        }
        if !editable, let onRead {
            Button("Read Aloud", systemImage: "speaker.wave.2") { onRead(text) }
        }
    }

    var body: some View {
        switch line.kind {
        case .user(let text):
            HStack {
                Spacer(minLength: 48)
                Text(text)
                    .font(.system(size: textSize))
                    .foregroundStyle(accent.ink)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(accent.fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .contextMenu { actions(for: text, editable: true) }
                    .swipeToReply(ChatModel.split(text).text)
            }
            .sheet(item: Binding(get: { selecting.map(SelectionText.init) }, set: { selecting = $0?.text })) {
                SelectTextSheet(text: $0.text)
            }
            .transition(.scale(scale: 0.8, anchor: .bottomTrailing).combined(with: .opacity))
        case .assistant(let text):
            HStack {
                MarkdownText(text: text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .contextMenu { actions(for: text, editable: false) }
                    .swipeToReply(text)
                Spacer(minLength: 36)
            }
            .sheet(item: Binding(get: { selecting.map(SelectionText.init) }, set: { selecting = $0?.text })) {
                SelectTextSheet(text: $0.text)
            }
        case .card:
            EmptyView()
        case .handoff, .attachments:
            EmptyView()
        case .time(let date):
            Text(date.separatorLabel)
                .font(.system(size: scaled(14)))
                .foregroundStyle(Theme.tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        case .growth(let note):
            GrowthRow(note: note)
        case .helper:
            EmptyView()  // drawn by TranscriptRows, which knows the bot
        case .call(let record):
            CallRow(record: record)
        case .answered(let title):
            HStack(spacing: 5) {
                Spacer(minLength: 48)
                Image(systemName: "arrow.turn.down.right").font(.system(size: scaled(11), weight: .semibold))
                Text(title).font(.system(size: scaled(13))).lineLimit(1)
            }
            .foregroundStyle(Theme.tertiary)
            .padding(.trailing, 8)
            .padding(.top, 10)
            .padding(.bottom, -8)
            .accessibilityLabel("Answering \(title)")
        }
    }
}

/// The only sign of work in progress: the bot and a short phrase with a soft moving highlight.
private struct ActivityLine: View {
    let bot: Bot
    let text: String
    let icon: String
    /// A connector's site. Its own icon replaces the symbol once it has been fetched.
    var app: String?
    @State private var icons = AppIconCache.shared

    var body: some View {
        HStack(spacing: 10) {
            BotFace(bot: bot, size: 26)
            Group {
                if let app, let image = icons.image(for: app) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(2)
                        .background(Color.white)
                        .frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    Image(systemName: icon)
                        .font(.system(size: scaled(15), weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 20)
                        .symbolEffect(.pulse, options: .repeating)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .task(id: app) { if let app { icons.load(app) } }
            .accessibilityHidden(true)
            ShimmerText(text: text)
            .id(text)
            .transition(.opacity)
        }
        .padding(.leading, 6)
        .animation(.easeInOut(duration: 0.3), value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// A band of light crossing the words, over and over. The band is a mask that slides, which the system
/// animates by itself. Before, the words were given a new gradient in a body that ran on every frame.
private struct ShimmerText: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var crossed = false

    var body: some View {
        let words = Text(text).font(.system(size: scaled(17))).lineLimit(1)
        words
            .foregroundStyle(Theme.secondary)
            .overlay {
                words
                    .foregroundStyle(Theme.primary)
                    .mask {
                        GeometryReader { proxy in
                            let width = proxy.size.width
                            LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: width * 0.6)
                                .offset(x: width * (crossed ? 1.1 : -0.7))
                        }
                    }
            }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 1.8).repeatForever(autoreverses: false)) { crossed = true }
            }
    }
}

/// Hides or shows the inbox beside a chat on iPad and Mac. Remembered, and also on ⌃⌘S.
struct SidebarToggle: View {
    @AppStorage("sidebarHidden") private var hidden = false

    var body: some View {
        GlassCircleButton(systemName: "sidebar.left", label: hidden ? "Show Inbox" : "Hide Inbox") {
            withAnimation(.snappy) { hidden.toggle() }
        }
    }
}

private struct BesideListKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// The chat sits beside the inbox, on iPad and Mac, so it has no back button.
    var besideList: Bool {
        get { self[BesideListKey.self] }
        set { self[BesideListKey.self] = newValue }
    }
}

private struct HiddenCard: Identifiable { let id: String }

/// A waiting card whose row the chat doesn't have: compacting hid it, or it's further back than the chat loads.
/// The Mac sent it whole, so it's answered here like any card, and the answer goes into the chat.
private struct HiddenCardSheet: View {
    let id: String
    let chat: ChatModel
    /// Something else, or Chat about this: back to the chat with the card quoted.
    let reply: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    private var isUpcoming: Bool {
        chat.bot.sessionId.flatMap { store.inbox[$0]?.upcoming }?.contains { $0.card == id } == true
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let card = chat.card(withID: id) {
                    RichCardView(card: chat.editedCards[id] ?? card, answered: chat.answeredCards[id],
                                 perform: { action, final in
                                     chat.perform(action, onCard: id, final: final)
                                     if action.message != nil { dismiss() }
                                 }, mail: chat, mailCard: id,
                                 solo: chat.soloJobs[id], soloTaken: chat.soloTaken.contains(id),
                                 onSoloTake: { talk in chat.takeSolo(onCard: id, talk: talk) })
                        .padding(Theme.gutter)
                        .environment(\.replyToMessage, ReplyAction(perform: reply))
                }
            }
            .background(Theme.background)
            .navigationTitle(isUpcoming ? "Upcoming" : "Waiting on you")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}


/// On a card's menu: keeps it on the Home Screen as a widget, where the bot's newer one takes its place.
struct PinCardButton: View {
    let card: RichCard
    let bot: Bot

    var body: some View {
        #if !targetEnvironment(macCatalyst)
        if Pins.canPin(card) {
            if Pins.isPinned(card, profile: bot.profile) {
                Button("Unpin from Home Screen", systemImage: "pin.slash") { Pins.unpin(card, profile: bot.profile) }
            } else {
                Button("Pin to Home Screen", systemImage: "pin") { Pins.pin(card, bot: bot) }
            }
        }
        #endif
    }
}
