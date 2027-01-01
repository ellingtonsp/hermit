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

/// What turning on Call me has to move first. A call starts from the bot's chat, and the switch is kept by name, so it
/// covers every routine with that name whose results go somewhere else.
@MainActor struct CallMove {
    let profile: String
    let name: String
    /// The bot, as the inbox names it.
    let bot: String
    /// The routines that would move.
    let jobs: [Job]
    /// Notify me is off for it on this device, which also stops its calls.
    let isMuted: Bool
    let botName: (String) -> String

    /// Nil when every routine with this name already reaches the bot's chat.
    init?(name: String, profile: String, jobs: [Job], isMuted: Bool, botName: @escaping (String) -> String) {
        let elsewhere = jobs.filter { $0.name == name && !RoutineDelivery($0.deliver).reachesChat(of: profile) }
        guard !elsewhere.isEmpty else { return nil }
        (self.profile, self.name, self.isMuted, self.botName) = (profile, name, isMuted, botName)
        self.jobs = elsewhere
        bot = botName(profile)
    }

    /// Everything the yes changes: each routine, where it goes now, and its notifications when those are off.
    var question: String {
        var said = jobs.count == 1
            ? "Now: \(place(jobs[0])). A call needs its results in the bot's chat instead, for all your devices."
            : "\(jobs.count) routines have this name, and a call needs the results of each in the bot's chat instead, for all your devices:\n"
                + jobs.map { "\(when($0)). Now: \(place($0))." }.joined(separator: "\n")
        if isMuted { said += "\n\nNotify me is off for it on this \(Device.name), which also stops its calls, so that goes on too." }
        return said
    }

    /// Moves each one, whatever happens to the others. Nil when all of them moved, else which did and which didn't.
    func run(_ move: (Job) async throws -> Void) async -> String? {
        var moved: [Job] = [], left: [Job] = [], reason = ""
        for job in jobs {
            do {
                try await move(job)
                moved.append(job)
            } catch {
                left.append(job)
                reason = AppStore.friendly(error)
            }
        }
        guard !left.isEmpty else { return nil }
        let still = left.map { jobs.count == 1 ? place($0) : "\(when($0)) (\(place($0)))" }.joined(separator: ", ")
        let done = moved.isEmpty ? "" : "Moved to \(bot)'s chat: \(moved.map(when).joined(separator: ", ")). "
        return "\(done)Didn't move: \(still). Call me is still off. \(reason)"
    }

    private func place(_ job: Job) -> String { RoutineDelivery(job.deliver).words(profile: profile, name: botName) }
    private func when(_ job: Job) -> String { job.scheduleWords ?? job.scheduleText }
}

/// Settings → Notifications → Routines: each routine once, with whether it notifies and whether it calls.
/// A call starts from the bot's chat, so a routine that posts elsewhere has to move there first, which is asked.
struct RoutineAlertsSection: View {
    @Environment(AppStore.self) private var store
    @Binding var jobs: [String: [Job]]
    /// Bumped when a notification setting changes, since those are kept in UserDefaults.
    @Binding var refresh: Int
    @State private var moving: CallMove?
    /// What the last change did or why it didn't, under the routine it was for.
    @State private var said: (routine: String, text: String, failed: Bool)?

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
                ForEach(places(name, profile), id: \.self) { note("Results: \($0).") }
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
            Text(move.question)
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

    /// Where its results go, when that isn't its bot's chat. Each place once.
    private func places(_ name: String, _ profile: String) -> [String] {
        let all = same(name, profile).map { RoutineDelivery($0.deliver) }.filter { !$0.reachesChat(of: profile) }
        return Array(Set(all.map { $0.words(profile: profile, name: botName) })).sorted()
    }

    private func setRinging(_ on: Bool, name: String, profile: String) {
        said = nil
        let move = CallMove(name: name, profile: profile, jobs: jobs[profile] ?? [], isMuted: store.isRoutineMuted(profile, name), botName: botName)
        if on, let move {
            moving = move
            return
        }
        store.setRoutineRinging(on, profile: profile, routine: name)
        if !on, move == nil { said = ("\(profile)/\(name)", "It won't call. Its results still go to \(botName(profile))'s chat.", false) }
    }

    private func move(_ move: CallMove) async {
        guard let api = store.api(for: move.profile) else { return }
        let problem = await move.run { job in
            try await api.updateJob(job.id, deliver: RoutineDelivery.chat)
            if let index = jobs[move.profile]?.firstIndex(where: { $0.id == job.id }) { jobs[move.profile]?[index].deliver = RoutineDelivery.chat }
        }
        if let problem {
            said = ("\(move.profile)/\(move.name)", problem, true)
            return
        }
        if move.isMuted { store.setRoutineNotifies(true, profile: move.profile, routine: move.name) }
        store.setRoutineRinging(true, profile: move.profile, routine: move.name)
        refresh += 1
    }
}
