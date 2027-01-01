import SwiftUI

/// Everything Hermit can do, under the four parts of its loop. Each row says whether it's on, ready to try, or
/// needs something on the computer first, and one tap tries it or opens where it's set up. From Settings, and
/// offered on Home after the first few minutes.
struct GetMoreView: View {
    /// Settings, scrolled to where something is switched on. This closes first.
    let openSettings: (SettingsPage) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Integrations.botBrowser) private var botBrowser = false
    @AppStorage(Integrations.macScreen) private var macScreen = false
    @AppStorage(Integrations.androidPhone) private var androidPhone = false
    @AppStorage(Integrations.subjects) private var projects = false
    @State private var designs = 0
    @State private var hasBrief = false
    @State private var hasGuide = false
    @State private var watches = false
    /// This device may use the computer. Nil until it's known, or from an older bridge.
    @State private var computerAllowed: Bool?
    @State private var showNewDesign = false

    enum Status: Equatable {
        case on, ready, needsComputer

        /// For a feature that has a switch and also needs Computer on for this device.
        static func of(on: Bool, allowed: Bool?) -> Status {
            if allowed == false { return .needsComputer }
            return on ? .on : .ready
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        GlassCircleButton(systemName: "xmark", label: "Close") { dismiss() }
                        Text("Get more from Hermit").font(.system(size: scaled(28), weight: .bold)).padding(.top, 8)
                        Text(LoopStage.promise).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    SettingsCard {
                        ask("Set up my workspace", "Look over my Hermit workspace and suggest what to set up or fix. Change nothing until I choose.",
                            symbol: "checklist", bot: store.bots.first { $0.profile == "default" && $0.usesBotChat })
                    }
                    .buttonStyle(.plain)
                    section(.information) {
                        button("Design a card", "Pick something you check often. A bot lays it out with your real data, and uses it from then on.",
                               symbol: "paintbrush.fill", status: designs > 0 ? .on : .ready) { showNewDesign = true }
                        CardDivider()
                        ask("Try one now", "Show me today's meetings and what's due as a card.", symbol: "rectangle.on.rectangle")
                    }
                    section(.decisions) {
                        button("Waiting on You", "Every question and draft from every bot. Answer here, or put one off until its day.",
                               symbol: "tray.full.fill", status: nil) {
                            store.pendingScreen = "waiting"
                            dismiss()
                        }
                        CardDivider()
                        button("Projects", "One page for each thing you're working on, with what to do next.",
                               symbol: "circle.hexagongrid.fill", status: projects ? .on : .ready) {
                            dismiss()
                            openSettings(.projects)
                        }
                    }
                    section(.actions) {
                        link("Connect your apps", "Sign in to Notion, Linear and others, so a tap finishes the job where it lives.",
                             symbol: "point.3.connected.trianglepath.dotted", status: nil) { ConnectorsView() }
                        CardDivider()
                        ask("Have it draft for you", "When someone asks to meet, find a time that works and draft the reply. Send nothing until I approve it.",
                            symbol: "envelope.fill")
                        CardDivider()
                        link("Bot browser", "Watch a bot use a website, and step in for a sign-in.",
                             symbol: "globe", status: .of(on: botBrowser, allowed: computerAllowed)) { IntegrationsView() }
                        if Integrations.offersScreen {
                            CardDivider()
                            link("Your \(Host.name)'s screen", "See and use the computer Hermes runs on.",
                                 symbol: "display", status: .of(on: macScreen, allowed: computerAllowed)) { IntegrationsView() }
                        }
                        if Integrations.offersAndroid(hasDeviceKey: store.hasDeviceKey, isOn: androidPhone) {
                            CardDivider()
                            link("Android phone", "Beta. Let a bot use apps that have no good website, on a phone that runs on your \(Host.name).",
                                 symbol: "candybarphone", status: .of(on: androidPhone, allowed: computerAllowed)) { AndroidSettingsView() }
                        }
                    }
                    section(.insights) {
                        link("What to look out for", "Your own words. Everything your bots notice starts here.",
                             symbol: "eye.fill", status: hasGuide ? .on : .ready) { WatchGuideView() }
                        CardDivider()
                        link("Morning brief", "Your day, and what's waiting on you, at the time you choose.",
                             symbol: "sun.max.fill", status: hasBrief ? .on : .ready) { MorningBriefView() }
                        CardDivider()
                        link("What's watched", "The calendars, mail and apps Hermit may look at by itself.",
                             symbol: "antenna.radiowaves.left.and.right", status: .of(on: watches, allowed: computerAllowed)) { WatchingView() }
                        CardDivider()
                        ask("Keep watch on a page", "Check this page every 15 minutes and tell me only when it changes: ", symbol: "clock.arrow.circlepath")
                    }
                    if computerAllowed == false, !store.isDemo { AllowComputerNote() }
                    if !Device.isMac {
                        Text("Hermit also has widgets for your Home Screen and Lock Screen. Touch and hold the Home Screen, then choose Edit and Add Widget.")
                            .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .foregroundStyle(Theme.primary)
            .background(Theme.surface)
            .toolbar(.hidden, for: .navigationBar)
            // Again on coming back from a page where something was switched on.
            .onAppear { Task { await load() } }
        }
        .presentationCornerRadius(40)
        .sheet(isPresented: $showNewDesign) { NewCardDesignView().environment(store) }
        // The design's request is in a bot's chat, so this gets out of the way.
        .onChange(of: store.pendingOpen) { _, opening in if opening != nil { dismiss() } }
    }

    private func load() async {
        guard let api = store.bridgeAPI else { return }
        async let kinds = try? api.cardDesigns()
        async let guide = try? api.watchGuide()
        async let watching = try? api.watching()
        async let devices = try? api.devices()
        async let brief = MorningBrief.existing(in: store)
        if let kinds = await kinds { designs = kinds.count }
        if let guide = await guide { hasGuide = !guide.owner.isEmpty || !guide.active.isEmpty }
        if let watching = await watching {
            watches = watching.sources.contains(where: \.on) || watching.bots.contains { $0.connectors.contains(where: \.on) }
        }
        computerAllowed = await devices?.computerApproving
        hasBrief = await brief != nil
    }

    // MARK: Rows

    private func section<Rows: View>(_ stage: LoopStage, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(stage.id).font(.system(size: scaled(20), weight: .semibold)).accessibilityAddTraits(.isHeader)
                Text(stage.text).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            SettingsCard { rows() }
        }
        .buttonStyle(.plain)
    }

    private func button(_ title: String, _ text: String, symbol: String, status: Status?, action: @escaping () -> Void) -> some View {
        Button(action: action) { row(title, text, symbol: symbol, status: status) }
    }

    private func link<Page: View>(_ title: String, _ text: String, symbol: String, status: Status?, @ViewBuilder page: () -> Page) -> some View {
        NavigationLink { page().environment(store) } label: { row(title, text, symbol: symbol, status: status) }
    }

    /// Words left in a bot's composer to change or send. Nothing goes until you send it.
    private func ask(_ title: String, _ words: String, symbol: String, bot chosen: Bot? = nil) -> some View {
        Button {
            guard let bot = chosen ?? store.sortedBots.first(where: \.usesBotChat) else { return }
            store.pendingDraft = PendingAsk(profile: bot.profile, text: words)
            store.openChat(bot)
            dismiss()
        } label: {
            row(title, "“\(words.trimmingCharacters(in: CharacterSet(charactersIn: ": ")))”", symbol: symbol, status: nil)
        }
        .accessibilityHint("Puts this in a chat for you to send")
    }

    private func row(_ title: String, _ text: String, symbol: String, status: Status?) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: scaled(17), weight: .medium))
                .frame(width: 26)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: scaled(17), weight: .medium))
                Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let status { label(status).padding(.top, 2) }
            }
            Spacer(minLength: 4)
            RowChevron().padding(.top, 5)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func label(_ status: Status) -> some View {
        switch status {
        case .on: Label("On", systemImage: "checkmark").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(.green)
        case .ready: Text("Ready to try").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Color.accentColor)
        case .needsComputer: Text("Needs a step on your \(Host.name)").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(.orange)
        }
    }
}

/// The one thing only the computer can say yes to, with the command ready to send there.
struct AllowComputerNote: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Allow this \(Device.name) once").font(.system(size: scaled(16), weight: .semibold))
            Text("Watching your calendar and mail, the bot browser and the screen need a yes from your \(Host.name). Run this there, in a terminal, and choose this \(Device.name).")
                .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            CommandBox(command: DeviceKeys.computerSetupCommand)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

/// A command meant for the computer, with a way to get it there from here.
struct CommandBox: View {
    let command: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(command)
                .font(.system(size: scaled(13), design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                if !Device.isMac {
                    ShareLink(item: command) { Label("Send to your computer", systemImage: "square.and.arrow.up") }
                }
                Button {
                    UIPasteboard.general.string = command
                    Haptics.step()
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: scaled(14), weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .frame(minHeight: 28)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.codeFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
