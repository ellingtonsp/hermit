import SwiftUI

/// Settings → Notifications → Calls: whether bots may ring this device, which routines always do, and a test.
/// A ringing routine has to post to its bot's chat, so turning one on moves its results there.
struct CallsSettingsSection: View {
    @Environment(AppStore.self) private var store
    /// Each paired bot's routines, as Notifications loaded them.
    let jobs: [String: [Job]]
    @State private var testing = false
    @State private var testText: String?
    @State private var errorText: String?

    var body: some View {
        Text("Calls").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
        SettingsCard {
            ToggleRow(title: "Bots can call you",
                      subtitle: "A bot rings this \(Device.name) when it decides something needs a talk, or you ask it to. Each bot rings at most every five minutes.",
                      isOn: Binding(get: { store.botsCanCall }, set: { store.botsCanCall = $0 }))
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
        let profiles = store.pairedProfiles.filter { !(jobs[$0] ?? []).isEmpty }
        if !profiles.isEmpty {
            Text("Routines that call you").font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
            Text("When one of these finishes, its bot rings you to talk the result through, even if bots can't otherwise call.")
                .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary)
            ForEach(profiles, id: \.self) { profile in
                Text(store.displayName(handle: profile)).font(.system(size: scaled(13))).foregroundStyle(Theme.tertiary).padding(.horizontal, 4)
                SettingsCard {
                    let list = (jobs[profile] ?? []).filter { $0.name != nil }
                    ForEach(list) { job in
                        ToggleRow(title: job.name ?? "", subtitle: nil,
                                  isOn: Binding(get: { store.isRoutineRinging(profile, job.name ?? "") },
                                                set: { on in Task { await setRinging(on, job: job, profile: profile) } }))
                        if job.id != list.last?.id { CardDivider() }
                    }
                }
            }
        }
    }

    private func setRinging(_ on: Bool, job: Job, profile: String) async {
        guard let name = job.name else { return }
        errorText = nil
        // It rings once its result reaches the bot's chat. A routine kept inside Hermes never would.
        if on, job.deliver != MorningBrief.deliver, let api = store.api(for: profile) {
            do {
                try await api.updateJob(job.id, name: name, schedule: job.scheduleText, prompt: job.prompt ?? "",
                                        deliver: MorningBrief.deliver)
            } catch {
                errorText = AppStore.friendly(error)
                return
            }
        }
        store.setRoutineRinging(on, profile: profile, routine: name)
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
            errorText = (error as? APIError)?.status == 404
                ? "Calls need the latest Hermit bridge on your \(Host.name)." : AppStore.friendly(error)
        }
    }
}
