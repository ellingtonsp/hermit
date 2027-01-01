import SwiftUI

/// Settings → Notifications → Calls: whether bots may ring this device, how many routines still do, and a test.
struct CallsSettingsSection: View {
    @Environment(AppStore.self) private var store
    /// How many routines are set to call, which the switch here doesn't stop.
    let ringing: Int
    @State private var testing = false
    @State private var testText: String?
    @State private var errorText: String?

    var body: some View {
        Text("Calls").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
        SettingsCard {
            ToggleRow(title: "Bots can call you",
                      subtitle: "When a bot decides something needs a talk, or you ask it to call. At most once every five minutes for each bot.",
                      isOn: Binding(get: { store.botsCanCall }, set: { store.botsCanCall = $0 }))
            if ringing > 0 {
                CardDivider()
                SettingsRow(title: ringing == 1 ? "1 routine calls you" : "\(ringing) routines call you",
                            subtitle: "When it finishes, even with the switch above off. Change it under Routines, below.",
                            showsChevron: false)
            }
            CardDivider()
            Button {
                Task { await test() }
            } label: {
                HStack {
                    Text("Try a call").font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                    Spacer()
                    if testing { ProgressView() }
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(testing || store.callToken == nil)
        }
        if let note = errorText ?? testText ?? (store.callToken == nil ? "This \(Device.name) hasn't registered for calls yet. Open Hermit again in a moment." : nil) {
            Text(note).font(.system(size: scaled(13)))
                .foregroundStyle(errorText == nil ? Theme.secondary : Theme.danger).padding(.horizontal, 4)
        }
    }

    private func test() async {
        guard let token = store.callToken, let profile = store.pairedProfiles.first, let api = store.api(for: profile) else { return }
        testing = true
        errorText = nil
        testText = nil
        defer { testing = false }
        do {
            try await api.testCall(callToken: token)
            testText = "It should ring now. Answer to talk with \(store.displayName(handle: profile))."
        } catch {
            errorText = switch (error as? APIError)?.status {
            case 404: "Update the Hermit plugin on your \(Host.name) first."
            case 502: "It didn't ring. If your notifications go through Hermit's relay, it can't carry calls: those need your own Apple push key on your \(Host.name)."
            default: AppStore.friendly(error)
            }
        }
    }
}

/// Settings → Notifications → Routines: each routine once, with whether it notifies and whether it calls.
/// A call starts from the bot's chat, so a routine that posts elsewhere has to move there first, which is asked.
struct RoutineAlertsSection: View {
    @Environment(AppStore.self) private var store
    @Binding var jobs: [String: [Job]]
    /// Bumped when a notification setting changes, since those are kept in UserDefaults.
    @Binding var refresh: Int
    @State private var moving: Move?
    /// What the last change did or why it didn't, under the routine it was for.
    @State private var said: (routine: String, text: String, failed: Bool)?

    /// A routine to call about whose results go somewhere else for now.
    private struct Move {
        let profile: String
        let name: String
        let place: String
    }

    var body: some View {
        let _ = refresh
        Text("Routines").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
        Text("For this \(Device.name). A routine that repeats posts to its bot's chat without notifying you, unless you turn on Notify me. A question with choices notifies either way, as long as its bot is on above.")
            .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
        ForEach(store.pairedProfiles.filter { !names($0).isEmpty }, id: \.self) { profile in
            Text(botName(profile)).font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
            SettingsCard {
                let names = names(profile)
                ForEach(names, id: \.self) { name in
                    row(name, profile: profile)
                    if name != names.last { CardDivider() }
                }
            }
            .disabled(store.isMuted(profile))
            .opacity(store.isMuted(profile) ? 0.5 : 1)
        }
    }

    private func row(_ name: String, profile: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: scaled(18))).foregroundStyle(Theme.primary)
                if let place = places(name, profile).first { note("Its results go to \(place).") }
            }
            Toggle(isOn: Binding(
                get: { store.routineNotifies(profile, name, keepsRunning: same(name, profile).contains(where: \.keepsRunning)) },
                set: { store.setRoutineNotifies($0, profile: profile, routine: name); refresh += 1 })) { label("Notify me") }
                .accessibilityLabel("Notify me about \(name)")
            if IncomingCalls.isSupported {
                Toggle(isOn: Binding(get: { store.isRoutineRinging(profile, name) },
                                     set: { setRinging($0, name: name, profile: profile) })) { label("Call me") }
                    .accessibilityLabel("Call me about \(name)")
                if store.isRoutineRinging(profile, name), store.isRoutineMuted(profile, name) {
                    note("Its notifications are off, so it won't call either.")
                }
            }
            if let said, said.routine == "\(profile)/\(name)" { note(said.text, failed: said.failed) }
        }
        .tint(.green)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .alert("Send \u{201C}\(name)\u{201D} to \(botName(profile))'s chat?",
               isPresented: Binding(get: { moving?.profile == profile && moving?.name == name }, set: { if !$0 { moving = nil } }),
               presenting: moving) { move in
            Button("Send There and Call Me") { Task { await self.move(move) } }
            Button("Cancel", role: .cancel) {}
        } message: { move in
            Text("Its results go to \(move.place) now. A call needs them in the bot's chat instead, for all your devices.")
        }
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(15))).foregroundStyle(Theme.secondary)
    }

    private func note(_ text: String, failed: Bool = false) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(failed ? Theme.danger : Theme.tertiary)
    }

    private func botName(_ profile: String) -> String { store.bots.first { $0.profile == profile }?.name ?? store.displayName(handle: profile) }
    /// Settings are kept by name, so two routines with one name share a row.
    private func names(_ profile: String) -> [String] { Array(Set((jobs[profile] ?? []).compactMap(\.name))).sorted() }
    private func same(_ name: String, _ profile: String) -> [Job] { (jobs[profile] ?? []).filter { $0.name == name } }

    private func places(_ name: String, _ profile: String) -> [String] {
        same(name, profile).compactMap { $0.resultsElsewhere(bot: profile, botName: botName) }
    }

    private func setRinging(_ on: Bool, name: String, profile: String) {
        said = nil
        let places = places(name, profile)
        if on, let place = places.first {
            moving = Move(profile: profile, name: name, place: place)
            return
        }
        store.setRoutineRinging(on, profile: profile, routine: name)
        if !on, places.isEmpty { said = ("\(profile)/\(name)", "It won't call. Its results still go to \(botName(profile))'s chat.", false) }
    }

    private func move(_ move: Move) async {
        guard let api = store.api(for: move.profile) else { return }
        do {
            for job in same(move.name, move.profile) where job.resultsElsewhere(bot: move.profile, botName: botName) != nil {
                try await api.sendJob(job.id, to: MorningBrief.deliver)
                if let index = jobs[move.profile]?.firstIndex(where: { $0.id == job.id }) { jobs[move.profile]?[index].deliver = MorningBrief.deliver }
            }
            store.setRoutineRinging(true, profile: move.profile, routine: move.name)
        } catch {
            said = ("\(move.profile)/\(move.name)", AppStore.friendly(error), true)
        }
    }
}
