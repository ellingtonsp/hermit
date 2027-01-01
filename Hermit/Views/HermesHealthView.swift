import SwiftUI

/// Whether Hermes is well, and what to do on the computer when it isn't. A device with Computer on can also restart it, and
/// choose who may message a bot (`HermesManageView.swift`).
struct HermesHealthView: View {
    static let title = "Hermes"
    static let subtitle = "Check your bots and sign-ins"

    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var check = HermesCheck()

    private var health: HermesHealth? { check.health }
    private var hermes: BridgeStatus.Hermes? { check.hermes }
    private var loading: Bool { check.loading && store.bridgeAPI != nil }
    private var bots: [HermesHealth.Bot] {
        (health?.bots ?? []).sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }

    private var steps: [HermesHealth.Step] {
        let problem = hermes?.compatible == false ? hermes?.problem ?? "Update Hermes on your \(Host.name)." : nil
        if let health { return health.steps(compatibility: problem, host: Host.name, name: name) }
        return problem.map { [.init(title: "Hermes and Hermit don't match", detail: $0)] } ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SettingsPageTitle(Self.title)
                if store.bridgeAPI == nil {
                    quiet("Pair a bot to check Hermes.")
                } else if loading {
                    quiet(HermesHealth.checking(since: check.lastChecked))
                } else if let health {
                    quiet(health.summary(steps: steps.count, compatible: hermes?.compatible))
                }
                if let note = check.note { quiet(note) }
                if check.canCheckAgain {
                    Button("Check again") { Task { await load() } }
                        .font(.system(size: scaled(15), weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .buttonStyle(.plain)
                        .padding(.horizontal, 4)
                }
                Group {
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
                }
                .opacity(stale)
                HermesRestartSection(looks: check.looks, name: name(profile:)) { Task { await load() } }
                Group {
                    if !bots.isEmpty {
                        Text("Bots").font(.system(size: scaled(15))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                        SettingsCard {
                            ForEach(Array(bots.enumerated()), id: \.element.profile) { index, bot in
                                if index > 0 { CardDivider() }
                                SettingsRow(title: name(bot), subtitle: bot.note, value: bot.state, showsChevron: false)
                            }
                        }
                    }
                    if let unknown = health?.unknownSignIns { quiet(unknown) }
                }
                .opacity(stale)
                HermesPeopleSection(looks: check.looks, name: name(profile:))
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await Task { await load() }.value }  // one of its own, since drawing the page again can end this one early
        // Starts over when the page shows again, and when the app comes back to the front with it open.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active || check.looks == 0 else { return }
            await load()
        }
    }

    /// What was seen before is dimmed while it looks again.
    private var stale: Double { loading && check.looks > 1 ? 0.45 : 1 }
    private var unknown: String { loading ? "Checking" : "Not known" }
    private var running: String { loading ? "Checking" : !check.reached ? "Can't be reached" : health?.running ?? "Not known" }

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
        guard let api = store.bridgeAPI else { return }
        await check.look(store.hasDeviceKey || store.isDemo ? [api] : store.pairedProfiles.compactMap { store.api(for: $0) })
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
