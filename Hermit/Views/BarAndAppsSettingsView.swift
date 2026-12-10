import SwiftUI

/// Every bot's status bar and mini apps in one place, so nothing a bot pins or runs is hidden inside a chat.
struct BarAndAppsSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var found: [String: Entry] = [:]
    @State private var loaded = false
    @State private var editingBar: Bot?
    @State private var viewingServer: ServerChoice?
    @AppStorage(HiddenMiniApps.key) private var hiddenApps = ""

    struct Entry: Equatable {
        var bar: BarSettings?
        var apps: [MiniApp] = []
    }

    struct ServerChoice: Identifiable {
        let bot: Bot
        let app: MiniApp
        var id: String { bot.profile + "/" + app.name }
    }

    /// One row per bot, however many chats it has.
    private var bots: [Bot] {
        var seen = Set<String>()
        return store.bots.filter { seen.insert($0.profile).inserted }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                Text("A bot can pin a line of live values under its chat and keep small apps there. Choose what shows, who can update it, and which apps may run a server on your \(Host.name). A hidden app is still in the chat's ••• menu.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
                ForEach(bots) { bot in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(bot.name).font(.system(size: scaled(14), weight: .semibold)).foregroundStyle(Theme.secondary).padding(.leading, 6)
                        SettingsCard {
                            Button { editingBar = bot } label: {
                                SettingsRow(title: "Status bar", subtitle: Self.barSummary(found[bot.profile]?.bar, loaded: loaded))
                            }
                            .buttonStyle(.plain)
                            ForEach(found[bot.profile]?.apps ?? []) { app in
                                CardDivider()
                                if app.server != nil {
                                    Button { viewingServer = ServerChoice(bot: bot, app: app) } label: {
                                        SettingsRow(title: app.title, subtitle: Self.serverSummary(app.server))
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    SettingsRow(title: app.title, subtitle: "A page with no server", showsChevron: false)
                                }
                                CardDivider()
                                ToggleRow(title: "Show under the chat header", subtitle: nil,
                                          isOn: Binding(get: { !HiddenMiniApps.isHidden(app.name, profile: bot.profile, in: hiddenApps) },
                                                        set: { hiddenApps = HiddenMiniApps.set(app.name, hidden: !$0, profile: bot.profile, in: hiddenApps) }))
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .sheet(item: $editingBar, onDismiss: { Task { await load() } }) { bot in
            StatusBarSheet(bot: bot).environment(store)
        }
        .sheet(item: $viewingServer, onDismiss: { Task { await load() } }) { choice in
            NavigationStack {
                MiniAppServerPanel(app: choice.app, bot: choice.bot, server: nil) { _ in }
                    .navigationTitle(choice.app.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { viewingServer = nil } } }
            }
            .environment(store)
        }
    }

    nonisolated static func barSummary(_ bar: BarSettings?, loaded: Bool) -> String {
        guard let bar else { return loaded ? "Not available. Update Hermit on your \(Host.name)." : "Loading" }
        if !bar.show { return "Hidden" }
        return bar.text ?? "Nothing pinned yet"
    }

    nonisolated static func serverSummary(_ server: MiniApp.ServerState?) -> String {
        switch server?.state {
        case "needs_ok": "Its server is waiting for your OK"
        case "running": "Its server is running on your \(Host.name)"
        case "stopped": server?.problem ?? "Its server isn't running"
        default: server?.problem ?? "Its server can't run"
        }
    }

    private func load() async {
        await withTaskGroup(of: (String, Entry).self) { group in
            for bot in bots {
                guard let api = store.api(for: bot.profile) else { continue }
                group.addTask {
                    async let bar = try? api.bar()
                    async let apps = try? api.miniApps()
                    return (bot.profile, Entry(bar: await bar, apps: await apps ?? []))
                }
            }
            for await (profile, entry) in group where found[profile] != entry { found[profile] = entry }
        }
        loaded = true
    }
}
