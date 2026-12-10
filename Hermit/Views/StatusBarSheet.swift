import SwiftUI

/// One bot's status bar: whether it shows, who may fill it, and how its values are arranged.
/// The bot can arrange the same things with its own tool, so this always loads what's on the Mac.
struct StatusBarSheet: View {
    let bot: Bot
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var settings: BarSettings?
    @State private var errorText: String?
    @State private var confirmingRemove = false

    nonisolated static let paces = [60, 300, 900, 3600]

    var body: some View {
        NavigationStack {
            Group {
                if let settings {
                    form(settings)
                } else if let errorText {
                    VStack(spacing: 14) {
                        Image(systemName: "slider.horizontal.3").font(.system(size: scaled(32))).foregroundStyle(Theme.tertiary)
                        Text(errorText).font(.system(size: scaled(16))).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                        Button("Try Again") { Task { await load() } }.font(.system(size: scaled(16), weight: .medium))
                    }
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Status Bar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .task { await load() }
    }

    private func form(_ settings: BarSettings) -> some View {
        Form {
            Section {
                Toggle("Show Status Bar", isOn: Binding(get: { settings.show }, set: { on in change(["show": on]) { $0.show = on } }))
            } footer: {
                Text(settings.show ? (settings.text ?? "Nothing to show yet. Ask \(bot.name) to pin something here.")
                                   : "Hidden in this chat. \(bot.name) can still keep its values up to date.")
            }
            Section {
                Toggle(bot.name, isOn: source(\.bot, "bot", settings))
                if settings.feed != nil { Toggle("Live Feed", isOn: source(\.feed, "feed", settings)) }
                Toggle("Mini Apps", isOn: source(\.app, "app", settings))
            } header: {
                Text("Who Can Update It")
            } footer: {
                Text("\(bot.name) sets values as it works. A live feed is an address your \(Host.name) reads on a schedule. Mini apps can set values while they're open.")
            }
            if let feed = settings.feed {
                Section("Live Feed") {
                    LabeledContent("Reads From", value: feed.host)
                    Picker("Refreshes", selection: Binding(get: { feed.every }, set: { pace in
                        change(["feed": ["every": pace] as [String: any Sendable]]) { $0.feed?.every = pace }
                    })) {
                        ForEach(Array(Set(Self.paces + [feed.every])).sorted(), id: \.self) { Text(Self.pace($0)).tag($0) }
                    }
                    if let at = feed.at {
                        LabeledContent("Last Read", value: Date(timeIntervalSince1970: at).formatted(date: .omitted, time: .shortened))
                    }
                    if let problem = feed.problem {
                        Text(problem).font(.system(size: scaled(14))).foregroundStyle(Theme.danger)
                    }
                    Button("Remove Feed", role: .destructive) { confirmingRemove = true }
                        .confirmationDialog("Remove the live feed? \(bot.name) can set it up again.", isPresented: $confirmingRemove, titleVisibility: .visible) {
                            Button("Remove Feed", role: .destructive) { change(["feed": NSNull()]) { $0.feed = nil } }
                        }
                }
            }
            if !settings.values.isEmpty {
                Section {
                    ForEach(settings.values) { value in
                        Toggle(isOn: Binding(get: { !value.hidden }, set: { shown in hide(value.key, !shown, settings) })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(value.text).font(.system(size: scaled(16)).monospacedDigit()).lineLimit(1)
                                Text("\(value.key) · \(from(value.source))").font(.system(size: scaled(12))).foregroundStyle(Theme.secondary).lineLimit(1)
                            }
                        }
                    }
                    .onMove { from, to in move(from, to, settings) }
                } header: {
                    Text("Values")
                } footer: {
                    Text("Drag to reorder. Switch one off to hide it without losing it.")
                }
            }
        }
        .environment(\.editMode, .constant(.active))
    }

    nonisolated static func pace(_ seconds: Int) -> String {
        switch seconds {
        case ..<120: "Every minute"
        case ..<3600: "Every \(seconds / 60) minutes"
        case 3600: "Every hour"
        default: "Every \(seconds / 3600) hours"
        }
    }

    private func from(_ source: String) -> String {
        switch source {
        case "feed": "from the live feed"
        case "app": "from a mini app"
        default: "from \(bot.name)"
        }
    }

    private func source(_ path: WritableKeyPath<BarSettings.Sources, Bool>, _ name: String, _ settings: BarSettings) -> Binding<Bool> {
        Binding(get: { settings.sources[keyPath: path] },
                set: { on in change(["sources": [name: on] as [String: any Sendable]]) { $0.sources[keyPath: path] = on } })
    }

    private func hide(_ key: String, _ hidden: Bool, _ settings: BarSettings) {
        let keys = settings.values.filter { $0.key == key ? hidden : $0.hidden }.map(\.key)
        change(["hidden": keys]) { now in
            if let index = now.values.firstIndex(where: { $0.key == key }) { now.values[index].hidden = hidden }
        }
    }

    private func move(_ from: IndexSet, _ to: Int, _ settings: BarSettings) {
        var values = settings.values
        values.move(fromOffsets: from, toOffset: to)
        change(["order": values.map(\.key)]) { $0.values = values }
    }

    /// Shows the change at once, then takes the Mac's answer as the truth.
    private func change(_ fields: [String: any Sendable], _ local: (inout BarSettings) -> Void) {
        guard var now = settings, let api = store.api(for: bot.profile) else { return }
        local(&now)
        settings = now
        Haptics.tap()
        Task {
            do {
                settings = try await api.changeBar(fields)
            } catch {
                await load()
            }
        }
    }

    private func load() async {
        errorText = nil
        guard let api = store.api(for: bot.profile) else {
            errorText = "\(bot.name) isn't connected."
            return
        }
        do {
            settings = try await api.bar()
        } catch let error as APIError where error.status == 404 {
            errorText = "Your \(Host.name)'s Hermit setup is too old for status bar settings. Update it in Settings, then try again."
        } catch {
            if settings == nil { errorText = AppStore.friendly(error) }
        }
    }
}
