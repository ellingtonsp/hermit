import SwiftUI

/// Whether Hermes is well, and what to do on the computer when it isn't. A device with Computer on can also restart it, and
/// choose who may message a bot (`HermesManageView.swift`).
struct HermesHealthView: View {
    static let title = "Hermes"
    static let subtitle = "Check your bots and sign-ins"

    @Environment(AppStore.self) private var store
    @State private var health: HermesHealth?
    @State private var hermes: BridgeStatus.Hermes?
    @State private var reached = true
    @State private var loading = true
    @State private var note: String?
    @State private var lastChecked: Date?
    /// Goes up with each look, so the parts below look again too.
    @State private var looks = 0

    private var steps: [HermesHealth.Step] {
        let problem = hermes?.compatible == false ? hermes?.problem ?? "Update Hermes on your \(Host.name)." : nil
        if let health { return health.steps(compatibility: problem, host: Host.name, name: name) }
        return problem.map { [.init(title: "Hermes and Hermit don't match", detail: $0)] } ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle(Self.title)
                if let note { quiet(note) }
                if let health {
                    quiet(health.summary(steps: steps.count, compatible: hermes?.compatible))
                }
                if !steps.isEmpty {
                    SettingsCard {
                        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                            if index > 0 { CardDivider() }
                            row(step)
                        }
                    }
                }
                SettingsCard {
                    SettingsRow(title: "Hermes", value: running, showsChevron: false)
                    CardDivider()
                    SettingsRow(title: "Version", value: hermes?.version ?? unknown, showsChevron: false)
                    CardDivider()
                    SettingsRow(title: "Works with this Hermit", value: hermes.map { $0.compatible ? "Yes" : "No" } ?? unknown, showsChevron: false)
                }
                HermesRestartSection(looks: looks, name: name(profile:)) { Task { await load() } }
                if let health, !health.bots.isEmpty {
                    Text("Bots").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                    SettingsCard {
                        ForEach(Array(health.bots.enumerated()), id: \.element.profile) { index, bot in
                            if index > 0 { CardDivider() }
                            SettingsRow(title: name(bot), subtitle: bot.note, value: bot.state, showsChevron: false)
                        }
                    }
                }
                if let unknown = health?.unknownSignIns { quiet(unknown) }
                HermesPeopleSection(looks: looks, name: name(profile:))
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            looks += 1
            await load()
        }
        .task { await load() }
    }

    private var unknown: String { loading ? "Checking" : "Not known" }
    private var running: String { loading ? "Checking" : !reached ? "Can't be reached" : health?.running ?? "Not known" }

    private func name(_ bot: HermesHealth.Bot) -> String {
        store.bots.first { $0.profile == bot.profile && $0.followsBotChat }?.name ?? bot.name ?? (bot.profile == "default" ? "Your main bot" : bot.profile)
    }

    private func name(profile: String) -> String {
        name(health?.bots.first { $0.profile == profile } ?? .init(profile: profile))
    }

    private func quiet(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }

    private func row(_ step: HermesHealth.Step) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(step.title).font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
            Text(step.detail).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
            if let command = step.command {
                CommandBox(command: command).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    private func load() async {
        defer { loading = false }
        guard let api = store.bridgeAPI else { note = "Pair a bot to check Hermes."; return }
        let asking = store.hasDeviceKey || store.isDemo ? [api] : store.pairedProfiles.compactMap { store.api(for: $0) }
        async let status = try? api.bridgeStatus()
        do {
            let found = try await HermesHealth.ask(asking)
            hermes = await status?.hermes
            health = found
            health?.bots.sort { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
            lastChecked = found.map { Date(timeIntervalSince1970: $0.checked) }
            reached = true
            note = health == nil ? HermesHealth.tooOld : nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            // What was seen before may not be so now, so only the time it was seen stays.
            hermes = await status?.hermes
            health = nil
            reached = !(error is URLError)
            note = "\(HermesHealth.notChecked(since: lastChecked)) \(AppStore.friendly(error))"
        }
    }
}

extension View {
    /// HERMES_SCREEN=hermes opens this page at launch in a debug build.
    func opensHermesPage() -> some View {
        #if DEBUG
        modifier(HermesPageAtLaunch())
        #else
        self
        #endif
    }
}

#if DEBUG
private struct HermesPageAtLaunch: ViewModifier {
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .task {
                guard ProcessInfo.processInfo.environment["HERMES_SCREEN"] == "hermes" else { return }
                try? await Task.sleep(for: .seconds(2))
                shown = true
            }
            .sheet(isPresented: $shown) { NavigationStack { HermesHealthView() }.environment(AppStore.shared) }
    }
}
#endif
