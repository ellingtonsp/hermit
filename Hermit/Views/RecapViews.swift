import SwiftUI

/// Under a chat's header when you come back after a while: where things were left, to play or to read.
struct WhereWeLeftOff: View {
    /// Nil while the Mac is still writing it.
    let text: String?
    let away: String
    let player: RecapPlayer
    /// Off during a call, which has the speaker.
    let canPlay: Bool
    let play: () -> Void
    let dismiss: () -> Void
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 10) {
                if text == nil {
                    ProgressView().frame(width: 34, height: 34)
                } else {
                    Button(action: play) {
                        Group {
                            if player.state == .loading {
                                ProgressView()
                            } else {
                                Image(systemName: player.state == .playing ? "stop.fill" : "play.fill")
                                    .font(.system(size: scaled(13), weight: .bold))
                                    .contentTransition(.symbolEffect(.replace))
                            }
                        }
                        .foregroundStyle(Theme.primary)
                        .frame(width: 34, height: 34)
                        .background(Theme.fill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canPlay)
                    .opacity(canPlay ? 1 : 0.4)
                    .accessibilityLabel(player.state == .idle ? "Play summary" : "Stop")
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Where we left off").font(.system(size: scaled(15), weight: .semibold))
                    Text(text == nil ? "Catching you up" : "You were away \(away)")
                        .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                }
                Spacer(minLength: 4)
                if text != nil {
                    Image(systemName: "chevron.down").font(.system(size: scaled(12), weight: .semibold)).foregroundStyle(Theme.tertiary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.system(size: scaled(11), weight: .bold)).foregroundStyle(Theme.tertiary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .padding(-10)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            if let text, expanded {
                Text(text).font(.system(size: scaled(15))).foregroundStyle(Theme.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .transition(.opacity)
            }
            if let note = player.note {
                Text(note).font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        // It floats over the chat, whose bubbles are the same colour, so it needs an edge of its own.
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.fill, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture {
            guard text != nil else { return }
            Haptics.tap()
            withAnimation(.snappy) { expanded.toggle() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityHint(text == nil ? "" : "Shows the summary")
    }
}

/// Above Home's search field: one line across all your bots, which opens into the whole summary.
struct InboxSummaryStrip: View {
    @Environment(AppStore.self) private var store
    let overview: InboxOverview
    @State private var expanded = false
    @State private var player = RecapPlayer()

    private var line: String {
        if let text = overview.text, !text.isEmpty { return text }
        if overview.running { return "Writing your summary" }
        return overview.problem ?? "Your summary will appear here"
    }

    private var updated: String? {
        guard let at = overview.at, overview.text != nil else { return nil }
        return "Updated " + Date(timeIntervalSince1970: at).formatted(.relative(presentation: .named))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.secondary)
                    .symbolEffect(.pulse, isActive: overview.running)
                if expanded {
                    Text("Your inbox").font(.system(size: scaled(14), weight: .semibold))
                } else {
                    Text(line).font(.system(size: scaled(14))).foregroundStyle(overview.text == nil ? Theme.secondary : Theme.primary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up").font(.system(size: scaled(11), weight: .semibold)).foregroundStyle(Theme.tertiary)
                    .rotationEffect(.degrees(expanded ? 180 : 0))
                    .accessibilityHidden(true)
            }
            if expanded {
                Text(line).font(.system(size: scaled(15))).foregroundStyle(Theme.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: 10) {
                    if let text = overview.text, !text.isEmpty {
                        Button {
                            Haptics.tap()
                            player.toggle(text, voice: Recap.voice, api: store.bridgeAPI)
                        } label: {
                            Group {
                                if player.state == .loading {
                                    ProgressView()
                                } else {
                                    Image(systemName: player.state == .playing ? "stop.fill" : "play.fill")
                                        .font(.system(size: scaled(12), weight: .bold))
                                        .contentTransition(.symbolEffect(.replace))
                                }
                            }
                            .foregroundStyle(Theme.primary)
                            .frame(width: 32, height: 32)
                            .background(Theme.fill, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(player.state == .idle ? "Play summary" : "Stop")
                    }
                    Text(player.note ?? (overview.running ? "Writing a new one" : updated ?? ""))
                        .font(.system(size: scaled(12))).foregroundStyle(Theme.tertiary)
                    Spacer()
                    Button {
                        Haptics.tap()
                        Task { if let latest = try? await store.bridgeAPI?.changeOverview(nil) { store.take(latest) } }
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: scaled(13), weight: .semibold)).foregroundStyle(Theme.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                            .padding(-6)
                    }
                    .buttonStyle(.plain)
                    .disabled(overview.running)
                    .accessibilityLabel("Write a new summary")
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, expanded ? 12 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(RoundedRectangle(cornerRadius: expanded ? 20 : 17, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onTapGesture {
            Haptics.tap()
            withAnimation(.snappy) { expanded.toggle() }
            if !expanded { player.stop() }
        }
        // While the Mac is writing, look again every few seconds. Otherwise Home's own refresh is enough.
        .task(id: overview.running) {
            while overview.running, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                await store.refreshOverview()
            }
        }
        .onDisappear { player.stop() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Inbox summary")
        .accessibilityHint(expanded ? "Collapses" : "Shows the whole summary")
    }
}

/// Settings for the summary: how long a chat must sit before it's offered, and which voice reads it.
struct RecapSettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Recap.afterKey) private var afterHours = 0
    @AppStorage(Recap.voiceKey) private var voice = Recap.Voice.apple.rawValue
    @State private var status: SpeechStatus?
    /// Whether Hermes on the Mac is signed in to ChatGPT, which is what its voice needs.
    @State private var chatGPT: Bool?
    /// Which model writes summaries. It's kept with Tidings, and is the same one whether or not Tidings is on.
    @State private var tidings: Tidings?
    @State private var models: [ConfiguredModel] = []
    @State private var modelProblem: String?
    @State private var player = RecapPlayer()
    @State private var inbox = SavedChoices<InboxOverview>()

    private var voices: [(String, String)] {
        var all = [(Recap.Voice.apple.rawValue, "This \(Device.name)")]
        // Listed when the Mac can do it, and kept listed when it's the one already chosen.
        if status?.mac.available == true || voice == Recap.Voice.mac.rawValue {
            all.append((Recap.Voice.mac.rawValue, "Your \(Host.name)"))
        }
        if chatGPT == true || voice == Recap.Voice.chatgpt.rawValue {
            all.append((Recap.Voice.chatgpt.rawValue, "ChatGPT"))
        }
        if status?.openai.available == true || voice == Recap.Voice.openai.rawValue {
            all.append((Recap.Voice.openai.rawValue, "OpenAI API key"))
        }
        return all
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Summaries").font(.system(size: scaled(19)))
                }
                if let overview = inbox.shown {
                    title("Inbox")
                    SettingsCard {
                        ToggleRow(title: "Inbox summary", subtitle: "One line on Home about the bots you choose",
                                  isOn: Binding(get: { overview.on }, set: { on in change({ $0.switched(on: on) }) { $0.on = on } }))
                        if overview.on {
                            CardDivider()
                            ToggleRow(title: "Waiting on you", subtitle: "Mentions cards and approvals you haven't answered",
                                      isOn: Binding(get: { overview.waiting }, set: { on in change({ _ in ["waiting": on] }) { $0.waiting = on } }))
                        }
                    }
                    if overview.on {
                        title("Chats it reads")
                        SettingsCard {
                            ForEach(Array(overview.choices.enumerated()), id: \.element) { index, choice in
                                if index > 0 { CardDivider() }
                                ToggleRow(title: choice.name, subtitle: nil, isOn: Binding(
                                    get: { overview.bots.contains(choice.profile) },
                                    set: { include in change({ ["bots": $0.bots] }) { $0.reads(choice.profile, include) } }))
                            }
                        }
                        if overview.bots.isEmpty {
                            Text("Choose at least one. With none, there's nothing to summarize.")
                                .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                        }
                    }
                    if let problem = inbox.problem {
                        Text(problem).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                    }
                }
                title("Where we left off")
                SettingsCard {
                    menu("Offer a summary", subtitle: "When a chat hasn't been opened for", options: Recap.choices, current: afterHours) {
                        afterHours = $0
                        store.syncIntegrations(changed: ["recaps"])
                    }
                    SwitchNote(name: "recaps").padding(.horizontal, 18).padding(.bottom, 12)
                }
                Text("The time is for this \(Device.name). Off stops these on your other devices too.")
                    .font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
                if let tidings {
                    title("Model")
                    TidingsModelCard(tidings: tidings, models: models, pick: choose)
                    if let modelProblem { Text(modelProblem).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4) }
                }
                title("Voice")
                SettingsCard {
                    menu("Voice", subtitle: "Reads the summary when you press play", options: voices, current: voice) { voice = $0 }
                    CardDivider()
                    Button {
                        player.toggle("This is the voice that will read where you left off.", voice: Recap.Voice(rawValue: voice) ?? .apple,
                                      api: store.pairedProfiles.first.flatMap { store.api(for: $0) })
                    } label: {
                        SettingsRow(title: player.state == .idle ? "Play a sample" : "Stop", subtitle: player.note, showsChevron: false)
                    }
                    .buttonStyle(.plain)
                }
                Text("Your \(Host.name) has the model above write each summary, from only the chats named here or the one you opened, and keeps it until they move on. The model may be online, and Tidings uses the same one. All but the time and the voice are for every device.")
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
                Text(voiceNotes)
                    .font(.system(size: scaled(13)))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(16)
        }
        .foregroundStyle(Theme.primary)
        .background(Theme.surface)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if let api = store.bridgeAPI {
                try? await inbox.read {
                    let latest = try await api.overview()
                    store.take(latest)
                    return latest
                }
            }
            if let latest = try? await store.bridgeAPI?.tidings() {
                models = (try? await store.bridgeAPI?.configuredModels()) ?? []
                tidings = latest
            }
            guard let profile = store.pairedProfiles.first else { return }
            status = try? await store.api(for: profile)?.speechStatus()
            chatGPT = try? await store.api(for: profile)?.voiceStatus().subscription.available
        }
        .onDisappear { player.stop() }
    }

    /// What each voice is, and why one that could be here isn't.
    private var voiceNotes: String {
        var notes = ["This \(Device.name)'s voice works anywhere."]
        if status == nil {
            notes.append("Your \(Host.name)'s voice, the one Hermes is set up with, appears once the Hermit plugin on your \(Host.name) is up to date.")
        } else if status?.mac.available == true {
            notes.append("Your \(Host.name)'s voice is the one Hermes is set up with\(status?.mac.name.map { " (\($0))" } ?? "").")
        }
        if chatGPT == true {
            notes.append("ChatGPT's voice uses the ChatGPT sign-in Hermes has on your \(Host.name), opens a short call to read aloud, and asks for the microphone, which stays muted.")
        } else if chatGPT == false {
            notes.append("ChatGPT's voice appears once Hermes on your \(Host.name) is signed in to ChatGPT, which is done there with Hermes's own sign-in for OpenAI Codex.")
        }
        notes.append(status?.openai.available == true ? "The OpenAI API key voice sends the summary to OpenAI to be spoken."
                                                      : "An OpenAI API key, saved under Voice service, adds OpenAI's voice too.")
        return notes.joined(separator: " ")
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14), weight: .medium)).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }

    /// Sent to the Mac, which holds these so every device shows the same summary.
    private func change(_ fields: @escaping (InboxOverview) -> [String: any Sendable], _ apply: @escaping (inout InboxOverview) -> Void) {
        guard let api = store.bridgeAPI else { return }
        inbox.change(apply) { next in
            let latest = try await api.changeOverview(JSONSerialization.data(withJSONObject: fields(next)))
            store.take(latest)
            return latest
        }
    }

    private func choose(_ model: ConfiguredModel?) {
        guard let api = store.bridgeAPI, let body = try? JSONSerialization.data(withJSONObject: Tidings.modelFields(model)) else { return }
        Task {
            do {
                let latest = try await api.changeTidings(body)
                tidings = latest
                store.take(latest)
                modelProblem = nil
            } catch {
                modelProblem = AppStore.friendly(error)
            }
        }
    }

    private func menu<Value: Hashable>(_ title: String, subtitle: String, options: [(Value, String)], current: Value,
                                       pick: @escaping (Value) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.0) { option in
                Button { pick(option.0) } label: {
                    if option.0 == current { Label(option.1, systemImage: "checkmark") } else { Text(option.1) }
                }
            }
        } label: {
            SettingsRow(title: title, subtitle: subtitle, value: options.first { $0.0 == current }?.1, showsChevron: false)
        }
        .buttonStyle(.plain)
    }
}
