import LocalAuthentication
import SwiftUI

/// A part of Settings that something elsewhere in the app, such as a tip, opens directly.
enum SettingsPage: String, Identifiable {
    case devices, integrations, summaries, projects, liveActivities

    var id: String { rawValue }
}

struct SettingsView: View {
    /// Where to start, or nil for the top. Back from there is the rest of Settings.
    @Binding var opens: SettingsPage?
    @State private var page: SettingsPage?
    @AppStorage(Whimsy.key) private var whimsy = true
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var model: String?
    @State private var usage: String?
    @State private var enabledTools: Int?
    @State private var confirmDisconnect = false
    @State private var showPairing = false
    @State private var showGetMore = false
    @AppStorage("typingHaptics") private var typingHaptics = true
    @AppStorage("haptics") private var haptics = true
    @AppStorage("returnSends") private var returnSends = Device.isMac
    @AppStorage("busySendMode") private var busySendMode = BusySend.queue
    @AppStorage("appLock") private var appLock = false
    @AppStorage(ScrollMeter.key) private var scrollStats = AppIdentity.isDev
    @AppStorage("appearance") private var appearance = Appearance.system
    @AppStorage("chatTextSize") private var textSize = 17.0
    @AppStorage(FaceFrame.key) private var faceFrame = FaceFrame.none

    init(opens: Binding<SettingsPage?> = .constant(nil)) { _opens = opens }

    private var host: String { URL(string: store.serverURL)?.host() ?? (store.isDemo ? "Demo" : "Not connected") }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        HStack(spacing: 14) {
                            GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                            Text("Settings").font(.system(size: scaled(19)))
                        }

                        SettingsCard {
                            HStack(spacing: 14) {
                                InitialsBadge(name: store.userName, size: 50)
                                TextField("Your name", text: $store.userName)
                                    .font(.system(size: scaled(19)))
                            }
                            .padding(14)
                            CardDivider()
                            NavigationLink { ConnectionView() } label: {
                                SettingsRow(title: "Connection", subtitle: host)
                            }
                            CardDivider()
                            NavigationLink { DevicesView() } label: {
                                SettingsRow(title: "Devices", subtitle: "Who can send mail, use the \(Host.name) and open the terminal")
                            }
                        }

                        BridgeUpdateSection()

                        sectionTitle("Notifications and privacy").id(SettingsPage.liveActivities)
                        SettingsCard {
                            NavigationLink { NotificationSettingsView() } label: {
                                SettingsRow(title: "Notifications", subtitle: "Choose which bots can alert you")
                            }
                            LiveActivitiesRow()
                            CardDivider()
                            ToggleRow(title: Self.lockTitle, subtitle: "Also hides chats in the app switcher", isOn: $appLock)
                        }

                        SettingsCard {
                            NavigationLink { IntegrationsView() } label: {
                                SettingsRow(title: "Integrations", subtitle: "Calendar, Reminders, Health, Files, Messages, Notes, Terminal and more")
                            }
                        }

                        sectionTitle("Bots")
                        BotsSettingsCard(model: model, enabledTools: enabledTools,
                                         onModel: { Task { await loadSummary() } }, onPair: { showPairing = true })

                        sectionTitle("Cards")
                        CardsSettingsCard()

                        sectionTitle("Features")
                        FeaturesSettingsCard()

                        sectionTitle("Voice")
                        VoiceSettingsCard()

                        sectionTitle("Chat")
                        SettingsCard {
                            ToggleRow(title: "Return key sends",
                                      subtitle: Device.isMac ? "Shift-Return starts a new line. Command-Return always sends."
                                                             : "Otherwise it starts a new line", isOn: $returnSends)
                            CardDivider()
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("While a bot is working").font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                                    Text(busySendMode.detail).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                Picker("While a bot is working", selection: $busySendMode) {
                                    ForEach(BusySend.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 11)
                            CardDivider()
                            ToggleRow(title: "Haptics", subtitle: nil, isOn: $haptics)
                            if haptics {
                                CardDivider()
                                ToggleRow(title: "Typing haptics", subtitle: "A faint tap as replies appear", isOn: $typingHaptics)
                            }
                            // Not a haptic, so it stays reachable with haptics off.
                            CardDivider()
                            ToggleRow(title: "Show scrolling stats", subtitle: "Late frames and open time, at the top of each chat", isOn: $scrollStats)
                        }

                        sectionTitle("Appearance")
                        SettingsCard {
                            SegmentRow(title: "Theme") {
                                Picker("Theme", selection: $appearance) {
                                    ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
                                }
                            }
                            CardDivider()
                            SegmentRow(title: "Text size") {
                                Picker("Text size", selection: $textSize) {
                                    ForEach(TextScale.choices, id: \.size) { choice in
                                        Text(choice.name).tag(choice.size)
                                    }
                                }
                                // Everything in the app is sized from this, not only messages.
                                .onChange(of: textSize) { TextScale.shared.refresh() }
                            }
                            CardDivider()
                            SegmentRow(title: "Bot icon border") {
                                Picker("Bot icon border", selection: $faceFrame) {
                                    ForEach(FaceFrame.allCases, id: \.self) { Text($0.title).tag($0) }
                                }
                            }
                            CardDivider()
                            ToggleRow(title: "Playful touches", subtitle: "Little celebrations, and a hermit when you're caught up",
                                      isOn: $whimsy)
                        }

                        SettingsCard {
                            NavigationLink { UsageView() } label: {
                                SettingsRow(title: "Usage", value: usage)
                            }
                            CardDivider()
                            NavigationLink { AchievementsView() } label: {
                                SettingsRow(title: "Achievements", subtitle: "Badges earned from how you use your bots")
                            }
                        }

                        sectionTitle("Help")
                        SettingsCard {
                            Button { showGetMore = true } label: {
                                SettingsRow(title: "Get more from Hermit", subtitle: "What it can do for you, and what's set up")
                            }
                            CardDivider()
                            NavigationLink { FeedbackView() } label: {
                                SettingsRow(title: "Send Feedback", subtitle: "A problem, an idea or a question")
                            }
                        }

                        Button(store.isDemo ? "Leave Demo" : "Disconnect", role: .destructive) {
                            if store.isDemo {
                                store.disconnect()
                                dismiss()
                            } else {
                                confirmDisconnect = true
                            }
                        }
                            .foregroundStyle(Theme.danger)
                            .frame(maxWidth: .infinity)
                        IndependentNote()
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                }
                .task {
                    guard opens == .liveActivities else { return }
                    scroll.scrollTo(SettingsPage.liveActivities, anchor: .top)
                    opens = nil
                }
            }
            .background(Theme.surface)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $page) { page in
                switch page {
                case .devices: DevicesView()
                case .integrations: IntegrationsView()
                case .summaries: RecapSettingsView()
                case .projects: ProjectsSettingsView()
                case .liveActivities: EmptyView()
                }
            }
            .confirmationDialog("Remove all bots and keys from this \(Device.name)?", isPresented: $confirmDisconnect,
                                titleVisibility: .visible) {
                Button("Disconnect", role: .destructive) {
                    store.disconnect()
                    dismiss()
                }
            } message: {
                Text("Saved chats, pinned cards and what the widgets show are removed too.")
            }
            .sheet(isPresented: $showPairing) { PairView().environment(store) }
            .sheet(isPresented: $showGetMore) { GetMoreView().environment(store) }
        }
        .presentationCornerRadius(40)
        .onAppear {
            guard let opens, opens != .liveActivities else { return }
            page = opens
            self.opens = nil
        }
        .task { await loadSummary() }
    }

    /// Named for what this device unlocks with. A Mac or an iPad with Touch ID never shows Face ID.
    private static let lockTitle: String = {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return switch context.biometryType {
        case .faceID: "Require Face ID"
        case .touchID: "Require Touch ID"
        case .opticID: "Require Optic ID"
        default: "Require passcode"
        }
    }()

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: scaled(14)))
            .foregroundStyle(Theme.tertiary)
            .padding(.leading, 18)
            .padding(.bottom, -14)
    }

    private func loadSummary() async {
        guard let profile = store.pairedProfiles.first, let api = store.api(for: profile) else { return }
        model = try? await api.capabilities().model
        if let sets = try? await api.toolsets() { enabledTools = sets.filter(\.enabled).count }
        if let sessions = try? await api.sessions(limit: 200) {
            let cost = sessions.compactMap(\.estimatedCostUsd).reduce(0, +)
            usage = cost.formatted(.currency(code: "USD"))
        }
    }
}

/// The top of a page in Settings: the way back, and what the page is.
struct SettingsPageTitle: View {
    let title: String
    @Environment(\.dismiss) private var dismiss

    init(_ title: String) { self.title = title }

    var body: some View {
        HStack(spacing: 14) {
            GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
            Text(title).font(.system(size: scaled(19)))
        }
    }
}

struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.hairline))
    }
}

/// Hermit works with software made by others. It says plainly that it isn't theirs.
struct IndependentNote: View {
    static let text = "Hermit is an independent app. It isn't affiliated with, endorsed by or sponsored by Nous Research. Hermes Agent is a trademark of Nous Research, Inc."

    var body: some View {
        Text(Self.text)
            .font(.system(size: scaled(12)))
            .foregroundStyle(Theme.tertiary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
    }
}

struct ToggleRow: View {
    let title: String
    let subtitle: String?
    @Binding var isOn: Bool
    /// The Mac's name for a switch it holds, so the row can say when the Mac refused it or hasn't got it.
    var held: String?

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                if let subtitle {
                    Text(subtitle).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                }
                if let held { SwitchNote(name: held) }
            }
        }
        .tint(.green)
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
    }
}

/// Under a switch the Mac holds, when the Mac refused the change or hasn't got it yet.
struct SwitchNote: View {
    let name: String
    @Environment(AppStore.self) private var store

    var body: some View {
        if let note = store.switchNote(name) {
            Text(note).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
        }
    }
}

struct SegmentRow<Content: View>: View {
    let title: String
    @ViewBuilder let picker: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
            picker.pickerStyle(.segmented)
                .frame(height: scaledHeight(32))
                .id(TextScale.shared.factor)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }
}

struct CardDivider: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 18)
    }
}

struct SettingsRow: View {
    let title: String
    var subtitle: String?
    var value: String?
    var showsChevron = true

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                if let subtitle {
                    Text(subtitle).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).lineLimit(2)
                }
            }
            Spacer()
            if let value {
                Text(value).font(.system(size: scaled(17))).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            if showsChevron { RowChevron() }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

/// Cost and token totals from each paired profile's API sessions.
struct UsageView: View {
    @Environment(AppStore.self) private var store
    @State private var rows: [(profile: String, cost: Double, tokens: Int)] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle("Usage")
                SettingsCard {
                    ForEach(rows, id: \.profile) { row in
                        SettingsRow(title: store.displayName(handle: row.profile),
                                    subtitle: "\(row.tokens.formatted()) tokens",
                                    value: row.cost.formatted(.currency(code: "USD")), showsChevron: false)
                    }
                }
                Text("Covers the latest 200 app conversations per profile.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            var result: [(profile: String, cost: Double, tokens: Int)] = []
            for profile in store.pairedProfiles {
                guard let sessions = try? await store.api(for: profile)?.sessions(limit: 200) else { continue }
                let tokens = sessions.reduce(0) { $0 + ($1.inputTokens ?? 0) + ($1.outputTokens ?? 0) }
                result.append((profile, sessions.compactMap(\.estimatedCostUsd).reduce(0, +), tokens))
            }
            rows = result
        }
    }
}

/// Shows what's actually working, so a silent fallback can't hide.
struct ConnectionView: View {
    @Environment(AppStore.self) private var store
    @State private var api = "Checking"
    @State private var live = "Checking"
    @State private var push = "Checking"
    @State private var hermesVersion = "Checking"
    @State private var hermesProblem: String?

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle("Connection")
                SettingsCard {
                    SettingsRow(title: "Server", subtitle: store.isDemo ? "Demo" : store.serverURL, showsChevron: false)
                    if URL(string: store.serverURL)?.scheme == "http" {
                        Text("HTTP · Your private network provides encryption. Disconnect and reconnect to change the server address.")
                            .font(.system(size: scaled(13)))
                            .foregroundStyle(Theme.secondary)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }
                    CardDivider()
                    NavigationLink { ProxySettingsView() } label: {
                        SettingsRow(title: "Proxy Sign-In", subtitle: ProxyAuth.shared.signedInHost.map { "Signed in to \($0)" }
                                    ?? (ProxyAuth.shared.hasHeaders ? "Extra headers on" : "For a server behind a sign-in proxy"))
                    }
                    .buttonStyle(.plain)
                    CardDivider()
                    SettingsRow(title: "Hermes", value: api, showsChevron: false)
                    CardDivider()
                    SettingsRow(title: "Live updates", value: live, showsChevron: false)
                    CardDivider()
                    SettingsRow(title: "Push", value: push, showsChevron: false)
                    CardDivider()
                    SettingsRow(title: "Hermes version", value: hermesVersion, showsChevron: false)
                    CardDivider()
                    SettingsRow(title: "App version", value: version, showsChevron: false)
                }
                if let hermesProblem {
                    Text(hermesProblem).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                }
                IndependentNote()
            }
            .padding(16)
        }
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard let profile = store.pairedProfiles.first, let client = store.api(for: profile) else {
                api = "Not paired"; live = "Off"; push = "Off"
                hermesVersion = "Not paired"
                return
            }
            api = (try? await client.health()) != nil ? "Connected" : "Unreachable"
            if let status = try? await client.bridgeStatus() {
                live = "On"
                push = status.push ? "Ready" : "Needs Apple key"
                hermesVersion = status.hermes?.version ?? "Unknown"
                hermesProblem = status.hermes?.compatible == false ? status.hermes?.problem : nil
            } else {
                live = "Off"
                push = "Off"
                hermesVersion = "Unknown"
            }
        }
    }
}

struct IntegrationsView: View {
    @AppStorage(Integrations.calendar) private var calendar = true
    @AppStorage(Integrations.reminders) private var reminders = true
    @AppStorage(Integrations.health) private var health = false
    @AppStorage(Integrations.places) private var places = false
    @AppStorage(Integrations.messagesCompose) private var messagesCompose = true
    @AppStorage(Integrations.messagesRead) private var messagesRead = false
    @AppStorage(Integrations.notes) private var notes = false
    @AppStorage(Integrations.terminal) private var terminal = false
    @AppStorage(Integrations.botBrowser) private var botBrowser = false
    @AppStorage(Integrations.macScreen) private var macScreen = false
    @AppStorage(Integrations.androidPhone) private var androidPhone = false
    @AppStorage(Integrations.browserLogins) private var browserLogins = true
    @AppStorage(BrowserPiP.autoKey) private var browserTile = true
    @AppStorage(BrowserPiP.outsideKey) private var browserOutside = true
    @AppStorage(BrowserPiP.shareKey) private var browserShare = true
    @AppStorage(TerminalStore.faceIDKey) private var terminalFaceID = false
    @AppStorage(Integrations.files) private var files = true
    @AppStorage(Integrations.invites) private var invites = true
    @Environment(AppStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle("Integrations")
                title("On this \(Device.name)")
                SettingsCard { deviceRows }
                title("On your \(Host.name)")
                SettingsCard { hostRows }
                if Host.isMac {
                    Text("Read messages and Notes are enforced on the \(Host.name): a bot asking for them is stopped while they're off. They need Hermit's Messages and Notes tools set up on the \(Host.name), and Messages also needs Full Disk Access there.")
                        .font(.system(size: scaled(13)))
                        .foregroundStyle(Theme.secondary)
                }
            }
            .padding(20)
        }
        .background(Theme.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: messagesRead) { store.syncIntegrations(changed: ["messagesRead"]) }
        .onChange(of: notes) { store.syncIntegrations(changed: ["notes"]) }
        .onChange(of: terminal) { store.syncIntegrations(changed: ["terminal"]) }
        .onChange(of: botBrowser) { store.syncIntegrations(changed: ["botBrowser"]) }
        .onChange(of: macScreen) { store.syncIntegrations(changed: ["macScreen"]) }
        .onChange(of: browserLogins) { store.syncIntegrations(changed: ["browserLogins"]) }
        .onChange(of: files) { AutoLinks.refresh() }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary).padding(.leading, 18).padding(.bottom, -10)
    }

    /// Apple's apps and sensors on this device.
    @ViewBuilder private var deviceRows: some View {
        ToggleRow(title: "Calendar", subtitle: "Add events from cards, and check them for clashes", isOn: $calendar)
            // Tidings may hold this device's events or reminders on the Mac, and takes them back now.
            .onChange(of: calendar) { Task { await store.sendTidingsContext(now: true) } }
            .onChange(of: reminders) { Task { await store.sendTidingsContext(now: true) } }
        if calendar {
            CardDivider()
            NavigationLink { AppleSettingsView(kind: .event) } label: {
                SettingsRow(title: "Calendars", subtitle: "Default calendar and which ones to check")
            }
            .buttonStyle(.plain)
            CardDivider()
            ToggleRow(title: "Meeting invitations", subtitle: "Send invites from a card, through Google Calendar on your \(Host.name)",
                      isOn: $invites)
        }
        CardDivider()
        ToggleRow(title: "Reminders", subtitle: "Add reminders from cards and tick them off", isOn: $reminders)
        if reminders {
            CardDivider()
            NavigationLink { AppleSettingsView(kind: .reminder) } label: {
                SettingsRow(title: "Reminders lists", subtitle: "Default list for new reminders")
            }
            .buttonStyle(.plain)
        }
        if HealthSummary.isAvailable {
            CardDivider()
            ToggleRow(title: "Health", subtitle: "A daily summary from Apple Health, for Watching: sleep, steps, workouts, heart rate and more",
                      isOn: $health)
                .onChange(of: health) { _, isOn in
                    Task {
                        if isOn { _ = await HealthSummary.shared.requestAccess() }
                        await store.startDeviceSources()
                        await store.sendDeviceData(now: true)
                    }
                }
        }
        if Places.isAvailable {
            CardDivider()
            ToggleRow(title: "Places", subtitle: "Notice arriving at and leaving places you save, for Watching. Never a trail of where you go.",
                      isOn: $places)
                .onChange(of: places) { _, isOn in
                    Task {
                        if isOn { Places.shared.requestAccess() }
                        await store.startDeviceSources()
                        await store.sendDeviceData(now: true)
                    }
                }
            if places {
                CardDivider()
                NavigationLink { PlacesView() } label: {
                    SettingsRow(title: "Saved places", subtitle: Places.shared.saved.isEmpty ? "None yet"
                                : ListFormatter.localizedString(byJoining: Places.shared.saved.map(\.name)))
                }
                .buttonStyle(.plain)
            }
        }
        CardDivider()
        ToggleRow(title: "Write messages", subtitle: "Bots draft texts, and you send them from Messages", isOn: $messagesCompose)
    }

    /// What bots may reach on the computer Hermes runs on.
    @ViewBuilder private var hostRows: some View {
        ToggleRow(title: "Files", subtitle: "Open documents a bot mentions, from its folder on the \(Host.name)", isOn: $files)
        // Messages and Notes are Apple's, so a Linux server has neither to offer.
        if Host.isMac {
            CardDivider()
            ToggleRow(title: "Read messages", subtitle: "Bots can read and send your texts on the \(Host.name)", isOn: $messagesRead, held: "messagesRead")
            CardDivider()
            ToggleRow(title: "Notes", subtitle: "Bots can read and write your notes on the \(Host.name)", isOn: $notes, held: "notes")
        }
        if store.hasDeviceKey {
            CardDivider()
            ToggleRow(title: "Terminal", subtitle: "Open a shell, or connect to servers over SSH and Mosh, through your \(Host.name)",
                      isOn: $terminal, held: "terminal")
            if terminal {
                CardDivider()
                ToggleRow(title: "Ask for Face ID", subtitle: "Before the terminal opens, each time Hermit comes back to the front",
                          isOn: $terminalFaceID)
            }
        }
        CardDivider()
        NavigationLink { ComputerSettingsView() } label: {
            SettingsRow(title: "Remote desktop", subtitle: "Adds a computer button to the app")
        }
        .buttonStyle(.plain)
        if Integrations.offersScreen {
            CardDivider()
            ToggleRow(title: "Computer screen", subtitle: "Preview: watch and use the \(Host.name)'s own screen from here",
                      isOn: $macScreen, held: "macScreen")
            if macScreen {
                CardDivider()
                NavigationLink { MacScreenSettingsView() } label: {
                    SettingsRow(title: "Screen permissions", subtitle: "What the \(Host.name) still has to allow, and when the picture shows")
                }
                .buttonStyle(.plain)
            }
        }
        if Integrations.offersAndroid(hasDeviceKey: store.hasDeviceKey) {
            CardDivider()
            NavigationLink { AndroidSettingsView() } label: {
                SettingsRow(title: "Android phone", subtitle: "Beta: a phone on the \(Host.name) that your bots can use apps on",
                            value: androidPhone ? "On" : nil)
            }
            .buttonStyle(.plain)
        }
        do {
            CardDivider()
            ToggleRow(title: "Bot browser", subtitle: "Preview: one browser your bots share, in the \(Host.name)'s sandbox, that you can step into",
                      isOn: $botBrowser, held: "botBrowser")
            if botBrowser {
                CardDivider()
                NavigationLink { BotBrowserView() } label: {
                    SettingsRow(title: "Open the bot browser", subtitle: "Watch and use its tabs")
                }
                .buttonStyle(.plain)
                CardDivider()
                ToggleRow(title: "Show a bot's page as it browses", subtitle: "A small live picture in a corner of the chat",
                          isOn: $browserTile)
                CardDivider()
                ToggleRow(title: "Tell a bot which page you have up", subtitle: "A message sent with the small picture up names its page",
                          isOn: $browserShare)
                CardDivider()
                ToggleRow(title: "Saved logins", subtitle: "Sign in there from the password manager Hermes uses, picked by name",
                          isOn: $browserLogins, held: "browserLogins")
                if browserLogins {
                    CardDivider()
                    NavigationLink { VaultStatusView() } label: {
                        SettingsRow(title: "Password manager", subtitle: "Which bots have one, and what each can see")
                    }
                    .buttonStyle(.plain)
                }
                if BrowserVideo.supported {
                    CardDivider()
                    ToggleRow(title: "Keep the picture up outside Hermit", subtitle: "Picture in picture, over your other apps",
                              isOn: $browserOutside)
                }
            }
        }
    }
}

struct NotificationSettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var refresh = 0
    @State private var jobs: [String: [Job]] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle("Notifications")
                if IncomingCalls.isSupported { CallsSettingsSection(ringing: store.routinesThatRing(jobs)) }
                heading("Bots")
                SettingsCard {
                    ForEach(store.pairedProfiles, id: \.self) { profile in
                        ToggleRow(title: store.bots.first { $0.profile == profile }?.name ?? profile, subtitle: nil,
                                  isOn: Binding(get: { _ = refresh; return !store.isMuted(profile) },
                                                set: { store.setMuted(!$0, profile: profile); refresh += 1 }))
                        if profile != store.pairedProfiles.last { CardDivider() }
                    }
                }
                RoutineAlertsSection(jobs: $jobs, refresh: $refresh)
                Button(Device.isMac ? "Open System Settings" : "Open \(Device.name) Settings") {
                    // Opened directly: the app's filter for links a bot wrote lets only web, mail and phone links out.
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .font(.system(size: scaled(13), weight: .semibold))
            }
            .padding(16)
        }
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            for profile in store.pairedProfiles {
                guard let found = try? await store.api(for: profile)?.jobs() else { continue }
                jobs[profile] = found.sorted { ($0.name ?? "") < ($1.name ?? "") }
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }
}

/// Opens a VNC link in whichever viewer the person has installed.
struct ComputerSettingsView: View {
    @AppStorage("vncURL") private var address = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle("Remote desktop")
                SettingsCard {
                    TextField("your-mac:5900", text: $address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(size: scaled(17)))
                        .padding(18)
                }
                Text("Use a Tailscale name to reach it from anywhere. You'll need a VNC viewer on this \(Device.name), such as Screens or RealVNC, and Screen Sharing turned on for the computer.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
    }
}

enum Computer {
    static func url(from address: String) -> URL? {
        let clean = address.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return nil }
        return URL(string: clean.contains("://") ? clean : "vnc://\(clean)")
    }
}

struct ComputerButton: View {
    @AppStorage("vncURL") private var address = ""
    @State private var failed = false

    var body: some View {
        if let url = Computer.url(from: address) {
            GlassCircleButton(systemName: "desktopcomputer", label: "Open computer") {
                Haptics.tap()
                // The owner's own address, opened directly. The app's filter for links a bot wrote would drop it.
                UIApplication.shared.open(url) { accepted in failed = !accepted }
            }
            .alert("No VNC viewer found", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Install a VNC viewer such as Screens or RealVNC, then try again.")
            }
        }
    }
}

struct ComputerMenuItem: View {
    @AppStorage("vncURL") private var address = ""

    var body: some View {
        if let url = Computer.url(from: address) {
            Button("Open Computer", systemImage: "desktopcomputer") { UIApplication.shared.open(url) }
        }
    }
}

/// Chooses what pays for voice calls. Credentials stay on the Mac.
struct VoiceSettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage("voiceBilling") private var billing = VoiceCatalog.defaultBilling
    @AppStorage("typingSound") private var typingSound = true
    @AppStorage(MacCallModel.key) private var macModel = ""
    @AppStorage(BusySend.voiceKey) private var busyMode = BusySend.steer
    @State private var status: VoiceStatus?
    @State private var key = ""
    @State private var saving = false
    @State private var errorText: String?

    private var api: HermesAPI? { store.pairedProfiles.first.flatMap { store.api(for: $0) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle("Voice service")
                SettingsCard {
                    option(.api, problem: status?.api.available == false ? (status?.api.reason ?? "Not set up yet") : nil)
                    if VoiceCatalog.offersSubscription(available: status?.subscription.available, selected: billing) {
                        CardDivider()
                        option(.subscription, problem: status?.subscription.available == false
                               ? (status?.subscription.reason ?? "Not set up yet") : nil)
                    }
                    CardDivider()
                    option(.mac, problem: macProblem, locked: macProblem != nil && status != nil)
                    CardDivider()
                    option(.apple, problem: AppleCallSupport.problem, locked: AppleCallSupport.problem != nil)
                }
                if billing == "api" { keyCard }
                if billing == "mac", let mac = status?.mac, mac.hears != nil || mac.speaks != nil { speechCard(mac) }
                if billing == "mac", let mac = status?.mac, !mac.models.isEmpty { modelCard(mac) }
                SettingsCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("If you ask while a bot is working").font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                            Text(busyMode.voiceDetail).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Picker("If you ask while a bot is working", selection: $busyMode) {
                            ForEach(BusySend.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                }
                SettingsCard {
                    if VoiceCatalog.picksVoices(billing) {
                        NavigationLink { VoicePickerView(bot: nil) } label: {
                            SettingsRow(title: "Default voice", value: VoiceCatalog.defaultVoice(for: billing).capitalized)
                        }
                        .buttonStyle(.plain)
                    } else {
                        SettingsRow(title: "Voice", value: VoiceCatalog.fixedVoice(for: billing), showsChevron: false)
                    }
                }
                SettingsCard {
                    ToggleRow(title: "Typing sound", subtitle: "Quiet keystrokes while a bot works during a call", isOn: $typingSound)
                }
                if let errorText { Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger) }
                Text(footnote)
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    /// Why calls on the Mac can't be used, once the Mac has said. A bridge too old to know them says nothing.
    private var macProblem: String? {
        guard let status else { return nil }
        guard let mac = status.mac else { return "Update the Hermit plugin on your \(Host.name) first" }
        return mac.available ? nil : (mac.reason ?? "Not set up yet")
    }

    private var footnote: String {
        let switching = "The app won't switch services on its own. If the one you chose is unavailable, the call won't start."
        guard !VoiceCatalog.picksVoices(billing) else { return switching }
        return "Tap the call bar while the bot is talking to stop it and speak. " + switching
    }

    /// `locked` keeps a service that can't run here from being picked. One already picked stays listed with why.
    private func option(_ service: CallService, problem: String?, locked: Bool = false) -> some View {
        Button {
            Haptics.step()
            billing = service.rawValue
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(service.title).font(.system(size: scaled(18)))
                        .foregroundStyle(locked && billing != service.rawValue ? Theme.secondary : Theme.primary)
                    Text(problem ?? service.detail)
                        .font(.system(size: scaled(14)))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                if billing == service.rawValue {
                    Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked && billing != service.rawValue)
    }

    /// What the Mac hears and speaks with on a call. These are Hermes's own settings, shown and not changed
    /// here, so a call always uses the voice the owner set up for Hermes.
    private func speechCard(_ mac: VoiceStatus.MacCalls) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Speech").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
            SettingsCard {
                SettingsRow(title: "Hears with", subtitle: mac.hears?.summary ?? "Hermes's own choice", showsChevron: false)
                CardDivider()
                SettingsRow(title: "Speaks with", subtitle: mac.speaks?.summary ?? "Hermes's own choice", showsChevron: false)
            }
            Text("Hermes's speech-to-text and voice, as set up on your \(Host.name). Change them in Hermes.")
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 4)
        }
    }

    /// The model a call on the Mac talks with. Hermes's own providers, with ones on the Mac or its network first.
    private func modelCard(_ mac: VoiceStatus.MacCalls) -> some View {
        let chosen = mac.models.contains { $0.id == macModel } ? macModel : (mac.model ?? "")
        return VStack(alignment: .leading, spacing: 8) {
            Text("Conversation model").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
            SettingsCard {
                ForEach(mac.models) { model in
                    Button {
                        Haptics.step()
                        macModel = model.id
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(model.name).font(.system(size: scaled(17)))
                                Text(model.local ? "\(model.provider), on your \(Host.name) or network"
                                     : model.default == true ? "\(model.provider), online. Hermes's default" : "\(model.provider), online")
                                    .font(.system(size: scaled(13)))
                                    .foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            if chosen == model.id {
                                Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold))
                            }
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if model != mac.models.last { CardDivider() }
                }
            }
            Text("Not the voice. This model sits between hearing and speaking: it talks with you and hands the real work to the bot. One on your \(Host.name) answers quickest and keeps the whole call there. An online one adds about a second to each reply.")
                .font(.system(size: scaled(13)))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 4)
        }
    }

    private var keyCard: some View {
        SettingsCard {
            SecureField(status?.api.available == true ? "Key saved on your \(Host.name)" : "Paste your OpenAI API key", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: scaled(17)))
                .padding(18)
            CardDivider()
            HStack {
                if status?.api.available == true {
                    Button("Remove key") { save("") }.foregroundStyle(Theme.danger)
                }
                Spacer()
                Button(saving ? "Saving" : "Save") { save(key) }
                    .disabled(key.isEmpty || saving)
            }
            .buttonStyle(.plain)
            .font(.system(size: scaled(16), weight: .medium))
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
        }
    }

    private func load() async {
        do {
            status = try await api?.voiceStatus()
        } catch {
            errorText = AppStore.friendly(error)
        }
    }

    private func save(_ value: String) {
        saving = true
        errorText = nil
        Task {
            defer { saving = false }
            do {
                try await api?.saveVoiceKey(value)
                key = ""
                await load()
                Haptics.success()
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}

/// Picks the default call voice, or one bot's override when `bot` is set.
struct VoicePickerView: View {
    let bot: Bot?
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("voiceBilling") private var billing = VoiceCatalog.defaultBilling
    @State private var refresh = 0

    private var current: Bot? { bot.flatMap { bot in store.bots.first { $0.id == bot.id } } }
    private var override: String? { current?.voices?[billing] }
    private var selected: String? {
        _ = refresh
        return bot == nil ? VoiceCatalog.defaultVoice(for: billing) : override
    }

    private func choose(_ voice: String?) {
        Haptics.step()
        if var updated = current {
            var voices = updated.voices ?? [:]
            voices[billing] = voice
            updated.voices = voices
            store.upsert(updated)
            store.chat(for: updated).applyBot(updated)
        } else if let voice {
            UserDefaults.standard.set(voice, forKey: "defaultVoice.\(billing)")
        }
        refresh += 1
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text(bot == nil ? "Default Voice" : "Call Voice").font(.system(size: scaled(19)))
                }
                SettingsCard {
                    if bot != nil {
                        row("Use default", detail: VoiceCatalog.defaultVoice(for: billing).capitalized, isSelected: selected == nil) {
                            choose(nil)
                        }
                        CardDivider()
                    }
                    let voices = VoiceCatalog.voices(for: billing)
                    ForEach(voices, id: \.self) { voice in
                        row(voice.capitalized, detail: nil, isSelected: selected == voice) { choose(voice) }
                        if voice != voices.last { CardDivider() }
                    }
                }
                Text(billing == "api" ? "Voices for your OpenAI API key." : "Voices for your Codex subscription.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func row(_ title: String, detail: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(.system(size: scaled(18)))
                if let detail { Text(detail).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary) }
                Spacer()
                if isSelected { Image(systemName: "checkmark").font(.system(size: scaled(15), weight: .semibold)) }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The plugin and bridge on the Mac. Hidden on a bridge too old to report its version.
private struct BridgeUpdateSection: View {
    @Environment(AppStore.self) private var store
    @AppStorage(Integrations.autoUpdate) private var auto = false
    @State private var status: HermesAPI.BridgeUpdate?
    @State private var confirming = false
    @State private var started = false
    @State private var errorText: String?

    private var api: HermesAPI? { store.pairedProfiles.first.flatMap { store.api(for: $0) } }

    private var detail: String {
        if let errorText { return errorText }
        if started { return "Updating. Bots will be back in about a minute." }
        guard let status else { return "" }
        let latest = status.latest ?? ""
        if status.available, status.canUpdate {
            if auto, status.failed == true { return "Version \(latest) didn't install by itself. Tap Update to try again." }
            if auto { return "Version \(latest) installs when your bots are quiet" }
            return HomeNotices.needsPluginUpdate(status) ? "This version of Hermit needs \(latest)" : "Version \(latest) is available"
        }
        if status.available { return "Version \(status.latest ?? "") is available. Update it on the \(Host.name)." }
        return "Up to date"
    }

    var body: some View {
        if let status {
            SettingsCard {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hermit plugin \(status.installed ?? "")").font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                        Text(detail).font(.system(size: scaled(14))).foregroundStyle(errorText == nil ? Theme.secondary : Theme.danger)
                    }
                    Spacer()
                    if status.available, status.canUpdate, !started {
                        Button("Update") { confirming = true }.font(.system(size: scaled(16), weight: .semibold))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                if status.canUpdate, status.auto != nil {
                    CardDivider()
                    ToggleRow(title: "Update automatically",
                              subtitle: "When no bot is working and you aren't using Hermit. Bots are away for about a minute.",
                              isOn: $auto, held: "autoUpdate")
                }
            }
            .onChange(of: auto) { store.syncIntegrations(changed: ["autoUpdate"]) }
            .confirmationDialog("Update and restart?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Update and Restart") { install() }
            } message: {
                Text("Every gateway and dashboard on your \(Host.name) will restart. Any reply in progress will stop.")
            }
        } else {
            Color.clear.frame(height: 0).task {
                await store.refreshPluginUpdate(now: true)
                if let known = store.pluginUpdate { status = known } else { status = try? await api?.bridgeUpdate() }
            }
        }
    }

    private func install() {
        Task {
            do {
                // Through the store, so the inbox's own notice says it's updating too.
                try await store.installPluginUpdate()
                errorText = nil
                started = true
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }
}
