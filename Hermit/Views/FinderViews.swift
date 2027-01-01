import SwiftUI

/// Offers to look for projects in your chats, until you say yes or no.
struct FinderOffer: View {
    let choose: () -> Void
    let decline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Find projects in your chats", systemImage: "text.magnifyingglass")
                .font(.system(size: scaled(15), weight: .semibold))
            Text("Once a day, Hermit can read the chats you choose and suggest projects from what keeps coming up, even across bots. Nothing is added until you say so.")
                .font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
            HStack {
                Button {
                    Haptics.tap()
                    choose()
                } label: {
                    Text("Choose chats").font(.system(size: scaled(14), weight: .semibold)).foregroundStyle(Theme.pillText)
                        .padding(.horizontal, 14).frame(height: scaledHeight(32)).background(Theme.pill, in: Capsule())
                }
                Spacer(minLength: 0)
                Button("Not now", action: decline)
                    .font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline))
    }
}

/// Whether Hermit looks for projects in your chats, and in whose. Nothing changes on the Mac until a switch does.
struct FinderSettingsView: View {
    @Environment(AppStore.self) private var store
    @State var finder: ProjectList.Finder?
    var changed: (ProjectList) -> Void = { _ in }
    /// The bots chosen here, kept apart so turning it on sends the ones you see.
    @State private var bots: Set<String>?
    @State private var problem: String?
    @State private var loaded = false

    /// Only bots listed here, so one this device doesn't show is never switched on unseen.
    private var chosen: Set<String> { (bots ?? Set(finder?.bots ?? [])).intersection(store.bots.map(\.profile)) }
    private var isOn: Bool { finder?.on == true }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let finder {
                    SettingsCard {
                        ToggleRow(title: "Find projects in your chats", subtitle: "Once a day, files new cards and suggests projects from what keeps coming up",
                                  isOn: Binding(get: { isOn }, set: { on in send(on: on, bots: on ? chosen.sorted() : nil, look: on) }))
                            .disabled(!isOn && chosen.isEmpty)
                    }
                    note("Each day a model reads the last 45 days of every chat and card from the bots you choose. It's Claude Sonnet, or another Hermes has if you don't have that, at that account's cost. Cards that fit a project you have are filed there by themselves. New projects and merges wait for your yes.")
                    Text("Bots").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                    SettingsCard {
                        ForEach(store.bots) { bot in
                            ToggleRow(title: bot.name, subtitle: nil, isOn: reads(bot.profile))
                            if bot.id != store.bots.last?.id { CardDivider() }
                        }
                    }
                    if isOn {
                        SettingsCard {
                            Button {
                                Haptics.tap()
                                send(look: true)
                            } label: {
                                HStack {
                                    Text(finder.running == true ? "Looking through your chats" : "Look now").font(.system(size: scaled(18)))
                                    Spacer()
                                    if finder.running == true { ProgressView() }
                                }
                                .padding(.vertical, 14).padding(.horizontal, 18)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(finder.running == true)
                        }
                        if let status = status(finder) { note(status) }
                    }
                } else if problem == nil {
                    if loaded {
                        note("Update the Hermit plugin on your \(Host.name) in Settings to use this.")
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                    }
                }
                if let problem { note(problem) }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .navigationTitle("Find projects")
        .navigationBarTitleDisplayMode(.inline)
        .task { if finder == nil { await load() } }
        .task(id: finder?.running == true) {
            while !Task.isCancelled, finder?.running == true {
                try? await Task.sleep(for: .seconds(5))
                await load()
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }

    private func status(_ finder: ProjectList.Finder) -> String? {
        if finder.running == true { return "This takes a minute or two. Suggestions show at the top of Projects." }
        if let problem = finder.problem { return problem }
        return finder.ran.map { "Last looked \(Date(timeIntervalSince1970: $0).formatted(.relative(presentation: .named)))" }
    }

    private func reads(_ profile: String) -> Binding<Bool> {
        Binding(get: { chosen.contains(profile) }, set: { value in
            var next = chosen
            if value { next.insert(profile) } else { next.remove(profile) }
            // While it's off, a choice waits here: only turning it on lets anything be read.
            if isOn, next.isEmpty { problem = "Choose at least one bot, or turn this off."; return }
            bots = next
            if isOn { send(bots: next.sorted()) }
        })
    }

    private func send(on: Bool? = nil, bots: [String]? = nil, look: Bool = false) {
        guard let api = store.bridgeAPI else { return }
        problem = nil
        if let on { finder?.on = on }
        Task {
            do {
                take(try await api.changeFinder(on: on, bots: bots, look: look))
            } catch {
                problem = AppStore.friendly(error)
                await load()
            }
        }
    }

    private func load() async {
        guard let api = store.bridgeAPI else {
            problem = "Connect to your \(Host.name) to change this."
            return
        }
        do { take(try await api.projects()) } catch {
            guard !Task.isCancelled else { return }
            problem = AppStore.friendly(error)
        }
    }

    private func take(_ list: ProjectList) {
        finder = list.finder
        loaded = true
        changed(list)
    }
}
