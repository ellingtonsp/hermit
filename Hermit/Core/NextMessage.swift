import SwiftUI

/// A message you might send next, shown in the empty box in gray after a bot's reply. Space, Tab or its button
/// takes it into the box to edit or send, and typing or dictating goes over it. The Mac writes it.
enum NextMessage {
    /// The Mac's settings for it: the model chosen for every bot, or nil for each bot's own.
    struct Settings: Decodable, Sendable {
        struct Model: Decodable, Sendable, Hashable {
            let id: String
            let name: String
            let provider: String
        }
        var model: String?
        let models: [Model]
    }

    struct Answer: Decodable, Sendable { let text: String? }

    /// Whether what was typed takes the suggestion: a lone space or Tab in an empty box.
    static func takes(_ typed: String, into text: String) -> Bool {
        text.isEmpty && (typed == " " || typed == "\t")
    }
}

/// Asks for a suggestion when a reply is finished. A view of its own, so only it is redrawn as messages come in.
struct NextMessageLoader: View {
    let chat: ChatModel
    @Environment(AppStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Integrations.nextMessage) private var isOn = true

    private struct Ask: Equatable {
        let reply: String?
        let isActive: Bool
    }

    var body: some View {
        let wanted = isOn && store.suggestsNext(chat.bot.profile)
        Color.clear
            .accessibilityHidden(true)
            .task(id: Ask(reply: wanted ? chat.replyToFollow : nil, isActive: scenePhase == .active)) { [chat] in
                await load(wanted ? chat.replyToFollow : nil)
            }
    }

    private func load(_ reply: String?) async {
        let box = chat.composer
        guard let reply else { return box.suggestion = nil }
        // Asked once for each reply, so one you typed over doesn't come back.
        guard box.suggestedFor != reply else { return }
        box.suggestion = nil
        // A finished reply is saved and drawn again in the first moments.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, scenePhase == .active, box.isBlank, let session = chat.bot.sessionId,
              let api = store.api(for: chat.bot.profile),
              let answer = try? await api.nextMessage(session: session), !Task.isCancelled else { return }
        box.suggestedFor = reply
        // Started writing meanwhile: too late to be of use.
        if box.isBlank { box.suggestion = answer.text }
    }
}

/// In Settings, under the main switch: which model writes suggestions.
struct NextMessageModelRow: View {
    @Environment(AppStore.self) private var store
    @State private var settings: NextMessage.Settings?

    private static let own = "Each bot's own model"

    var body: some View {
        Group {
            if let settings {
                CardDivider()
                Menu {
                    choice(Self.own, id: nil, in: settings)
                    ForEach(settings.models, id: \.self) { choice("\($0.name) · \($0.provider)", id: $0.id, in: settings) }
                } label: {
                    SettingsRow(title: "Suggestions written by", subtitle: settings.models.first { $0.id == settings.model }?.name ?? Self.own,
                                showsChevron: false)
                }
                .buttonStyle(.plain)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .task { settings = try? await api?.nextMessageSettings() }
    }

    private var api: HermesAPI? { store.pairedProfiles.first.flatMap { store.api(for: $0) } }

    private func choice(_ title: String, id: String?, in settings: NextMessage.Settings) -> some View {
        Button {
            let before = self.settings
            self.settings?.model = id
            Task {
                do { self.settings = try await api?.setNextMessageModel(id) ?? before } catch { self.settings = before }
            }
        } label: {
            if settings.model == id { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }
}
