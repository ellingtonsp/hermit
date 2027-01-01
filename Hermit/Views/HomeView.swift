import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var selected: Bot?
    @State private var messageSearch = MessageSearch()
    @State private var searchAttempt = 0
    @State private var unlocked: AchievementList.Achievement?
    @State private var showAchievements = false
    @State private var showHidden = false
    @State private var muting: Bot?
    @State private var removing: Bot?
    @State private var path: [Bot] = []
    @State private var search = ""
    @AppStorage(Integrations.subjects) private var projectsOn = false
    /// The place shown on a phone, picked in the bar at the bottom. Every launch opens on the chats.
    @State private var phonePlace = HomePlace.chats
    /// The search field is open over the places bar.
    @State private var searching = false
    @State private var showSettings = false
    /// Where Settings starts, when a tip opens it at what the tip is about.
    @State private var settingsPage: SettingsPage?
    @State private var showTidingsSettings = false
    @State private var showWatching = false
    @State private var showPlaces = false
    @State private var showBrowser = false
    @State private var showScreen = false
    @State private var showPhone = false
    @State private var showPhoneSetup = false
    @State private var showWatchGuide = false
    @State private var showBrief = false
    @State private var showReport = false
    @State private var offersCrash = false
    @State private var reportsCrash = false
    @State private var showGetMore = false
    @State private var welcome = Welcome.shared
    @State private var showCardDesigns = false
    @AppStorage("sidebarHidden") private var sidebarHidden = false
    @State private var hasRoom = true
    @State private var threeColumns = true
    /// The places column, which the Mac lets you fold away by dragging its divider.
    /// Not kept between launches: a window always opens with its places showing.
    @State private var placesShown = ProcessInfo.processInfo.environment["HERMES_PLACES"] != "folded"
    /// The place shown in the middle column of a wide window.
    @AppStorage("place") private var placeName = HomePlace.chats.rawValue
    /// A project's or area's page open on the right, in place of a chat.
    @State private var openPage: PageRef?
    @State private var showRoutines = false
    @State private var showHub = false
    @State private var editor: BotEditorMode?
    @State private var showNewGroup = false
    @State private var openRoom: GroupRoom?
    @State private var showModels = false
    @State private var showVoices = false
    /// How often to ask for news, and a count that starts the asking over when it had slowed down.
    @State private var pace = HomePace()
    @State private var wakes = 0
    /// Set in the background, so coming back can tell a real return from a passing Face ID prompt.
    @State private var wasAway = false
    @FocusState private var searchFocused: Bool

    private var query: String { MessageSearch.normalized(search) }

    private func matches(_ entry: InboxEntry) -> Bool {
        guard !query.isEmpty else { return true }
        if entry.name.localizedCaseInsensitiveContains(query) { return true }
        guard case .bot(let bot) = entry.item else { return false }
        return store.summaries[bot.id]?.preview.localizedCaseInsensitiveContains(query) ?? false
    }

    private func hitRow(_ hit: SearchHit) -> some View {
        let bot = store.bots.first { $0.profile == hit.profile && $0.usesBotChat }
        return Button {
            guard let bot else { return }
            // Opened in the session it was found in, which may not be the one the chat is showing.
            let chat = store.chat(for: bot)
            if hit.inBotChat { if !chat.bot.followsBotChat { chat.open(session: nil) } } else { chat.open(session: hit.session) }
            store.pendingJump = .init(profile: hit.profile, message: hit.id, search: true, newer: hit.newer)
            show(bot)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                if let bot { BotFace(bot: bot, size: 34) }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(hit.role == "user" ? "You to \(bot?.name ?? hit.profile)" : bot?.name ?? hit.profile)
                            .font(.system(size: scaled(14), weight: .medium))
                            .lineLimit(1)
                            .layoutPriority(1)
                        Text(hit.place)
                            .font(.system(size: scaled(11.5), weight: .medium))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.pill.opacity(0.18), in: Capsule())
                        Spacer(minLength: 4)
                        Text(hit.date.listLabel).font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary)
                    }
                    Text(hit.highlighted).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).lineLimit(3)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// One badge at a time, for a few seconds, and only when Playful touches are on.
    private func checkAchievements() async {
        guard Whimsy.isOn, let profile = store.pairedProfiles.first,
              let list = try? await store.api(for: profile)?.achievements(),
              let badge = list.newUnlocks().first else { return }
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) { unlocked = badge }
        try? await Task.sleep(for: .seconds(6))
        withAnimation(.snappy) { unlocked = nil }
    }

    private func open(_ entry: InboxEntry) {
        switch entry.item {
        case .bot(let bot):
            store.markRead(bot)
            show(bot)
        case .group(let room):
            store.updateGroup(room) {
                $0.lastRead = Date.now.timeIntervalSince1970
                $0.markedUnread = false
            }
            if isSplit { selected = nil }
            openPage = nil
            openRoom = room
        }
    }

    var body: some View { presentedHome }

    private var navigationHome: some View {
        Group {
            if isSplit {
                // Always side by side. Left to itself the list slides over the chat in a narrower window, or
                // hides with no way back, since there's no toolbar to bring it out again.
                // The owner can hide it with the button beside a chat or ⌃⌘S, and it stays hidden until shown.
                // Places on the left, the place's list in the middle, and what's open on the right. A window
                // too narrow for all three keeps the middle and right, with the places in the middle's title.
                Group {
                    if place.isFeed {
                        // Waiting, Tidings and Routines are whole pages: they take the width beside the places,
                        // and a chat opened from one opens in Chats.
                        if threeColumns {
                            NavigationSplitView(columnVisibility: Binding(get: { placesShown ? .all : .detailOnly },
                                                                          set: { placesShown = $0 != .detailOnly })) {
                                sidebar
                            } detail: {
                                feedPage
                            }
                        } else {
                            feedPage
                        }
                    } else if threeColumns {
                        NavigationSplitView(columnVisibility: Binding(
                            get: { sidebarHidden ? .detailOnly : placesShown ? .all : .doubleColumn },
                            set: {
                                sidebarHidden = $0 == .detailOnly
                                if $0 != .detailOnly { placesShown = $0 == .all }
                            })) {
                            sidebar
                        } content: {
                            middleColumn
                        } detail: {
                            detailColumn
                        }
                    } else {
                        // iPad in portrait or a narrower window: two columns, with the places in the middle's title.
                        // A three-column view told to show two still showed all three on iPad, and squeezed the chat.
                        NavigationSplitView(columnVisibility: Binding(get: { sidebarHidden ? .detailOnly : .all },
                                                                      set: { sidebarHidden = $0 == .detailOnly })) {
                            middleColumn
                        } detail: {
                            detailColumn
                        }
                    }
                }
                .navigationSplitViewStyle(.balanced)
                // ⌃⌘S, as in Apple's apps. Here rather than in the app's menus: a menu group placed beside the
                // system's sidebar items took the iPad down while it built its menus.
                .background {
                    Button(sidebarHidden ? "Show Inbox" : "Hide Inbox") { withAnimation(.snappy) { sidebarHidden.toggle() } }
                        .keyboardShortcut("s", modifiers: [.command, .control])
                        .opacity(0)
                        .accessibilityHidden(true)
                }
            } else {
                NavigationStack(path: $path) {
                    // A call follows you out of its chat, to the inbox and every other chat. Each screen
                    // carries it, since the stack ignores an inset from outside it.
                    home
                        .followsCall()
                        .navigationDestination(for: Bot.self) { bot in
                            ChatView(chat: store.chat(for: bot)).followsCall()
                        }
                        .navigationDestination(item: $openRoom) { room in GroupChatView(room: room).followsCall() }
                }
            }
        }
    }

    private var activeHome: some View {
        navigationHome
        .onChange(of: store.pendingScreen, initial: true) { _, screen in
            guard let screen, ["watch-guide", "tidings", "waiting"].contains(screen) else { return }
            store.pendingScreen = nil
            closeEverything()
            // A bot's proposal opens the guide; a meeting prep card opens the feed it's in.
            switch screen {
            case "watch-guide": showWatchGuide = true
            case "tidings": go(.tidings)
            default: go(.waiting)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            hasRoom = $0 >= Self.splitWidth
            threeColumns = $0 >= Self.threeColumnWidth
        }
        // Resizing a window across the line keeps the open chat open.
        .onChange(of: isSplit) { _, split in
            if split {
                if let bot = path.first { selected = bot }
                path = []
            } else if let bot = selected {
                path = [bot]
            }
        }
        .task {
            // Asked once there's a real bot to hear from, not in a demo. Someone new is asked by the step that
            // says what for.
            if !store.isDemo, !welcome.holdsNotifications { PushManager.requestPermission() }
            // Unread counts are one quick request, so they don't wait behind every row's reload.
            async let counts: Void = store.refreshInbox()
            await store.refresh()
            await counts
            await checkAchievements()
            #if DEBUG
            let env = ProcessInfo.processInfo.environment
            // The chat opened at launch closes whatever is over it, so a screen asked for by name waits its turn.
            if env["HERMES_SCREEN"] != nil { try? await Task.sleep(for: .seconds(1.5)) }
            if let name = env["HERMES_OPEN"], let bot = store.bots.first(where: { $0.name == name }) { show(bot) }
            #if DEBUG && !targetEnvironment(macCatalyst)
            LiveActivities.debugShow()
            #endif
            if env["HERMES_SCREEN"] == "settings" { showSettings = true }
            // settings-devices and the like open Settings there, as a tip does.
            if let name = env["HERMES_SCREEN"], name.hasPrefix("settings-"), let page = SettingsPage(rawValue: String(name.dropFirst(9))) {
                settingsPage = page
                showSettings = true
            }
            if env["HERMES_SCREEN"] == "tidings-settings" { showTidingsSettings = true }
            if env["HERMES_SCREEN"] == "watching" { showWatching = true }
            if env["HERMES_SCREEN"] == "projects" { go(.projects) }
            if env["HERMES_SCREEN"] == "places" { showPlaces = true }
            if env["HERMES_SCREEN"] == "browser" { showBrowser = true }
            if env["HERMES_SCREEN"] == "browser-pip" { BrowserPiP.shared.showFirstTab() }
            if env["HERMES_SCREEN"] == "mac-screen" { showScreen = true }
            if env["HERMES_SCREEN"] == "android-phone" { showPhone = true }
            if env["HERMES_SCREEN"] == "android-setup" { showPhoneSetup = true }
            if env["HERMES_SCREEN"] == "android-pip" { BrowserPiP.shared.show(tab: BrowserTile.androidPhone) }
            if env["HERMES_SCREEN"] == "mac-pip" { BrowserPiP.shared.show(tab: BrowserTile.macScreen) }
            if env["HERMES_SCREEN"] == "watch-guide" { showWatchGuide = true }
            if env["HERMES_SCREEN"] == "morning-brief" { showBrief = true }
            if env["HERMES_SCREEN"] == "tidings" { go(.tidings) }
            if env["HERMES_SCREEN"] == "get-more" { showGetMore = true }
            // HERMES_WELCOME=1 goes through the first few minutes again, or =look, =rhythm, =watch from there.
            if let start = env["HERMES_WELCOME"] { welcome.debugBegin(at: start) }
            if env["HERMES_SCREEN"] == "report" { showReport = true }
            if env["HERMES_SCREEN"] == "crash-offer" { offersCrash = true }
            if env["HERMES_SCREEN"] == "card-designs" { showCardDesigns = true }
            // HERMES_FILE=<full path> opens that file a moment after launch, over whatever screen is up.
            if let path = env["HERMES_FILE"] {
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    FilePresenter.show(path, bot: nil)
                }
            }
            if env["HERMES_SCREEN"] == "create" { editor = .create }
            if env["HERMES_SCREEN"] == "sidechat" { editor = .createSideChat }
            if env["HERMES_SCREEN"] == "routines" { go(.routines) }
            if env["HERMES_SCREEN"] == "hub" { showHub = true }
            if env["HERMES_SCREEN"] == "waiting" { go(.waiting) }
            if env["HERMES_SCREEN"] == "profile", let bot = store.bots.first { editor = .edit(bot) }
            if env["HERMES_SCREEN"] == "models" { showModels = true }
            if env["HERMES_SCREEN"] == "voices" { showVoices = true }
            if env["HERMES_SCREEN"] == "terminal" { TerminalStore.shared.isPresented = true }
            // HERMES_PAGE=area:<name> or project:<name> opens that page, beside its list in a wide window.
            if let page = env["HERMES_PAGE"], let colon = page.firstIndex(of: ":") {
                let name = String(page[page.index(after: colon)...])
                let ref: PageRef = page.hasPrefix("area") ? .area(name) : .project(name)
                if isSplit {
                    placeName = HomePlace.projects.rawValue
                    openPage = ref
                }
            }
            #endif
        }
        .task {
            await store.refreshTidings()
            await store.refreshOverview()
            await store.refreshPluginUpdate()
            await store.moveToOwnKey()
        }
        // Status every few seconds, which also reloads a row the moment it changes, and now and then all the rows
        // anyway, for anything the status can't show. Slower while nothing happens (see `HomePace`).
        // Started over when the app becomes active, not checked inside: a task keeps the `scenePhase` it began
        // with, which at a cold launch is inactive, and then it would never ask at all.
        .task(id: Polling(active: scenePhase == .active, wakes: wakes)) {
            guard scenePhase == .active else { return }
            if wakes > 0 { await store.refreshInbox() }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(pace.wait(besideChat: isSplit)))
                // An open chat on a phone covers the list and keeps the status fresh itself.
                guard !Task.isCancelled, isSplit || path.isEmpty else { continue }
                let before = store.inbox
                if pace.wantsFull() {
                    await store.refresh()
                    await store.refreshTidings()
                    await store.refreshOverview()
                }
                await store.refreshInbox()
                pace.round(changed: store.inbox != before, busy: store.inbox.values.contains(where: \.working))
            }
        }
        .background { TouchNotice { wakePolling() }.accessibilityHidden(true) }
        // Coming back to the app or to the list is when it has to be right, so don't wait for the next tick.
        // Only a return from the background reloads everything. Face ID, Control Center and a notification
        // banner also pass through inactive and back, and the counts are enough for those.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wasAway = true }
            guard phase == .active else { return }
            wakePolling()
            let full = wasAway
            wasAway = false
            Task {
                await store.refreshInbox()
                guard full else { return }
                await store.refresh()
                await store.refreshTidings()
                await store.refreshOverview()
                await store.refreshPluginUpdate()
                await store.moveToOwnKey()
            }
        }
        .onChange(of: path.count) { _, depth in
            guard depth == 0 else { return }
            wakePolling()
            Task {
                await store.refreshInbox()
                await store.refresh()
            }
        }
        // Message search, after a short pause in typing.
        .task(id: "\(searchAttempt):\(query)") {
            let api = store.pairedProfiles.first.flatMap { store.api(for: $0) }
            await messageSearch.run(query) { text in
                guard let api else { throw APIError(status: 0, message: "Connect to Hermes to search messages.") }
                return try await api.search(text)
            }
        }
        .onChange(of: store.wantsSettings) { _, wanted in
            guard wanted else { return }
            store.wantsSettings = false
            showSettings = true
        }
        // Also as the inbox first appears, and again once the bots are known. A shortcut that starts the app
        // names its bot before there's an inbox to hear it, and the chat never opened.
        .onChange(of: store.pendingOpen, initial: true) { openPending() }
        .onChange(of: store.bots.map(\.profile)) { openPending() }
        .onChange(of: store.bots.map(\.name), initial: true) { store.publishShortcutNames() }
    }

    private var dialogsHome: some View {
        activeHome
        .confirmationDialog(muting.map { "Mute \($0.name)" } ?? "Mute",
                            isPresented: Binding(get: { muting != nil }, set: { if !$0 { muting = nil } }),
                            titleVisibility: .visible) {
            if let bot = muting { muteChoices(bot) }
        } message: {
            Text("Notifications stop until then. The chat stays in your inbox.")
        }
        .confirmationDialog(removing.map { "Remove \($0.name) from this \(Device.name)?" } ?? "Remove",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let bot = removing { store.remove(bot) } }
        } message: {
            Text("The bot keeps running on your \(Host.name). To get it back here, you'd connect again.")
        }
        .sheet(isPresented: $showSettings) { SettingsView(opens: $settingsPage).environment(store).followsCall(always: true) }
        .sheet(isPresented: Binding(get: { !whatsNew.isEmpty }, set: { if !$0 { whatsNew = [] } })) {
            WhatsNewView(releases: whatsNew)
        }
        .task {
            // A moment after opening, so it doesn't land on top of a chat a notification is opening.
            try? await Task.sleep(for: .seconds(1))
            guard !store.isDemo, store.pendingOpen == nil, !welcome.isShown else { return }
            whatsNew = WhatsNew.pending(paired: !store.bots.isEmpty)
        }
        // So the button's dot shows sessions already running on the Mac.
        .task(id: showsTerminal) { if showsTerminal { await TerminalStore.shared.refresh() } }
        .sheet(isPresented: Binding(get: { TerminalStore.shared.isPresented }, set: { TerminalStore.shared.isPresented = $0 })) {
            TerminalSheet(terminal: TerminalStore.shared).environment(store).followsCall(always: true)
        }
    }

    private var presentedHome: some View {
        dialogsHome
        .sheet(isPresented: Binding(get: { welcome.isShown }, set: { if !$0, welcome.isShown { welcome.postpone() } })) {
            WelcomeView().environment(store).followsCall(always: true)
        }
        // Just paired, or opened again partway through. Whatever paired it closes first.
        .task(id: welcome.isWaitingToShow) {
            guard welcome.isWaitingToShow else { return }
            closeEverything()
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { welcome.show() }
        }
        .onChange(of: welcome.holdsNotifications) { _, holds in
            if !holds, !store.isDemo, store.isPaired { PushManager.requestPermission() }
        }
        // Answered here, in its chat or on another device: the first look is done either way.
        .onChange(of: store.inbox) { welcome.follow(needs: store.needs(of: welcome.profile)) }
        .sheet(isPresented: $showGetMore, onDismiss: { if settingsPage != nil { showSettings = true } }) {
            GetMoreView { settingsPage = $0 }.environment(store).followsCall(always: true)
        }
        .sheet(isPresented: $showTidingsSettings) { NavigationStack { TidingsSettingsView() }.environment(store).followsCall(always: true) }
        .sheet(isPresented: $showWatching) { NavigationStack { WatchingView() }.environment(store).followsCall(always: true) }
        .sheet(isPresented: $showPlaces) { NavigationStack { PlacesView() }.environment(store).followsCall(always: true) }
        .fullScreenCover(isPresented: $showBrowser) { NavigationStack { BotBrowserView() }.environment(store) }
        .fullScreenCover(isPresented: $showScreen) { NavigationStack { MacScreenView() }.environment(store) }
        .fullScreenCover(isPresented: $showPhone) { NavigationStack { AndroidPhoneView() }.environment(store) }
        .fullScreenCover(isPresented: $showPhoneSetup) { NavigationStack { AndroidSettingsView() }.environment(store) }
        .sheet(isPresented: $showWatchGuide) { NavigationStack { WatchGuideView() }.environment(store).followsCall(always: true) }
        .sheet(isPresented: $showBrief) { NavigationStack { MorningBriefView() }.environment(store).followsCall(always: true) }
        .sheet(isPresented: $showReport) { NavigationStack { FeedbackView(afterCrash: reportsCrash) }.environment(store).followsCall(always: true) }
        .onChange(of: showReport) { _, shown in if !shown { reportsCrash = false } }
        .task {
            // Apple hands over the report of a crash in the first moments of the next launch.
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, !store.isDemo, !welcome.isShown, CrashOffer.isDue() else { return }
            offersCrash = true
        }
        .alert("Hermit closed unexpectedly", isPresented: $offersCrash) {
            Button("Send Report…") {
                reportsCrash = true
                showReport = true
            }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("A report of what went wrong helps us fix it. You can read it before it's sent, and it holds none of your chats.")
        }
        .sheet(isPresented: $showCardDesigns) { NavigationStack { CardDesignsView() }.environment(store).followsCall(always: true) }
        .sheet(isPresented: $showRoutines) { RoutinesView().environment(store).followsCall(always: true) }
        .sheet(isPresented: $showHub) { HubView().environment(store).followsCall(always: true) }
        .sheet(isPresented: $showAchievements) { NavigationStack { AchievementsView() }.environment(store).followsCall(always: true) }
        #if DEBUG
        .sheet(isPresented: $showVoices) {
            NavigationStack { VoicePickerView(bot: store.bots.first) }.environment(store)
        }
        .sheet(isPresented: $showModels) {
            if let profile = store.pairedProfiles.first {
                NavigationStack { ModelPickerView(scope: .bot(profile), current: nil) {} }.environment(store)
            }
        }
        #endif
        .sheet(isPresented: $showNewGroup) { NewGroupView { openRoom = $0 }.environment(store) }
        .sheet(item: $editor) { mode in BotSheet(mode: mode).environment(store).followsCall(always: true) }
    }

    /// The inbox. On a phone with iOS 26 the places are the system's own tab bar, so the glass, the lens under a
    /// finger and the search button that opens into a field are the system's. Elsewhere, the bar drawn here.
    @ViewBuilder private var home: some View {
        if #available(iOS 26.0, *), !isSplit, !Device.isMac { tabbedHome } else { barredHome }
    }

    /// Which tab is up: a place's name, or "search".
    private var phoneTab: Binding<String> {
        Binding(get: { searching ? "search" : shown.rawValue }, set: { name in
            guard let place = HomePlace(rawValue: name) else {
                phonePlace = .chats
                searching = true
                return
            }
            searching = false
            search = ""
            go(place)
        })
    }

    @available(iOS 26.0, *)
    private var tabbedHome: some View {
        TabView(selection: phoneTab) {
            Tab(HomePlace.chats.short, systemImage: HomePlace.chats.symbol, value: HomePlace.chats.rawValue) {
                tabPage { list }
                    .safeAreaInset(edge: .top, spacing: 0) { header }
                    .safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 10) { notices }.padding(.bottom, 6) }
            }
            if projectsOn {
                Tab(HomePlace.projects.short, systemImage: HomePlace.projects.symbol, value: HomePlace.projects.rawValue) {
                    tabPage { ProjectsView() }.safeAreaInset(edge: .top, spacing: 0) { header }
                }
            }
            Tab(HomePlace.waiting.short, systemImage: HomePlace.waiting.symbol, value: HomePlace.waiting.rawValue) {
                tabPage { placeList(.waiting) }
            }
            .badge(waitingCount)
            if showsTidingsButton {
                Tab(HomePlace.tidings.short, systemImage: HomePlace.tidings.symbol, value: HomePlace.tidings.rawValue) {
                    // Off, tapping it opens its settings and the tab never shows.
                    tabPage { if store.tidingsOn { placeList(.tidings) } }
                }
                .badge(store.tidingsOn && store.tidingsHasNews ? Text("New") : nil)
            }
            Tab(value: "search", role: .search) {
                // The app's own field, over the keyboard: the system's needs a navigation bar, and Home has none.
                tabPage { list }
                    .safeAreaInset(edge: .top, spacing: 0) { header }
                    .safeAreaInset(edge: .bottom, spacing: 0) { searchField.padding(.horizontal, 16).padding(.bottom, 8) }
            }
        }
        .onChange(of: searching) { _, on in
            if on { searchFocused = true }
        }
        // A chat opened from the results puts the keyboard away, so coming back shows the results and the
        // field, not a keyboard over them.
        .onChange(of: path.isEmpty) { _, home in
            if !home { searchFocused = false }
        }
        .tint(Theme.primary)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func tabPage<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            content()
        }
    }

    private var barredHome: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch shown {
            case .projects: ProjectsView()
            // Waiting and Tidings head their own pages, as they do beside the places on a wide screen.
            case .waiting, .tidings: placeList(shown)
            default: list
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if !shown.isFeed { header } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if shown == .chats { notices }
                bottomBar
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        // The keyboard put away with nothing typed: the places come back.
        .onChange(of: searchFocused) { _, focused in
            if !focused, search.isEmpty, searching { withAnimation(.snappy) { searching = false } }
        }
    }

    /// What a phone shows under the header: the place picked in the bar. A wide window has its places beside it.
    private var shown: HomePlace {
        isSplit ? .chats : HomePlace.shown(phonePlace, among: phonePlaces)
    }

    private var phonePlaces: [HomePlace] { HomePlace.bar(projects: projectsOn, tidings: showsTidingsButton) }

    /// What sits over the bar on the chats: setup, updates, offers, and the summary of the day.
    @ViewBuilder private var notices: some View {
                if store.isDemo, !Self.marketingShots { DemoBanner() }
                if store.bridgeMissing {
                    FinishSetupBanner(title: "Finish setting up Hermit", detail: "Cards and notifications need one step on your \(Host.name).")
                } else if !store.botsNeedingSetup.isEmpty {
                    FinishSetupBanner(title: Self.needsSetup(store.botsNeedingSetup.map { Bot.displayName(for: $0) }),
                                      detail: "It can chat, but cards and notifications need setup run again.")
                }
                if showsPluginUpdate { PluginUpdateBanner() }
                #if targetEnvironment(macCatalyst)
                MacUpdateBanner()
                #endif
                if welcome.step != nil {
                    HomeOfferCard(symbol: "eye.fill", title: "Finish getting started", detail: "A few minutes, and your bots start coming to you.",
                                  button: "Continue", open: { welcome.show() }, close: { welcome.leave() })
                } else if welcome.offersGuide, !store.isDemo {
                    HomeOfferCard(symbol: "sparkles", title: "Get more from Hermit", detail: "Start with a card designed for something you check often.",
                                  button: "Look", open: {
                                      welcome.offersGuide = false
                                      showGetMore = true
                                  }, close: { welcome.offersGuide = false })
                }
                if showsTidingsOffer {
                    HomeOfferCard(symbol: "sparkles", title: "Try Tidings",
                                  detail: "Suggestions from the chats you choose. It's off until you switch it on.", button: "Set Up", open: {
                                      store.tidingsOfferSeen = true
                                      showTidingsSettings = true
                                  }, close: { store.tidingsOfferSeen = true })
                }
                if let unlocked {
                    UnlockBanner(badge: unlocked) {
                        showAchievements = true
                        withAnimation(.snappy) { self.unlocked = nil }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                if search.isEmpty, !searchFocused, store.overview?.on == true || showsTerminal {
                    HStack(alignment: .center, spacing: 10) {
                        if let overview = store.overview, overview.on {
                            InboxSummaryStrip(overview: overview)
                        } else {
                            Spacer()
                        }
                        if showsTerminal { TerminalButton(terminal: terminal) }
                    }
                    .padding(.horizontal, 14)
                    .transition(.opacity)
                }
    }

    /// Narrower than this, a list and a chat side by side leave the chat too little room.
    private static let splitWidth: CGFloat = 760

    /// Never on an iPhone. A large one counts as wide on its side, which only a live view allows, and swapping the
    /// layout under that view closed it.
    private var isSplit: Bool { sizeClass == .regular && hasRoom && UIDevice.current.userInterfaceIdiom != .phone }

    /// Narrower than this, the places fold into the middle column's title.
    private static let threeColumnWidth: CGFloat = 1060

    /// Tidings while the Mac has it, and Projects while it's on.
    private var places: [HomePlace] {
        HomePlace.allCases.filter {
            switch $0 {
            case .tidings: showsTidingsButton
            case .projects: projectsOn
            default: true
            }
        }
    }

    private var place: HomePlace {
        let chosen = HomePlace(rawValue: placeName) ?? .chats
        return places.contains(chosen) ? chosen : .chats
    }

    private var placeBinding: Binding<HomePlace> {
        Binding(get: { place }, set: { placeName = $0.rawValue })
    }

    private func placeCount(_ place: HomePlace) -> Int {
        switch place {
        case .chats: store.entries().reduce(0) { $0 + ($1.hidden ? 0 : $1.unread) }
        case .waiting: waitingCount
        default: 0
        }
    }

    private func placeDot(_ place: HomePlace) -> Bool { place == .tidings && store.tidingsOn && store.tidingsHasNews }

    /// Waiting, Tidings and Routines in the middle of a wide window; sheets on a phone.
    private func go(_ place: HomePlace) {
        if isSplit {
            placeName = place.rawValue
            if sidebarHidden { sidebarHidden = false }
            return
        }
        switch place {
        case .chats:
            path = []
            phonePlace = .chats
        case .waiting, .projects: phonePlace = place
        case .tidings:
            // Off, it opens its own settings, which say what it is and hold the switch.
            if store.tidingsOn { phonePlace = .tidings } else {
                store.tidingsOfferSeen = true
                showTidingsSettings = true
            }
        case .routines: showRoutines = true
        }
    }

    private var sidebar: some View {
        PlacesSidebar(place: placeBinding, places: places, count: placeCount, dot: placeDot,
                      settings: { showSettings = true }, newBot: { editor = .create },
                      newSideChat: { editor = .createSideChat }, newProject: { newProject() },
                      newGroup: { showNewGroup = true }, more: { showHub = true })
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
            .toolbar(removing: .sidebarToggle)
            .toolbar(.hidden, for: .navigationBar)
    }

    /// The places are out of sight: in a narrower window, or folded away on the Mac by dragging the divider.
    /// The place's title is then the way to them, with a button to bring the column back.
    private var placesFolded: Bool { !threeColumns || !placesShown }

    private var switcher: PlaceSwitcher? {
        guard placesFolded else { return nil }
        return PlaceSwitcher(place: placeBinding, places: places,
                             showPlaces: threeColumns ? { withAnimation(.snappy) { placesShown = true } } : nil)
    }

    private var feedPage: some View {
        placeList(place)
            .environment(\.placeSwitcher, switcher)
            .macUpdateNotice()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .toolbar(.hidden, for: .navigationBar)
            .followsCall()
    }

    private var middleColumn: some View {
        placeColumn
            .navigationSplitViewColumnWidth(min: 320, ideal: 380, max: 480)
            // Hermit's own button beside the chat does this, so the system's would be a second one.
            .toolbar(removing: .sidebarToggle)
            .toolbar(.hidden, for: .navigationBar)
    }

    /// What's open on the right: a chat, a group, or a project's or area's page.
    @ViewBuilder private var detailColumn: some View {
        if let page = openPage, openRoom == nil {
            // Pages bring their own stack, for a project opened from an area.
            pageView(page).id(page).followsCall()
        } else {
            NavigationStack {
                if let room = openRoom {
                    GroupChatView(room: room).id(room.id).environment(\.besideList, true).followsCall()
                } else if let selected {
                    ChatView(chat: store.chat(for: selected)).id(selected.id).environment(\.besideList, true).followsCall()
                } else {
                    VStack(spacing: 12) {
                        Image("HermitMark").resizable().frame(width: 72, height: 72).foregroundStyle(Theme.tertiary)
                        Text("Choose a bot to chat with").foregroundStyle(Theme.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Where the chat header puts it, so it doesn't jump when a chat opens or closes.
                    .overlay(alignment: .topLeading) { SidebarToggle().padding(.horizontal, Theme.gutter).padding(.top, 6) }
                    .background(Theme.background)
                    .toolbar(.hidden, for: .navigationBar)
                    .followsCall()
                }
            }
        }
    }

    /// The middle column: the chosen place's list.
    @ViewBuilder private var placeColumn: some View {
        switch place {
        case .chats:
            home
        default:
            VStack(spacing: 0) {
                // Waiting, Tidings and Routines head their own pages; Projects needs a title.
                if place == .projects {
                    PlaceHeader(place: placeBinding, places: places, switcher: placesFolded, showPlaces: switcher?.showPlaces)
                }
                placeList(place)
                    .environment(\.placeSwitcher, switcher)
            }
            .background(Theme.background)
            .macUpdateNotice()
        }
    }

    @ViewBuilder private func placeList(_ place: HomePlace) -> some View {
        Group {
            switch place {
            case .chats: EmptyView()
            case .waiting:
                WaitingView { bot, card in
                    if let card { store.pendingJump = .init(profile: bot.profile, message: card) }
                    show(bot)
                }
            case .tidings:
                if store.tidingsOn {
                    TidingsView(open: { show($0) }, chat: { bot, quote in
                        store.pendingQuote = PendingAsk(profile: bot.profile, text: quote)
                        show(bot)
                    }, settings: { showTidingsSettings = true }, go: { destination in
                        switch destination {
                        case .settings(let page):
                            settingsPage = page
                            showSettings = true
                        case .tidingsSettings: showTidingsSettings = true
                        case .terminal: TerminalStore.shared.isPresented = true
                        }
                    })
                } else {
                    NavigationStack { TidingsSettingsView() }
                }
            case .projects: ProjectsView()
            case .routines: RoutinesView()
            }
        }
        .environment(\.inColumn, true)
        .environment(\.openPage) { page in
            openRoom = nil
            openPage = page
        }
    }

    @ViewBuilder private func pageView(_ page: PageRef) -> some View {
        Group {
            switch page {
            case .project(let name): NavigationStack { SubjectView(name: name).toolbar(.hidden, for: .navigationBar) }
            case .area(let name): AreaView(name: name)
            }
        }
        .environment(\.inColumn, true)
    }

    /// "Therapist needs setup", "Therapist and Coach need setup", "3 bots need setup".
    static func needsSetup(_ names: [String]) -> String {
        switch names.count {
        case 1: "\(names[0]) needs setup"
        case 2: "\(names[0]) and \(names[1]) need setup"
        default: "\(names.count) bots need setup"
        }
    }

    /// On iPad and Mac the chat opens beside the list. On iPhone it replaces it, one level above the inbox,
    /// so opening a chat that's already showing (from a notification, say) never stacks another copy.
    private func show(_ bot: Bot) {
        openRoom = nil
        openPage = nil
        // From Waiting or Tidings, the chat opens in Chats, beside the inbox.
        if isSplit, place.isFeed { placeName = HomePlace.chats.rawValue }
        if isSplit {
            selected = bot
        } else if path.map(\.id) != [bot.id] {
            path = [bot]
        }
    }

    private func newProject() {
        go(.projects)
        store.startsProject = true
    }

    /// A notification tap lands in its chat, not under whatever happened to be open.
    private func closeEverything() {
        showSettings = false
        settingsPage = nil
        showRoutines = false
        showHub = false
        showAchievements = false
        showNewGroup = false
        showModels = false
        showVoices = false
        showReport = false
        showGetMore = false
        if welcome.isShown { welcome.postpone() }
        showCardDesigns = false
        showTidingsSettings = false
        showWatching = false
        showWatchGuide = false
        showPlaces = false
        showBrief = false
        showBrowser = false
        showScreen = false
        showPhone = false
        showPhoneSetup = false
        whatsNew = []
        editor = nil
        TerminalStore.shared.isPresented = false
        FilePresenter.closeAll()
    }

    private var header: some View {
        HStack {
            if isSplit {
                // Settings, More and New are at the top of the places beside it.
                PlaceHeader(place: placeBinding, places: places, switcher: placesFolded, padded: false, showPlaces: switcher?.showPlaces)
            } else {
                Button { showSettings = true } label: {
                    InitialsBadge(name: store.userName, size: 46)
                }
                .buttonStyle(.pressable(0.9))
                .accessibilityLabel("Settings")
                Spacer()
            }
            ComputerButton()
            MacScreenButton()
            AndroidPhoneButton()
            BotBrowserButton()
            if !isSplit {
            GlassCircleButton(systemName: "ellipsis", label: "Routines, tools, connectors and usage") { showHub = true }
            Menu {
                Button("New Bot", systemImage: "sparkles") { editor = .create }
                Button("New Side Chat", systemImage: "bubble.left.and.bubble.right") { editor = .createSideChat }
                Button("New Group", systemImage: "person.3") { showNewGroup = true }
                if projectsOn { Button("New Project", systemImage: "circle.hexagongrid", action: newProject) }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: scaled(18), weight: .medium))
                    .foregroundStyle(Theme.primary)
                    .frame(width: 46, height: 46)
                    .glass(Circle())
            }
            .accessibilityLabel("New")
            }
        }
        .frame(minHeight: isSplit ? 40 : nil)
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
    }

    private var list: some View {
        let entries = store.entries()
        let found = entries.filter(matches)
        let flat = !query.isEmpty
        let sections = InboxEntry.sections(found)
        // Pinned chats are ordinary rows kept at the top, so pinning never hides a chat's preview.
        let rows = query.isEmpty ? sections.pinned + sections.rows : found
        let order: [String] = flat ? [] : rows.map(\.id)
        return List {
            if let error = store.loadError {
                Button {
                    Haptics.tap()
                    Task {
                        await store.refresh()
                        await store.refreshInbox()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "wifi.exclamationmark").font(.system(size: scaled(15), weight: .semibold))
                        Text(error).font(.system(size: scaled(15))).lineLimit(2)
                        Spacer(minLength: 8)
                        Text("Retry").font(.system(size: scaled(15), weight: .semibold))
                    }
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
                .buttonStyle(.plain)
                .inboxRow()
            }
            ForEach(rows) { entry in row(entry) }
            if rows.isEmpty, query.isEmpty {
                Text("No chats yet")
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                    .inboxRow()
            }
            if !flat, Whimsy.isOn, !entries.isEmpty, entries.allSatisfy({ $0.unread == 0 && $0.needs.isEmpty }) {
                CaughtUpHermit().inboxRow()
            }
            if !query.isEmpty, messageSearch.query != query || messageSearch.phase != .loaded || messageSearch.showsNoResults(chatCount: rows.count) {
                searchFeedback(chatCount: rows.count).inboxRow()
            }
            if !query.isEmpty, messageSearch.query == query, !messageSearch.hits.isEmpty {
                Text("In messages").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 20).padding(.top, 14).inboxRow()
                ForEach(messageSearch.hits) { hit in hitRow(hit).inboxRow() }
            }
            if !flat, !sections.hidden.isEmpty {
                Button {
                    withAnimation(.snappy) { showHidden.toggle() }
                } label: {
                    HStack {
                        Text("Hidden")
                        Text("\(sections.hidden.count)").foregroundStyle(Theme.tertiary)
                        Spacer()
                        Image(systemName: showHidden ? "chevron.up" : "chevron.down").font(.system(size: scaled(13), weight: .semibold))
                    }
                    .font(.system(size: scaled(16)))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .inboxRow()
                if showHidden { ForEach(sections.hidden) { entry in row(entry) } }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        // A chat with something new glides to its place rather than jumping there. Not while searching, when
        // the list changes with every letter.
        .motion(.snappy, value: order)
        .refreshable {
            await store.refresh()
            await store.refreshInbox()
        }
    }

    @ViewBuilder private func searchFeedback(chatCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if query.count < 2 {
                Text("Type at least 2 characters to search messages")
            } else if messageSearch.query != query || messageSearch.phase == .searching {
                HStack(spacing: 10) { ProgressView(); Text("Searching messages…") }
            } else if case .failed(let problem) = messageSearch.phase {
                Text("Couldn't search messages").fontWeight(.semibold)
                Text(problem)
                Button("Retry") { searchAttempt += 1 }
                    .frame(minHeight: 44)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.primary)
            } else if messageSearch.showsNoResults(chatCount: chatCount) {
                Text("No matches for “\(query)”")
            }
        }
        .font(.system(size: scaled(15)))
        .foregroundStyle(Theme.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    /// The conversation open beside the list, on iPad and Mac.
    private func isOpen(_ entry: InboxEntry) -> Bool {
        guard isSplit else { return false }
        switch entry.item {
        case .bot(let bot): return openRoom == nil && selected?.id == bot.id
        case .group(let room): return openRoom?.id == room.id
        }
    }

    private func row(_ entry: InboxEntry) -> some View {
        Button { open(entry) } label: {
            switch entry.item {
            case .bot(let bot):
                BotRow(bot: bot, entry: entry, summary: store.summaries[bot.id], muted: store.isMuted(bot.profile),
                       activity: bot.sessionId.flatMap { store.rowLines.activity[$0] },
                       brief: store.summaries[bot.id].flatMap { store.rowLines.brief(for: bot.id, preview: $0.preview) })
            case .group(let room):
                GroupRow(room: room, entry: entry)
            }
        }
        .buttonStyle(InboxRowStyle(isOpen: isOpen(entry)))
        .accessibilityAddTraits(isOpen(entry) ? .isSelected : [])
        .contextMenu { menu(entry) }
        // Swiping is a touch gesture. On the Mac a trackpad swipe squeezed the row to a sliver around its button,
        // and the right-click menu has the same actions.
        #if !targetEnvironment(macCatalyst)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { toggleRead(entry) } label: {
                Label(entry.unread > 0 ? "Read" : "Unread", systemImage: entry.unread > 0 ? "envelope.open" : "envelope.badge")
            }
            .tint(.blue)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { toggleHidden(entry) } label: {
                Label(entry.hidden ? "Unhide" : "Hide", systemImage: entry.hidden ? "eye" : "eye.slash")
            }
            .tint(.indigo)
            if case .bot(let bot) = entry.item {
                let muted = store.isMuted(bot.profile)
                Button {
                    if muted { store.setMuted(false, profile: bot.profile) } else { muting = bot }
                } label: {
                    Label(muted ? "Unmute" : "Mute", systemImage: muted ? "bell" : "bell.slash")
                }
                .tint(.gray)
            }
            Button { togglePin(entry) } label: {
                Label(entry.pinned ? "Unpin" : "Pin", systemImage: entry.pinned ? "pin.slash" : "pin")
            }
            .tint(.orange)
        }
        #endif
        .inboxRow()
    }

    @ViewBuilder
    private func menu(_ entry: InboxEntry) -> some View {
        Button(entry.pinned ? "Unpin" : "Pin", systemImage: entry.pinned ? "pin.slash" : "pin") { togglePin(entry) }
        Button(entry.unread > 0 ? "Mark as Read" : "Mark as Unread",
               systemImage: entry.unread > 0 ? "envelope.open" : "envelope.badge") { toggleRead(entry) }
        Button(entry.hidden ? "Unhide" : "Hide",
               systemImage: entry.hidden ? "eye" : "eye.slash") { toggleHidden(entry) }
        if case .bot(let bot) = entry.item {
            if store.isMuted(bot.profile) {
                let end = store.muteEnd(bot.profile)
                Button(end.map { "Unmute (muted until \($0.formatted(date: .omitted, time: .shortened)))" } ?? "Unmute",
                       systemImage: "bell") { store.setMuted(false, profile: bot.profile) }
            } else {
                Menu("Mute", systemImage: "bell.slash") { muteChoices(bot) }
            }
            Button("Customize", systemImage: "paintbrush") { editor = .edit(bot) }
            Button("Remove", systemImage: "trash", role: .destructive) { removing = bot }
        }
    }

    @ViewBuilder
    private func muteChoices(_ bot: Bot) -> some View {
        Button("For 1 hour") { store.mute(bot.profile, until: .now.addingTimeInterval(3600)) }
        Button("Until tomorrow morning") { store.mute(bot.profile, until: Self.tomorrowMorning()) }
        Button("Until I unmute") { store.setMuted(true, profile: bot.profile) }
    }

    /// 8 AM tomorrow, local time.
    static func tomorrowMorning(from now: Date = .now) -> Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    private func togglePin(_ entry: InboxEntry) {
        Haptics.tap()
        withAnimation(.snappy) {
            switch entry.item {
            case .bot(let bot): store.setPinned(!entry.pinned, bot: bot)
            case .group(let room): store.updateGroup(room) { $0.pinned.toggle() }
            }
        }
    }

    private func toggleRead(_ entry: InboxEntry) {
        Haptics.tap()
        switch entry.item {
        case .bot(let bot): store.setUnread(entry.unread == 0, bot: bot)
        case .group(let room):
            store.updateGroup(room) {
                $0.markedUnread = entry.unread == 0
                if entry.unread > 0 { $0.lastRead = Date.now.timeIntervalSince1970 }
            }
        }
    }

    private func toggleHidden(_ entry: InboxEntry) {
        Haptics.tap()
        withAnimation(.snappy) {
            switch entry.item {
            case .bot(let bot): store.setHidden(!entry.hidden, bot: bot)
            case .group(let room): store.updateGroup(room) { $0.hidden.toggle() }
            }
        }
    }

    @AppStorage(Integrations.terminal) private var terminalOn = false
    /// What this build added, shown once after an update.
    @State private var whatsNew: [WhatsNew.Release] = []
    private var terminal: TerminalStore { TerminalStore.shared }
    private var showsTerminal: Bool {
        #if DEBUG
        // HERMES_TERMINAL=1 shows it without a device key, against a bridge run by hand.
        if ProcessInfo.processInfo.environment["HERMES_TERMINAL"] == "1" { return true }
        #endif
        return terminalOn && store.hasDeviceKey
    }

    /// HERMES_MARKETING=1, in a debug build, leaves the demo banner off for screenshots.
    private static var marketingShots: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["HERMES_MARKETING"] == "1"
        #else
        false
        #endif
    }

    /// What the polling starts over for.
    private struct Polling: Equatable {
        let active: Bool
        let wakes: Int
    }

    /// Back to asking often. Only when it had slowed down does the wait start over, so a touch costs nothing.
    private func wakePolling() {
        let slow = pace.isSlow
        pace.wake()
        if slow { wakes += 1 }
    }

    /// Opens the chat a notification, a card or a shortcut asked for, in the session it's about.
    private func openPending() {
        guard let opening = store.pendingOpen, let bot = opening.bot(in: store.bots) else { return }
        store.pendingOpen = nil
        let chat = store.chat(for: bot)
        // A chat moved to another session goes back to the one asked for. One that can't leave where it is says
        // so, rather than showing another conversation as if it were that one.
        if let session = opening.session, session != chat.bot.sessionId {
            if chat.canSwitch {
                chat.open(session: session)
            } else {
                chat.errorText = "That's in another conversation. \(bot.name) is busy in this one, so open it again in a moment."
                // Not in this composer, where it would go to the wrong conversation, but not lost either.
                if let draft = opening.draft { chat.errorText? += " Your reply was: \(draft)" }
                return finishOpening(chat, message: nil, draft: nil)
            }
        }
        finishOpening(chat, message: opening.message, draft: opening.draft)
    }

    private func finishOpening(_ chat: ChatModel, message: String?, draft: String?) {
        // Replaced even with nothing: a jump whose message never loaded would scroll a later chat.
        store.pendingJump = message.map { .init(profile: chat.bot.profile, message: $0) }
        if let draft { chat.composer.giveBack(draft) }
        closeEverything()
        show(chat.bot)
    }

    private var showsPluginUpdate: Bool {
        HomeNotices.showsPluginUpdate(store.pluginUpdate, closed: store.pluginUpdateClosed, demo: store.isDemo)
    }

    /// There whenever the Mac has Tidings, on or off, so it can be found before it's switched on.
    private var showsTidingsButton: Bool { store.tidingsOn || store.tidings != nil }

    private var showsTidingsOffer: Bool {
        HomeNotices.showsTidingsOffer(tidingsOn: store.tidings?.on, seen: store.tidingsOfferSeen, demo: store.isDemo,
                                      busy: welcome.step != nil || welcome.offersGuide || store.bridgeMissing || !store.botsNeedingSetup.isEmpty || showsPluginUpdate)
    }

    /// Every card and approval waiting, across bots.
    private var waitingCount: Int { store.entries().reduce(0) { $0 + $1.needs.count } }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            // Beside the places in a wide window there's only the search. On a phone the places are the bar,
            // and search opens over them from the button at its end.
            if isSplit || searching {
                searchField
                if !isSplit {
                    Button("Cancel") {
                        search = ""
                        searchFocused = false
                        withAnimation(.snappy) { searching = false }
                    }
                    .font(.system(size: scaled(17)))
                    .foregroundStyle(Theme.primary)
                    .frame(minHeight: 44)
                }
            } else {
                PlacesBar(places: phonePlaces, place: shown, count: waitingCount,
                          news: store.tidingsOn && store.tidingsHasNews) { go($0) }
                Button {
                    go(.chats)
                    withAnimation(.snappy) { searching = true }
                    searchFocused = true
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: scaled(19), weight: .medium))
                        .foregroundStyle(Theme.primary)
                        .frame(width: 54, height: 54)
                        .glass(Circle())
                }
                .buttonStyle(.pressable(0.9))
                .accessibilityLabel("Search")
            }
        }
        .padding(.horizontal, isSplit ? 28 : 16)
        .padding(.bottom, 6)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.primary)
            TextField("Search", text: $search)
                .focused($searchFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button {
                    search = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .font(.system(size: scaled(17)))
        .padding(.horizontal, 16)
        .frame(height: 50)
        .glass(Capsule())
    }
}

/// A phone's places, in one bar under the thumb: where you are is lit, and what's waiting is counted.
private struct PlacesBar: View {
    let places: [HomePlace]
    let place: HomePlace
    /// Cards and approvals waiting, across bots.
    let count: Int
    /// Tidings has something new.
    let news: Bool
    let go: (HomePlace) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(places) { item in
                Button {
                    Haptics.tap()
                    go(item)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol)
                            .font(.system(size: scaled(18), weight: .medium))
                            .frame(height: 22)
                            .overlay(alignment: .topTrailing) {
                                if item == .waiting { CountBadge(count: count).offset(x: 14, y: -6) }
                                if item == .tidings, news { Circle().fill(Theme.pill).frame(width: 9, height: 9).offset(x: 6, y: -2) }
                            }
                        Text(item.short).font(.system(size: scaled(11), weight: .medium)).lineLimit(1)
                    }
                    .foregroundStyle(item == place ? Theme.primary : Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background { if item == place { Capsule().fill(Theme.fill) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable(0.94))
                .accessibilityLabel(item.title)
                .accessibilityValue(item == .waiting ? (count == 0 ? "Nothing" : "\(count)") : item == .tidings && news ? "New" : "")
                .accessibilityAddTraits(item == place ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(height: 54)
        .glass(Capsule())
    }
}

private extension View {
    func inboxRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// An inbox row lights up under a finger, in the shape that marks the open chat on iPad and Mac.
private struct InboxRowStyle: ButtonStyle {
    let isOpen: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.fill)
                .padding(.horizontal, 8)
                .opacity(isOpen || configuration.isPressed ? 1 : 0)
                .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.25), value: configuration.isPressed)
        }
    }
}

/// The number on a row or pinned face, in the bot's color.
private struct UnreadBubble: View {
    let count: Int
    let accent: BotAccent

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: scaled(13), weight: .semibold))
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(count)))
            .foregroundStyle(accent.ink)
            .padding(.horizontal, 6)
            .frame(minWidth: 22, minHeight: 22)
            .background(accent.fill, in: Capsule())
            .motion(.snappy, value: count)
            .accessibilityLabel("\(count) unread")
    }
}

/// Three dots that take turns, for a bot that's busy.
struct WorkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.4)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.4) % 3
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Theme.secondary)
                        .frame(width: 5, height: 5)
                        .opacity(reduceMotion || index == step ? 1 : 0.35)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct BotRow: View {
    let bot: Bot
    let entry: InboxEntry
    let summary: BotSummary?
    let muted: Bool
    /// What the bot is doing right now, in a few words.
    var activity: String?
    /// A short summary standing in for a long reply.
    var brief: String?

    private var isUnread: Bool { entry.unread > 0 }

    var body: some View {
        HStack(spacing: 16) {
            BotFace(bot: bot, size: 52)
                .modifier(Breathing(active: entry.working))
                .hop(on: entry.unread)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(bot.name)
                        .font(.system(size: scaled(19), weight: .regular))
                        .foregroundStyle(Theme.primary)
                        .lineLimit(1)
                    if entry.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: scaled(11)))
                            .foregroundStyle(Theme.tertiary)
                            .accessibilityLabel("Pinned")
                    }
                    if muted {
                        Image(systemName: "bell.slash.fill")
                            .font(.system(size: scaled(12)))
                            .foregroundStyle(Theme.tertiary)
                            .accessibilityLabel("Muted")
                    }
                    Spacer(minLength: 8)
                    if let date = summary?.date {
                        Text(date.listLabel)
                            .font(.system(size: scaled(14)))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                HStack(spacing: 8) {
                    detail
                    if isUnread {
                        Spacer(minLength: 0)
                        UnreadBubble(count: entry.unread, accent: AvatarStore.shared.accent(for: bot))
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    /// What needs you comes first, then what the bot is doing, then its latest message.
    @ViewBuilder
    private var detail: some View {
        if let need = entry.needs.first {
            Text(need.label)
                .font(.system(size: scaled(16.5)))
                .foregroundStyle(need.kind == "approval" ? Theme.danger : Theme.primary)
                .lineLimit(1)
        } else if entry.working {
            HStack(spacing: 7) {
                Image(systemName: ActivityIcon.symbol(forTool: entry.tool))
                    .font(.system(size: scaled(14), weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .symbolEffect(.pulse, options: .repeating)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                Text(activity ?? (entry.tool == nil ? "Thinking" : "Working"))
                    .font(.system(size: scaled(16.5)))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
                WorkingDots()
            }
            .animation(.easeInOut(duration: 0.25), value: activity)
        } else if let brief {
            // A summary, not the reply itself, so it's marked with a sparkle.
            HStack(spacing: 6) {
                Image(systemName: "sparkle")
                    .font(.system(size: scaled(12), weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
                Text(brief)
                    .font(.system(size: scaled(16.5)))
                    .foregroundStyle(isUnread ? Theme.primary : Theme.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Summary: \(brief)")
        } else {
            if summary?.isHandoff == true {
                Image(systemName: "paperplane")
                    .font(.system(size: scaled(14)))
                    .foregroundStyle(Theme.secondary)
            }
            Text(summary?.preview.isEmpty == false ? summary!.preview : "Say hello")
                .font(.system(size: scaled(16.5)))
                .foregroundStyle(isUnread ? Theme.primary : Theme.secondary)
                .lineLimit(1)
        }
    }
}

private struct GroupRow: View {
    let room: GroupRoom
    let entry: InboxEntry

    var body: some View {
        HStack(spacing: 16) {
            GroupFaces(members: room.members)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(room.name)
                        .font(.system(size: scaled(19)))
                        .foregroundStyle(Theme.primary)
                        .lineLimit(1)
                    if entry.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: scaled(11)))
                            .foregroundStyle(Theme.tertiary)
                            .accessibilityLabel("Pinned")
                    }
                }
                Text("\(room.members.count) bots")
                    .font(.system(size: scaled(16.5)))
                    .foregroundStyle(entry.unread > 0 ? Theme.primary : Theme.secondary)
            }
            Spacer()
            if entry.unread > 0 {
                Circle()
                    .fill(Theme.pill)
                    .frame(width: 10, height: 10)
                    .accessibilityLabel("Unread")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

struct InitialsBadge: View {
    let name: String
    var size: CGFloat

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        Text(initials)
            .font(.system(size: scaled(size * 0.36), weight: .semibold))
            .foregroundStyle(Theme.primary)
            .frame(width: size, height: size)
            .background(Theme.surfaceRaised, in: Circle())
            .overlay(Circle().stroke(Theme.hairline, lineWidth: 1))
    }
}

/// A newer plugin is published than the one on the Mac. Most "it doesn't do that for me" comes down to this.
private struct PluginUpdateBanner: View {
    @Environment(AppStore.self) private var store
    @State private var confirming = false
    @State private var errorText: String?

    private var detail: String {
        if let errorText { return errorText }
        if store.pluginUpdating { return "Updating. Bots will be back in about a minute." }
        if store.pluginUpdate?.failed == true { return "It didn't install by itself on your \(Host.name)." }
        if HomeNotices.needsPluginUpdate(store.pluginUpdate) { return "This version of Hermit needs it on your \(Host.name)." }
        if store.pluginUpdate?.canUpdate == true { return "New features and fixes for your \(Host.name)." }
        return "Update it on your \(Host.name) for new features and fixes."
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: scaled(20))).foregroundStyle(Theme.primary)
            VStack(alignment: .leading, spacing: 1) {
                Text("Plugin update \(store.pluginUpdate?.latest ?? "")")
                    .font(.system(size: scaled(15), weight: .semibold)).lineLimit(1)
                Text(detail).font(.system(size: scaled(12)))
                    .foregroundStyle(errorText == nil ? Theme.secondary : Theme.danger)
            }
            Spacer(minLength: 4)
            if store.pluginUpdating {
                ProgressView()
            } else {
                if store.pluginUpdate?.canUpdate == true {
                    Button("Update") { confirming = true }.buttonStyle(.prominent)
                }
                Button { withAnimation(.snappy) { store.pluginUpdateClosed = true } } label: {
                    Image(systemName: "xmark").font(.system(size: scaled(13), weight: .semibold))
                        .foregroundStyle(Theme.secondary).frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
        }
        .padding(14)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
        .confirmationDialog("Update and restart?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Update and Restart") {
                Task {
                    do {
                        try await store.installPluginUpdate()
                        errorText = nil
                    } catch {
                        errorText = AppStore.friendly(error)
                    }
                }
            }
        } message: {
            Text("Every gateway and dashboard on your \(Host.name) will restart. Any reply in progress will stop.")
        }
    }
}

/// Something worth setting up, over the bar until it's opened or put away.
private struct HomeOfferCard: View {
    let symbol: String
    let title: String
    let detail: String
    let button: String
    let open: () -> Void
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: scaled(20))).foregroundStyle(Theme.primary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: scaled(15), weight: .semibold)).lineLimit(1)
                Text(detail).font(.system(size: scaled(12))).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(button, action: open).buttonStyle(.prominent)
            Button { withAnimation(.snappy, close) } label: {
                Image(systemName: "xmark").font(.system(size: scaled(13), weight: .semibold))
                    .foregroundStyle(Theme.secondary).frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Not now")
        }
        .padding(14)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Chat works with only an API key, but cards, notifications and the inbox need Hermit's setup on the Mac.
private struct FinishSetupBanner: View {
    let title: String
    let detail: String
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").font(.system(size: scaled(20))).foregroundStyle(Theme.primary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: scaled(15), weight: .semibold)).lineLimit(1)
                Text(copied ? "Now send it to your Hermes bot." : detail)
                    .font(.system(size: scaled(12)))
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button(copied ? "Copied" : "Copy Prompt") {
                UIPasteboard.general.string = SetupPrompt.text
                Haptics.step()
                copied = true
            }
            .buttonStyle(.prominent)
        }
        .padding(14)
        .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, 14)
    }
}
