import SwiftUI

/// Settings → Features → Watching: one switch for each thing Hermit may keep an eye on without being asked.
/// Tidings reads Calendar and Reminders through the same switches, so the two screens always agree.
struct WatchingView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var watching: Watching?
    @State private var saving = false
    @State private var errorText: String?

    private var api: HermesAPI? { store.bridgeAPI }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Watching").font(.system(size: scaled(19)))
                    if saving { ProgressView() }
                }
                note("What Hermit may keep an eye on without being asked, to tell you about something before you ask. All of it is off until you turn it on, and your \(Host.name) refuses to read anything that's off.")
                SettingsCard {
                    NavigationLink { WatchGuideView() } label: {
                        SettingsRow(title: "Watch guide", subtitle: "What to look out for, in your words")
                    }
                    .buttonStyle(.plain)
                }
                if !store.hasDeviceKey {
                    note("Turning something on needs this device paired with its own key. Pair again from Settings to get one.")
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                    if watching == nil {
                        Button("Try again") {
                            self.errorText = nil
                            Task { await load() }
                        }
                        .font(.system(size: scaled(15), weight: .semibold))
                        .padding(.horizontal, 4)
                    }
                }
                if let watching {
                    sources(watching, where: "phone", heading: "From this \(Device.name)")
                    readers(watching)
                    sources(watching, where: "mac", heading: "On your \(Host.name)")
                    connectors(watching)
                } else if errorText == nil {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
    }

    @ViewBuilder private func sources(_ watching: Watching, where place: String, heading: String) -> some View {
        // Messages and Notes are Apple's, so a Linux server has neither to offer.
        let shown = watching.sources.filter { $0.where == place && (Host.isMac || !["messages", "notes"].contains($0.id))
            && (Self.readsHere($0.id) || $0.on) }
        if !shown.isEmpty {
            title(heading)
            SettingsCard {
                ForEach(shown) { source in
                    ToggleRow(title: source.title, subtitle: source.detail + ". " + Watching.usage(source.uses) + ".",
                              isOn: sourceBinding(source))
                    if source.id != shown.last?.id { CardDivider() }
                }
            }
        }
    }

    @ViewBuilder private func connectors(_ watching: Watching) -> some View {
        title("Connectors")
        if watching.bots.isEmpty {
            note("None of your bots has a connector yet. Add one from a bot's profile, under Connectors.")
        } else {
            note("Each one is watched by the bot it belongs to, so its sign-in stays with that bot. \(Watching.usage([])).")
            ForEach(watching.bots) { bot in
                // The app's own name for the bot, as the inbox shows it; the Mac's is often only the profile.
                title(store.displayName(handle: bot.bot))
                SettingsCard {
                    if !bot.available {
                        Text("\(store.displayName(handle: bot.bot)) didn't answer, so its connectors couldn't be listed.")
                            .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                            .padding(.horizontal, 18).padding(.vertical, 11)
                    }
                    ForEach(bot.connectors) { connector in
                        ToggleRow(title: connector.name, subtitle: connector.ready ? nil : "Needs signing in again",
                                  isOn: connectorBinding(bot.bot, connector.name))
                        if connector.id != bot.connectors.last?.id { CardDivider() }
                    }
                }
            }
        }
    }

    /// Health and Places are read on a device that has them. Another device still shows them while they're on,
    /// so they can be turned off from there.
    static func readsHere(_ source: String) -> Bool {
        switch source {
        case "health": HealthSummary.isAvailable
        case "location": Places.isAvailable
        default: true
        }
    }

    /// The bots the owner lets read Health or Places for themselves, under those sources.
    @ViewBuilder private func readers(_ watching: Watching) -> some View {
        let profiles = Array(Set(store.bots.map(\.profile))).sorted { store.displayName(handle: $0) < store.displayName(handle: $1) }
        ForEach(watching.sources.filter { $0.readers != nil && $0.on }) { source in
            title("Bots that may read \(source.title)")
            SettingsCard {
                ForEach(profiles, id: \.self) { profile in
                    ToggleRow(title: store.displayName(handle: profile), subtitle: nil, isOn: readerBinding(source.id, profile))
                    if profile != profiles.last { CardDivider() }
                }
            }
            note("Tidings reads \(source.title) while it's on. A bot you choose here can also read it when it helps, such as \(source.id == "health" ? "a training plan or your morning brief" : "knowing whether you've left work").")
        }
    }

    private func readerBinding(_ source: String, _ profile: String) -> Binding<Bool> {
        Binding(get: { watching?.sources.first { $0.id == source }?.readers?.contains(profile) ?? false },
                set: { value in
                    Task {
                        await change(readers: [source: [profile: value]]) { next in
                            guard let index = next.sources.firstIndex(where: { $0.id == source }) else { return }
                            var chosen = Set(next.sources[index].readers ?? [])
                            if value { chosen.insert(profile) } else { chosen.remove(profile) }
                            next.sources[index].readers = chosen.sorted()
                        }
                    }
                })
    }

    private func sourceBinding(_ source: Watching.Source) -> Binding<Bool> {
        Binding(get: { watching?.sources.first { $0.id == source.id }?.on ?? false },
                set: { value in
                    Task {
                        // Calendar and Reminders are read on this device, so it needs access before it can share them.
                        if value, source.id == "health" || source.id == "location" {
                            let integration = source.id == "health" ? Integrations.health : Integrations.places
                            guard Integrations.isOn(integration, default: false) else {
                                errorText = "Turn on \(source.title) under Integrations first."
                                return
                            }
                            // Asked here too, in case the sheet was dismissed when the integration went on.
                            if source.id == "health" {
                                _ = await HealthSummary.shared.requestAccess()
                            } else if !Places.shared.canWatch {
                                Places.shared.requestAccess()
                            }
                        }
                        if value, let kind = Self.appleKind(source.id) {
                            let integration = kind == .event ? Integrations.calendar : Integrations.reminders
                            guard Integrations.isOn(integration), await AppleItems.shared.requestAccess(kind) else {
                                errorText = Integrations.isOn(integration)
                                    ? "Hermit can't read \(source.title). Allow it for Hermit in the Settings app."
                                    : "Turn on \(source.title) under Integrations first."
                                return
                            }
                        }
                        await change(sources: [source.id: value]) { next in
                            if let index = next.sources.firstIndex(where: { $0.id == source.id }) { next.sources[index].on = value }
                        }
                    }
                })
    }

    private func connectorBinding(_ bot: String, _ name: String) -> Binding<Bool> {
        Binding(get: { watching?.bots.first { $0.bot == bot }?.connectors.first { $0.name == name }?.on ?? false },
                set: { value in
                    Task {
                        await change(connectors: ["\(bot)/\(name)": value]) { next in
                            guard let row = next.bots.firstIndex(where: { $0.bot == bot }),
                                  let column = next.bots[row].connectors.firstIndex(where: { $0.name == name }) else { return }
                            next.bots[row].connectors[column].on = value
                        }
                    }
                })
    }

    static func appleKind(_ source: String) -> AppleItems.Kind? {
        switch source {
        case "calendar": .event
        case "reminders": .reminder
        default: nil
        }
    }

    /// Shows the change at once, then takes the Mac's word for how things stand.
    private func change(sources: [String: Bool] = [:], connectors: [String: Bool] = [:], readers: [String: [String: Bool]] = [:],
                        _ apply: (inout Watching) -> Void) async {
        guard let api, var next = watching else { return }
        let before = watching
        apply(&next)
        watching = next
        saving = true
        errorText = nil
        defer { saving = false }
        do {
            let latest = try await api.changeWatching(sources: sources, connectors: connectors, readers: readers)
            watching = latest
            // Health and Places are read and sent only while on, so this device learns at once.
            if sources.keys.contains(where: { $0 == "health" || $0 == "location" }) {
                AppStore.deviceSourcesOn = Set(latest.sources.filter { ($0.id == "health" || $0.id == "location") && $0.on }.map(\.id))
                await store.sendDeviceData(now: true)
            }
            // Tidings reads Calendar and Reminders through these switches: refresh it, and send or take back
            // what this device shares.
            if sources.keys.contains(where: { Self.appleKind($0) != nil }), let tidings = try? await api.tidings() {
                store.take(tidings)
                await store.sendTidingsContext(now: true)
            }
        } catch {
            watching = before
            errorText = AppStore.friendly(error)
        }
    }

    private func load() async {
        guard let api else {
            errorText = "Pair Hermes first."
            return
        }
        do {
            let latest = try await api.watching()
            watching = latest
            AppStore.deviceSourcesOn = Set(latest.sources.filter { ($0.id == "health" || $0.id == "location") && $0.on }.map(\.id))
        } catch {
            errorText = (error as? APIError)?.status == 404 || error is DecodingError
                ? "Watching needs the latest Hermit bridge on your \(Host.name)." : AppStore.friendly(error)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary).padding(.leading, 18).padding(.bottom, -10)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }
}
