import SwiftUI

/// The watch guide: your own words on what Hermit should look out for, lines bots proposed waiting for your
/// yes, and the lines in use. Reached from Watching, Tidings' settings, and a bot's proposal notification.
struct WatchGuideView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var guide: WatchGuide?
    @State private var owner = ""
    @State private var newLine = ""
    @State private var saving = false
    @State private var errorText: String?
    /// A waiting line being reworded before it's accepted, or an accepted one being reworded.
    @State private var editing: WatchGuide.Entry?
    @State private var editText = ""

    private var api: HermesAPI? { store.bridgeAPI }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    GlassCircleButton(systemName: "chevron.left", label: "Back") { dismiss() }
                    Text("Watch guide").font(.system(size: scaled(19)))
                    if saving { ProgressView() }
                }
                note("What Hermit should look out for, in your words. Tidings reads it every run. Your bots can suggest lines, which wait here until you accept them, and your words always come first.")
                if !store.hasDeviceKey {
                    note("Changing the guide needs this device paired with its own key. Pair again from Settings to get one.")
                }
                if let errorText {
                    Text(errorText).font(.system(size: scaled(13))).foregroundStyle(Theme.danger).padding(.horizontal, 4)
                    if guide == nil {
                        Button("Try again") {
                            self.errorText = nil
                            Task { await load() }
                        }
                        .font(.system(size: scaled(15), weight: .semibold))
                        .padding(.horizontal, 4)
                    }
                }
                if let guide {
                    yourWords(guide)
                    if !guide.waiting.isEmpty { waiting(guide.waiting) }
                    lines(guide.active)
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
        .alert("Reword", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("What to look out for", text: $editText)
            Button(editing?.isWaiting == true ? "Accept" : "Save") {
                guard let entry = editing else { return }
                let text = editText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                change(["action": entry.isWaiting ? "accept" : "edit", "id": entry.id, "text": text])
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder private func yourWords(_ guide: WatchGuide) -> some View {
        title("Your words")
        SettingsCard {
            VStack(alignment: .trailing, spacing: 8) {
                TextField("What to flag and what to skip", text: $owner, axis: .vertical)
                    .lineLimit(3...10)
                    .font(.system(size: scaled(17)))
                if trimmed(owner) != guide.owner {
                    Button("Save") {
                        let words = String(trimmed(owner).prefix(guide.limit))
                        owner = words
                        change(["owner": words])
                    }
                    .font(.system(size: scaled(15), weight: .semibold))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
    }

    @ViewBuilder private func waiting(_ entries: [WatchGuide.Entry]) -> some View {
        title("Waiting for you")
        SettingsCard {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        face(entry)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.text).font(.system(size: scaled(17)))
                            Text(detail(entry)).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                        }
                    }
                    HStack(spacing: 10) {
                        Spacer()
                        Button("No") { change(["action": "decline", "id": entry.id]) }
                            .buttonStyle(.bordered)
                        Button("Reword") {
                            editText = entry.text
                            editing = entry
                        }
                        .buttonStyle(.bordered)
                        // The accent is near white in dark mode, so its label takes the background's colour.
                        Button { change(["action": "accept", "id": entry.id]) } label: {
                            Text("Accept").foregroundStyle(Theme.surface)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .font(.system(size: scaled(15), weight: .semibold))
                    .tint(Theme.primary)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                if entry.id != entries.last?.id { CardDivider() }
            }
        }
    }

    @ViewBuilder private func lines(_ entries: [WatchGuide.Entry]) -> some View {
        title("Lines")
        SettingsCard {
            ForEach(entries) { entry in
                HStack(alignment: .top, spacing: 10) {
                    face(entry)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.text).font(.system(size: scaled(17)))
                        Text(detail(entry)).font(.system(size: scaled(14))).foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        editText = entry.text
                        editing = entry
                    }
                    Button {
                        change(["action": "remove", "id": entry.id])
                    } label: {
                        Image(systemName: "xmark").font(.system(size: scaled(13), weight: .semibold))
                            .foregroundStyle(Theme.secondary).padding(6)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove")
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                CardDivider()
            }
            HStack(spacing: 10) {
                TextField("Add a line", text: $newLine)
                    .font(.system(size: scaled(17)))
                    .onSubmit(add)
                if !trimmed(newLine).isEmpty {
                    Button("Add", action: add).font(.system(size: scaled(15), weight: .semibold))
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        if entries.isEmpty {
            note("Short lines work best, like \u{201C}Replies from Dana about the lease\u{201D} or \u{201C}Anything from the school before Friday\u{201D}.")
        }
    }

    @ViewBuilder private func face(_ entry: WatchGuide.Entry) -> some View {
        if let bot = store.bots.first(where: { $0.profile == entry.by }) {
            BotFace(bot: bot, size: 28)
        } else {
            Image(systemName: entry.by == "owner" ? "person.crop.circle" : "eye")
                .font(.system(size: scaled(20))).foregroundStyle(Theme.secondary).frame(width: 28, height: 28)
        }
    }

    /// Who added it, why, how far it reaches and for how long.
    private func detail(_ entry: WatchGuide.Entry) -> String {
        var parts = [entry.by == "owner" ? "You" : store.displayName(handle: entry.by)]
        if !entry.reason.isEmpty { parts.append(entry.reason) }
        if entry.scope == "bot" { parts.append("Only for its own work") }
        if let until = entry.untilText { parts.append(until) }
        return parts.joined(separator: " · ")
    }

    private func add() {
        let text = trimmed(newLine)
        guard !text.isEmpty else { return }
        newLine = ""
        change(["action": "add", "text": text])
    }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func change(_ fields: [String: Any]) {
        guard let api, let body = try? JSONSerialization.data(withJSONObject: fields) else { return }
        let ownWords = fields["owner"] != nil
        saving = true
        errorText = nil
        Task {
            defer { saving = false }
            do {
                let latest = try await api.changeWatchGuide(body)
                guide = latest
                if ownWords { owner = latest.owner }
            } catch {
                errorText = AppStore.friendly(error)
            }
        }
    }

    private func load() async {
        guard let api else {
            errorText = "Pair Hermes first."
            return
        }
        do {
            let latest = try await api.watchGuide()
            guide = latest
            owner = latest.owner
        } catch {
            errorText = (error as? APIError)?.status == 404 || error is DecodingError
                ? "The watch guide needs the latest Hermit bridge on your \(Host.name)." : AppStore.friendly(error)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(14))).foregroundStyle(Theme.tertiary).padding(.leading, 18).padding(.bottom, -10)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: scaled(13))).foregroundStyle(Theme.secondary).padding(.horizontal, 4)
    }
}
